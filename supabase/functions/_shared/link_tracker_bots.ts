// [crm] P4-10: classifies a redirect request's User-Agent as a known link-
// preview crawler/bot rather than a real human tap. WhatsApp itself (and
// Facebook's own crawler) fetches a link to build a preview the instant a
// message is composed/sent -- that hit must not count as a "click," which
// is the whole reason crm.link_clicks.is_bot exists. Deliberately a
// substring allow-list of well-known crawlers plus a few generic bot
// tokens, not an attempt at exhaustive bot detection -- false negatives
// (an obscure bot slipping through as "human") just slightly inflate
// unique_human_clicks, which is an acceptable, visible trade-off; this is
// analytics, not a security control.
const KNOWN_BOT_USER_AGENT_TOKENS = [
  "facebookexternalhit",
  "whatsapp",
  "slackbot",
  "telegrambot",
  "twitterbot",
  "linkedinbot",
  "googlebot",
  "bingbot",
  "skypeuripreview",
  "discordbot",
  "pinterest",
  "crawler",
  "spider",
  "bot",
];

export function isKnownBotUserAgent(userAgent: string | null): boolean {
  if (!userAgent) return false;
  const lower = userAgent.toLowerCase();
  return KNOWN_BOT_USER_AGENT_TOKENS.some((token) => lower.includes(token));
}
