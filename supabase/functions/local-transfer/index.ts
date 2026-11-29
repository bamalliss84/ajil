// نقل اشتراك الباقة المحلية لهذا الجوال (docs/DECISIONS.md §6) — من «استعادة بقالتي»
// طلب موقّع بمفتاح الجوال الجديد (يثبت امتلاكه)، الرؤوس مثل local-activate والمسار "local-transfer"،
// و x-ajil-device = معرّف الجهاز الجديد (UUID من الجوال).
// الجسم: { token, store_id, password | new_password, public_key, device_key }
//   token        = جلسة الاسترجاع بعد التحقق عبر واتساب (backup-restore open)
//   password     = كلمة مرور البقالة (حماية من سارق معه الشريحة وواتساب، §9ب)
//   new_password = فقط مع إذن نقل من الدعم «بلا كلمة مرور» (نسيها): تصير كلمة مرور البقالة بعد النقل
//   lost_at      = اختياري: الجوال السابق مفقود أو مسروق منذ هذا الوقت (ISO)
// ← { license, transfers_left }  الجهاز القديم يُوقف ويصير «قراءة فقط» عند اتصاله
import { createClient } from "npm:@supabase/supabase-js@2";
import { dbError, env, handler, json, serviceClient } from "../_shared/http.ts";
import { AppError, derivedEmail, validatePassword } from "../_shared/identity.ts";
import { importLicenseKey, type LicenseInfo, licensePayload, signLicense } from "../_shared/license.ts";
import { readSignedRequest } from "../_shared/device_request.ts";

Deno.serve(handler(async (req) => {
  const r = await readSignedRequest(req, "local-transfer");
  const b = JSON.parse(r.body);
  await r.verify(String(b.public_key ?? ""));

  const token = String(b.token ?? "");
  const storeId = String(b.store_id ?? "");
  const svc = serviceClient();
  const db = svc.schema("app");

  // الرقم من جلسة واتساب (لا من الطلب)
  const { data: phone, error: pErr } = await db.rpc("restore_phone", { p_token: token });
  if (pErr) dbError(pErr);

  // إذن الدعم «بلا كلمة مرور»: كلمة جديدة بدل القديمة
  const { data: permit, error: permitErr } = await db.rpc("transfer_permit_for", { p_token: token, p_store: storeId });
  if (permitErr) dbError(permitErr);
  const resetPassword = Boolean(permit?.skip_password) && !b.password;

  if (resetPassword) {
    validatePassword(String(b.new_password ?? ""));
  } else {
    if (!b.password) throw new AppError("password_required", "اكتب كلمة مرور البقالة");
    // كلمة مرور البقالة = حساب المالك (المستخدم 1)
    const anon = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { auth: { persistSession: false } });
    const { error: signErr } = await anon.auth.signInWithPassword({
      email: derivedEmail(String(phone), 1), password: String(b.password),
    });
    if (signErr) {
      throw new AppError("password_wrong", "كلمة مرور البقالة غير صحيحة — من نسيها يتواصل مع الوكيل أو الدعم", 401);
    }
  }

  // قبل النقل: إن انقطع بعدها، إعادة المحاولة تكون بالكلمة الجديدة (الإذن يبقى حتى ينجح النقل)
  if (resetPassword) {
    const { data: owner, error: oErr } = await db.from("app_users")
      .select("auth_user_id").eq("store_id", storeId).eq("role", "owner").single();
    if (oErr || !owner?.auth_user_id) throw new AppError("owner_missing", "حساب المالك غير موجود — تواصل مع الدعم");
    const { error: uErr } = await svc.auth.admin.updateUserById(owner.auth_user_id, { password: String(b.new_password) });
    if (uErr) throw uErr;
  }

  const { data: info, error } = await db.rpc("local_transfer", {
    p_token: token, p_store: storeId, p_device: r.deviceId,
    p_device_key: String(b.device_key ?? ""), p_public_key: String(b.public_key ?? ""),
  });
  if (error) dbError(error);

  const key = await importLicenseKey(env("AJIL_LICENSE_PRIVATE_KEY"));
  const license = await signLicense(key, await licensePayload(info as LicenseInfo));
  await db.rpc("license_issued", { p_device: r.deviceId, p_reason: "transfer" });

  // الجوال السابق مفقود أو مسروق (§9ب): يُعلَّم، وتُعلَّم النسخ بعد وقت الفقد، وقفل 24 ساعة على النقل الذاتي
  if (b.lost_at) {
    const { error: lErr } = await db.rpc("mark_device_lost", {
      p_token: token, p_store: storeId, p_lost_at: String(b.lost_at),
    });
    if (lErr) dbError(lErr);
  }
  const { data: left } = await db.rpc("transfers_left", { p_store: storeId });
  return json({ license, transfers_left: left });
}));
