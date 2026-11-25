// بدء التحقق العكسي عبر واتساب (docs/DECISIONS.md §7)
// POST { phone, purpose: "register" | "reset_owner" | "transfer" | "restore" }
// ← { request_id, secret, code, text, wa_number, wa_link, expires_at }
// التطبيق يفتح wa_link (رقم المنصة + الرسالة جاهزة) والعميل يضغط «إرسال» بنفسه، ثم يسأل wa-verify-status بسرّه.
import { dbError, env, handler, json, serviceClient } from "../_shared/http.ts";
import { AppError, normalizePhone } from "../_shared/identity.ts";
import { verifyText, waLink } from "../_shared/whatsapp.ts";

Deno.serve(handler(async (req) => {
  const { phone, purpose } = await req.json();
  if (!["register", "reset_owner", "transfer", "restore"].includes(purpose)) {
    throw new AppError("purpose_invalid", "نوع الطلب غير صحيح");
  }
  const p = normalizePhone(String(phone ?? ""));
  const { data, error } = await serviceClient().schema("app").rpc("wa_start", { p_phone: p, p_purpose: purpose });
  if (error) dbError(error);
  const row = (data as { request_id: string; code: string; secret: string; expires_at: string }[])[0];

  // رقم المنصة يُضبط في الإعدادات فقط — الرقم الحقيقي يُركَّب عند الإطلاق
  const number = env("WA_PLATFORM_NUMBER");
  const text = verifyText(purpose, row.code);
  return json({
    request_id: row.request_id,
    secret: row.secret,
    code: row.code,
    text,
    wa_number: number,
    wa_link: waLink(number, text),
    expires_at: row.expires_at,
  });
}));
