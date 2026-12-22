import { expect, test } from "@playwright/test";

test("private JSON is compressed before the tunnel without changing content", async ({ request, baseURL }) => {
  expect((await request.post("/api/palimpsest/auth/login", {
    headers: { Origin: baseURL! }, data: { token: "fixture-access" }
  })).status()).toBe(200);
  const path = "/api/palimpsest/api/artifacts/2026-09-15";
  const plain = await request.get(path, { headers: { "Accept-Encoding": "identity" } });
  expect(plain.status()).toBe(200);
  expect(plain.headers()["content-encoding"]).toBeUndefined();
  const compressed = await request.get(path, { headers: { "Accept-Encoding": "gzip" } });
  expect(compressed.status()).toBe(200);
  expect(compressed.headers()["content-encoding"]).toBe("gzip");
  expect(compressed.headers()["content-length"]).toBeUndefined();
  expect(compressed.headers()["cache-control"]).toContain("no-store");
  expect(compressed.headers()["vary"]).toContain("Accept-Encoding");
  expect(await compressed.json()).toEqual(await plain.json());
  const refused = await request.get(path, { headers: { "Accept-Encoding": "gzip;q=0, identity" } });
  expect(refused.headers()["content-encoding"]).toBeUndefined();
});
