import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { ContainerRunner, buildEdgeCacheKey, fetchWithEdgeCache, isCacheableResponse, prepareRequest } from "./runtime.mjs";
import { DatabaseSync } from "node:sqlite";
import { MetricsStore, isMetricsEndpoint, isValidThemeSlug, parseThemeInstallSlug } from "./metrics.mjs";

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
      "x-forwarded-port": "9999",
      "x-forwarded-scheme": "http",
      "x-forwarded-ssl": "off",
      "x-forwarded-proto": "http",
      accept: "text/html",
    },
  });

  const forwarded = prepareRequest(incoming);
  assert.equal(forwarded.url, "http://themes.omarchy.org/themes?q=nord");
  assert.equal(forwarded.headers.get("forwarded"), null);
  assert.equal(forwarded.headers.get("x-forwarded-host"), null);
  assert.equal(forwarded.headers.get("x-forwarded-port"), null);
  assert.equal(forwarded.headers.get("x-forwarded-scheme"), null);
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

test("waiting request restarts container when target image changes during startup", async () => {
  const fake = createFakeContainer("img@sha256:v1");
  const runner = new ContainerRunner({
    container: fake.container,
    port: 8080,
    inactivityTimeoutMs: 900_000,
    entrypoint: ["/rails/bin/rails", "server"],
    env: {},
    wait: async () => {},
  });

  const req1 = runner.fetch(new Request("https://themes.omarchy.org/a"));
  await new Promise((r) => setTimeout(r, 10));

  // Target image updates while v1 is still booting and req2 joins the wait.
  fake.container.images.base = "img@sha256:v2";
  const req2 = runner.fetch(new Request("https://themes.omarchy.org/b"));
  await new Promise((r) => setTimeout(r, 10));

  // Finish v1 health check, then v2 health check.
  fake.markHealthy();
  await new Promise((r) => setTimeout(r, 10));
  fake.markHealthy();

  const [res1, res2] = await Promise.all([req1, req2]);
  assert.equal(res1.status, 200);
  assert.equal(res2.status, 200);
  assert.equal(fake.destroys, 1);
  assert.equal(fake.starts, 2);
  assert.equal((await fake.container.inspect())?.image, "img@sha256:v2");
});

test("isCacheableResponse rejects Set-Cookie, non-token public, no-cache, and zero max-age", () => {
  assert.equal(isCacheableResponse(new Response("ok", { headers: { "cache-control": "public, max-age=300" } })), true);
  assert.equal(isCacheableResponse(new Response("ok", { headers: { "cache-control": "public, max-age=0, s-maxage=300" } })), true);
  assert.equal(isCacheableResponse(new Response("ok", { headers: { "cache-control": "public, max-age=300", "set-cookie": "s=1" } })), false);
  assert.equal(isCacheableResponse(new Response("ok", { headers: { "cache-control": "public, no-cache, max-age=300" } })), false);
  assert.equal(isCacheableResponse(new Response("ok", { headers: { "cache-control": "public, max-age=0" } })), false);
  assert.equal(isCacheableResponse(new Response("ok", { headers: { "cache-control": "public, max-age=300, s-maxage=0" } })), false);
  assert.equal(isCacheableResponse(new Response("ok", { headers: { "cache-control": "x-public, max-age=300" } })), false);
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

/** The Durable Object's `sql.exec` over a real in-memory SQLite database. */
function createSql() {
  const db = new DatabaseSync(":memory:");
  return {
    exec(query, ...bindings) {
      const rows = db.prepare(query).all(...bindings);
      return { toArray: () => rows };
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
  const sql = createSql();
  const store = new MetricsStore({ sql, salt: "test-salt" });

  assert.equal(await store.record("nord", "1.2.3.4", new Date("2026-10-01T12:00:00Z")), true);
  assert.equal(await store.record("nord", "1.2.3.4", new Date("2026-10-01T18:00:00Z")), false);
  assert.equal(await store.record("nord", "5.6.7.8", new Date("2026-12-01T12:00:00Z")), true);
  assert.equal(await store.record("nord", "1.2.3.4", new Date("2026-12-20T12:00:00Z")), true);

  const snap = store.snapshot(new Date("2026-12-22T12:00:00Z"));
  assert.deepEqual(snap.themes.nord, { total: 3, week: 1, month: 2 });
  assert.deepEqual(snap.days, { "2026-10-01": 1, "2026-12-01": 1, "2026-12-20": 1 }, "daily totals are never pruned");
  const oldRows = sql.exec("SELECT * FROM daily_installs WHERE day = ?", "2026-10-01").toArray();
  assert.equal(oldRows.length, 0, "rows older than 45d pruned");
});

test("MetricsStore fills daily totals from installs recorded before they were kept, once", async () => {
  const sql = createSql();
  sql.exec("CREATE TABLE daily_installs (day TEXT NOT NULL, slug TEXT NOT NULL, count INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (day, slug))");
  sql.exec("INSERT INTO daily_installs VALUES ('2026-12-23', 'nord', 4), ('2026-12-23', 'dune', 3), ('2026-12-24', 'nord', 2)");

  await new MetricsStore({ sql }).record("dune", "1.2.3.4", new Date("2026-12-24T12:00:00Z"));
  const restarted = new MetricsStore({ sql });
  assert.deepEqual(restarted.snapshot(new Date("2026-12-24T13:00:00Z")).days, { "2026-12-23": 7, "2026-12-24": 3 });
});

test("isValidThemeSlug rejects malformed, traversal, and oversized slugs", async () => {
  assert.equal(isValidThemeSlug("nord"), true);
  assert.equal(isValidThemeSlug("tokyo_night-2.0+dark"), true);
  assert.equal(isValidThemeSlug(""), false);
  assert.equal(isValidThemeSlug("a..b"), false);
  assert.equal(isValidThemeSlug("A-Upper"), false);
  assert.equal(isValidThemeSlug("a".repeat(129)), false);

  const sql = createSql();
  const store = new MetricsStore({ sql, salt: "test-salt" });
  assert.equal(await store.record("bad..slug", "1.2.3.4", new Date("2026-12-24T12:00:00Z")), false);
  assert.deepEqual(store.snapshot(new Date("2026-12-24T13:00:00Z")).themes, {});
});
