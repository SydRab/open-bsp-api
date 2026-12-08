// [crm] Pre-pilot hardening (2026-12-08): feature kill switches checked from
// edge functions. Features the platform is not ready to support (AI
// agents, media pre-processing, Instagram, MCP access, ...) are switched
// off with crm.features.kill_switch (P1-09) and can be turned back on from
// the Admin console without a code change. The database enforces the same
// switches (10-29zv_pre_pilot_kill_switches.sql); these checks stop the
// edge functions from doing work (or spending money) for a feature that is
// off. Both fail closed: if the lookup itself fails, the feature is off.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "./types/database_types.ts";
import * as log from "./logger.ts";
import { createUnsecureClient } from "./supabase_client.ts";

export type FeatureClient = Pick<SupabaseClient<Database>, "schema">;

// Same precedence as crm.has_feature (kill switch, then override, then
// tier), without its membership check -- callers here are service-role.
export async function crmFeatureEnabled(
  organizationId: string,
  featureKey: string,
  client: FeatureClient = createUnsecureClient(),
): Promise<boolean> {
  const { data, error } = await client.schema("crm").rpc("_feature_enabled", {
    p_organization_id: organizationId,
    p_feature_key: featureKey,
  });

  if (error) {
    log.error("Feature check failed; treating the feature as off", {
      organization_id: organizationId,
      feature: featureKey,
      error,
    });
    return false;
  }

  return data === true;
}

// For routes that run before an organization is known (e.g. a public
// onboarding page): true when the platform kill switch is on.
export async function crmFeatureKilled(
  featureKey: string,
  client: FeatureClient = createUnsecureClient(),
): Promise<boolean> {
  const { data, error } = await client.schema("crm")
    .from("features")
    .select("kill_switch")
    .eq("key", featureKey)
    .maybeSingle();

  if (error || !data) {
    log.error("Feature kill-switch lookup failed; treating it as killed", {
      feature: featureKey,
      error,
    });
    return true;
  }

  return data.kill_switch;
}

export const FEATURE_UNAVAILABLE_MESSAGE =
  "This feature isn't available on this platform.";
