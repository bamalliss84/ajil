-- =====================================================================
-- التحقق العكسي عبر واتساب (docs/DECISIONS.md §7)
-- العميل يرسل لنا رسالة جاهزة فيها رمز («تفعيل آجل 482913») بضغطة منه، ونحن لا نرسل له شيئاً.
--   1) wa_start: الجوال يطلب رمزاً + سراً لا يعرفه غيره (الطلب مربوط بالجوال الذي طلبه)
--   2) wa_inbound: الخادم يستقبل الرسالة (webhook) ويطابق رقم المُرسِل والرمز
--   3) wa_status: الجوال يسأل بسرّه ← verified
--   4) wa_consume: الدالة (التسجيل، الشراء، استعادة كلمة المرور) تستهلك الإثبات مرة واحدة
-- رمز OTP القديم (otp_verify) يبقى احتياطاً.
-- =====================================================================

create table app.wa_verifications (
  id           uuid primary key default gen_random_uuid(),
  phone        text not null,                          -- بلا مفتاح الدولة (مثل owner_phone)
  purpose      text not null check (purpose in ('register', 'reset_owner', 'transfer')),
  code         text not null,                          -- 6 أرقام، تُطابق مع رقم المُرسِل
  secret_hash  text not null,                          -- sha256 لسرّ الجوال الطالب
  status       text not null default 'pending' check (status in ('pending', 'verified', 'consumed')),
  created_at   timestamptz not null default now(),
  expires_at   timestamptz not null,
  verified_at  timestamptz,
  consumed_at  timestamptz
);
create index on app.wa_verifications (phone, code) where status = 'pending';
create index on app.wa_verifications (phone, created_at desc);
alter table app.wa_verifications enable row level security;

-- رسائل واتساب الواردة (للتدقيق) — لا نحفظ نص الرسالة كاملاً، فقط الرقم والنتيجة
create table app.wa_inbound_log (
  id          bigint generated always as identity primary key,
  from_phone  text not null,
  matched     uuid references app.wa_verifications(id),
  at          timestamptz not null default now()
);
alter table app.wa_inbound_log enable row level security;
create policy wa_inbound_admin on app.wa_inbound_log for select to authenticated using (app.is_platform_admin());

-- 1) طلب تحقق: 10 دقائق، ونفس حدود OTP (3 كل 10 دقائق و10 في اليوم)
create or replace function app.wa_start(p_phone text, p_purpose text)
returns table (request_id uuid, code text, secret text, expires_at timestamptz)
language plpgsql security definer set search_path = app, public, extensions as $$
declare
  v_code   text;
  v_secret text := encode(gen_random_bytes(24), 'hex');
  v_id     uuid;
  v_exp    timestamptz := now() + interval '10 minutes';
  b        bytea;
begin
  perform app.service_only();
  if p_purpose not in ('register', 'reset_owner', 'transfer') then
    raise exception 'purpose_invalid: نوع الطلب غير صحيح';
  end if;
  if p_purpose = 'register' and exists (select 1 from app.stores where owner_phone = p_phone) then
    raise exception 'phone_taken: هذا الرقم مسجل لبقالة — استخدم الدخول أو استعادة كلمة المرور';
  end if;
  if p_purpose in ('reset_owner', 'transfer') and not exists (select 1 from app.stores where owner_phone = p_phone) then
    raise exception 'phone_unknown: لا توجد بقالة بهذا الرقم';
  end if;
  if (select count(*) from app.wa_verifications w where w.phone = p_phone and w.created_at > now() - interval '10 minutes') >= 3 then
    raise exception 'otp_rate_limited: طلبت رموزاً كثيرة — انتظر 10 دقائق';
  end if;
  if (select count(*) from app.wa_verifications w where w.phone = p_phone and w.created_at > now() - interval '1 day') >= 10 then
    raise exception 'otp_daily_limit: تجاوزت الحد اليومي للرموز';
  end if;
  b := gen_random_bytes(4);
  v_code := lpad(((get_byte(b, 0)::bigint * 16777216 + get_byte(b, 1) * 65536 + get_byte(b, 2) * 256 + get_byte(b, 3))
                 % 1000000)::text, 6, '0');
  -- طلب جديد يُبطل الطلبات المعلقة القديمة لنفس الرقم والغرض
  update app.wa_verifications w set expires_at = now()
   where w.phone = p_phone and w.purpose = p_purpose and w.status = 'pending' and w.expires_at > now();
  insert into app.wa_verifications (phone, purpose, code, secret_hash, expires_at)
  values (p_phone, p_purpose, v_code, encode(sha256(convert_to(v_secret, 'UTF8')), 'hex'), v_exp)
  returning id into v_id;
  return query select v_id, v_code, v_secret, v_exp;
end $$;

-- 2) رسالة واردة: رقم المُرسِل (بلا مفتاح الدولة) والرمز المستخرج من النص ← معرّف الطلب أو null
create or replace function app.wa_inbound(p_from text, p_body text) returns uuid
language plpgsql security definer set search_path = app, public as $$
declare
  v_code text := substring(translate(coalesce(p_body, ''), '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹', '01234567890123456789') from '(\d{6})');
  v_id   uuid;
begin
  perform app.service_only();
  if v_code is not null then
    update app.wa_verifications w set status = 'verified', verified_at = now()
     where w.id = (select x.id from app.wa_verifications x
                    where x.phone = p_from and x.code = v_code and x.status = 'pending' and x.expires_at > now()
                    order by x.created_at desc limit 1)
    returning w.id into v_id;
  end if;
  insert into app.wa_inbound_log (from_phone, matched) values (p_from, v_id);
  return v_id;
end $$;

-- 3) الجوال الطالب يسأل عن حالة طلبه (بسرّه فقط)
create or replace function app.wa_status(p_id uuid, p_secret text) returns text
language plpgsql stable security definer set search_path = app, public as $$
declare w app.wa_verifications;
begin
  perform app.service_only();
  select * into w from app.wa_verifications
   where id = p_id and secret_hash = encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex');
  if w.id is null then raise exception 'wa_request_invalid: طلب التحقق غير صحيح'; end if;
  if w.status = 'pending' and w.expires_at <= now() then return 'expired'; end if;
  return w.status;
end $$;

-- 4) استهلاك الإثبات: نفس الرقم والغرض، متحقق، خلال 15 دقيقة من التحقق، مرة واحدة
create or replace function app.wa_consume(p_id uuid, p_secret text, p_phone text, p_purpose text) returns boolean
language plpgsql security definer set search_path = app, public as $$
declare w app.wa_verifications;
begin
  perform app.service_only();
  select * into w from app.wa_verifications
   where id = p_id and secret_hash = encode(sha256(convert_to(coalesce(p_secret, ''), 'UTF8')), 'hex')
   for update;
  if w.id is null or w.phone <> p_phone or w.purpose <> p_purpose then
    raise exception 'wa_request_invalid: طلب التحقق غير صحيح';
  end if;
  if w.status = 'consumed' then raise exception 'wa_used: استُخدم هذا التحقق — تحقق من جديد'; end if;
  if w.status <> 'verified' then raise exception 'wa_not_verified: لم تصل رسالة واتساب بعد'; end if;
  if w.verified_at < now() - interval '15 minutes' then
    raise exception 'otp_expired: انتهت صلاحية التحقق — تحقق من جديد';
  end if;
  update app.wa_verifications set status = 'consumed', consumed_at = now() where id = w.id;
  return true;
end $$;

revoke execute on function app.wa_start(text, text), app.wa_inbound(text, text), app.wa_status(uuid, text),
  app.wa_consume(uuid, text, text, text) from public, anon, authenticated;
