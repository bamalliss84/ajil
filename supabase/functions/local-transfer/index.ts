// نقل اشتراك الباقة المحلية لهذا الجوال (docs/DECISIONS.md §6) — من «استعادة بقالتي»
// طلب موقّع بمفتاح الجوال الجديد (يثبت امتلاكه)، الرؤوس مثل local-activate والمسار "local-transfer"،
// و x-ajil-device = معرّف الجهاز الجديد (UUID من الجوال).
// الجسم: { token, store_id, password, public_key, device_key }
//   token    = جلسة الاسترجاع بعد التحقق عبر واتساب (backup-restore open)
//   password = كلمة مرور البقالة (حماية من سارق معه الشريحة وواتساب، §9ب)
// ← { license, transfers_left }  الجهاز القديم يُوقف ويصير «قراءة فقط» عند اتصاله
import { createClient } from "npm:@supabase/supabase-js@2";
import { dbError, env, handler, json, serviceClient } from "../_shared/http.ts";
import { AppError, derivedEmail } from "../_shared/identity.ts";
import { importLicenseKey, type LicenseInfo, licensePayload, signLicense } from "../_shared/license.ts";
import { readSignedRequest } from "../_shared/device_request.ts";

Deno.serve(handler(async (req) => {
  const r = await readSignedRequest(req, "local-transfer");
  const b = JSON.parse(r.body);
  await r.verify(String(b.public_key ?? ""));

  const token = String(b.token ?? "");
  const storeId = String(b.store_id ?? "");
  if (!b.password) throw new AppError("password_required", "اكتب كلمة مرور البقالة");

  const db = serviceClient().schema("app");

  // الرقم من جلسة واتساب (لا من الطلب)
  const { data: phone, error: pErr } = await db.rpc("restore_phone", { p_token: token });
  if (pErr) dbError(pErr);

  // كلمة مرور البقالة = حساب المالك (المستخدم 1)
  const anon = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { auth: { persistSession: false } });
  const { error: signErr } = await anon.auth.signInWithPassword({
    email: derivedEmail(String(phone), 1), password: String(b.password),
  });
  if (signErr) {
    throw new AppError("password_wrong", "كلمة مرور البقالة غير صحيحة — من نسيها يتواصل مع الوكيل أو الدعم", 401);
  }

  const { data: info, error } = await db.rpc("local_transfer", {
    p_token: token, p_store: storeId, p_device: r.deviceId,
    p_device_key: String(b.device_key ?? ""), p_public_key: String(b.public_key ?? ""),
  });
  if (error) dbError(error);

  const key = await importLicenseKey(env("AJIL_LICENSE_PRIVATE_KEY"));
  const license = await signLicense(key, await licensePayload(info as LicenseInfo));
  await db.rpc("license_issued", { p_device: r.deviceId, p_reason: "transfer" });
  const { data: left } = await db.rpc("transfers_left", { p_store: storeId });
  return json({ license, transfers_left: left });
}));
