// crm-link-redirect (P4-10): the public, unauthenticated short-link
// redirect for crm.tracked_links. Reached when a WhatsApp recipient taps a
// tracked link inside a broadcast's body text -- there is no user session
// here, same "public, service-role only" shape as whatsapp-webhook.
//
//   GET /crm-link-redirect?t=<token>
//   -> 302 to the real destination, or 404 for an unknown/bad token.
//
// The raw client IP is hashed here, before it ever reaches Postgres --
// crm.record_link_click only ever sees ip_hash, never a raw IP (CLAUDE.md's
// "mask PII" rule, applied to this new surface).
import * as log from "../_shared/logger.ts";
import { createUnsecureClient } from "../_shared/supabase.ts";
import { isKnownBotUserAgent } from "../_shared/link_tracker_bots.ts";
import { extractClientIp, hashIp } from "./lib.ts";

Deno.serve(async (req) => {
  if (req.method !== "GET") {
    return new Response("Method not implemented", { status: 501 });
  }

  const token = new URL(req.url).searchParams.get("t");
  if (!token) {
    return new Response("Missing link token", { status: 400 });
  }

  const userAgent = req.headers.get("user-agent");
  const clientIp = extractClientIp(req.headers);
  const ipHash = clientIp ? await hashIp(clientIp) : null;
  const isBot = isKnownBotUserAgent(userAgent);

  const client = createUnsecureClient();
  const { data: destinationUrl, error } = await client
    .schema("crm")
    .rpc("record_link_click", {
      p_token: token,
      p_user_agent: userAgent ?? "",
      p_ip_hash: ipHash ?? "",
      p_is_bot: isBot,
    });

  if (error || !destinationUrl) {
    log.warn("crm-link-redirect: unknown or invalid link token", {
      error: error?.message,
    });
    return new Response("Link not found", { status: 404 });
  }

  return Response.redirect(destinationUrl, 302);
});
