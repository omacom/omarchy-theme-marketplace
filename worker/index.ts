import { DurableObject } from "cloudflare:workers";
import { ContainerRunner, fetchWithEdgeCache } from "./runtime.mjs";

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
        SECRET_KEY_BASE: env.SECRET_KEY_BASE,
      },
    });
  }

  fetch(request: Request): Promise<Response> {
    return this.runner.fetch(request);
  }
}

export default {
  fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    return fetchWithEdgeCache(
      request,
      () => env.THEMES_SITE.getByName("main").fetch(request),
      caches.default,
      (promise) => ctx.waitUntil(promise),
    );
  },
};
