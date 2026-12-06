import { assertEquals } from "jsr:@std/assert@1.0.13";
import { isKnownBotUserAgent } from "./link_tracker_bots.ts";

Deno.test("isKnownBotUserAgent: WhatsApp's own link-preview fetch is a bot", () => {
  assertEquals(isKnownBotUserAgent("WhatsApp/2.23.20.0 A"), true);
});

Deno.test("isKnownBotUserAgent: Facebook's crawler is a bot", () => {
  assertEquals(
    isKnownBotUserAgent(
      "facebookexternalhit/1.1 (+http://www.facebook.com/externalhit_uatext.php)",
    ),
    true,
  );
});

Deno.test("isKnownBotUserAgent: Slackbot is a bot", () => {
  assertEquals(isKnownBotUserAgent("Slackbot-LinkExpanding 1.0"), true);
});

Deno.test("isKnownBotUserAgent: Telegram's preview bot is a bot", () => {
  assertEquals(isKnownBotUserAgent("TelegramBot (like TwitterBot)"), true);
});

Deno.test("isKnownBotUserAgent: a real Chrome on Android is not a bot", () => {
  assertEquals(
    isKnownBotUserAgent(
      "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Mobile Safari/537.36",
    ),
    false,
  );
});

Deno.test("isKnownBotUserAgent: a real iPhone Safari is not a bot", () => {
  assertEquals(
    isKnownBotUserAgent(
      "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
    ),
    false,
  );
});

Deno.test("isKnownBotUserAgent: null user-agent is not a bot", () => {
  assertEquals(isKnownBotUserAgent(null), false);
});

Deno.test("isKnownBotUserAgent: empty string user-agent is not a bot", () => {
  assertEquals(isKnownBotUserAgent(""), false);
});
