# محاكي WhatsApp Cloud API للتطوير: يرسل للدالة wa-webhook رسالة واردة بنفس شكل Meta وتوقيعها
# الاستخدام:
#   powershell -ExecutionPolicy Bypass -File scripts\wa-simulate.ps1 -From 777123456
#       يأخذ آخر رمز ينتظر لهذا الرقم من القاعدة المحلية ويرسل «تفعيل آجل <الرمز>» كأن صاحب الرقم ضغط «إرسال»
#   ... -From 777123456 -Text "تفعيل آجل 482913"    نص محدد (لتجربة رمز خاطئ مثلاً)
# عند الإطلاق: لا محاكي — الرسائل تأتي من Meta إلى نفس الدالة بعد ضبط WA_APP_SECRET والرقم الحقيقي.
param([Parameter(Mandatory = $true)][string]$From, [string]$Text = '')
. "$PSScriptRoot\_common.ps1"

$envFile = Join-Path $Root 'supabase\functions\.env'
$secret = ((Get-Content $envFile | Where-Object { $_ -match '^WA_APP_SECRET=' }) -split '=', 2)[1].Trim()
if (-not $secret) { throw 'WA_APP_SECRET فارغ — شغّل scripts\dev-up.ps1' }
$cc = ((Get-Content $envFile | Where-Object { $_ -match '^PHONE_COUNTRY_CODE=' }) -split '=', 2)[1].Trim()
if (-not $cc) { $cc = '967' }
$local = ($From -replace '\D', '') -replace "^00", '' -replace "^$cc", '' -replace '^0+', ''

if (-not $Text) {
  $sql = "select purpose || ' ' || code from app.wa_verifications where phone = '$local' and status = 'pending' and expires_at > now() order by created_at desc limit 1"
  $row = docker exec $DbContainer psql -U postgres -d postgres -tA -c $sql
  if (-not $row) { throw "لا يوجد طلب تحقق ينتظر للرقم $local — اضغط «تحقق عبر واتساب» في التطبيق أولاً" }
  $purpose, $code = $row.Trim() -split ' '
  $word = switch ($purpose) { 'reset_owner' { 'استعادة' } 'transfer' { 'نقل' } 'restore' { 'استرجاع' } default { 'تفعيل' } }
  $Text = "$word آجل $code"
}

$payload = @{
  object = 'whatsapp_business_account'
  entry  = @(@{ id = 'dev'; changes = @(@{ field = 'messages'; value = @{
    messaging_product = 'whatsapp'
    messages = @(@{ from = "$cc$local"; id = "wamid.dev.$([DateTimeOffset]::Now.ToUnixTimeMilliseconds())"; type = 'text'; text = @{ body = $Text } })
  } }) })
} | ConvertTo-Json -Depth 10 -Compress
$bytes = [Text.Encoding]::UTF8.GetBytes($payload)
$hmac = New-Object Security.Cryptography.HMACSHA256 (, [Text.Encoding]::UTF8.GetBytes($secret))
$sig = -join ($hmac.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') })

$st = Get-SupabaseStatus
$res = Invoke-WebRequest -UseBasicParsing -Method Post -Uri "$($st.API_URL)/functions/v1/wa-webhook" `
  -Headers @{ 'x-hub-signature-256' = "sha256=$sig" } -ContentType 'application/json; charset=utf-8' -Body $bytes
$out = $res.Content | ConvertFrom-Json
if ($out.matched -gt 0) { Write-Host "✓ أُرسلت «$Text» من +$cc$local — تم التحقق" -ForegroundColor Green }
else { Write-Host "أُرسلت «$Text» من +$cc$local — لم تطابق أي طلب" -ForegroundColor Yellow }
