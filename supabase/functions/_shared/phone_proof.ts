// إثبات ملكية رقم البقالة: التحقق العكسي عبر واتساب (الأساس، §7)، أو رمز OTP (احتياط)
// الجسم: { wa_request, wa_secret } أو رمز OTP في الحقل otpField
import type { SupabaseClient } from "npm:@supabase/supabase-js@2";
import { dbError } from "./http.ts";
import { AppError } from "./identity.ts";

export async function verifyOwnerPhone(
  db: ReturnType<SupabaseClient["schema"]>,
  phone: string,
  purpose: "register" | "reset_owner" | "transfer" | "restore",
  b: Record<string, unknown>,
  otpField: "code" | "otp" = "code",
): Promise<void> {
  if (b.wa_request) {
    const { error } = await db.rpc("wa_consume", {
      p_id: String(b.wa_request), p_secret: String(b.wa_secret ?? ""), p_phone: phone, p_purpose: purpose,
    });
    if (error) dbError(error);
    return;
  }
  const { data: ok, error } = await db.rpc("otp_verify", {
    p_phone: phone, p_purpose: purpose, p_code: String(b[otpField] ?? ""),
  });
  if (error) dbError(error);
  if (!ok) throw new AppError("otp_wrong", "رمز التحقق غير صحيح");
}
