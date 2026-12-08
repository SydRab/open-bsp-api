// [crm] P2-01: the WhatsApp webhook's processing logic, extracted verbatim
// from whatsapp-webhook/index.ts so it can run from whatsapp-webhook-
// processor (invoked async by pg_cron, same pattern as whatsapp-dispatcher)
// instead of inline in the HTTP request that Meta is waiting on. The webhook
// endpoint itself now only verifies the signature, dedupes, and stores the
// raw event — see crm.webhook_events and its own schema file comment.
import type { SupabaseClient } from "@supabase/supabase-js";
import * as log from "./logger.ts";
import {
  type ContactAddressInsert,
  type Database,
  type EditedMessage,
  type IncomingMessage,
  type Json,
  type MessageInsert,
  type MetaWebhookPayload,
  type OrganizationAddressRow,
  type OutgoingMessage,
  type OutgoingStatus,
  type WebhookEchoMessage,
  type WebhookError,
  type WebhookHistoryMessage,
  type WebhookIncomingMessage,
  type WebhookStatus,
  type WhatsAppOrganizationAddressExtra,
} from "./supabase.ts";
import {
  fetchMedia,
  MAX_STORAGE_UPLOAD_SIZE,
  uploadToStorage,
} from "./media.ts";
import { whatsappToMarkdown } from "./markdown.ts";
import { getWhatsAppAccessToken } from "./whatsapp_credentials.ts";
import {
  updateTemplateQuality,
  updateTemplateStatus,
} from "./whatsapp_templates.ts";
import {
  confirmationTextFor,
  getSetting,
  matchesKeyword,
} from "./send_policy.ts";
import { isLimitDowngraded } from "./number_health.ts";

const API_VERSION = "v24.0";

const digitsOnly = (s: string) => s.replace(/\D/g, "");

/** [crm] P2-10/P2-11: a WABA can have more than one connected number, so
 * the generic "most recent row for this waba_id" lookup used for the
 * WABA-level events (templates) is only right by coincidence for a
 * phone-number-level event. Re-resolves the SPECIFIC row by the event's
 * own display_phone_number, matched digits-only since Meta's webhook and
 * the GET endpoint's extra.phone_number (stored at connect time) aren't
 * guaranteed to use the same formatting. Falls back to `fallback` (the
 * generic lookup's result) if no exact match is found. */
async function resolveAddressByDisplayPhone(
  client: SupabaseClient<Database>,
  waba_id: string,
  display_phone_number: string,
  fallback: OrganizationAddressRow,
): Promise<OrganizationAddressRow> {
  const target = digitsOnly(display_phone_number);

  const { data: candidates } = await client
    .from("organizations_addresses")
    .select()
    .eq("extra->>waba_id", waba_id)
    .throwOnError();

  return candidates?.find((row) => {
    const rowExtra = row.extra as WhatsAppOrganizationAddressExtra | null;
    return rowExtra?.phone_number &&
      digitsOnly(rowExtra.phone_number) === target;
  }) ?? fallback;
}

/**
 * Queries the database for organization addresses and returns a map.
 * Fetches first active address per address value (ordered by created_at desc).
 */
async function buildOrgAddressMap(
  client: SupabaseClient<Database>,
  addresses: string[],
): Promise<Map<string, OrganizationAddressRow>> {
  const { data } = await client
    .from("organizations_addresses")
    .select()
    .in("address", addresses)
    .eq("status", "connected")
    .eq("service", "whatsapp")
    .order("created_at", { ascending: false })
    .throwOnError();

  // Build map, keeping only the first (most recent) address per address value
  const map = new Map<string, OrganizationAddressRow>();

  for (const row of data) {
    // Narrow the discriminated union — SELECT filtered to "whatsapp".
    //if (row.service !== "whatsapp") continue;
    if (!map.has(row.address)) {
      map.set(row.address, row);
    }
  }

  return map;
}

/**
 * Collects all unique organization addresses from a webhook payload.
 */
function collectOrgAddresses(payload: MetaWebhookPayload): Array<string> {
  const addresses = new Set<string>();

  for (const entry of payload.entry) {
    for (const { value } of entry.changes) {
      if ("metadata" in value && value.metadata?.phone_number_id) {
        addresses.add(value.metadata.phone_number_id);
      }
    }
  }

  return Array.from(addresses);
}

async function downloadMediaItem({
  organization_id,
  access_token,
  message,
  client,
}: {
  organization_id: string;
  access_token: string;
  message: MessageInsert;
  client: SupabaseClient;
}): Promise<MessageInsert> {
  if (message.content.type !== "file") {
    return message;
  }

  const media_id = message.content.file.uri;
  const filename = message.content.file.name;

  // Fetch part 1: Get the download url using the media id
  const response = await fetch(
    `https://graph.facebook.com/${API_VERSION}/${media_id}`,
    {
      headers: { Authorization: `Bearer ${access_token}` },
    },
  );

  if (!response.ok) {
    throw Error("Could not download media item from WhatsApp servers", {
      cause: await response.json().catch(() => ({})),
    });
  }

  const mediaMetadata = (await response.json()) as {
    messaging_product: "whatsapp";
    url: string;
    mime_type: string;
    sha256: string;
    file_size: number;
    id: string;
  };

  log.info("Downloading media", {
    media_id,
    file_size: mediaMetadata.file_size,
    mime_type: mediaMetadata.mime_type,
  });

  message.content.file.size = mediaMetadata.file_size;

  // Check storage upload size limit before downloading
  if (mediaMetadata.file_size > MAX_STORAGE_UPLOAD_SIZE) {
    const sizeMB = (mediaMetadata.file_size / (1000 * 1000)).toFixed(1);
    const limitMB = (MAX_STORAGE_UPLOAD_SIZE / (1000 * 1000)).toFixed(0);

    log.warn("Media file exceeds storage upload limit", {
      media_id,
      file_size: mediaMetadata.file_size,
      limit: MAX_STORAGE_UPLOAD_SIZE,
    });

    // Preserve message with original WhatsApp media reference and error status
    message.status = {
      error: `File too large: ${sizeMB} MB (limit: ${limitMB} MB)`,
    };
    return message;
  }

  // Fetch part 2: Get the file using the download url
  const file = await fetchMedia(mediaMetadata.url, access_token);

  // Store the file
  const uri = await uploadToStorage(client, organization_id, file, filename);

  message.content.file.uri = uri; // Overwrite WA media id with the internal uri

  return message;
}

/**
 * A Meta status webhook entry as the patch merged into messages.status.
 * [crm] P4-09: also keeps Meta's billing verdict (pricing.type/category) for
 * campaign "actual cost" -- extracted from the loop below so it is testable.
 * https://developers.facebook.com/documentation/business-messaging/whatsapp/pricing
 */
export function webhookStatusToOutgoingStatus(
  status: WebhookStatus,
): OutgoingStatus {
  return {
    [status.status]: new Date(parseInt(status.timestamp) * 1000).toISOString(),
    errors: status.errors,
    pricing: status.pricing,
  };
}

export function webhookMessageToIncomingMessage(
  message: WebhookIncomingMessage | WebhookEchoMessage | WebhookHistoryMessage,
): IncomingMessage | undefined {
  let re_message_id: string | undefined;
  let forwarded: boolean | undefined;

  // Handle context information for incoming messages
  if ("context" in message && message.context) {
    if (message.context.id) {
      re_message_id = message.context.id;
    }
    if (message.context.forwarded || message.context.frequently_forwarded) {
      forwarded = true;
    }
  }

  // Handle reactions - they reference a message differently
  if (message.type === "reaction") {
    re_message_id = message.reaction.message_id;
  }

  const baseMessage = {
    version: "1" as const,
    ...(re_message_id && { re_message_id }),
    ...(forwarded && { forwarded }),
    ...("referral" in message && { referral: message.referral }),
    ...("context" in message && message.context?.referred_product &&
      { referred_product: message.context.referred_product }),
  };

  switch (message.type) {
    case "text": {
      return {
        ...baseMessage,
        type: "text",
        kind: "text",
        text: whatsappToMarkdown(message.text.body),
      };
    }

    case "reaction": {
      // Cross-service reaction shape (see ReactionPart), data-only;
      // removals carry no emoji on WhatsApp (single reaction per user),
      // hence no name/unicode then.
      const emoji = message.reaction.emoji;
      return {
        ...baseMessage,
        type: "data",
        kind: "reaction",
        data: emoji
          ? { action: "added", name: emoji, unicode: emoji }
          : { action: "removed" },
      };
    }

    case "audio": {
      return {
        ...baseMessage,
        type: "file",
        kind: "audio",
        file: {
          mime_type: message.audio.mime_type,
          uri: message.audio.id, // Will be replaced with internal URI after download
          size: 0, // Will be updated after download
        },
      };
    }

    case "image": {
      return {
        ...baseMessage,
        type: "file",
        kind: "image",
        file: {
          mime_type: message.image.mime_type,
          uri: message.image.id, // Will be replaced with internal URI after download
          size: 0, // Will be updated after download
        },
        ...(message.image.caption &&
          { text: whatsappToMarkdown(message.image.caption) }),
      };
    }

    case "video": {
      return {
        ...baseMessage,
        type: "file",
        kind: "video",
        file: {
          mime_type: message.video.mime_type,
          uri: message.video.id, // Will be replaced with internal URI after download
          name: message.video.filename,
          size: 0, // Will be updated after download
        },
        ...(message.video.caption &&
          { text: whatsappToMarkdown(message.video.caption) }),
      };
    }

    case "document": {
      return {
        ...baseMessage,
        type: "file",
        kind: "document",
        file: {
          mime_type: message.document.mime_type,
          uri: message.document.id, // Will be replaced with internal URI after download
          name: message.document.filename,
          size: 0, // Will be updated after download
        },
        ...(message.document.caption &&
          { text: whatsappToMarkdown(message.document.caption) }),
      };
    }

    case "sticker": {
      return {
        ...baseMessage,
        type: "file",
        kind: "sticker",
        file: {
          mime_type: message.sticker.mime_type,
          uri: message.sticker.id, // Will be replaced with internal URI after download
          size: 0, // Will be updated after download
        },
      };
    }

    case "contacts": {
      return {
        ...baseMessage,
        type: "data",
        kind: "contacts",
        data: message.contacts,
      };
    }

    case "location": {
      return {
        ...baseMessage,
        type: "data",
        kind: "location",
        data: message.location,
      };
    }

    case "order": {
      return {
        ...baseMessage,
        type: "data",
        kind: "order",
        data: message.order,
      };
    }

    case "interactive": {
      // [crm] P2-06: nfm_reply (a completed Flow) gets its own kind so
      // response_json -- an escaped JSON string, Meta's choice, not ours --
      // is parsed once here rather than by every later reader. A malformed
      // response_json (shouldn't happen, but Meta doesn't guarantee it)
      // falls back to the raw string under `_raw` instead of throwing and
      // losing the whole webhook event.
      if (message.interactive.type === "nfm_reply") {
        const { name, body, response_json } = message.interactive.nfm_reply;
        let response: Record<string, unknown>;
        try {
          response = JSON.parse(response_json);
        } catch {
          log.warn("nfm_reply.response_json was not valid JSON", {
            response_json,
          });
          response = { _raw: response_json };
        }

        return {
          ...baseMessage,
          type: "data",
          kind: "nfm_reply",
          data: { name, body, response },
        };
      }

      return {
        ...baseMessage,
        type: "data",
        kind: "interactive",
        data: message.interactive,
      };
    }

    case "button": {
      return {
        ...baseMessage,
        type: "data",
        kind: "button",
        data: message.button,
      };
    }

    case "media_placeholder": {
      return {
        ...baseMessage,
        type: "data",
        kind: "media_placeholder",
        data: {},
      };
    }

    case "unsupported":
      return {
        ...baseMessage,
        type: "data",
        kind: "unsupported",
        data: message.unsupported,
      };

    case "system": {
      // System messages (user_changed_number / user_changed_user_id) announce a
      // phone-number / BSUID change. No-op: we never re-key here. Identifier
      // relinking is driven by the user_id_update webhook. Log for visibility.
      log.info("System message (no-op)", message);
      break;
    }

    case "errors":
    default: {
      // System and unsupported messages are not converted to IncomingMessage
      // They should be handled separately or filtered out before calling this function
      log.warn(
        `Message type "${message.type}" cannot be converted to IncomingMessage`,
        message,
      );
    }
  }
}

/**
 * Extracts the new text/caption from an edited message. WhatsApp only allows
 * editing text bodies and media captions, so that is the only field that can
 * change; returns undefined for message types we do not edit in place.
 */
function extractEditedText(message: EditedMessage): string | undefined {
  switch (message.type) {
    case "text":
      return whatsappToMarkdown(message.text.body);
    case "image":
      return message.image.caption
        ? whatsappToMarkdown(message.image.caption)
        : "";
    case "video":
      return message.video.caption
        ? whatsappToMarkdown(message.video.caption)
        : "";
    case "document":
      return message.document.caption
        ? whatsappToMarkdown(message.document.caption)
        : "";
    default:
      return undefined;
  }
}

/**
 * Everything whatsapp-webhook used to do inline after signature validation —
 * unchanged logic, moved here so whatsapp-webhook-processor can run it
 * asynchronously. Throws on the first unrecoverable DB error (upsert
 * failures); the caller is responsible for catching that, recording it on
 * the crm.webhook_events row, and leaving it for a retry.
 */
export async function processWhatsAppWebhookPayload(
  body: string,
  client: SupabaseClient<Database>,
): Promise<void> {
  const payload = JSON.parse(body) as MetaWebhookPayload;

  if (payload.object !== "whatsapp_business_account") {
    log.warn("Unexpected webhook object", { object: payload.object });
    return;
  }

  // Collect all unique organization addresses and build lookup map
  const uniqueOrgAddresses = collectOrgAddresses(payload);
  const orgAddressMap = await buildOrgAddressMap(client, uniqueOrgAddresses);

  const messages: MessageInsert[] = [];
  // [crm] P2-08: external_id + status only -- applied via
  // public.apply_message_statuses, an UPDATE-only RPC that never creates a
  // row, so none of MessageInsert's other required columns are needed here.
  const statuses: { external_id: string; status: OutgoingStatus }[] = [];
  const contacts_addresses: ContactAddressInsert[] = [];
  // Coexistence edit/revoke events modify existing rows by their ORIGINAL id,
  // so they are applied as UPDATEs after the upserts rather than batched.
  const edits: {
    original_message_id: string;
    text: string;
    timestamp: string;
  }[] = [];
  const revokes: { original_message_id: string; timestamp: string }[] = [];

  for (const entry of payload.entry) {
    const waba_id = entry.id; // WhatsApp business account ID (WABA ID)

    for (const { value, field } of entry.changes) {
      log.info(`WhatsApp ${field} payload`, value);

      if (field === "account_update") {
        // Query directly since account_update events do not populate orgAddressMap
        const { data: address } = await client
          .from("organizations_addresses")
          .select()
          .eq("extra->>waba_id", waba_id)
          .order("created_at", { ascending: false })
          .limit(1)
          .maybeSingle()
          .throwOnError();

        if (!address?.organization_id) {
          log.warn(
            "Could not log account update payload: No organization found for WABA",
            value,
          );
          continue;
        }

        log.info("Account update event", {
          organization_id: address.organization_id,
          event: value.event,
          waba_id,
        });

        await client
          .from("logs")
          .insert({
            organization_id: address.organization_id,
            category: "account_update",
            service: "whatsapp",
            level: "info",
            message: value.event.toLocaleLowerCase(),
            metadata: { waba_id, value },
          })
          .throwOnError();

        // Coexistence lifecycle: PARTNER_REMOVED and ACCOUNT_OFFBOARDED
        // disconnect the address; ACCOUNT_RECONNECTED re-enables it after the
        // client re-onboards (device switch, reinstall, or re-registration).
        const nextStatus = value.event === "PARTNER_REMOVED" ||
            value.event === "ACCOUNT_OFFBOARDED"
          ? "disconnected"
          : value.event === "ACCOUNT_RECONNECTED"
          ? "connected"
          : null;

        if (nextStatus) {
          log.info(`Account ${value.event}, setting address status`, {
            status: nextStatus,
            waba_id,
          });

          await client
            .from("organizations_addresses")
            .update({ status: nextStatus })
            .eq("organization_id", address.organization_id)
            .eq("extra->>waba_id", waba_id)
            .throwOnError();
        }
      }

      // A user's BSUID changed (previous → current), e.g. after a phone-number
      // change. We never re-key an address: instead mark the old address(es)
      // inactive and leave a `replaced_by_bsuid` trail. The new address is
      // created naturally by the first message under the new identity (phone- or
      // bsuid-keyed) and linked back to the same contact via that trail.
      if (field === "user_id_update") {
        const org = orgAddressMap.get(value.metadata.phone_number_id);

        if (!org) {
          log.warn("user_id_update: no organization for phone number", value);
          continue;
        }

        for (const update of value.user_id_update) {
          const { previous, current } = update.user_id;

          const { count } = await client
            .from("contacts_addresses")
            .update({
              status: "inactive",
              extra: { replaced_by_bsuid: current },
            }, { count: "exact" })
            .eq("organization_id", org.organization_id)
            .eq("status", "active")
            .eq("extra->>bsuid", previous)
            .throwOnError();

          log.info("user_id_update: deactivated old addresses", {
            organization_id: org.organization_id,
            previous,
            current,
            count,
          });
        }
        continue;
      }

      // [crm] P2-01: template and phone-number events are WABA-level, not
      // tied to one phone_number_id, so they resolve the organization the
      // same way account_update does — by waba_id. (P2-10 adds the
      // phone_number_quality_update branch below, which re-resolves the
      // SPECIFIC number this event is about -- a WABA can have more than
      // one connected number, and "most recent row for this waba" below is
      // only ever right for that branch by coincidence.)
      if (
        field === "message_template_status_update" ||
        field === "message_template_quality_update" ||
        field === "phone_number_quality_update" ||
        field === "phone_number_name_update"
      ) {
        const { data: address } = await client
          .from("organizations_addresses")
          .select()
          .eq("extra->>waba_id", waba_id)
          .order("created_at", { ascending: false })
          .limit(1)
          .maybeSingle()
          .throwOnError();

        if (!address?.organization_id) {
          log.warn(
            `Could not log ${field} payload: No organization found for WABA`,
            {
              waba_id,
              value,
            },
          );
          continue;
        }

        log.info(field, { organization_id: address.organization_id, value });

        await client
          .from("logs")
          .insert({
            organization_id: address.organization_id,
            category: field,
            service: "whatsapp",
            level: "info",
            message: "event" in value
              ? value.event.toLowerCase()
              : "decision" in value
              ? value.decision.toLowerCase()
              : field,
            metadata: { waba_id, value },
          })
          .throwOnError();

        // [crm] P2-04: beyond the log line above, these two also update
        // crm.templates -- the local cache the UI/MCP read instead of
        // live-fetching Meta on every view. A miss (no cached row yet) is
        // not an error: the next list sync creates the row properly.
        if (field === "message_template_status_update") {
          const previous = await updateTemplateStatus(
            client,
            address.organization_id,
            value.message_template_id.toString(),
            value.event,
            value.reason === "NONE" ? null : value.reason,
            value.message_template_category,
          );

          if (!previous) {
            log.info(
              "message_template_status_update named a template crm.templates doesn't have yet",
              { organization_id: address.organization_id, value },
            );
          } else if (
            value.message_template_category &&
            value.message_template_category !== previous.category
          ) {
            // [crm] P4-07: Meta can reclassify a template at any status
            // transition, not only at creation -- this is the ongoing
            // half of the "detects Meta reclassification" roadmap line
            // (createTemplate's own create-time check, whatsapp-management/
            // templates.ts, is the other half).
            await client.schema("crm").rpc("alert_template_category_flagged", {
              p_organization_id: address.organization_id,
              p_template_name: previous.name,
              p_language: previous.language,
              p_reason: "meta_reclassified",
              p_details: {
                declared_category: previous.category,
                assigned_category: value.message_template_category,
              },
            }).throwOnError();
          }
        } else if (field === "message_template_quality_update") {
          const updated = await updateTemplateQuality(
            client,
            address.organization_id,
            value.message_template_id.toString(),
            value.new_quality_score,
          );

          if (!updated) {
            log.info(
              "message_template_quality_update named a template crm.templates doesn't have yet",
              { organization_id: address.organization_id, value },
            );
          }
        } else if (field === "phone_number_quality_update") {
          const specific = await resolveAddressByDisplayPhone(
            client,
            waba_id,
            value.display_phone_number,
            address,
          );

          const specificExtra =
            (specific.extra ?? {}) as WhatsAppOrganizationAddressExtra;
          const newTier = value.max_daily_conversations_per_business ??
            value.current_limit;

          if (newTier) {
            const downgraded = isLimitDowngraded(
              specificExtra.messaging_limit_tier,
              newTier,
            );

            await client
              .from("organizations_addresses")
              .update({
                extra: {
                  messaging_limit_tier: newTier,
                  messaging_limit_checked_at: new Date().toISOString(),
                },
              })
              .eq("organization_id", specific.organization_id)
              .eq("address", specific.address)
              .throwOnError();

            if (downgraded) {
              await client
                .from("logs")
                .insert({
                  organization_id: specific.organization_id,
                  organization_address: specific.address,
                  category: "whatsapp_number_quality",
                  service: "whatsapp",
                  level: "warning",
                  message:
                    `WhatsApp messaging limit downgraded from ${specificExtra.messaging_limit_tier} to ${newTier}`,
                })
                .throwOnError();

              // [crm] P2-10 follow-up: same owner/admin WhatsApp alert as
              // the quality-rating poller (number_health.ts) -- the logs
              // row above alone never reached anyone.
              await client.schema("crm").rpc("alert_number_health_degraded", {
                p_organization_id: specific.organization_id,
                p_address: specific.address,
                p_issue: "messaging_limit",
                p_current: newTier,
                ...(specificExtra.messaging_limit_tier
                  ? { p_previous: specificExtra.messaging_limit_tier }
                  : {}),
              }).throwOnError();
            }
          }
        } else if (field === "phone_number_name_update") {
          // [crm] P2-11: same multi-number resolution fix as
          // phone_number_quality_update above -- this event is also
          // phone-number-level, not WABA-level.
          const specific = await resolveAddressByDisplayPhone(
            client,
            waba_id,
            value.display_phone_number,
            address,
          );

          await client
            .from("organizations_addresses")
            .update({
              extra: {
                name_status: value.decision,
                requested_verified_name: value.requested_verified_name,
                name_rejection_reason: value.rejection_reason,
                name_checked_at: new Date().toISOString(),
              },
            })
            .eq("organization_id", specific.organization_id)
            .eq("address", specific.address)
            .throwOnError();

          if (value.decision === "REJECTED") {
            await client
              .from("logs")
              .insert({
                organization_id: specific.organization_id,
                organization_address: specific.address,
                category: "whatsapp_display_name",
                service: "whatsapp",
                level: "warning",
                message:
                  `WhatsApp display name change rejected: "${value.requested_verified_name}" (${
                    value.rejection_reason ?? "unknown reason"
                  })`,
              })
              .throwOnError();
          }
        }

        continue;
      }

      if (!("metadata" in value)) {
        continue;
      }

      const errors: Omit<WebhookError, "href">[] = [];

      const orgAddressRow = orgAddressMap.get(value.metadata!.phone_number_id); // WhatsApp business account phone number id

      if (!orgAddressRow) {
        log.warn("No organization address");
        continue;
      }

      // TODO: whatsapp coexistence privacy feature: skip storing messages from stored contacts

      const organization_id = orgAddressRow.organization_id;
      const organization_address = orgAddressRow.address;

      if (
        (field === "messages" || field === "smb_message_echoes" ||
          field === "history") && "contacts" in value
      ) {
        // Both incoming and status (sent/delivered/read) payloads carry contacts;
        // status contacts is optional (omitted for failed), hence `?? []`.
        for (const contact of value.contacts ?? []) {
          contacts_addresses.push({
            organization_id,
            organization_address,
            address: contact.wa_id ?? contact.user_id,
            service: "whatsapp",
            extra: {
              name: contact.profile?.name,
              username: contact.profile?.username,
              phone_number: contact.wa_id,
              bsuid: contact.user_id,
              address_type: contact.wa_id ? "phone" : "bsuid",
            },
          });
        }
      }

      if (
        (field === "messages" || field === "history") && "messages" in value
      ) {
        for (const webhookMessage of value.messages ?? []) {
          // Payload-literal keying: prefer the phone number, fall back to the
          // BSUID (present only-phone-less for username users). The conversation
          // is created/looked up on this address and never re-keyed.
          const contact_address = webhookMessage.from ??
            webhookMessage.from_user_id;

          if (webhookMessage.type === "errors") {
            errors.push(...webhookMessage.errors);
            continue;
          }

          // ---- Revoke (deletion): merge a `deleted` status onto the original
          // row. Coexistence-only event.
          if (webhookMessage.type === "revoke") {
            revokes.push({
              original_message_id: webhookMessage.revoke.original_message_id,
              timestamp: new Date(webhookMessage.timestamp * 1000)
                .toISOString(),
            });
            continue;
          }

          // ---- Edit: replace the text/caption of the original row in place.
          // Coexistence-only event. WhatsApp only lets users edit text or media
          // captions, so the media itself is unchanged — update just the text
          // leaf (merged in) and leave the stored file alone.
          if (webhookMessage.type === "edit") {
            const text = extractEditedText(webhookMessage.edit.message);
            if (text === undefined) {
              log.warn(
                "Unsupported edited message type",
                webhookMessage.edit.message,
              );
              continue;
            }
            edits.push({
              original_message_id: webhookMessage.edit.original_message_id,
              text,
              timestamp: new Date(webhookMessage.timestamp * 1000)
                .toISOString(),
            });
            continue;
          }

          const content = webhookMessageToIncomingMessage(webhookMessage);

          if (!content) {
            continue;
          }

          // [crm] P2-05/P4-02: "STOP/unsubscribe is honored instantly"
          // (CLAUDE.md); P4-02 adds the START/opt-back-in half and a
          // confirmation reply for either. Live inbound text only -- this
          // branch is the one case with a real sender_address (echoes/
          // history below are not from the contact). Recorded regardless
          // of the contact's current status: a status change is always
          // safe to write, and crm.get_consent_status reads the latest
          // row either way.
          if (content.type === "text") {
            const [optOutKeywords, optInKeywords] = await Promise.all([
              getSetting<string[]>(
                client,
                organization_id,
                "compliance.opt_out_keywords",
              ),
              getSetting<string[]>(
                client,
                organization_id,
                "compliance.opt_in_keywords",
              ),
            ]);

            const matchedOut = matchesKeyword(content.text, optOutKeywords);
            const matchedIn = matchedOut
              ? null
              : matchesKeyword(content.text, optInKeywords);
            const matched = matchedOut ?? matchedIn;
            const status = matchedOut ? "opted_out" : "opted_in";

            if (matched) {
              log.info("Inbound opt-out/opt-in keyword matched", {
                organization_id,
                organization_address,
                contact_address,
                matched,
                status,
              });

              await client.schema("crm").rpc("record_consent_event", {
                p_organization_id: organization_id,
                p_organization_address: organization_address,
                p_service: "whatsapp",
                p_address: contact_address,
                p_status: status,
                p_source: "keyword",
                p_keyword_matched: matched,
              }).throwOnError();

              // A plain free-form reply, not a template: always sent within
              // the 24h window (it IS the reply to this very message), so
              // checkSendPolicy's window-only rule for non-template sends
              // applies -- never blocked by the status we just recorded.
              messages.push({
                organization_id,
                service: "whatsapp",
                organization_address,
                conversation_address: contact_address,
                sender_address: null,
                content: {
                  version: "1",
                  type: "text",
                  kind: "text",
                  text: confirmationTextFor(status, matched),
                },
                timestamp: new Date().toISOString(),
              });
            }
          }

          const message = {
            organization_id,
            // id is the internal (aka surrogate) identifier given by the DB, while
            // external_id is the one given by the service, such as the WhatsApp message id (WAMID)
            external_id: webhookMessage.id,
            service: "whatsapp" as const,
            organization_address,
            // Direct chats only on WhatsApp Cloud: the contact is both the
            // conversation's peer and the author.
            conversation_address: contact_address,
            sender_address: contact_address,
            content,
            // A history media asset describes a message that already
            // happened: stating `pending` null leaves it unarmed, so neither
            // agent-client nor the media preprocessor wakes for a backfill.
            // The threaded replay fills in its delivery status. A live
            // message takes the column default, the arm bit.
            ...(field === "history" && { status: { pending: null } }),
            timestamp: new Date(webhookMessage.timestamp * 1000).toISOString(),
          };

          messages.push(message);
        }
      }

      if (field === "messages" && "statuses" in value) {
        for (const status of value.statuses) {
          statuses.push({
            external_id: status.id,
            status: webhookStatusToOutgoingStatus(status),
          });
        }
      }

      if (field === "messages" && "errors" in value) {
        for (const error of value.errors) {
          log.error("WhatsApp messages error", {
            organization_id,
            organization_address,
            error_code: error.code,
            error_title: error.title,
          });

          await client
            .from("logs")
            .insert({
              organization_id,
              organization_address,
              category: "messages",
              service: "whatsapp",
              level: "error",
              message: error.message,
              metadata: error,
            })
            .throwOnError();
        }
      }

      if (
        (field === "smb_message_echoes" || field === "history") &&
        "message_echoes" in value
      ) {
        for (const webhookMessage of value.message_echoes ?? []) {
          const contact_address = webhookMessage.to ??
            webhookMessage.to_user_id;

          if (webhookMessage.type === "errors") {
            errors.push(...webhookMessage.errors);
            continue;
          }

          // ---- Revoke (deletion) by the business customer via the WhatsApp
          // Business app: merge a `deleted` status onto the original row, same
          // as an incoming revoke (applied below, keyed by external_id).
          if (webhookMessage.type === "revoke") {
            revokes.push({
              original_message_id: webhookMessage.revoke.original_message_id,
              timestamp: new Date(webhookMessage.timestamp * 1000)
                .toISOString(),
            });
            continue;
          }

          // ---- Edit by the business customer via the WhatsApp Business app:
          // replace the text/caption of the original row, same as an incoming
          // edit (applied below, keyed by external_id).
          if (webhookMessage.type === "edit") {
            const text = extractEditedText(webhookMessage.edit.message);
            if (text === undefined) {
              log.warn(
                "Unsupported edited message type",
                webhookMessage.edit.message,
              );
              continue;
            }
            edits.push({
              original_message_id: webhookMessage.edit.original_message_id,
              text,
              timestamp: new Date(webhookMessage.timestamp * 1000)
                .toISOString(),
            });
            continue;
          }

          const content = webhookMessageToIncomingMessage(webhookMessage);

          if (!content) {
            continue;
          }

          const message = {
            organization_id,
            // id is the internal (aka surrogate) identifier given by the DB, while
            // external_id is the one given by the service, such as the WhatsApp message id (WAMID)
            external_id: webhookMessage.id,
            service: "whatsapp" as const,
            organization_address,
            conversation_address: contact_address,
            content: content as OutgoingMessage, // Incoming are a superset of outgoing, except for templates
            status: {
              sent: new Date(webhookMessage.timestamp * 1000).toISOString(),
              // Replayed by the history sync, so the same disarming applies as
              // in the threads branch below: the live echo may already have
              // minted the row with the default arm bit.
              ...(field === "history" && { pending: null }),
            },
            timestamp: new Date(webhookMessage.timestamp * 1000).toISOString(),
          };

          messages.push(message);
        }
      }

      if (field === "history" && "history" in value) {
        for (const history of value.history) {
          if ("threads" in history) {
            const convCount = history.threads.length;
            const msgCount = history.threads.reduce(
              (acc, thread) => acc + thread.messages.length,
              0,
            );

            log.info("History sync (threaded)", {
              organization_id,
              organization_address,
              conversations: convCount,
              messages: msgCount,
            });

            await client
              .from("logs")
              .insert({
                organization_id,
                organization_address,
                category: "history",
                service: "whatsapp",
                level: "info",
                message:
                  `Syncing ${convCount} conversations and ${msgCount} messages`,
                metadata: history.metadata,
              })
              .throwOnError();

            for (const thread of history.threads) {
              // The thread's context identifies the contact for the whole
              // conversation (phone preferred, BSUID fallback). Register the
              // address and key every message in the thread to it.
              const contact_address = thread.context.wa_id ??
                thread.context.user_id;

              contacts_addresses.push({
                organization_id,
                organization_address,
                address: contact_address,
                service: "whatsapp",
                extra: {
                  username: thread.context.username,
                  phone_number: thread.context.wa_id,
                  bsuid: thread.context.user_id,
                  address_type: thread.context.wa_id ? "phone" : "bsuid",
                },
              });

              for (const webhookMessage of thread.messages) {
                // Echoes (business → user) carry a recipient; incoming messages
                // (user → business) do not.
                const isEcho = "to" in webhookMessage ||
                  "to_user_id" in webhookMessage;

                if (webhookMessage.type === "errors") {
                  errors.push(...webhookMessage.errors);
                  continue;
                }

                // Edits/revokes can appear in history too (coexistence). Merge
                // them onto the original row by external_id, same as the live
                // and echo paths — otherwise they hit webhookMessageToIncoming-
                // Message's default branch and get dropped with a warning.
                if (webhookMessage.type === "revoke") {
                  revokes.push({
                    original_message_id:
                      webhookMessage.revoke.original_message_id,
                    timestamp: new Date(webhookMessage.timestamp * 1000)
                      .toISOString(),
                  });
                  continue;
                }

                if (webhookMessage.type === "edit") {
                  const text = extractEditedText(webhookMessage.edit.message);
                  if (text === undefined) {
                    log.warn(
                      "Unsupported edited message type",
                      webhookMessage.edit.message,
                    );
                    continue;
                  }
                  edits.push({
                    original_message_id:
                      webhookMessage.edit.original_message_id,
                    text,
                    timestamp: new Date(webhookMessage.timestamp * 1000)
                      .toISOString(),
                  });
                  continue;
                }

                const content = webhookMessageToIncomingMessage(webhookMessage);

                if (!content) {
                  continue;
                }

                const historyStatusMap = {
                  read: "read",
                  delivered: "delivered",
                  sent: "sent",
                  error: "failed",
                  played: "read",
                  pending: "accepted",
                };

                const originalStatus = webhookMessage.history_context.status
                  .toLowerCase() as keyof typeof historyStatusMap;

                const status = historyStatusMap[originalStatus] ||
                  originalStatus;

                // Coexistence overlaps: a message recent enough to arrive live
                // (`messages`/`smb_message_echoes`) is ALSO replayed by the
                // history sync. The live row is minted first and takes the
                // column default `{pending: now()}` — the arm bit — and the
                // history row that follows only merges its own key in, leaving
                // `pending` set on a message that was delivered months ago.
                // That is what woke the dispatcher and agent-client on a
                // backfill. A null in a merge patch REMOVES the key
                // (merge_update_jsonb, RFC 7396), so stating it here disarms
                // the row the sync is describing as already-happened.
                const historyStatus = {
                  [status]: new Date(webhookMessage.timestamp * 1000)
                    .toISOString(),
                  pending: null,
                };

                const message = isEcho
                  ? {
                    organization_id,
                    // id is the internal (aka surrogate) identifier given by the DB, while
                    // external_id is the one given by the service, such as the WhatsApp message id (WAMID)
                    external_id: webhookMessage.id,
                    service: "whatsapp" as const,
                    organization_address,
                    conversation_address: contact_address,
                    content: content as OutgoingMessage, // Incoming is a superset of outgoing, except for templates
                    status: historyStatus,
                    timestamp: new Date(
                      webhookMessage.timestamp * 1000,
                    ).toISOString(),
                  }
                  : {
                    organization_id,
                    // id is the internal (aka surrogate) identifier given by the DB, while
                    // external_id is the one given by the service, such as the WhatsApp message id (WAMID)
                    external_id: webhookMessage.id,
                    service: "whatsapp" as const,
                    organization_address,
                    conversation_address: contact_address,
                    sender_address: contact_address,
                    content, // Incoming is a superset of outgoing, except for templates
                    status: historyStatus,
                    timestamp: new Date(
                      webhookMessage.timestamp * 1000,
                    ).toISOString(),
                  };

                messages.push(message);
              }
            }
          }

          if ("errors" in history) {
            for (const error of history.errors) {
              log.error("History sync error", {
                organization_id,
                organization_address,
                error_code: error.code,
                error_message: error.message,
              });

              await client
                .from("logs")
                .insert({
                  organization_id,
                  organization_address,
                  category: "history",
                  service: "whatsapp",
                  level: "error",
                  message: error.message,
                  metadata: error,
                })
                .throwOnError();
            }
          }
        }
      }

      if (field === "smb_app_state_sync") {
        for (const syncItem of value.state_sync) {
          if (syncItem.type === "contact") {
            contacts_addresses.push({
              organization_id,
              organization_address,
              address: syncItem.contact.phone_number ??
                syncItem.contact.user_id,
              service: "whatsapp" as const,
              extra: {
                phone_number: syncItem.contact.phone_number,
                bsuid: syncItem.contact.user_id,
                address_type: syncItem.contact.phone_number ? "phone" : "bsuid",
                username: syncItem.contact.username,
                synced: {
                  name: syncItem.contact.full_name,
                  action: syncItem.action,
                },
              },
            });
          }
        }
      }

      if (errors.length > 0) {
        const errorCounts = errors.reduce(
          (acc, curr) => {
            const code = curr.code;

            if (!acc[code]) {
              acc[code] = { count: 0, error: curr };
            }

            acc[code].count += 1;

            return acc;
          },
          {} as Record<
            string,
            { count: number; error: Omit<WebhookError, "href"> }
          >,
        );

        for (const { count, error } of Object.values(errorCounts)) {
          log.warn(`Received ${count} error messages with code ${error.code}`, {
            organization_id,
            organization_address,
            error_code: error.code,
            error_message: error.message,
          });

          await client
            .from("logs")
            .insert({
              organization_id,
              organization_address,
              category: field,
              service: "whatsapp",
              level: "error",
              message:
                `Received ${count} error messages with code ${error.code}`,
              metadata: error,
            })
            .throwOnError();
        }
      }
    }
  }

  const orgSummary = Array.from(orgAddressMap.entries()).map((
    [address, row],
  ) => ({
    organization_id: row.organization_id,
    organization_address: address,
    waba_id: (row.extra as WhatsAppOrganizationAddressExtra)?.waba_id,
  }));

  log.info("Webhook processing summary", {
    messages: messages.length,
    statuses: statuses.length,
    edits: edits.length,
    revokes: revokes.length,
    contacts_addresses: contacts_addresses.length,
    organizations: orgSummary,
  });

  const downloadMediaPromise = Promise.all(
    messages.map(async (message) => {
      const orgAddress = orgAddressMap.get(message.organization_address)!;

      try {
        const access_token = await getWhatsAppAccessToken(
          client,
          orgAddress.organization_id,
          message.organization_address,
        );

        return await downloadMediaItem({
          organization_id: orgAddress.organization_id,
          access_token,
          message,
          client,
        });
      } catch (error) {
        log.warn(
          "Failed to download media, preserving message with original reference",
          {
            error: error instanceof Error ? error.message : String(error),
            message_id: message.external_id,
          },
        );

        message.status = {
          error: error instanceof Error ? error.message : String(error),
        };
        return message;
      }
    }),
  );

  if (contacts_addresses.length > 0) {
    // Deduplicate by the PK: Meta may send the same contact multiple times in
    // one payload (e.g. accumulated state sync events). PostgreSQL's ON
    // CONFLICT cannot affect the same row twice in a single statement. Keep
    // the last entry — most recent event wins.
    const dedupedContactsAddresses = Array.from(
      new Map(
        contacts_addresses.map((ca) => [
          `${ca.organization_id}|${ca.organization_address}|${ca.address}|${ca.service}`,
          ca,
        ]),
      ).values(),
    );

    const { error: contactsError } = await client
      .from("contacts_addresses")
      .upsert(dedupedContactsAddresses);

    if (contactsError) {
      log.error("Failed to upsert contacts_addresses", {
        error: contactsError,
        organizations: orgSummary,
        contacts_addresses: dedupedContactsAddresses,
      });
      throw contactsError;
    }

    log.info("Persisted contacts_addresses", {
      count: contacts_addresses.length,
    });
  }

  // Download media before upserting incoming messages. Patched messages
  // include media local id and file size.
  const patchedMessages = await downloadMediaPromise;

  // A status row and a message row can carry the same external_id within
  // one webhook (e.g. an echo plus a status for the same WAMID). Messages
  // first, statuses second: public.apply_message_statuses only UPDATEs
  // existing rows (P2-08 -- see its own comment for why), so if the two
  // arrived in the same batch, the message row needs to exist before its
  // status is applied, or the status silently no-ops as an orphan.
  if (patchedMessages.length > 0) {
    const { error } = await client
      .from("messages")
      .upsert(patchedMessages, { onConflict: "external_id" });

    if (error) {
      log.error("Failed to upsert messages", {
        error,
        organizations: orgSummary,
        count: patchedMessages.length,
      });
      throw error;
    }

    log.info("Persisted messages", { count: patchedMessages.length });
  }

  if (statuses.length > 0) {
    const { data: matched, error } = await client.rpc(
      "apply_message_statuses",
      { p_statuses: statuses as unknown as Json },
    );

    if (error) {
      log.error("Failed to apply statuses", {
        error,
        organizations: orgSummary,
        count: statuses.length,
      });
      throw error;
    }

    const matchedIds = new Set(matched ?? []);
    const orphaned = statuses
      .map((s) => s.external_id)
      .filter((id) => !matchedIds.has(id));

    if (orphaned.length > 0) {
      log.warn(
        "Status event(s) for an external_id we have no message row for -- dropped, not fabricated",
        { organizations: orgSummary, external_ids: orphaned },
      );
    }

    log.info("Persisted statuses", { count: matchedIds.size });
  }

  // Apply edits and revokes as in-place updates keyed by the ORIGINAL message
  // id (not the event's own id). They modify existing rows, so an UPDATE lets
  // the content/status merge triggers run without clobbering the row's
  // direction; if we never stored the original, the update matches no rows (you
  // cannot edit or delete a message we do not have). Run after the upserts so an
  // original delivered in the same webhook already exists.
  for (const { original_message_id, text, timestamp } of edits) {
    await client
      .from("messages")
      .update({ content: { text }, status: { edited: timestamp } })
      .eq("external_id", original_message_id)
      .throwOnError();
  }

  for (const { original_message_id, timestamp } of revokes) {
    await client
      .from("messages")
      .update({ status: { deleted: timestamp } })
      .eq("external_id", original_message_id)
      .throwOnError();
  }
}
