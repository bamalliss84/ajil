// شراء الباقة المحلية: تسجيل البقالة التي أُنشئت على الجوال بدون نت (docs/DECISIONS.md §4)
// طلب موقّع بمفتاح الجهاز الجديد (يثبت امتلاكه) — الرؤوس مثل sync-push، والمسار "local-activate"
// الجسم: { phone, (wa_request + wa_secret) | otp, password, code, public_key, device_key,
//          store: { store_id, branch_id, owner_id, device_id, name, owner_name, currency } }
// ← { license } ترخيص موقّع يتحقق منه التطبيق بلا نت
// cloud: true (الترقية من التجربة لسحابية مباشرة): الكود لباقة سحابية ← { cloud: true, phone } بلا ترخيص،
//   والتطبيق يدخل بكلمة المرور نفسها ويرفع دفتره بالمزامنة العادية.
// كلمة المرور = كلمة مرور البقالة (شرط النقل لاحقاً، §9ب). الخادم لا يحفظ الزبائن ولا الحركات.
import { dbError, env, handler, json, serviceClient } from "../_shared/http.ts";
import { AppError, derivedEmail, normalizePhone, validatePassword } from "../_shared/identity.ts";
import { importLicenseKey, type LicenseInfo, licensePayload, signLicense } from "../_shared/license.ts";
import { readSignedRequest } from "../_shared/device_request.ts";
import { verifyOwnerPhone } from "../_shared/phone_proof.ts";

Deno.serve(handler(async (req) => {
  const r = await readSignedRequest(req, "local-activate");
  const b = JSON.parse(r.body);
  const s = b.store ?? {};
  if (s.device_id !== r.deviceId) throw new AppError("device_mismatch", "معرّف الجهاز لا يطابق الطلب", 401);
  await r.verify(String(b.public_key ?? ""));

  const phone = normalizePhone(String(b.phone ?? ""));
  validatePassword(b.password);
  if (!String(b.code ?? "").trim()) throw new AppError("code_required", "اكتب كود التفعيل من الوكيل");

  const svc = serviceClient();
  const db = svc.schema("app");

  // التحقق من الرقم: واتساب العكسي (wa_request + wa_secret)، أو رمز OTP احتياطاً
  await verifyOwnerPhone(db, phone, "register", b, "otp");

  const { data: created, error: authErr } = await svc.auth.admin.createUser({
    email: derivedEmail(phone, 1), password: b.password, email_confirm: true,
    user_metadata: { store_phone: phone, user_no: 1, display_name: s.owner_name },
  });
  if (authErr || !created.user) {
    throw new AppError("auth_create_failed", "تعذّر إنشاء الحساب — ربما الرقم مسجل مسبقاً");
  }

  const cloud = b.cloud === true;
  const { data: info, error: claimErr } = await db.rpc("claim_phone_store", {
    p_store: s.store_id, p_branch: s.branch_id, p_owner: s.owner_id, p_device: s.device_id,
    p_name: s.name, p_phone: phone, p_owner_name: s.owner_name, p_currency: s.currency ?? "YER",
    p_auth_user_id: created.user.id, p_device_key: b.device_key, p_public_key: b.public_key, p_code: b.code,
    p_cloud: cloud,
  });
  if (claimErr) {
    await svc.auth.admin.deleteUser(created.user.id); // تراجع: لا حساب بدون بقالة
    dbError(claimErr);
  }

  if (cloud) return json({ cloud: true, phone });

  const key = await importLicenseKey(env("AJIL_LICENSE_PRIVATE_KEY"));
  const license = await signLicense(key, await licensePayload(info as LicenseInfo));
  await db.rpc("license_issued", { p_device: s.device_id, p_reason: "activate" });
  return json({ license, phone });
}));
