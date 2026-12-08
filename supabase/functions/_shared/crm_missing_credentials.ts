// [crm] Pre-pilot hardening (2026-12-08): what the WhatsApp dispatcher does
// when a number has no stored access token (see whatsapp_credentials.ts --
// there is no platform-token fallback any more).
//
// 1. The message is marked failed, terminally (pending: null), with the
//    category "credentials_missing" and a reconnect instruction, so the
//    12-hour retry cron never picks it up again and nothing reaches Meta.
// 2. A durable public.logs error row (no token, no contact address).
// 3. crm.handle_whatsapp_credentials_missing: pauses any sending campaign
//    on this number and puts the affected recipient back in the queue (so a
//    campaign is paused, not failed recipient by recipient), then alerts the
//    owners and admins once per 24 hours.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "./types/database_types.ts";
import * as log from "./logger.ts";
import {
  MISSING_CREDENTIALS_CATEGORY,
  MISSING_CREDENTIALS_MESSAGE,
} from "./whatsapp_credentials.ts";

export function missingCredentialsStatus(now: Date) {
  return {
    pending: null,
    failed: now.toISOString(),
    errors: [
      {
        category: MISSING_CREDENTIALS_CATEGORY,
        message: MISSING_CREDENTIALS_MESSAGE,
      },
    ],
  };
}

export async function handleMissingCredentials(
  client: SupabaseClient<Database>,
  message: {
    id: string;
    organization_id: string;
    organization_address: string;
  },
): Promise<void> {
  const request_id = crypto.randomUUID();

  log.error("Dispatch failed: number has no stored access token", {
    message_id: message.id,
    organization_id: message.organization_id,
    request_id,
  });

  await client
    .from("messages")
    .update({ status: missingCredentialsStatus(new Date()) })
    .eq("id", message.id)
    .throwOnError();

  await client.from("logs").insert({
    organization_id: message.organization_id,
    organization_address: message.organization_address,
    category: "whatsapp_credentials_missing",
    service: "whatsapp",
    level: "error",
    message: MISSING_CREDENTIALS_MESSAGE,
    metadata: { message_id: message.id, request_id },
  });

  await client.schema("crm").rpc("handle_whatsapp_credentials_missing", {
    p_organization_id: message.organization_id,
    p_address: message.organization_address,
    p_message_id: message.id,
  }).throwOnError();
}
