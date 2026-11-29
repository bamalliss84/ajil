// تغيير رقم البقالة من لوحة الإدارة (docs/DECISIONS.md §6 — النقل عبر الدعم): صاحب البقالة فقد رقمه أو واتساب.
// POST { store_id, new_phone, reason } بتوكن مدير المنصة ← { phone, users }
// 1) app.admin_change_phone (بتوكن المدير: تتحقق من platform_admin، تغيّر الرقم وتسجّل التغيير)
// 2) بريد الدخول المشتق لكل مستخدم: u{user_no}.{الرقم الجديد}@users.ajil.app
// إعادة الطلب بنفس الرقم آمنة: تكمل تحديث البريد إن انقطع.
import { dbError, handler, json, serviceClient, userClient } from "../_shared/http.ts";
import { AppError, derivedEmail } from "../_shared/identity.ts";

Deno.serve(handler(async (req) => {
  const b = await req.json();
  const { data, error } = await userClient(req).schema("app").rpc("admin_change_phone", {
    p_store: String(b.store_id ?? ""), p_new_phone: String(b.new_phone ?? ""), p_reason: String(b.reason ?? ""),
  });
  if (error) dbError(error);

  const phone = String(data.phone);
  const svc = serviceClient();
  for (const u of (data.users ?? []) as { auth_user_id: string; user_no: number }[]) {
    const { error: uErr } = await svc.auth.admin.updateUserById(u.auth_user_id, {
      email: derivedEmail(phone, u.user_no), email_confirm: true,
    });
    if (uErr) throw new AppError("auth_update_failed", "تغيّر الرقم لكن تعذّر تحديث حساب الدخول — أعد المحاولة", 500);
  }
  return json({ phone, users: (data.users ?? []).length });
}));
