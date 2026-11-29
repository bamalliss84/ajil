# ينشر الخادم على مشروع Supabase السحابي (مرة أولى ثم عند كل تحديث):
#   1) ربط المشروع  2) تطبيق كل migrations  3) أسرار الدوال من supabase/functions/.env.production
#   4) نشر كل Edge Functions  5) تهيئة سر البوابة في app.platform_config
# الاستخدام:
#   powershell -ExecutionPolicy Bypass -File scripts/deploy-cloud.ps1 -ProjectRef abcdefghijklmnop
#   ... -NewLicenseKeys     يولّد زوج مفاتيح ترخيص جديداً للإنتاج ويكتبه في .env.production (مرة واحدة فقط!)
#   ... -SkipDb / -SkipFunctions
# يحتاج: npx supabase login (مرة)، وكلمة مرور قاعدة البيانات عند السؤال، و node لتوليد المفاتيح.
param([Parameter(Mandatory = $true)][string]$ProjectRef, [switch]$NewLicenseKeys, [switch]$SkipDb, [switch]$SkipFunctions)
. "$PSScriptRoot\_common.ps1"
Set-Location $Root

$prodEnv = Join-Path $Root 'supabase\functions\.env.production'
if (-not (Test-Path $prodEnv)) {
  Copy-Item (Join-Path $Root 'supabase\functions\.env.production.example') $prodEnv
  Write-Warning "أُنشئ $prodEnv من المثال — املأ قيم واتساب وOTP ثم أعد التشغيل"
}

function Set-EnvValue([string]$file, [string]$key, [string]$value) {
  $lines = @(Get-Content $file -Encoding UTF8)
  $found = $false
  $lines = $lines | ForEach-Object { if ($_ -match "^$key=") { $found = $true; "$key=$value" } else { $_ } }
  if (-not $found) { $lines += "$key=$value" }
  [IO.File]::WriteAllLines($file, $lines, (New-Object Text.UTF8Encoding $false))
}
function Get-EnvValue([string]$file, [string]$key) {
  $l = Get-Content $file -Encoding UTF8 | Where-Object { $_ -match "^$key=" } | Select-Object -First 1
  if ($l) { return ($l -split '=', 2)[1].Trim() } else { return '' }
}

if ($NewLicenseKeys) {
  if (Get-EnvValue $prodEnv 'AJIL_LICENSE_PRIVATE_KEY') { throw 'يوجد مفتاح ترخيص للإنتاج — تغييره يبطل كل التراخيص المُصدرة. احذفه يدوياً إن كنت متأكداً.' }
  $js = @'
const { subtle } = require('node:crypto').webcrypto;
(async () => {
  const k = await subtle.generateKey({ name: 'ECDSA', namedCurve: 'P-256' }, true, ['sign', 'verify']);
  const priv = Buffer.from(await subtle.exportKey('pkcs8', k.privateKey)).toString('base64');
  const pub = Buffer.from(await subtle.exportKey('spki', k.publicKey)).toString('base64');
  console.log(priv + ' ' + pub);
})();
'@
  $pair = (node -e $js).Trim() -split ' '
  Set-EnvValue $prodEnv 'AJIL_LICENSE_PRIVATE_KEY' $pair[0]
  Set-EnvValue $prodEnv 'AJIL_LICENSE_PUBLIC_KEY' $pair[1]
  Write-Host 'مفاتيح ترخيص الإنتاج كُتبت في .env.production — انسخ AJIL_LICENSE_PUBLIC_KEY إلى LICENSE_PUBLIC_KEY في release.env' -ForegroundColor Yellow
}
if (-not (Get-EnvValue $prodEnv 'AJIL_GATEWAY_SECRET')) {
  $bytes = New-Object byte[] 32; [Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  Set-EnvValue $prodEnv 'AJIL_GATEWAY_SECRET' (($bytes | ForEach-Object { $_.ToString('x2') }) -join '')
  Write-Host 'سر البوابة وُلّد في .env.production' -ForegroundColor Yellow
}
foreach ($k in 'AJIL_LICENSE_PRIVATE_KEY', 'AJIL_LICENSE_PUBLIC_KEY') {
  if (-not (Get-EnvValue $prodEnv $k)) { throw "$k فارغ — شغّل مرة واحدة مع -NewLicenseKeys" }
}
if ((Get-EnvValue $prodEnv 'OTP_DEV_ECHO') -eq 'true') { throw 'OTP_DEV_ECHO=true ممنوع في الإنتاج (يكشف رمز التحقق)' }

$prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
try {
  npx supabase link --project-ref $ProjectRef
  if ($LASTEXITCODE -ne 0) { throw 'فشل ربط المشروع — شغّل: npx supabase login' }

  if (-not $SkipDb) {
    npx supabase db push
    if ($LASTEXITCODE -ne 0) { throw 'فشل تطبيق migrations' }
  }

  npx supabase secrets set --env-file $prodEnv
  if ($LASTEXITCODE -ne 0) { throw 'فشل رفع أسرار الدوال' }

  if (-not $SkipFunctions) {
    Get-ChildItem (Join-Path $Root 'supabase\functions') -Directory | Where-Object { $_.Name -notlike '_*' } | ForEach-Object {
      # verify_jwt لكل دالة من supabase/config.toml (الدوال قبل الدخول والطلبات الموقّعة بلا JWT)
      npx supabase functions deploy $_.Name --project-ref $ProjectRef
      if ($LASTEXITCODE -ne 0) { throw "فشل نشر الدالة $($_.Name)" }
    }
  }
} finally { $ErrorActionPreference = $prev }

$secret = Get-EnvValue $prodEnv 'AJIL_GATEWAY_SECRET'
$sha = -join ([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($secret)) | ForEach-Object { $_.ToString('x2') })
Write-Host ''
Write-Host 'آخر خطوة (مرة واحدة): في Supabase ← SQL Editor نفّذ:' -ForegroundColor Green
Write-Host "  update app.platform_config set value = '$sha' where key = 'gateway_secret_sha256';"
Write-Host "  update app.platform_config set value = 'true' where key = 'require_gateway';"
Write-Host 'ثم أنشئ مدير المنصة: Authentication ← Add user، وبعدها:'
Write-Host "  insert into app.platform_admins (auth_user_id, name) select id, 'المدير' from auth.users where email = '<بريدك>';"
Write-Host 'وفي Authentication ← Hooks فعّل Custom Access Token = public.ajil_access_token_hook' -ForegroundColor Yellow
