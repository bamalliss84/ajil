// حالة طلب التحقق عبر واتساب — يسأل عنها الجوال الطالب بسرّه فقط
// POST { request_id, secret } ← { status: "pending" | "verified" | "consumed" | "expired" }
import { dbError, handler, json, serviceClient } from "../_shared/http.ts";

Deno.serve(handler(async (req) => {
  const { request_id, secret } = await req.json();
  const { data, error } = await serviceClient().schema("app").rpc("wa_status", {
    p_id: String(request_id ?? ""), p_secret: String(secret ?? ""),
  });
  if (error) dbError(error);
  return json({ status: data });
}));
