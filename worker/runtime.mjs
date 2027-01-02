const STRIPPED_HEADERS = [
  "forwarded",
  "x-forwarded-host",
  "x-forwarded-port",
  "x-forwarded-scheme",
  "x-forwarded-ssl",
];

const BYPASS_CACHE_PATHS = new Set(["/random", "/up"]);

/** @param {Request} request */
export function buildEdgeCacheKey(request) {
  const key = new URL("https://edge-cache.internal/");
  key.searchParams.set("u", request.url);
  key.searchParams.set("tf", request.headers.get("turbo-frame") || "");
  key.searchParams.set("ga", request.headers.get("x-gallery-append") || "");
  return new Request(key.toString(), { method: "GET" });
}

/** @param {Request} request */
export function shouldBypassEdgeCache(request) {
  if (request.method !== "GET") return true;
  const { pathname } = new URL(request.url);
  return BYPASS_CACHE_PATHS.has(pathname);
}

/** @param {Response} response */
export function isCacheableResponse(response) {
  if (response.status !== 200) return false;
  if (response.headers.has("set-cookie")) return false;
  const cc = (response.headers.get("cache-control") || "").toLowerCase();
  if (!cc) return false;

  let isPublic = false;
  /** @type {string | undefined} */
  let sMaxAge;
  /** @type {string | undefined} */
  let maxAge;
  for (const raw of cc.split(",")) {
    const part = raw.trim();
    if (!part) continue;
    const eq = part.indexOf("=");
    const name = eq === -1 ? part : part.slice(0, eq).trim();
    const value = eq === -1 ? "" : part.slice(eq + 1).trim().replace(/^"|"$/g, "");
    if (name === "no-store" || name === "no-cache" || name === "private") return false;
    if (name === "public") isPublic = true;
    if (name === "s-maxage") sMaxAge = value;
    if (name === "max-age") maxAge = value;
  }
  if (!isPublic) return false;

  const freshness = sMaxAge !== undefined ? sMaxAge : maxAge;
  if (freshness !== undefined && (!/^\d+$/.test(freshness) || Number(freshness) <= 0)) {
    return false;
  }
  return true;
}

/**
 * Edge-cache GET/HEAD responses in Cloudflare's cache API while keeping Turbo-Frame and
 * X-Gallery-Append variants distinct and bypassing /random and /up.
 * @param {Request} request
 * @param {() => Promise<Response>} originFetch
 * @param {{ match(req: Request): Promise<Response | undefined>; put(req: Request, res: Response): Promise<void> }} cache
 * @param {(promise: Promise<unknown>) => void} waitUntil
 */
export async function fetchWithEdgeCache(request, originFetch, cache, waitUntil) {
  if (shouldBypassEdgeCache(request)) {
    return originFetch();
  }
  const cacheKey = buildEdgeCacheKey(request);
  const cached = await cache.match(cacheKey);
  if (cached) {
    return cached;
  }
  const response = await originFetch();
  if (isCacheableResponse(response)) {
    waitUntil(cache.put(cacheKey, response.clone()));
  }
  return response;
}

/** @param {Request} request */
export function prepareRequest(request) {
  const url = new URL(request.url);
  const proto = url.protocol.slice(0, -1);
  url.protocol = "http:";
  const forwarded = new Request(url, request);
  for (const name of STRIPPED_HEADERS) {
    forwarded.headers.delete(name);
  }
  forwarded.headers.set("x-forwarded-proto", proto);
  return forwarded;
}

/**
 * @typedef {{
 *   running: boolean;
 *   images: Record<string, string>;
 *   inspect(): Promise<{ image: string } | null>;
 *   destroy(): Promise<void>;
 *   start(options: {
 *     image: string;
 *     instance: "basic";
 *     enableInternet: boolean;
 *     entrypoint: string[];
 *     env: Record<string, string>;
 *   }): void;
 *   setInactivityTimeout(ms: number): Promise<void>;
 *   getTcpPort(port: number): { fetch(input: Request | string, init?: RequestInit): Promise<Response> };
 * }} ContainerHandle
 */

export class ContainerRunner {
  /** @type {Promise<void> | undefined} */
  starting;
  /** @type {string | undefined} */
  readyImage;

  /**
   * @param {{
   *   container: ContainerHandle;
   *   port: number;
   *   inactivityTimeoutMs: number;
   *   entrypoint: string[];
   *   env: Record<string, string>;
   *   wait?: (ms: number) => Promise<void>;
   * }} config
   */
  constructor(config) {
    this.config = config;
  }

  /** @param {Request} request */
  async fetch(request) {
    const { container, port } = this.config;
    for (let attempt = 0; attempt < 3; attempt++) {
      if (!this.starting && container.running && this.readyImage === container.images.base) {
        break;
      }
      this.starting ??= this.ensureReady().finally(() => {
        this.starting = undefined;
      });
      await this.starting;
    }
    if (!container.running || this.readyImage !== container.images.base) {
      throw new Error("Container image did not stabilize");
    }
    return container.getTcpPort(port).fetch(prepareRequest(request));
  }

  async ensureReady() {
    const { container, port, inactivityTimeoutMs, entrypoint, env } = this.config;
    const wait = this.config.wait ?? ((ms) => scheduler.wait(ms));
    const targetImage = container.images.base;
    if (!targetImage) {
      throw new Error("Missing base container image");
    }
    this.readyImage = undefined;

    if (container.running) {
      const info = await container.inspect();
      if (info && info.image !== "" && info.image !== targetImage) {
        await container.destroy();
      }
    }

    if (!container.running) {
      container.start({
        image: targetImage,
        instance: "basic",
        enableInternet: true,
        entrypoint,
        env,
      });
    }
    await container.setInactivityTimeout(inactivityTimeoutMs);

    const tcpPort = container.getTcpPort(port);
    let lastError;
    for (let attempt = 0; attempt < 100; attempt++) {
      if (!container.running) {
        throw new Error("Container exited before /up became ready");
      }
      try {
        const res = await tcpPort.fetch("http://localhost/up", {
          signal: AbortSignal.timeout(1000),
        });
        await res.body?.cancel();
        if (res.ok) {
          this.readyImage = (await container.inspect())?.image || targetImage;
          return;
        }
        lastError = new Error(`/up returned ${res.status}`);
      } catch (error) {
        lastError = error;
      }
      await wait(200);
    }
    throw new Error(`Container did not become ready on port ${port}`, { cause: lastError });
  }
}
