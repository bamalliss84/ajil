// التحقق العكسي عبر واتساب (docs/DECISIONS.md §7) — منطق خالص يعمل في Deno و Node 22
// الرسائل تأتي من WhatsApp Cloud API (webhook) موقّعة بـ X-Hub-Signature-256 = HMAC-SHA256(سر التطبيق، الجسم الخام)

const enc = new TextEncoder();

/** نص الرسالة الجاهزة التي يرسلها العميل بضغطته */
export function verifyText(purpose: string, code: string): string {
  const word = purpose === "reset_owner" ? "استعادة" : purpose === "transfer" ? "نقل" : purpose === "restore" ? "استرجاع" : "تفعيل";
  return `${word} آجل ${code}`;
}

/** رابط wa.me إلى رقم المنصة مع الرسالة جاهزة */
export function waLink(platformNumber: string, text: string): string {
  return `https://wa.me/${platformNumber.replace(/\D/g, "")}?text=${encodeURIComponent(text)}`;
}

function hex(bytes: ArrayBuffer): string {
  return [...new Uint8Array(bytes)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export async function hmacSha256Hex(secret: string, body: string): Promise<string> {
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return hex(await crypto.subtle.sign("HMAC", key, enc.encode(body)));
}

/** مقارنة بزمن ثابت */
function safeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let r = 0;
  for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}

export async function verifyMetaSignature(appSecret: string, rawBody: string, header: string | null): Promise<boolean> {
  if (!header?.startsWith("sha256=")) return false;
  return safeEqual(header.slice(7).toLowerCase(), await hmacSha256Hex(appSecret, rawBody));
}

export interface InboundText {
  from: string; // الرقم الدولي كما يرسله واتساب (967777123456)
  body: string;
}

/** يستخرج الرسائل النصية من جسم webhook (يتجاهل الحالات والوسائط) */
export function parseWebhook(payload: unknown): InboundText[] {
  const out: InboundText[] = [];
  const entries = (payload as { entry?: unknown[] })?.entry ?? [];
  for (const e of entries as { changes?: { value?: { messages?: unknown[] } }[] }[]) {
    for (const c of e.changes ?? []) {
      for (const m of (c.value?.messages ?? []) as { from?: string; type?: string; text?: { body?: string } }[]) {
        if (m.type === "text" && m.from && typeof m.text?.body === "string") {
          out.push({ from: m.from, body: m.text.body });
        }
      }
    }
  }
  return out;
}

/** جسم webhook بنفس شكل Meta — للمحاكي المحلي والاختبارات */
export function fakeWebhook(from: string, body: string): unknown {
  return {
    object: "whatsapp_business_account",
    entry: [{
      id: "dev",
      changes: [{
        field: "messages",
        value: {
          messaging_product: "whatsapp",
          messages: [{ from, id: `wamid.dev.${Date.now()}`, timestamp: String(Math.floor(Date.now() / 1000)), type: "text", text: { body } }],
        },
      }],
    }],
  };
}
