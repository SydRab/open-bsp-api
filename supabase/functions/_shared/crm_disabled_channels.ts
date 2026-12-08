// [crm] Pre-pilot hardening (2026-12-08): channels this platform does not
// run. WhatsApp Web (the unofficial whatsmeow bridge, served by
// generic-webhook / generic-dispatcher / whatsapp-web-management) breaks
// the official-API-only rule; Slack is unused. Their functions stay in the
// tree so OpenBSP merges stay easy, but each answers 410 before doing
// anything. The database refuses connecting those services and fails their
// outgoing messages (10-29zu_disabled_channels.sql).
import { corsHeaders } from "./cors.ts";

export const DISABLED_SERVICES = ["whatsapp-web", "slack"] as const;

export const DISABLED_CHANNEL_MESSAGE =
  "This channel is disabled on this platform.";

// Every request gets this answer. Preflight requests get a plain 204 with
// CORS headers so the browser shows the 410 message, not a CORS error.
export function disabledChannelResponse(req: Request): Response {
  if (req.method === "OPTIONS") {
    return new Response(null, { status: 204, headers: corsHeaders });
  }
  return Response.json(
    { message: DISABLED_CHANNEL_MESSAGE },
    { status: 410, headers: corsHeaders },
  );
}
