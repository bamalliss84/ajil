// رفع نسخة احتياطية مشفّرة للباقة المحلية (docs/DECISIONS.md §5) — عند توفر النت فقط
// طلب موقّع بمفتاح الجهاز، و x-ajil-device = معرّف البقالة. المسار "backup-upload".
// الجسم: { register: { phone, store_name, device_key, public_key, key }, meta, data (base64) }
//   register: أول مرة تسجّل البقالة ومفتاح جهازها ومفتاح النسخ؛ بعدها يجب أن يطابق الجهاز المسجل.
// ← { id }   الخادم لا يفك النسخة: يحفظها كما هي ويطبّق الاحتفاظ (7 أيام + شهرية)
import { dbError, handler, json, serviceClient } from "../_shared/http.ts";
import { AppError, normalizePhone } from "../_shared/identity.ts";
import { readSignedRequest } from "../_shared/device_request.ts";
import { b64ToBytes } from "../_shared/signature.ts";

function toHex(bytes: Uint8Array): string {
  let s = "\\x";
  for (const b of bytes) s += b.toString(16).padStart(2, "0");
  return s;
}

Deno.serve(handler(async (req) => {
  const r = await readSignedRequest(req, "backup-upload");
  const storeId = r.deviceId;
  const b = JSON.parse(r.body);
  const reg = b.register ?? {};
  const db = serviceClient().schema("app");

  // الجهاز المسجل لهذه البقالة، أو المفتاح المرسل لأول مرة (أول نسخة)
  const { data: known, error: kErr } = await db.rpc("backup_check", { p_store: storeId, p_nonce: r.nonce });
  if (kErr) dbError(kErr);
  await r.verify((known as string | null) ?? String(reg.public_key ?? ""));

  const { error: regErr } = await db.rpc("backup_register", {
    p_store: storeId,
    p_phone: normalizePhone(String(reg.phone ?? "")),
    p_store_name: String(reg.store_name ?? "").slice(0, 120),
    p_device_key: String(reg.device_key ?? ""),
    p_public_key: String(reg.public_key ?? ""),
    p_key: String(reg.key ?? ""),
  });
  if (regErr) dbError(regErr);

  const data = b64ToBytes(String(b.data ?? ""));
  if (data.length < 32) throw new AppError("backup_corrupt", "النسخة فارغة");
  const { data: id, error } = await db.rpc("backup_put", { p_store: storeId, p_meta: b.meta ?? {}, p_data: toHex(data) });
  if (error) dbError(error);
  return json({ id });
}));
