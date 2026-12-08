// [crm] P2-02: the WhatsApp access token lives in Supabase Vault
// (crm.set_whatsapp_access_token / crm.get_whatsapp_access_token), never in
// organizations_addresses.extra directly -- extra has no column-level RLS,
// so any tenant member with row access could otherwise read a live Meta
// token straight through PostgREST.
//
// [crm] Pre-pilot hardening (2026-12-08): there is deliberately NO fallback
// to a platform-level token (the old META_SYSTEM_USER_ACCESS_TOKEN default).
// Every call -- sends, media, templates, profile, health checks -- must use
// the organization's own token, so Meta bills that organization directly
// (CLAUDE.md, "Tenant-isolated WhatsApp billing"). A number with no stored
// token fails with MissingWhatsAppCredentialsError instead.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "./types/database_types.ts";

export const MISSING_CREDENTIALS_CATEGORY = "credentials_missing";

export const MISSING_CREDENTIALS_MESSAGE =
  "This WhatsApp number has no stored access key. Reconnect it under Integrations → WhatsApp.";

export class MissingWhatsAppCredentialsError extends Error {
  readonly category = MISSING_CREDENTIALS_CATEGORY;

  constructor() {
    super(MISSING_CREDENTIALS_MESSAGE);
    this.name = "MissingWhatsAppCredentialsError";
  }
}

/** The stored token, or MissingWhatsAppCredentialsError. Never a fallback. */
export function resolveAccessToken(stored: string | null | undefined): string {
  if (typeof stored !== "string" || stored.trim() === "") {
    throw new MissingWhatsAppCredentialsError();
  }

  return stored;
}

export async function getWhatsAppAccessToken(
  client: SupabaseClient<Database>,
  organization_id: string,
  address: string,
): Promise<string> {
  const { data, error } = await client
    .schema("crm")
    .rpc("get_whatsapp_access_token", {
      p_organization_id: organization_id,
      p_address: address,
    });

  if (error) throw error;

  return resolveAccessToken(data);
}

/**
 * Like getWhatsAppAccessToken, but returns null instead of throwing when
 * the number has no stored token -- for batch jobs (health checks) that
 * handle a missing token themselves. Still never falls back.
 */
export async function findWhatsAppAccessToken(
  client: SupabaseClient<Database>,
  organization_id: string,
  address: string,
): Promise<string | null> {
  try {
    return await getWhatsAppAccessToken(client, organization_id, address);
  } catch (error) {
    if (error instanceof MissingWhatsAppCredentialsError) return null;
    throw error;
  }
}

export async function setWhatsAppAccessToken(
  client: SupabaseClient<Database>,
  organization_id: string,
  address: string,
  access_token: string,
): Promise<void> {
  const { error } = await client
    .schema("crm")
    .rpc("set_whatsapp_access_token", {
      p_organization_id: organization_id,
      p_address: address,
      p_access_token: access_token,
    });

  if (error) throw error;
}
