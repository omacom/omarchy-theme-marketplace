const STRIPPED_HEADERS = [
  "forwarded",
  "x-forwarded-host",
  "x-forwarded-ssl",
];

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
    if (this.starting || !container.running || this.readyImage !== container.images.base) {
      this.starting ??= this.ensureReady().finally(() => {
        this.starting = undefined;
      });
      await this.starting;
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
