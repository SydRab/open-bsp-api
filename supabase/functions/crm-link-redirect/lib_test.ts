import { assertEquals, assertMatch } from "jsr:@std/assert@1.0.13";
import { extractClientIp, hashIp } from "./lib.ts";

Deno.test("extractClientIp: takes the first IP in a multi-hop x-forwarded-for", () => {
  const headers = new Headers({
    "x-forwarded-for": "203.0.113.5, 10.0.0.1, 10.0.0.2",
  });
  assertEquals(extractClientIp(headers), "203.0.113.5");
});

Deno.test("extractClientIp: a single IP works the same way", () => {
  const headers = new Headers({ "x-forwarded-for": "203.0.113.5" });
  assertEquals(extractClientIp(headers), "203.0.113.5");
});

Deno.test("extractClientIp: missing header returns null, not a guess", () => {
  assertEquals(extractClientIp(new Headers()), null);
});

Deno.test("hashIp: produces a 64-char hex SHA-256 digest", async () => {
  const hash = await hashIp("203.0.113.5");
  assertMatch(hash, /^[0-9a-f]{64}$/);
});

Deno.test("hashIp: the same IP always hashes the same way", async () => {
  const a = await hashIp("203.0.113.5");
  const b = await hashIp("203.0.113.5");
  assertEquals(a, b);
});

Deno.test("hashIp: different IPs hash differently", async () => {
  const a = await hashIp("203.0.113.5");
  const b = await hashIp("203.0.113.6");
  assertEquals(a === b, false);
});
