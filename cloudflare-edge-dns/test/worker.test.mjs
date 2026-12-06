import assert from "node:assert/strict";
import test from "node:test";
import worker from "../src/index.js";

const origin = "https://edge-dns.example.workers.dev";
const name = "edge.mouwei.dpdns.org";
const zoneId = "a".repeat(32);
const token = "fixture-cloudflare-api-token";
const password = "local-test-admin-password-123";
const authorization = "Basic " + Buffer.from(`admin:${password}`).toString("base64");
const env = {
  CF_ZONE_ID: zoneId,
  CF_API_TOKEN: token,
  ADMIN_PASSWORD: password,
  DNS_RECORD_NAME: name,
  DNS_TTL: "60",
};
const record = {
  id: "b".repeat(32),
  name,
  type: "A",
  content: "104.16.1.1",
  ttl: 60,
  proxied: false,
};

function send(path, {
  method = "GET", auth = authorization, from = origin, address, contentType = "application/json",
} = {}) {
  const headers = new Headers();
  if (auth) headers.set("Authorization", auth);
  if (method === "POST") {
    headers.set("Content-Type", contentType);
    if (from) headers.set("Origin", from);
  }
  return worker.fetch(new Request(origin + path, {
    method,
    headers,
    body: method === "POST" ? JSON.stringify({ address }) : undefined,
  }), env);
}

function mockDns(t, records = [record], onWrite = () => assert.fail("unexpected DNS write")) {
  return t.mock.method(globalThis, "fetch", async (input, options) => {
    const request = new Request(input, options);
    const url = new URL(request.url);
    assert.equal(url.origin, "https://api.cloudflare.com");
    assert.equal(request.headers.get("Authorization"), `Bearer ${token}`);
    if (request.method !== "GET") return onWrite(request, url);
    assert.equal(url.pathname, `/client/v4/zones/${zoneId}/dns_records`);
    assert.equal(url.searchParams.get("name.exact"), name);
    return Response.json({
      success: true,
      result: records,
      result_info: { page: 1, total_pages: 1, count: records.length, total_count: records.length },
    });
  });
}

test("admin page is protected and the response omits secrets", async (t) => {
  const dns = mockDns(t);
  for (const auth of ["", "Basic YWRtaW46d3Jvbmc="]) {
    const response = await send("/", { auth });
    assert.equal(response.status, 401);
    assert.match(response.headers.get("WWW-Authenticate") ?? "", /^Basic /);
  }
  const page = await send("/");
  assert.equal(page.status, 200);
  assert.match(page.headers.get("Content-Type") ?? "", /^text\/html/);
  assert.match(page.headers.get("Cache-Control") ?? "", /\bno-store\b/);
  const html = await page.text();
  assert.match(html, /<form\b/);
  assert.ok(!html.includes(token));
  assert.ok(!html.includes(password));
  assert.equal(dns.mock.callCount(), 0);
});

test("reads the exact DNS record as an authenticated request", async (t) => {
  const dns = mockDns(t, [
    record,
    { ...record, id: "c".repeat(32), type: "TXT", content: "unrelated data" },
  ]);
  const response = await send("/api/dns");
  assert.equal(response.status, 200);
  const { name: hostname, address, type, ttl } = await response.json();
  assert.deepEqual({ name: hostname, address, type, ttl }, { name, address: record.content, type: "A", ttl: 60 });
  assert.equal(dns.mock.callCount(), 1);
});

test("rejects unauthenticated, cross-origin, and malformed submissions before any DNS write", async (t) => {
  const dns = mockDns(t);
  const address = "104.16.1.2";
  const unauthenticated = await send("/api/dns", { method: "POST", auth: "", address });
  assert.equal(unauthenticated.status, 401);
  for (const from of [null, "https://attacker.example.invalid"]) {
    const response = await send("/api/dns", { method: "POST", from, address });
    assert.equal(response.status, 403);
  }
  const wrongType = await send("/api/dns", { method: "POST", address, contentType: "text/plain" });
  assert.equal(wrongType.status, 415);
  for (const invalid of [
    "https://104.16.1.2", "104.16.1.2:443", "104.16.1.256", "104.016.1.2", "2606:4700::zz",
  ]) {
    const response = await send("/api/dns", { method: "POST", address: invalid });
    assert.equal(response.status, 400);
  }
  assert.ok(dns.mock.calls.every(({ arguments: [input, options] }) => new Request(input, options).method === "GET"));
});

test("leaves conflicting DNS records alone", async (t) => {
  for (const [label, records] of [
    ["missing initial record", []],
    ["CNAME", [{ ...record, type: "CNAME", content: "service.example.invalid" }]],
    ["proxied", [{ ...record, proxied: true }]],
    ["multiple address records", [record, { ...record, id: "c".repeat(32), content: "104.16.1.2" }]],
  ]) {
    await t.test(label, async (child) => {
      const dns = mockDns(child, records);
      const response = await send("/api/dns", { method: "POST", address: "104.16.1.3" });
      assert.equal(response.status, 409);
      assert.equal(dns.mock.callCount(), 1);
    });
  }
});

test("edits an IPv4 address in place and skips writes for the unchanged address", async (t) => {
  const address = "104.16.1.3";
  const path = `/client/v4/zones/${zoneId}/dns_records/${record.id}`;
  const dns = mockDns(t, [record], async (request, url) => {
    assert.equal(request.method, "PATCH");
    assert.equal(url.pathname, path);
    const body = await request.json();
    assert.deepEqual(body, { name, content: address, type: "A", ttl: 60, proxied: false });
    return Response.json({ success: true, result: { ...body, id: record.id } });
  });
  const unchanged = await send("/api/dns", { method: "POST", address: record.content });
  assert.equal(unchanged.status, 200);
  assert.equal(dns.mock.callCount(), 1);
  const updated = await send("/api/dns", { method: "POST", address });
  assert.equal(updated.status, 200);
  const result = await updated.json();
  assert.deepEqual({ name: result.name, address: result.address, type: result.type, ttl: result.ttl },
    { name, address, type: "A", ttl: 60 });
  assert.equal(dns.mock.callCount(), 3);
});

test("switches address families using one Cloudflare batch and a DNS-only record", async (t) => {
  const address = "2606:4700::1111";
  const dns = mockDns(t, [record], async (request, url) => {
    assert.equal(request.method, "POST");
    assert.equal(url.pathname, `/client/v4/zones/${zoneId}/dns_records/batch`);
    const saved = { name, content: address, type: "AAAA", ttl: 60, proxied: false };
    assert.deepEqual(await request.json(), { deletes: [{ id: record.id }], posts: [saved] });
    return Response.json({
      success: true,
      result: { deletes: [{ id: record.id }], posts: [{ ...saved, id: "c".repeat(32) }] },
    });
  });
  const response = await send("/api/dns", { method: "POST", address: "2606:4700:0:0:0:0:0:1111" });
  assert.equal(response.status, 200);
  const updated = await response.json();
  assert.deepEqual({ name: updated.name, address: updated.address, type: updated.type, ttl: updated.ttl },
    { name, address, type: "AAAA", ttl: 60 });
  assert.equal(dns.mock.callCount(), 2);
});

test("reports a Cloudflare write error without treating the DNS record as saved", async (t) => {
  const dns = mockDns(t, [record], () => Response.json({
    success: false,
    errors: [{ code: 10000, message: "Authentication error" }],
  }, { status: 403 }));
  const response = await send("/api/dns", { method: "POST", address: "104.16.1.3" });
  assert.equal(response.status, 502);
  assert.equal(dns.mock.callCount(), 2);
});
