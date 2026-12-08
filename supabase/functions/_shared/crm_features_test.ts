import { assertEquals } from "jsr:@std/assert@1.0.13";
import {
  crmFeatureEnabled,
  crmFeatureKilled,
  type FeatureClient,
} from "./crm_features.ts";

function fakeClient(result: { data: unknown; error: unknown }) {
  const calls: { fn: string; args: unknown }[] = [];
  const builder = {
    select: () => builder,
    eq: () => builder,
    maybeSingle: () => Promise.resolve(result),
  };
  const client = {
    schema: (_schema: string) => ({
      rpc: (fn: string, args: unknown) => {
        calls.push({ fn, args });
        return Promise.resolve(result);
      },
      from: () => builder,
    }),
  } as unknown as FeatureClient;
  return { client, calls };
}

Deno.test("crmFeatureEnabled: true only when the database says true", async () => {
  const on = fakeClient({ data: true, error: null });
  assertEquals(await crmFeatureEnabled("org-1", "ai_agents", on.client), true);
  assertEquals(on.calls[0], {
    fn: "_feature_enabled",
    args: { p_organization_id: "org-1", p_feature_key: "ai_agents" },
  });

  const off = fakeClient({ data: false, error: null });
  assertEquals(
    await crmFeatureEnabled("org-1", "ai_agents", off.client),
    false,
  );
});

Deno.test("crmFeatureEnabled: a failed lookup means off (fail closed)", async () => {
  const { client } = fakeClient({ data: null, error: new Error("down") });
  assertEquals(await crmFeatureEnabled("org-1", "mcp_access", client), false);
});

Deno.test("crmFeatureKilled: reads the platform kill switch", async () => {
  const killed = fakeClient({ data: { kill_switch: true }, error: null });
  assertEquals(await crmFeatureKilled("instagram", killed.client), true);
  const live = fakeClient({ data: { kill_switch: false }, error: null });
  assertEquals(await crmFeatureKilled("instagram", live.client), false);
});

Deno.test("crmFeatureKilled: a failed or missing lookup means killed (fail closed)", async () => {
  const failed = fakeClient({ data: null, error: new Error("down") });
  assertEquals(await crmFeatureKilled("instagram", failed.client), true);
  const missing = fakeClient({ data: null, error: null });
  assertEquals(await crmFeatureKilled("instagram", missing.client), true);
});
