// رابط كشف الحساب للباقة المحلية (إضافة مدفوعة، docs/DECISIONS.md §11)
// طلب موقّع من الجهاز (مثل license): x-ajil-device = devices.id، والمسار "statement-snapshot".
// الجسم: { items: [{ token, customer_key, customer_name, branch_name, revoked?, data }] }
//   data = { balances: [{currency, balance}], transactions: [{date, kind, amount, currency, signed, description}], promises }
// ← { saved }   أو addon_required إن لم تكن الإضافة مفعّلة
import { dbError, handler, json, serviceClient } from "../_shared/http.ts";
import { readSignedRequest } from "../_shared/device_request.ts";
import { AppError } from "../_shared/identity.ts";

Deno.serve(handler(async (req) => {
  const r = await readSignedRequest(req, "statement-snapshot");
  const db = serviceClient().schema("app");

  const { data: checked, error: cErr } = await db.rpc("license_check", { p_device: r.deviceId, p_nonce: r.nonce });
  if (cErr) dbError(cErr);
  await r.verify((checked as { public_key: string }).public_key);
  if ((checked as { revoked: boolean }).revoked) throw new AppError("device_invalid", "الجهاز ملغى");

  const items = JSON.parse(r.body || "{}").items;
  if (!Array.isArray(items)) throw new AppError("snapshot_invalid", "لا بيانات");
  const { data, error } = await db.rpc("snapshot_put", { p_device: r.deviceId, p_items: items });
  if (error) dbError(error);
  return json({ saved: data });
}));
