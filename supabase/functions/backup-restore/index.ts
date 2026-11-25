// «استعادة بقالتي» على جوال جديد (docs/DECISIONS.md §5) — بلا دعم ولا وكيل
// POST { action: "open", phone, wa_request, wa_secret }   ← { token, stores: [{store_id, store_name, backup_key, backups[]}] }
//      { action: "download", token, backup_id }            ← { data (base64) }
//      { action: "key", token, store_id }                  ← { backup_key }   (للاسترجاع «من ملف»)
//      { action: "rebind", token, store_id, device_key, public_key } ← { ok }  (الجوال الجديد يرفع النسخ بعدها)
// التحقق من الرقم عبر واتساب فقط (غرض restore). الجلسة 30 دقيقة.
import { dbError, handler, json, serviceClient } from "../_shared/http.ts";
import { AppError, normalizePhone } from "../_shared/identity.ts";
import { verifyOwnerPhone } from "../_shared/phone_proof.ts";

function hexToB64(hex: string): string {
  const h = hex.startsWith("\\x") ? hex.slice(2) : hex;
  let s = "";
  for (let i = 0; i < h.length; i += 2) s += String.fromCharCode(parseInt(h.slice(i, i + 2), 16));
  return btoa(s);
}

Deno.serve(handler(async (req) => {
  const b = await req.json();
  const db = serviceClient().schema("app");

  if (b.action === "open") {
    if (!b.wa_request) throw new AppError("wa_required", "الاسترجاع يحتاج التحقق عبر واتساب");
    const phone = normalizePhone(String(b.phone ?? ""));
    await verifyOwnerPhone(db, phone, "restore", b);
    const { data: token, error: tErr } = await db.rpc("restore_open", { p_phone: phone });
    if (tErr) dbError(tErr);
    const { data: stores, error } = await db.rpc("restore_list", { p_token: token });
    if (error) dbError(error);
    return json({ token, phone, stores });
  }

  if (b.action === "download") {
    const { data, error } = await db.rpc("restore_get", { p_token: String(b.token ?? ""), p_backup: String(b.backup_id ?? "") });
    if (error) dbError(error);
    return json({ data: hexToB64(data as string) });
  }

  if (b.action === "key") {
    const { data, error } = await db.rpc("restore_key", { p_token: String(b.token ?? ""), p_store: String(b.store_id ?? "") });
    if (error) dbError(error);
    return json({ backup_key: data });
  }

  if (b.action === "rebind") {
    const { error } = await db.rpc("restore_rebind", {
      p_token: String(b.token ?? ""), p_store: String(b.store_id ?? ""),
      p_device_key: String(b.device_key ?? ""), p_public_key: String(b.public_key ?? ""),
    });
    if (error) dbError(error);
    return json({ ok: true });
  }

  throw new AppError("action_invalid", "نوع الطلب غير صحيح");
}));
