// [crm] P4-07: pure, no network/DB -- directly unit-testable, same shape as
// _shared/number_health.ts. CLAUDE.md: "Template category rules (marketing
// vs utility vs authentication) are enforced before submission" -- this is
// what enforces it. Checked only against UTILITY/AUTHENTICATION templates
// (never MARKETING -- marketing language there is the whole point).
//
// Phrase list sourced from Meta's own template categorization guidance
// (fetched 2026-12-06): a template is UTILITY only if it is BOTH
// non-promotional AND account/transaction-specific. Meta's own examples of
// what crosses into MARKETING: discount/coupon codes, "offers", renewal
// pushes paired with savings ("Renew today to save..."), cart-abandonment
// urgency ("You left X in your cart! ... Checkout now"), upsell/cross-sell
// language. https://developers.facebook.com/docs/whatsapp/updates-to-pricing/new-template-guidelines
//
// Multi-word phrases, not bare words like "offer"/"save"/"deal" alone --
// those are too generic (a real utility notice can legitimately say "we
// offer three support channels") and this is a hard block with no
// override, so precision matters more than raw recall here.
const MARKETING_PHRASES = [
  "discount code",
  "coupon code",
  "% off",
  "percent off",
  "special offer",
  "limited time offer",
  "limited-time offer",
  "flash sale",
  "exclusive deal",
  "buy now",
  "shop now",
  "don't miss out",
  "upsell",
  "cross-sell",
  "abandoned cart",
  "left in your cart",
  "we saved them for you",
  "checkout now",
  "renew today to save",
  "upgrade now and save",
  "subscribe now and save",
];

/** Pure: does the given template text (header/body/footer, already
 * {{n}}-placeholder text, not rendered) contain language Meta's own
 * UTILITY guidelines would treat as promotional? Returns the first matched
 * phrase (for a clear, actionable error message), or null. Case-
 * insensitive; matches across the whole text, not line-by-line, so a
 * phrase split only by Meta's own template component boundaries (header
 * ends mid-sentence, body continues) is still caught when the caller joins
 * header+body+footer with a separator before calling this. */
export function scanForMarketingLanguage(text: string): string | null {
  const normalized = text.toLowerCase();
  return MARKETING_PHRASES.find((phrase) => normalized.includes(phrase)) ??
    null;
}

type TextComponent = { type: string; text?: string };

/** Pure: joins every HEADER/BODY/FOOTER component's own text into one
 * string for scanForMarketingLanguage, skipping BUTTONS (no free text) and
 * any component shape it doesn't recognize rather than throwing -- a
 * malformed/future component type should never block an otherwise-valid
 * submission on its own. */
export function extractTemplateText(components: TextComponent[]): string {
  return components
    .filter((c) =>
      c.type === "HEADER" || c.type === "BODY" || c.type === "FOOTER"
    )
    .map((c) => c.text ?? "")
    .join(" ");
}
