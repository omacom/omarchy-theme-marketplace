import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { prepareRequest } from "./forward.mjs";

const dockerignoreLines = new Set(
  readFileSync(new URL("../.dockerignore", import.meta.url), "utf8").split(/\r?\n/),
);

test("prepareRequest downgrades scheme to http, preserves host, strips spoofable headers, and sets x-forwarded-proto", () => {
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

test("Docker build context excludes Worker wrapper files and local dev secrets", () => {
  for (const entry of [
    "/.dev.vars*",
    "/worker",
    "/wrangler.jsonc",
    "/package.json",
    "/package-lock.json",
    "/.wrangler",
  ]) {
    assert.ok(dockerignoreLines.has(entry), `missing exact line ${entry} in .dockerignore`);
  }
});
