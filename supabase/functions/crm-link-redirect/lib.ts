// [crm] P4-10: pure/testable pieces of the redirect handler, same
// index.ts/lib.ts split as whatsapp-webhook.

// Supabase's own edge gateway sets x-forwarded-for; the first entry is the
// original client, everything after it is intermediate proxies. Returns
// null if absent rather than guessing -- a missing IP just means ip_hash
// stays null for that click, not a reason to fail the redirect.
export function extractClientIp(headers: Headers): string | null {
  const forwardedFor = headers.get("x-forwarded-for");
  if (!forwardedFor) return null;
  const first = forwardedFor.split(",")[0]?.trim();
  return first || null;
}

// Same SHA-256-hex pattern whatsapp-webhook/lib.ts's own sha256Hex uses --
// duplicated rather than cross-imported, since each edge function here is
// deployed independently. The raw IP is never stored; only this hash is.
export async function hashIp(ip: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(ip),
  );
  return Array.from(new Uint8Array(digest))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}
