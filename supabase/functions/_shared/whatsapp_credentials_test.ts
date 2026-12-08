// [crm] Pre-pilot hardening: a number without its own stored token must
// never fall back to a platform token.
import {
  assertEquals,
  assertRejects,
  assertThrows,
} from "jsr:@std/assert@1.0.13";
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "./types/database_types.ts";
import {
  getWhatsAppAccessToken,
  MISSING_CREDENTIALS_CATEGORY,
  MissingWhatsAppCredentialsError,
  resolveAccessToken,
} from "./whatsapp_credentials.ts";

function fakeClient(data: string | null): SupabaseClient<Database> {
  return {
    schema: () => ({
      rpc: () => Promise.resolve({ data, error: null }),
    }),
  } as unknown as SupabaseClient<Database>;
}

Deno.test("resolveAccessToken: returns a stored token as-is", () => {
  assertEquals(resolveAccessToken("EAAtenant"), "EAAtenant");
});

Deno.test("resolveAccessToken: null, undefined and blank throw", () => {
  for (const value of [null, undefined, "", "   "]) {
    const error = assertThrows(
      () => resolveAccessToken(value),
      MissingWhatsAppCredentialsError,
    );
    assertEquals(error.category, MISSING_CREDENTIALS_CATEGORY);
  }
});

Deno.test("getWhatsAppAccessToken: uses the organization's stored token", async () => {
  assertEquals(
    await getWhatsAppAccessToken(fakeClient("EAAtenant"), "org", "123"),
    "EAAtenant",
  );
});

Deno.test("getWhatsAppAccessToken: no stored token throws even when the old platform env var is set", async () => {
  const previous = Deno.env.get("META_SYSTEM_USER_ACCESS_TOKEN");
  Deno.env.set("META_SYSTEM_USER_ACCESS_TOKEN", "EAAplatform");

  try {
    await assertRejects(
      () => getWhatsAppAccessToken(fakeClient(null), "org", "123"),
      MissingWhatsAppCredentialsError,
    );
  } finally {
    if (previous === undefined) {
      Deno.env.delete("META_SYSTEM_USER_ACCESS_TOKEN");
    } else {
      Deno.env.set("META_SYSTEM_USER_ACCESS_TOKEN", previous);
    }
  }
});
