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
