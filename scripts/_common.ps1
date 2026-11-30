# أدوات مشتركة لسكربتات التطوير
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$DbContainer = 'supabase_db_ajil'
$FirewallRuleName = 'Ajil Supabase 54321'

function Get-Adb {
  $sdk = if ($env:ANDROID_HOME) { $env:ANDROID_HOME } elseif ($env:ANDROID_SDK_ROOT) { $env:ANDROID_SDK_ROOT } else { Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
  $adb = Join-Path $sdk 'platform-tools\adb.exe'
  if (-not (Test-Path $adb)) { throw "adb غير موجود في $adb — ثبّت Android SDK Platform-Tools" }
  return $adb
}

function Get-AndroidDevices {
  $adb = Get-Adb
  & $adb devices | Select-Object -Skip 1 | Where-Object { $_ -match '\tdevice$' } | ForEach-Object { ($_ -split "`t")[0] }
}

function Get-SupabaseStatus {
  Push-Location $Root
  # PowerShell 5.1 يعامل stderr الأوامر الخارجية كخطأ عند Stop — نخففه هنا مؤقتاً
  $prev = $ErrorActionPreference; $ErrorActionPreference = 'Continue'
  try { $json = (npx supabase status -o json 2>$null | Out-String) } finally { $ErrorActionPreference = $prev; Pop-Location }
  $json = $json.Substring([Math]::Max(0, $json.IndexOf('{')))
  if (-not $json) { throw 'Supabase غير مشغّل — شغّل scripts\dev-up.ps1 أولاً' }
  return $json | ConvertFrom-Json
}

# تصحيح لاسلكي: Wireless debugging في الجوال يعرض ip:port (يتغير المنفذ عند كل تفعيل)
function Connect-WirelessPhone([string]$Address) {
  if (-not $Address) { return }
  $out = & (Get-Adb) connect $Address 2>&1 | Out-String
  if ($out -notmatch 'connected') { throw "تعذّر الاتصال بالجوال $Address — تأكد أن Wireless debugging مفعّل وأن المنفذ صحيح (والجوال والكمبيوتر على نفس الشبكة): $out" }
  Write-Host "متصل لاسلكياً بـ $Address" -ForegroundColor Green
}

function Set-AdbReverse {
  $adb = Get-Adb
  $devs = @(Get-AndroidDevices)
  if ($devs.Count -eq 0) { Write-Warning 'لا يوجد جوال موصول (adb devices فارغ) — وصّل الجوال وفعّل USB debugging'; return $false }
  foreach ($d in $devs) {
    & $adb -s $d reverse tcp:54321 tcp:54321 | Out-Null
    Write-Host "adb reverse tcp:54321 ← $d" -ForegroundColor Green
  }
  return $true
}

# المفتاح العام لتوقيع التراخيص (من supabase/functions/.env) — يُمرَّر للتطبيق بـ --dart-define=LICENSE_PUBLIC_KEY
function Get-LicensePublicKey {
  $f = Join-Path $Root 'supabase\functions\.env'
  if (-not (Test-Path $f)) { return '' }
  $line = Get-Content $f | Where-Object { $_ -match '^AJIL_LICENSE_PUBLIC_KEY=' } | Select-Object -First 1
  if (-not $line) { return '' }
  return ($line -split '=', 2)[1].Trim()
}

# رقم واتساب الدعم للنسخ المحلية (زر «الدعم» و«اطلب هذه الباقة») — رقم المنصة من supabase/functions/.env
function Get-DevSupportNumber {
  $f = Join-Path $Root 'supabase\functions\.env'
  if (-not (Test-Path $f)) { return '' }
  $line = Get-Content $f | Where-Object { $_ -match '^WA_PLATFORM_NUMBER=' } | Select-Object -First 1
  if (-not $line) { return '' }
  return ($line -split '=', 2)[1].Trim()
}
