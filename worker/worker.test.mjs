import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { ContainerRunner, buildEdgeCacheKey, fetchWithEdgeCache, prepareRequest } from "./runtime.mjs";
import { MetricsStore, isMetricsEndpoint, parseThemeInstallSlug } from "./metrics.mjs";

const dockerignoreLines = new Set(
  readFileSync(new URL("../.dockerignore", import.meta.url), "utf8").split(/\r?\n/),
);

function createFakeContainer(initialImage = "img@sha256:aaa") {
  let running = false;
  let activeImage = "";
  let healthReady = false;
  let starts = 0;
  let destroys = 0;
  /** @type {string[]} */
  const events = [];
  /** @type {(() => void) | undefined} */
  let unblockHealth;

  const container = {
    images: { base: initialImage },
    get running() {
      return running;
    },
    set running(value) {
      running = value;
    },
    async inspect() {
      return running ? { image: activeImage } : null;
    },
    async destroy() {
      destroys++;
      running = false;
      activeImage = "";
      healthReady = false;
      events.push("destroy");
    },
    start(options) {
      starts++;
      running = true;
      activeImage = options.image;
      healthReady = false;
      events.push(`start:${options.image}`);
    },
    async setInactivityTimeout() {},
    getTcpPort() {
      return {
        async fetch(input) {
          const url = typeof input === "string" ? input : input.url;
          if (url === "http://localhost/up") {
            if (!healthReady) {
              await new Promise((resolve) => {
                unblockHealth = () => {
                  healthReady = true;
                  resolve(undefined);
                };
              });
            }
            events.push("health:200");
            return new Response("ok", { status: 200 });
          }
          events.push(`request:${healthReady ? "ready" : "early"}`);
          if (!healthReady) return new Response("not ready", { status: 502 });
          return new Response("ok", { status: 200 });
        },
      };
    },
  };

  return {
    container,
    events,
    get starts() { return starts; },
    get destroys() { return destroys; },
    markHealthy() {
      healthReady = true;
      unblockHealth?.();
    },
    stop() {
      running = false;
      healthReady = false;
    },
  };
}

test("prepareRequest downgrades scheme to http, preserves host and redirect, strips spoofable headers", () => {
  const incoming = new Request("https://themes.omarchy.org/themes?q=nord", {
    redirect: "manual",
    headers: {
      forwarded: "proto=http;host=evil.example",
      "x-forwarded-host": "evil.example",
      "x-forwarded-ssl": "off",
      "x-forwarded-proto": "http",
      accept: "text/html",
    },
  });

  const forwarded = prepareRequest(incoming);
  assert.equal(forwarded.url, "http://themes.omarchy.org/themes?q=nord");
  assert.equal(forwarded.headers.get("forwarded"), null);
  assert.equal(forwarded.headers.get("x-forwarded-host"), null);
  assert.equal(forwarded.headers.get("x-forwarded-ssl"), null);
  assert.equal(forwarded.headers.get("x-forwarded-proto"), "https");
  assert.equal(forwarded.headers.get("accept"), "text/html");
  assert.equal(forwarded.redirect, "manual");
});

test("overlapping requests during a same-image restart both wait for /up", async () => {
  const fake = createFakeContainer("img@sha256:v1");
  const runner = new ContainerRunner({
    container: fake.container,
    port: 8080,
    inactivityTimeoutMs: 900_000,
    entrypoint: ["/rails/bin/rails", "server"],
    env: {},
    wait: async () => {},
  });

  // Initial cold boot succeeds, so readyImage matches images.base.
  const boot = runner.fetch(new Request("https://themes.omarchy.org/"));
  await new Promise((r) => setTimeout(r, 10));
  fake.markHealthy();
  assert.equal((await boot).status, 200);

  // Container stops after idle sleep, keeping the same target image.
  fake.stop();
  fake.events.length = 0;

  // Request 1 triggers restart (container.running flips true while /up is still pending).
  const req1 = runner.fetch(new Request("https://themes.omarchy.org/a"));
  await new Promise((r) => setTimeout(r, 10));
  assert.equal(fake.container.running, true);

  // Request 2 arrives before /up succeeds and must wait rather than hitting port 8080 early.
  const req2 = runner.fetch(new Request("https://themes.omarchy.org/b"));
  await new Promise((r) => setTimeout(r, 10));
  assert.deepEqual(fake.events, ["start:img@sha256:v1"]);

  fake.markHealthy();
  const [res1, res2] = await Promise.all([req1, req2]);
  assert.equal(res1.status, 200);
  assert.equal(res2.status, 200);
  assert.equal(fake.starts, 2);
  assert.deepEqual(fake.events, ["start:img@sha256:v1", "health:200", "request:ready", "request:ready"]);
});

test("deploying a new image destroys the stale container and starts the new image", async () => {
  const fake = createFakeContainer("img@sha256:v1");
  const runner = new ContainerRunner({
    container: fake.container,
    port: 8080,
    inactivityTimeoutMs: 900_000,
    entrypoint: ["/rails/bin/rails", "server"],
    env: {},
    wait: async () => {},
  });

  const first = runner.fetch(new Request("https://themes.omarchy.org/"));
  await new Promise((r) => setTimeout(r, 10));
  fake.markHealthy();
  assert.equal((await first).status, 200);

  // Deploy updates images.base while the old container is still running.
  fake.container.images.base = "img@sha256:v2";
  const second = runner.fetch(new Request("https://themes.omarchy.org/"));
  await new Promise((r) => setTimeout(r, 10));
  fake.markHealthy();
  assert.equal((await second).status, 200);
  assert.equal(fake.destroys, 1);
  assert.equal(fake.starts, 2);
});

test("Docker build context excludes Worker wrapper files and local dev secrets", () => {
  for (const entry of ["/.dev.vars*", "/worker"]) {
    assert.ok(dockerignoreLines.has(entry), `missing exact line ${entry} in .dockerignore`);
  }
});

test("buildEdgeCacheKey separates Turbo-Frame and X-Gallery-Append variants without query collisions", () => {
  const full = buildEdgeCacheKey(new Request("https://themes.omarchy.org/?q=nord"));
  const frame = buildEdgeCacheKey(new Request("https://themes.omarchy.org/?q=nord", {
    headers: { "turbo-frame": "gallery" },
  }));
  const append = buildEdgeCacheKey(new Request("https://themes.omarchy.org/?q=nord", {
    headers: { "x-gallery-append": "1" },
  }));
  const spoofAppend = buildEdgeCacheKey(new Request("https://themes.omarchy.org/?page=2&__edge_ga=1"));
  const realAppend = buildEdgeCacheKey(new Request("https://themes.omarchy.org/?page=2", {
    headers: { "x-gallery-append": "1" },
  }));
  assert.notEqual(full.url, frame.url);
  assert.notEqual(full.url, append.url);
  assert.notEqual(frame.url, append.url);
  assert.notEqual(spoofAppend.url, realAppend.url);
});

test("fetchWithEdgeCache caches public 200 GET responses and bypasses HEAD, /random, and /up", async () => {
  /** @type {Map<string, Response>} */
  const store = new Map();
  let originCalls = 0;
  const cache = {
    async match(req) {
      return store.get(req.url)?.clone();
    },
    async put(req, res) {
      store.set(req.url, res);
    },
  };
  /** @type {Promise<unknown>[]} */
  const pending = [];
  const waitUntil = (p) => pending.push(p);
  const origin = async () => {
    originCalls++;
    return new Response("hello", {
      status: 200,
      headers: { "cache-control": "public, max-age=300" },
    });
  };

  await fetchWithEdgeCache(new Request("https://themes.omarchy.org/", { method: "HEAD" }), origin, cache, waitUntil);
  assert.equal(store.size, 0);
  assert.equal(originCalls, 1);

  const r1 = await fetchWithEdgeCache(new Request("https://themes.omarchy.org/"), origin, cache, waitUntil);
  assert.equal(await r1.text(), "hello");
  await Promise.all(pending);
  assert.equal(originCalls, 2);

  const r2 = await fetchWithEdgeCache(new Request("https://themes.omarchy.org/"), origin, cache, waitUntil);
  assert.equal(await r2.text(), "hello");
  assert.equal(originCalls, 2);

  await fetchWithEdgeCache(new Request("https://themes.omarchy.org/random"), origin, cache, waitUntil);
  await fetchWithEdgeCache(new Request("https://themes.omarchy.org/up"), origin, cache, waitUntil);
  assert.equal(originCalls, 4);
});

function createFakeSql() {
  /** @type {Map<string, number>} */
  const daily = new Map();
  /** @type {Map<string, number>} */
  const totals = new Map();
  return {
    daily,
    totals,
    exec(query, ...bindings) {
      if (query.startsWith("CREATE TABLE")) return { toArray: () => [] };
      if (query.startsWith("INSERT INTO daily_installs")) {
        const [day, slug] = bindings;
        const k = `${day}\0${slug}`;
        daily.set(k, (daily.get(k) || 0) + 1);
        return { toArray: () => [] };
      }
      if (query.startsWith("INSERT INTO total_installs")) {
        const [slug] = bindings;
        totals.set(String(slug), (totals.get(String(slug)) || 0) + 1);
        return { toArray: () => [] };
      }
      if (query.startsWith("DELETE FROM daily_installs")) {
        const cutoff = String(bindings[0]);
        for (const k of [...daily.keys()]) {
          if (k.split("\0")[0] < cutoff) daily.delete(k);
        }
        return { toArray: () => [] };
      }
      if (query.startsWith("SELECT slug, count FROM total_installs")) {
        return { toArray: () => [...totals.entries()].map(([slug, count]) => ({ slug, count })) };
      }
      if (query.startsWith("SELECT day, slug, count FROM daily_installs")) {
        const cutoff = String(bindings[0]);
        const rows = [];
        for (const [k, count] of daily.entries()) {
          const [day, slug] = k.split("\0");
          if (day >= cutoff) rows.push({ day, slug, count });
        }
        return { toArray: () => rows };
      }
      throw new Error(`Unexpected SQL: ${query}`);
    },
  };
}

test("parseThemeInstallSlug matches live theme JSON fetches and skips crawlers", () => {
  assert.equal(
    parseThemeInstallSlug(new Request("https://cdn.themes.omarchy.org/v1/themes/nord.json", {
      headers: { "user-agent": "curl/8.12.1" },
    })),
    "nord",
  );
  assert.equal(
    parseThemeInstallSlug(new Request("https://cdn.themes.omarchy.org/v1/themes/nord.json", {
      headers: { "user-agent": "Googlebot/2.1" },
    })),
    null,
  );
  assert.equal(
    parseThemeInstallSlug(new Request("https://cdn.themes.omarchy.org/v1/catalog.json")),
    null,
  );
  assert.equal(
    parseThemeInstallSlug(new Request("https://cdn.themes.omarchy.org/v1/themes/nord.json", { method: "HEAD" })),
    null,
  );
  assert.equal(isMetricsEndpoint(new Request("https://themes.omarchy.org/api/metrics.json")), true);
  assert.equal(isMetricsEndpoint(new Request("https://themes.omarchy.org/api/metrics.json", { method: "POST" })), false);
});

test("MetricsStore deduplicates per IP/slug/day, aggregates 7d/30d/total, and prunes old rows", async () => {
  const sql = createFakeSql();
  const store = new MetricsStore({ sql, salt: "test-salt" });

  assert.equal(await store.record("nord", "1.2.3.4", new Date("2026-10-01T12:00:00Z")), true);
  assert.equal(await store.record("nord", "1.2.3.4", new Date("2026-10-01T18:00:00Z")), false);
  assert.equal(await store.record("nord", "5.6.7.8", new Date("2026-12-01T12:00:00Z")), true);
  assert.equal(await store.record("nord", "1.2.3.4", new Date("2026-12-20T12:00:00Z")), true);

  const snap = store.snapshot(new Date("2026-12-22T12:00:00Z"));
  assert.deepEqual(snap.themes.nord, { total: 3, week: 1, month: 2 });
  assert.equal(sql.daily.has("2026-10-01\0nord"), false, "rows older than 45d pruned");
});
