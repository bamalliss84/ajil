// تحديث ترخيص الباقة المحلية أو تجديده بكود (طلب موقّع من الجهاز، بلا جلسة)
// الرؤوس مثل sync-push والمسار "license". الجسم: { code? }
// ← { license } أو { revoked: true } (الجهاز ملغى أو البقالة موقوفة ← «قراءة فقط»)
//   أو { cloud: true } (البقالة صارت سحابية — الترقية مهمة منفصلة)
import { dbError, env, handler, json, serviceClient } from "../_shared/http.ts";
import { importLicenseKey, type LicenseInfo, licensePayload, signLicense } from "../_shared/license.ts";
import { readSignedRequest } from "../_shared/device_request.ts";

Deno.serve(handler(async (req) => {
  const r = await readSignedRequest(req, "license");
  const db = serviceClient().schema("app");

  // يسجل الـ nonce أولاً (منع الإعادة) ثم يتحقق من التوقيع بمفتاح الجهاز المسجل
  const { data: checked, error: cErr } = await db.rpc("license_check", { p_device: r.deviceId, p_nonce: r.nonce });
  if (cErr) dbError(cErr);
  let info = checked as LicenseInfo;
  await r.verify(info.public_key);

  if (info.revoked) return json({ revoked: true });

  const code = String(JSON.parse(r.body || "{}").code ?? "").trim();
  if (code) {
    const { data, error } = await db.rpc("local_renew", { p_device: r.deviceId, p_code: code });
    if (error) dbError(error);
    info = data as LicenseInfo;
  }
  if (info.is_cloud) return json({ cloud: true });
  if (!info.expires_at) return json({ revoked: true });

  const key = await importLicenseKey(env("AJIL_LICENSE_PRIVATE_KEY"));
  const license = await signLicense(key, await licensePayload(info));
  await db.rpc("license_issued", { p_device: r.deviceId, p_reason: code ? "renew" : "refresh" });
  return json({ license });
}));
