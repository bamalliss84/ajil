// استقبال رسائل واتساب من WhatsApp Cloud API (docs/DECISIONS.md §7)
//  GET  ?hub.mode=subscribe&hub.verify_token=…&hub.challenge=…  ← تأكيد الاشتراك (مرة عند الإعداد في Meta)
//  POST جسم Meta موقّع بـ X-Hub-Signature-256 (HMAC بسر التطبيق WA_APP_SECRET)
// لكل رسالة نصية: رقم المُرسِل (لا يُنتحل في واتساب) + الرمز ← app.wa_inbound. الرد دائماً 200 سريعاً.
// لا نرسل شيئاً للعميل (الرسائل التي يبدأها العميل شبه مجانية، ولا رسائل آلية — القاعدة 9).
// التطوير: scripts/wa-simulate.ps1 يرسل جسماً بنفس الشكل موقّعاً بسر التطوير.
import { corsHeaders, env, serviceClient } from "../_shared/http.ts";
import { normalizePhone } from "../_shared/identity.ts";
import { parseWebhook, verifyMetaSignature } from "../_shared/whatsapp.ts";

Deno.serve(async (req) => {
  const url = new URL(req.url);
  if (req.method === "GET") {
    const ok = url.searchParams.get("hub.mode") === "subscribe" &&
      url.searchParams.get("hub.verify_token") === env("WA_VERIFY_TOKEN");
    return new Response(ok ? url.searchParams.get("hub.challenge") ?? "" : "forbidden", { status: ok ? 200 : 403 });
  }
  if (req.method !== "POST") return new Response("method", { status: 405, headers: corsHeaders });

  const raw = await req.text();
  if (!(await verifyMetaSignature(env("WA_APP_SECRET"), raw, req.headers.get("x-hub-signature-256")))) {
    return new Response("bad signature", { status: 401 });
  }

  const cc = Deno.env.get("PHONE_COUNTRY_CODE") ?? "967";
  const db = serviceClient().schema("app");
  let matched = 0;
  for (const m of parseWebhook(JSON.parse(raw))) {
    let from: string;
    try {
      from = normalizePhone(m.from, cc);
    } catch {
      continue;
    }
    const { data, error } = await db.rpc("wa_inbound", { p_from: from, p_body: m.body.slice(0, 200) });
    if (error) console.error("wa_inbound", error.message);
    else if (data) matched++;
  }
  return new Response(JSON.stringify({ ok: true, matched }), { headers: { "content-type": "application/json" } });
});
