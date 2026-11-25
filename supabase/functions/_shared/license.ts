// الترخيص الموقّع للباقة المحلية (docs/DECISIONS.md §4)
// الصيغة: base64url(JSON) "." base64url(توقيع ECDSA P-256/SHA-256 بصيغة r||s)
// التوقيع على نص الجزء الأول كما هو (لا حاجة لترتيب المفاتيح). التطبيق يتحقق بالمفتاح العام المضمَّن فيه.
// منطق خالص يعمل في Deno و Node 22 (WebCrypto)
import { b64ToBytes, sha256Hex } from "./signature.ts";

const enc = new TextEncoder();

export interface LicenseInfo {
  store_id: string;
  device_id: string;
  device_key: string;
  public_key: string;
  revoked: boolean;
  plan_code: string;
  is_cloud: boolean;
  expires_at: string;
}

export interface LicensePayload {
  v: 1;
  store: string;
  device: string;     // devices.id
  dkey: string;       // مفتاح الجهاز (DeviceIdentity.deviceKey)
  dpk: string;        // sha256 لمفتاحه العام (SPKI base64 كنص)
  plan: string;
  exp: string;        // ISO
  iat: string;        // ISO
}

export function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export async function licensePayload(i: LicenseInfo, now = new Date()): Promise<LicensePayload> {
  return {
    v: 1,
    store: i.store_id,
    device: i.device_id,
    dkey: i.device_key,
    dpk: await sha256Hex(i.public_key),
    plan: i.plan_code,
    exp: new Date(i.expires_at).toISOString(),
    iat: now.toISOString(),
  };
}

export async function importLicenseKey(pkcs8B64: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "pkcs8", b64ToBytes(pkcs8B64) as BufferSource, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"],
  );
}

export async function signLicense(key: CryptoKey, p: LicensePayload): Promise<string> {
  const head = b64url(enc.encode(JSON.stringify(p)));
  const sig = await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(head));
  return `${head}.${b64url(new Uint8Array(sig))}`;
}

/** للاختبارات ولأي تحقق في الخادم */
export async function verifyLicense(spkiB64: string, token: string): Promise<LicensePayload | null> {
  const [head, sig] = token.split(".");
  if (!head || !sig) return null;
  const key = await crypto.subtle.importKey(
    "spki", b64ToBytes(spkiB64) as BufferSource, { name: "ECDSA", namedCurve: "P-256" }, false, ["verify"],
  );
  const ok = await crypto.subtle.verify(
    { name: "ECDSA", hash: "SHA-256" }, key, b64ToBytes(sig) as BufferSource, enc.encode(head),
  );
  if (!ok) return null;
  return JSON.parse(new TextDecoder().decode(b64ToBytes(head)));
}
