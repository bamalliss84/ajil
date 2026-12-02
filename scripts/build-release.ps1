# يبني نسخ الإصدار لخادم الإنتاج (Supabase السحابي) من release.env:
#   release/ajil-<version>.aab   ← يُرفع إلى Google Play Console
#   release/ajil-<version>.apk   ← للتجربة على جوال قبل الرفع (نفس التوقيع)
#   release/web/                 ← صفحة المشترك (التطبيق للويب) — ارفعها على استضافة (مثلاً app.ajil.app)
#   release/admin/               ← لوحة الإدارة — استضافة منفصلة محمية
#   release/statement/ و landing/ ← صفحة كشف الحساب وصفحة التعريف والخصوصية (HTML ثابت، القيم من release.env)
# الاستخدام:
#   powershell -ExecutionPolicy Bypass -File scripts/build-release.ps1              # الكل
#   ... build-release.ps1 -Only android                                             # android | web | admin | pages
# يحتاج: release.env (انسخ release.env.example) و app/android/key.properties + upload-keystore.jks
param([ValidateSet('all', 'android', 'web', 'admin', 'pages')][string]$Only = 'all')
. "$PSScriptRoot\_common.ps1"
Set-Location $Root

$envFile = Join-Path $Root 'release.env'
if (-not (Test-Path $envFile)) { throw 'release.env غير موجود — انسخ release.env.example إلى release.env واملأ القيم' }
$cfg = @{}
Get-Content $envFile -Encoding UTF8 | Where-Object { $_ -match '^\s*[A-Z_]+=' } | ForEach-Object {
  $k, $v = $_ -split '=', 2; $cfg[$k.Trim()] = $v.Trim()
}
foreach ($k in 'SUPABASE_URL', 'SUPABASE_ANON_KEY', 'LICENSE_PUBLIC_KEY') {
  if (-not $cfg[$k]) { throw "release.env: القيمة $k فارغة" }
}
if ($cfg['SUPPORT_WHATSAPP'] -and $cfg['SUPPORT_WHATSAPP'] -notmatch '^[1-9]\d{7,14}$') {
  throw 'release.env: SUPPORT_WHATSAPP أرقام فقط بالصيغة الدولية بلا + ولا مسافات (مثال: 967777000000)'
}
if ($cfg['SUPABASE_URL'] -notmatch '^https://') { throw 'SUPABASE_URL يجب أن يبدأ بـ https:// (خادم الإنتاج، لا المحلي)' }
if (-not $cfg['STATEMENT_BASE_URL']) { Write-Warning 'STATEMENT_BASE_URL فارغ: روابط كشف الحساب لن تظهر في التطبيق' }
if (-not $cfg['SUPPORT_WHATSAPP']) { Write-Warning 'SUPPORT_WHATSAPP فارغ: زر الدعم لن يظهر' }

$defines = @(
  "--dart-define=SUPABASE_URL=$($cfg['SUPABASE_URL'])",
  "--dart-define=SUPABASE_ANON_KEY=$($cfg['SUPABASE_ANON_KEY'])",
  "--dart-define=LICENSE_PUBLIC_KEY=$($cfg['LICENSE_PUBLIC_KEY'])",
  "--dart-define=STATEMENT_BASE_URL=$($cfg['STATEMENT_BASE_URL'])",
  "--dart-define=SUPPORT_WHATSAPP=$($cfg['SUPPORT_WHATSAPP'])",
  "--dart-define=PHONE_COUNTRY_CODE=$(if ($cfg['PHONE_COUNTRY_CODE']) { $cfg['PHONE_COUNTRY_CODE'] } else { '967' })"
)
$out = Join-Path $Root 'release'
New-Item -ItemType Directory -Force $out | Out-Null
$version = ((Get-Content (Join-Path $Root 'app\pubspec.yaml') | Where-Object { $_ -match '^version:' }) -split ':\s*')[1].Trim()

function Invoke-Flutter([string]$dir, [string[]]$flutterArgs) {
  Push-Location (Join-Path $Root $dir)
  try {
    & flutter @flutterArgs
    if ($LASTEXITCODE -ne 0) { throw "فشل: flutter $($flutterArgs -join ' ') في $dir" }
  } finally { Pop-Location }
}

if ($Only -in 'all', 'android') {
  if (-not (Test-Path (Join-Path $Root 'app\android\key.properties'))) {
    throw 'app/android/key.properties غير موجود — بدونه يُوقَّع بمفتاح التصحيح ولا يقبله Google Play'
  }
  Invoke-Flutter 'app' (@('build', 'appbundle', '--release', '--obfuscate', '--split-debug-info=build/symbols') + $defines)
  Copy-Item (Join-Path $Root 'app\build\app\outputs\bundle\release\app-release.aab') (Join-Path $out "ajil-$version.aab") -Force
  Invoke-Flutter 'app' (@('build', 'apk', '--release') + $defines)
  Copy-Item (Join-Path $Root 'app\build\app\outputs\flutter-apk\app-release.apk') (Join-Path $out "ajil-$version.apk") -Force
  Write-Host "Android: release\ajil-$version.aab (للرفع) و .apk (للتجربة)" -ForegroundColor Green
}

if ($Only -in 'all', 'web') {
  Invoke-Flutter 'app' (@('build', 'web', '--release') + $defines)
  Remove-Item -Recurse -Force (Join-Path $out 'web') -ErrorAction SilentlyContinue
  Copy-Item -Recurse (Join-Path $Root 'app\build\web') (Join-Path $out 'web')
  Write-Host 'صفحة المشترك: release\web' -ForegroundColor Green
}

if ($Only -in 'all', 'admin') {
  Invoke-Flutter 'web\admin' (@('build', 'web', '--release',
      "--dart-define=SUPABASE_URL=$($cfg['SUPABASE_URL'])", "--dart-define=SUPABASE_ANON_KEY=$($cfg['SUPABASE_ANON_KEY'])"))
  Remove-Item -Recurse -Force (Join-Path $out 'admin') -ErrorAction SilentlyContinue
  Copy-Item -Recurse (Join-Path $Root 'web\admin\build\web') (Join-Path $out 'admin')
  Write-Host 'لوحة الإدارة: release\admin' -ForegroundColor Green
}

if ($Only -in 'all', 'pages') {
  # الصفحات الثابتة: تُستبدل القيم __…__ من release.env، ويفشل البناء إن بقيت قيمة فارغة —
  # لا تُنشر صفحة خصوصية بلا رقم الدعم وبريده (رابطها يوضع في Google Play و Google Cloud).
  $site = "$($cfg['SITE_URL'])".TrimEnd('/')
  $missing = @()
  if ($site -notmatch '^https://') { $missing += 'SITE_URL (يبدأ بـ https://)' }
  if (-not $cfg['SUPPORT_WHATSAPP']) { $missing += 'SUPPORT_WHATSAPP' }
  if ($cfg['SUPPORT_EMAIL'] -notmatch '^[^@\s]+@[^@\s]+\.[^@\s]+$') { $missing += 'SUPPORT_EMAIL' }
  if ($missing) { throw "release.env: لصفحة التعريف والخصوصية املأ: $($missing -join '، ')" }
  $values = [ordered]@{
    '__SITE_URL__'          = $site
    '__PLAY_URL__'          = $(if ($cfg['PLAY_URL']) { $cfg['PLAY_URL'] } else { 'https://play.google.com/store/apps/details?id=app.ajil.ajil' })
    '__SUPPORT_WHATSAPP__'  = $cfg['SUPPORT_WHATSAPP']
    '__SUPPORT_EMAIL__'     = $cfg['SUPPORT_EMAIL']
    '__SUPABASE_URL__'      = $cfg['SUPABASE_URL']
    '__SUPABASE_ANON_KEY__' = $cfg['SUPABASE_ANON_KEY']
    '__LANDING_URL__'       = $(if ($cfg['LANDING_URL']) { $cfg['LANDING_URL'] } else { "$site/" })
  }
  $utf8 = New-Object Text.UTF8Encoding $false
  function Write-Page([string]$src, [string]$dst) {
    $html = [IO.File]::ReadAllText($src, [Text.Encoding]::UTF8)
    foreach ($k in $values.Keys) { $html = $html.Replace($k, $values[$k]) }
    $left = [regex]::Matches($html, '__[A-Z_]+__') | ForEach-Object Value | Sort-Object -Unique
    if ($left) { throw "$src`: قيم لم تُستبدل: $($left -join '، ')" }
    [IO.File]::WriteAllText($dst, $html, $utf8)
  }
  foreach ($p in 'statement', 'landing') {
    Remove-Item -Recurse -Force (Join-Path $out $p) -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Force (Join-Path $out $p) | Out-Null
  }
  Write-Page (Join-Path $Root 'web\statement\index.html') (Join-Path $out 'statement\index.html')
  # صفحة التعريف: كل ملفات HTML تُستبدل قيمها، وما سواها (خطوط، صور إن أُضيفت) يُنسخ كما هو
  Get-ChildItem (Join-Path $Root 'web\landing') -Recurse -File | ForEach-Object {
    $rel = $_.FullName.Substring((Join-Path $Root 'web\landing').Length + 1)
    $dst = Join-Path $out "landing\$rel"
    New-Item -ItemType Directory -Force (Split-Path $dst) | Out-Null
    if ($_.Extension -eq '.html') { Write-Page $_.FullName $dst } else { Copy-Item $_.FullName $dst -Force }
  }
  Write-Host "صفحة الكشف والتعريف والخصوصية: release\statement و release\landing (الخصوصية: $site/privacy.html)" -ForegroundColor Green
}
if ($Only -in 'all', 'android') { Write-Host "تم. الإصدار $version — قبل الرفع جرّب release\ajil-$version.apk على جوال حقيقي." -ForegroundColor Green }
