import { DurableObject } from "cloudflare:workers";
import { prepareRequest } from "./forward.mjs";

const PORT = 8080;
const INACTIVITY_TIMEOUT_MS = 15 * 60 * 1000;

export class ThemesSite extends DurableObject<Env> {
  private starting: Promise<void> | undefined;
  private readyImage: string | undefined;

  async fetch(request: Request): Promise<Response> {
    const container = this.ctx.container!;
    if (!container.running || this.readyImage !== container.images.base) {
      this.starting ??= this.ensureReady().finally(() => {
        this.starting = undefined;
      });
      await this.starting;
    }
    return container.getTcpPort(PORT).fetch(prepareRequest(request));
  }

  private async ensureReady(): Promise<void> {
    const container = this.ctx.container!;
    const targetImage = container.images.base;

    if (container.running) {
      const info = await container.inspect();
      if (info && info.image !== "" && info.image !== targetImage) {
        this.readyImage = undefined;
        await container.destroy();
      }
    }

    if (!container.running) {
      container.start({
        image: targetImage,
        instance: "basic",
        enableInternet: true,
        entrypoint: ["/rails/bin/rails", "server", "-b", "0.0.0.0", "-p", String(PORT)],
        env: {
          CDN_BASE_URL: this.env.CDN_BASE_URL,
          SECRET_KEY_BASE: this.env.SECRET_KEY_BASE,
        },
      });
    }
    await container.setInactivityTimeout(INACTIVITY_TIMEOUT_MS);

    const port = container.getTcpPort(PORT);
    let lastError: unknown;
    for (let attempt = 0; attempt < 100; attempt++) {
      if (!container.running) {
        throw new Error("Container exited before /up became ready");
      }
      try {
        const res = await port.fetch("http://localhost/up", {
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
      await scheduler.wait(200);
    }
    throw new Error("Container did not become ready on port 8080", { cause: lastError });
  }
}

export default {
  fetch(request: Request, env: Env): Promise<Response> {
    return env.THEMES_SITE.getByName("main").fetch(request);
  },
};
