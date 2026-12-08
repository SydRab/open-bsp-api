// [crm] Pre-pilot hardening: a number connected through Embedded Signup
// always gets its token stored in Vault (crm.set_whatsapp_access_token,
// which records extra.access_token_secret_id -- see
// tests/database/crm_13_whatsapp_credentials.test.sql), never in extra. With
// the platform-token fallback gone, a number saved without a token could not
// send at all, so a failed token write leaves it disconnected.
import { assertEquals, assertRejects } from "jsr:@std/assert@1.0.13";
import { HTTPException } from "jsr:@hono/hono/http-exception";
import { persistConnectedNumber } from "./embedded_signup.ts";

type Call = { op: string; args: unknown };

function fakeClient(options: { rpcError?: Error } = {}) {
  const calls: Call[] = [];

  const filter = (op: string, args: unknown) => {
    calls.push({ op, args });
    const builder = {
      eq: (column: string, value: unknown) => {
        calls.push({ op: `${op}.eq`, args: [column, value] });
        return builder;
      },
      select: () => builder,
      single: () =>
        Promise.resolve({
          data: { address: "123", ...(args as object) },
          error: null,
        }),
      then: (resolve: (value: unknown) => void) =>
        resolve({ data: null, error: null }),
    };
    return builder;
  };

  const client = {
    from: (table: string) => ({
      upsert: (row: unknown) => filter(`${table}.upsert`, row),
      update: (row: unknown) => filter(`${table}.update`, row),
    }),
    schema: (schema: string) => ({
      rpc: (fn: string, args: unknown) => {
        calls.push({ op: `${schema}.rpc.${fn}`, args });
        return Promise.resolve({ data: null, error: options.rpcError ?? null });
      },
    }),
  };

  // deno-lint-ignore no-explicit-any
  return { client: client as any, calls };
}

const args = {
  address: "123",
  organization_id: "org-1",
  agent_id: null,
  access_token: "EAAtenant",
  extra: { waba_id: "waba-1", phone_number: "5550100" },
};

Deno.test("persistConnectedNumber: stores the token through Vault, never in extra", async () => {
  const { client, calls } = fakeClient();

  await persistConnectedNumber(client, args);

  const upsert = calls.find((c) => c.op === "organizations_addresses.upsert");
  const row = upsert!.args as {
    extra: Record<string, unknown>;
    status: string;
  };
  assertEquals(row.status, "connected");
  assertEquals("access_token" in row.extra, false);
  assertEquals(JSON.stringify(row).includes("EAAtenant"), false);

  const rpc = calls.find((c) => c.op === "crm.rpc.set_whatsapp_access_token");
  assertEquals(rpc?.args, {
    p_organization_id: "org-1",
    p_address: "123",
    p_access_token: "EAAtenant",
  });
});

Deno.test("persistConnectedNumber: if the token cannot be stored, the number is left disconnected", async () => {
  const { client, calls } = fakeClient({ rpcError: new Error("vault down") });

  await assertRejects(
    () => persistConnectedNumber(client, args),
    HTTPException,
    "Could not store the WhatsApp access token",
  );

  const update = calls.find((c) => c.op === "organizations_addresses.update");
  assertEquals(update?.args, { status: "disconnected" });
});
