import { assertEquals } from "jsr:@std/assert@1.0.13";
import {
  DISABLED_CHANNEL_MESSAGE,
  DISABLED_SERVICES,
  disabledChannelResponse,
} from "./crm_disabled_channels.ts";

Deno.test("disabled channels: WhatsApp Web and Slack", () => {
  assertEquals([...DISABLED_SERVICES], ["whatsapp-web", "slack"]);
});

Deno.test("disabledChannelResponse: any request gets 410 with the reason", async () => {
  const res = disabledChannelResponse(
    new Request("http://local/whatsapp-web-management/sessions", {
      method: "POST",
    }),
  );
  assertEquals(res.status, 410);
  assertEquals(await res.json(), { message: DISABLED_CHANNEL_MESSAGE });
  assertEquals(res.headers.get("Access-Control-Allow-Origin"), "*");
});

Deno.test("disabledChannelResponse: CORS preflight still succeeds", () => {
  const res = disabledChannelResponse(
    new Request("http://local/slack-management", { method: "OPTIONS" }),
  );
  assertEquals(res.status, 204);
  assertEquals(res.headers.get("Access-Control-Allow-Origin"), "*");
});
