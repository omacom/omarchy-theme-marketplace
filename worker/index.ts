import { DurableObject } from "cloudflare:workers";
import { ContainerRunner, fetchWithEdgeCache } from "./runtime.mjs";
import { MetricsStore, isMetricsEndpoint, isValidThemeSlug, parseThemeInstallSlug } from "./metrics.mjs";

const PORT = 8080;
const INACTIVITY_TIMEOUT_MS = 15 * 60 * 1000;

export class ThemesSite extends DurableObject<Env> {
  private readonly runner: ContainerRunner;

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.runner = new ContainerRunner({
      container: ctx.container!,
      port: PORT,
      inactivityTimeoutMs: INACTIVITY_TIMEOUT_MS,
      entrypoint: ["/rails/bin/thrust", "/rails/bin/rails", "server"],
      env: {
        HTTP_PORT: String(PORT),
        CDN_BASE_URL: env.CDN_BASE_URL,
        METRICS_URL: env.METRICS_URL,
        SECRET_KEY_BASE: env.SECRET_KEY_BASE,
      },
    });
  }

  fetch(request: Request): Promise<Response> {
    return this.runner.fetch(request);
  }
}

export class ThemeMetrics extends DurableObject<Env> {
  private readonly store: MetricsStore;

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    this.store = new MetricsStore({ sql: ctx.storage.sql });
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    if (request.method === "POST" && url.pathname === "/record") {
      const payload = (await request.json().catch(() => null)) as { slug?: unknown; ip?: unknown } | null;
      const slug = typeof payload?.slug === "string" ? payload.slug : "";
      const ip = typeof payload?.ip === "string" ? payload.ip : "";
      if (!isValidThemeSlug(slug)) return new Response("bad request", { status: 400 });
      await this.store.record(slug, ip);
      return new Response(null, { status: 204 });
    }
    if (request.method === "GET" && url.pathname === "/api/metrics.json") {
      return Response.json(this.store.snapshot(), {
        headers: {
          "cache-control": "public, max-age=300, stale-while-revalidate=600",
        },
      });
    }
    return new Response("not found", { status: 404 });
  }
}

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    if (url.hostname === "cdn.themes.omarchy.org") {
      const response = await fetch(request);
      const slug = response.ok ? parseThemeInstallSlug(request) : null;
      if (slug) {
        const ip = request.headers.get("cf-connecting-ip") || "";
        ctx.waitUntil(
          env.THEME_METRICS.getByName("main")
            .fetch("https://metrics.internal/record", {
              method: "POST",
              headers: { "content-type": "application/json" },
              body: JSON.stringify({ slug, ip }),
            })
            .then((res) => {
              if (!res.ok) console.warn("[metrics] record failed", { slug, status: res.status });
            })
            .catch((err) => {
              console.warn("[metrics] record error", { slug, error: err instanceof Error ? err.message : String(err) });
            }),
        );
      }
      return response;
    }

    if (isMetricsEndpoint(request)) {
      return fetchWithEdgeCache(
        request,
        () => env.THEME_METRICS.getByName("main").fetch(request),
        caches.default,
        (promise) => ctx.waitUntil(promise),
      );
    }

    return fetchWithEdgeCache(
      request,
      () => env.THEMES_SITE.getByName("main").fetch(request),
      caches.default,
      (promise) => ctx.waitUntil(promise),
    );
  },
};
