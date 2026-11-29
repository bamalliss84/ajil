// إعادة تعيين كلمة المرور
//  1) المالك لموظف:   POST { mode: "employee", user_id } (بتوكن المالك) ← { temp_password }
//  2) المالك لنفسه:   POST { mode: "owner", phone, code | (wa_request + wa_secret), new_password }
//     يحتاج إذن «استعادة كلمة المرور» من الدعم (DECISIONS §9ب، migration 23) ← وإلا reset_needs_support
//  3) تغيير كلمة المؤقتة: POST { mode: "self", new_password } (بتوكن المستخدم)
import { claimsOf, dbError, handler, json, serviceClient, userClient } from "../_shared/http.ts";import { AppError, normalizePhone, validatePassword } from "../_shared/identity.ts";
import { verifyOwnerPhone } from "../_shared/phone_proof.ts";

function tempPassword(): string {
  const chars = "ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789";
  return [...crypto.getRandomValues(new Uint8Array(10))].map((b) => chars[b % chars.length]).join("");
}

Deno.serve(handler(async (req) => {
  const b = await req.json();
  const svc = serviceClient();

  if (b.mode === "employee") {
    const claims = await claimsOf(req);
    if (claims.app_role !== "owner") throw new AppError("owner_only", "للمالك فقط", 403);
    // RLS: المالك يرى مستخدمي بقالته فقط
    const { data: u, error } = await userClient(req).schema("app").from("app_users")
      .select("auth_user_id, role").eq("id", b.user_id).single();
    if (error || !u) throw new AppError("user_not_found", "المستخدم غير موجود");
    if (u.role !== "employee") throw new AppError("not_employee", "استخدم استعادة كلمة مرور المالك");
    const pw = tempPassword();
    await svc.auth.admin.updateUserById(u.auth_user_id, {
      password: pw, user_metadata: { must_change_password: true },
    });
    return json({ temp_password: pw });
  }

  if (b.mode === "owner") {
    const phone = normalizePhone(String(b.phone ?? ""));
    validatePassword(b.new_password);
    const db = svc.schema("app");
    // §9ب: واتساب وحده لا يكفي (سارق معه الشريحة). من نسي كلمة المرور يأخذ إذناً من الدعم أولاً.
    // يُفحص قبل استهلاك التحقق، ليبقى صالحاً إن رجع بعد الإذن.
    const { error: cErr } = await db.rpc("password_permit_check", { p_phone: phone });
    if (cErr) dbError(cErr);
    await verifyOwnerPhone(db, phone, "reset_owner", b); // واتساب العكسي أو OTP
    const { data: authId, error: uErr } = await db.rpc("password_permit_use", { p_phone: phone });
    if (uErr) dbError(uErr);
    const { error: pErr } = await svc.auth.admin.updateUserById(String(authId), { password: b.new_password });
    if (pErr) throw pErr;
    return json({ ok: true });
  }

  if (b.mode === "self") {
    validatePassword(b.new_password);
    const jwt = (req.headers.get("authorization") ?? "").replace(/^Bearer\s+/i, "");
    const { data, error } = await svc.auth.getUser(jwt);
    if (error || !data.user) throw new AppError("not_authenticated", "سجّل الدخول أولاً", 401);
    await svc.auth.admin.updateUserById(data.user.id, {
      password: b.new_password, user_metadata: { must_change_password: false },
    });
    return json({ ok: true });
  }

  throw new AppError("mode_invalid", "نوع الطلب غير صحيح");
}));
