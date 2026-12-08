// [crm] P4-07: the hard-block decision is the business logic worth
// isolating here -- same reasoning as number_health_test.ts.
import { assertEquals } from "jsr:@std/assert@1.0.13";
import {
  extractTemplateText,
  scanForMarketingLanguage,
} from "./template_category_rules.ts";

Deno.test("scanForMarketingLanguage: plain utility text matches nothing", () => {
  assertEquals(
    scanForMarketingLanguage(
      "Your order {{1}} has shipped and will arrive on {{2}}.",
    ),
    null,
  );
});

Deno.test("scanForMarketingLanguage: a discount code is flagged", () => {
  assertEquals(
    scanForMarketingLanguage("Use discount code {{1}} at checkout."),
    "discount code",
  );
});

Deno.test("scanForMarketingLanguage: percent off is flagged", () => {
  assertEquals(
    scanForMarketingLanguage("Get 20% off your next order!"),
    "% off",
  );
});

Deno.test("scanForMarketingLanguage: a renewal pushed with savings is flagged (Meta's own example)", () => {
  assertEquals(
    scanForMarketingLanguage(
      "Your subscription will expire on {{1}}! Renew today to save {{2}}.",
    ),
    "renew today to save",
  );
});

Deno.test("scanForMarketingLanguage: cart-abandonment urgency is flagged (Meta's own example)", () => {
  assertEquals(
    scanForMarketingLanguage(
      "You have an abandoned cart! Don't worry, we saved them for you. Checkout now.",
    ),
    "abandoned cart",
  );
});

Deno.test("scanForMarketingLanguage: case-insensitive", () => {
  assertEquals(
    scanForMarketingLanguage("SPECIAL OFFER just for you!"),
    "special offer",
  );
});

Deno.test("scanForMarketingLanguage: a generic word used innocuously is never flagged -- precision over recall on a hard block", () => {
  assertEquals(
    scanForMarketingLanguage(
      "We offer three support channels: chat, email, and phone.",
    ),
    null,
  );
  assertEquals(
    scanForMarketingLanguage(
      "Your appointment has been saved for {{1}} at {{2}}.",
    ),
    null,
  );
});

Deno.test("extractTemplateText: joins header/body/footer, skips buttons", () => {
  assertEquals(
    extractTemplateText([
      { type: "HEADER", text: "Hi {{1}}" },
      { type: "BODY", text: "Your order {{2}} has shipped." },
      { type: "FOOTER", text: "Reply STOP to unsubscribe" },
      { type: "BUTTONS" },
    ]),
    "Hi {{1}} Your order {{2}} has shipped. Reply STOP to unsubscribe",
  );
});

Deno.test("extractTemplateText: a phrase split across header and body is still caught once joined", () => {
  const text = extractTemplateText([
    { type: "HEADER", text: "Don't miss" },
    { type: "BODY", text: "out on this limited time offer, {{1}}!" },
  ]);
  assertEquals(scanForMarketingLanguage(text), "limited time offer");
});

Deno.test("extractTemplateText: an unrecognized component shape is skipped, not thrown", () => {
  assertEquals(
    extractTemplateText([
      { type: "HEADER", text: "Hi {{1}}" },
      { type: "SOME_FUTURE_TYPE" },
    ]),
    "Hi {{1}}",
  );
});
