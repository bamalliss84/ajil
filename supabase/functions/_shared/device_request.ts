// طلب موقّع من جهاز البقالة المحلية (بلا جلسة مستخدم): نفس رؤوس sync-push
// x-ajil-device (devices.id), x-ajil-ts (ms), x-ajil-nonce, x-ajil-sig
import { AppError } from "./identity.ts";
import { canonicalString, checkTimestamp, verifySignature } from "./signature.ts";

export interface SignedRequest {
  deviceId: string;
  nonce: string;
  body: string;
  /** يتحقق من التوقيع بالمفتاح العام (SPKI base64) */
  verify(publicKey: string): Promise<void>;
}

export async function readSignedRequest(req: Request, path: string): Promise<SignedRequest> {
  const deviceId = req.headers.get("x-ajil-device") ?? "";
  const ts = req.headers.get("x-ajil-ts") ?? "";
  const nonce = req.headers.get("x-ajil-nonce") ?? "";
  const sig = req.headers.get("x-ajil-sig") ?? "";
  if (!deviceId || !nonce || !sig) throw new AppError("signature_missing", "طلب غير موقّع", 401);
  try {
    checkTimestamp(ts);
  } catch {
    throw new AppError("timestamp_skew", "ساعة الجوال غير مضبوطة — صحّح التاريخ والوقت", 401);
  }
  const body = await req.text();
  return {
    deviceId,
    nonce,
    body,
    async verify(publicKey: string) {
      const message = await canonicalString({ method: "POST", path, deviceId, timestamp: ts, nonce, body });
      if (!(await verifySignature(publicKey, message, sig))) {
        throw new AppError("signature_invalid", "توقيع الجهاز غير صحيح", 401);
      }
    },
  };
}
