-- =====================================================================
-- النسخ الاحتياطي والاسترجاع للباقة المحلية (docs/DECISIONS.md §5)
--  * النسخة ملف مشفّر AES-256-GCM على الجوال (ajil_core/BackupFile) — الخادم لا يفكها في التشغيل العادي
--  * مفتاح فك النسخ محفوظ هنا (app.backup_owners.backup_key) ولا يُعطى إلا بعد التحقق من المالك عبر واتساب
--  * نسخة على خادمنا عند توفر النت فقط: آخر 7 أيام (نسخة لكل يوم) + نسخة لكل شهر (آخر 12 شهراً)
--  * البقالة في التجربة غير مسجلة على الخادم: أول نسخة تسجّلها هنا (البقالة، الرقم، المفتاح العام للجهاز)،
--    وكل رفع بعدها موقّع بمفتاح ذلك الجهاز. الرقم يُتحقق منه عند الاسترجاع.
-- كل الدوال لمفتاح الخدمة فقط (Edge Functions).
-- =====================================================================

create table app.backup_owners (
  store_id     uuid primary key,                -- معرّف البقالة من الجوال (قد لا تكون في app.stores بعد)
  phone        text not null,
  store_name   text not null,
  device_key   text not null,
  public_key   text not null,                   -- SPKI base64 للجهاز الذي يرفع النسخ
  backup_key   text not null,                   -- مفتاح AES-256 (base64) — يُسلَّم بعد التحقق فقط
  created_at   timestamptz not null default now(),
  rebound_at   timestamptz                      -- آخر استرجاع على جوال جديد
);
create index on app.backup_owners (phone);
alter table app.backup_owners enable row level security;

create table app.backups (
  id          uuid primary key default gen_random_uuid(),
  store_id    uuid not null references app.backup_owners(store_id),
  created_at  timestamptz not null default now(),   -- وقت الاستلام (الخادم)
  meta        jsonb not null,                       -- غلاف النسخة المكشوف (التاريخ، العدد، الأرصدة، الجوال)
  size        int not null,
  data        bytea not null
);
create index on app.backups (store_id, created_at desc);
alter table app.backups enable row level security;

create table app.backup_nonces (
  store_id uuid not null,
  nonce    text not null,
  at       timestamptz not null default now(),
  primary key (store_id, nonce)
);
alter table app.backup_nonces enable row level security;

-- جلسة استرجاع بعد التحقق عبر واتساب (30 دقيقة)
create table app.restore_sessions (
  token_hash  text primary key,
  phone       text not null,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null
);
alter table app.restore_sessions enable row level security;

-- ---------------------------------------------------------------------
-- التحقق عبر واتساب لغرض «استعادة بقالتي»: الرقم في بقالة مسجلة أو له نسخ احتياطية
-- ---------------------------------------------------------------------
alter table app.wa_verifications drop constraint wa_verifications_purpose_check;
alter table app.wa_verifications add constraint wa_verifications_purpose_check
  check (purpose in ('register', 'reset_owner', 'transfer', 'restore'));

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
  if p_purpose not in ('register', 'reset_owner', 'transfer', 'restore') then
    raise exception 'purpose_invalid: نوع الطلب غير صحيح';
  end if;
  if p_purpose = 'register' and exists (select 1 from app.stores where owner_phone = p_phone) then
    raise exception 'phone_taken: هذا الرقم مسجل لبقالة — استخدم الدخول أو استعادة كلمة المرور';
  end if;
  if p_purpose in ('reset_owner', 'transfer') and not exists (select 1 from app.stores where owner_phone = p_phone) then
    raise exception 'phone_unknown: لا توجد بقالة بهذا الرقم';
  end if;
  if p_purpose = 'restore' and not exists (select 1 from app.stores where owner_phone = p_phone)
     and not exists (select 1 from app.backup_owners where phone = p_phone) then
    raise exception 'phone_unknown: لا توجد بقالة أو نسخ احتياطية بهذا الرقم';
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
  update app.wa_verifications w set expires_at = now()
   where w.phone = p_phone and w.purpose = p_purpose and w.status = 'pending' and w.expires_at > now();
  insert into app.wa_verifications (phone, purpose, code, secret_hash, expires_at)
  values (p_phone, p_purpose, v_code, encode(sha256(convert_to(v_secret, 'UTF8')), 'hex'), v_exp)
  returning id into v_id;
  return query select v_id, v_code, v_secret, v_exp;
end $$;

-- ---------------------------------------------------------------------
-- الرفع (طلب موقّع من الجهاز)
-- ---------------------------------------------------------------------

-- أول نسخة: تسجيل البقالة ومفتاح جهازها ومفتاح النسخ (مرة واحدة). بعدها: نفس الجهاز فقط.
create or replace function app.backup_register(
  p_store uuid, p_phone text, p_store_name text, p_device_key text, p_public_key text, p_key text)
returns void
language plpgsql security definer set search_path = app, public as $$
declare o app.backup_owners;
begin
  perform app.service_only();
  select * into o from app.backup_owners where store_id = p_store for update;
  if o.store_id is null then
    if coalesce(length(p_key), 0) < 40 then raise exception 'backup_key_invalid: مفتاح النسخ غير صالح'; end if;
    if (select count(*) from app.backup_owners where phone = p_phone) >= 5 then
      raise exception 'backup_phone_limit: هذا الرقم مرتبط بنسخ بقالات كثيرة — تواصل مع الدعم';
    end if;
    -- بقالة مسجلة (مفعّلة): الرقم يجب أن يكون رقمها
    if exists (select 1 from app.stores where id = p_store and owner_phone <> p_phone) then
      raise exception 'backup_owner_mismatch: الرقم لا يطابق رقم البقالة';
    end if;
    insert into app.backup_owners (store_id, phone, store_name, device_key, public_key, backup_key)
    values (p_store, p_phone, p_store_name, p_device_key, p_public_key, p_key);
    return;
  end if;
  if o.public_key <> p_public_key then
    raise exception 'backup_owner_mismatch: النسخ مرتبطة بجوال آخر — استرجع بقالتك أولاً';
  end if;
  if o.backup_key <> p_key then raise exception 'backup_key_mismatch: مفتاح النسخ تغيّر'; end if;
  update app.backup_owners set phone = p_phone, store_name = p_store_name where store_id = p_store;
end $$;

-- قبل التحقق من التوقيع: المفتاح العام المسجل + منع الإعادة
create or replace function app.backup_check(p_store uuid, p_nonce text) returns text
language plpgsql security definer set search_path = app, public as $$
declare k text;
begin
  perform app.service_only();
  select public_key into k from app.backup_owners where store_id = p_store;
  if k is null then return null; end if;
  insert into app.backup_nonces (store_id, nonce) values (p_store, p_nonce);
  delete from app.backup_nonces where store_id = p_store and at < now() - interval '1 day';
  return k;
exception when unique_violation then
  raise exception 'replay_detected: طلب مكرر';
end $$;

-- حفظ النسخة ثم تطبيق الاحتفاظ: أحدث نسخة لكل يوم من آخر 7 أيام فيها نسخ + أحدث نسخة لكل شهر (12 شهراً)
create or replace function app.backup_put(p_store uuid, p_meta jsonb, p_data bytea) returns uuid
language plpgsql security definer set search_path = app, public as $$
declare v_id uuid;
begin
  perform app.service_only();
  if not exists (select 1 from app.backup_owners where store_id = p_store) then
    raise exception 'backup_owner_unknown: سجّل البقالة أولاً';
  end if;
  if octet_length(p_data) > 20 * 1024 * 1024 then raise exception 'backup_too_large: النسخة أكبر من 20 ميجابايت'; end if;
  if (p_meta ->> 'store_id') is distinct from p_store::text then
    raise exception 'backup_meta_mismatch: النسخة لبقالة أخرى';
  end if;
  insert into app.backups (store_id, meta, size, data) values (p_store, p_meta, octet_length(p_data), p_data)
  returning id into v_id;
  perform app.backup_prune(p_store);
  return v_id;
end $$;

create or replace function app.backup_prune(p_store uuid) returns int
language plpgsql security definer set search_path = app, public as $$
declare n int;
begin
  perform app.service_only();
  delete from app.backups b
   where b.store_id = p_store
     and b.id not in (
       select x.id from (
         select id, created_at,
                row_number() over (partition by created_at::date order by created_at desc) rn_day,
                dense_rank() over (order by created_at::date desc) day_rank,
                row_number() over (partition by date_trunc('month', created_at) order by created_at desc) rn_month,
                dense_rank() over (order by date_trunc('month', created_at) desc) month_rank
           from app.backups where store_id = p_store) x
        where (x.rn_day = 1 and x.day_rank <= 7) or (x.rn_month = 1 and x.month_rank <= 12));
  get diagnostics n = row_count;
  return n;
end $$;

-- ---------------------------------------------------------------------
-- الاسترجاع (بعد التحقق عبر واتساب لغرض restore)
-- ---------------------------------------------------------------------
create or replace function app.restore_open(p_phone text) returns text
language plpgsql security definer set search_path = app, public, extensions as $$
declare t text := encode(gen_random_bytes(24), 'hex');
begin
  perform app.service_only();
  delete from app.restore_sessions where expires_at < now();
  insert into app.restore_sessions (token_hash, phone, expires_at)
  values (encode(sha256(convert_to(t, 'UTF8')), 'hex'), p_phone, now() + interval '30 minutes');
  return t;
end $$;

create or replace function app.restore_phone(p_token text) returns text
language plpgsql stable security definer set search_path = app, public as $$
declare ph text;
begin
  perform app.service_only();
  select phone into ph from app.restore_sessions
   where token_hash = encode(sha256(convert_to(coalesce(p_token, ''), 'UTF8')), 'hex') and expires_at > now();
  if ph is null then raise exception 'restore_expired: انتهت جلسة الاسترجاع — تحقق من جديد'; end if;
  return ph;
end $$;

-- بقالات هذا الرقم ونسخها (الأحدث أولاً) + مفتاح فكها
create or replace function app.restore_list(p_token text) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare ph text := app.restore_phone(p_token);
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'store_id', o.store_id,
             'store_name', o.store_name,
             'backup_key', o.backup_key,
             'backups', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'created_at', b.created_at,
                                                                      'meta', b.meta, 'size', b.size)
                                                   order by b.created_at desc)
                                    from app.backups b where b.store_id = o.store_id), '[]'::jsonb))
           order by (select max(created_at) from app.backups b where b.store_id = o.store_id) desc nulls last)
      from app.backup_owners o where o.phone = ph), '[]'::jsonb);
end $$;

create or replace function app.restore_get(p_token text, p_backup uuid) returns bytea
language plpgsql stable security definer set search_path = app, public as $$
declare
  ph text := app.restore_phone(p_token);
  d  bytea;
begin
  select b.data into d from app.backups b join app.backup_owners o on o.store_id = b.store_id
   where b.id = p_backup and o.phone = ph;
  if d is null then raise exception 'backup_not_found: النسخة غير موجودة'; end if;
  return d;
end $$;

-- مفتاح النسخ لبقالة هذا الرقم (للاسترجاع «من ملف»)
create or replace function app.restore_key(p_token text, p_store uuid) returns text
language plpgsql stable security definer set search_path = app, public as $$
declare
  ph text := app.restore_phone(p_token);
  k  text;
begin
  select backup_key into k from app.backup_owners where store_id = p_store and phone = ph;
  if k is null then raise exception 'backup_not_found: لا توجد نسخ لهذه البقالة بهذا الرقم'; end if;
  return k;
end $$;

-- بعد الاسترجاع: الجوال الجديد يصير صاحب الرفع (والقديم لا يستطيع الرفع بعدها)
create or replace function app.restore_rebind(p_token text, p_store uuid, p_device_key text, p_public_key text)
returns void
language plpgsql security definer set search_path = app, public as $$
declare ph text := app.restore_phone(p_token);
begin
  update app.backup_owners set device_key = p_device_key, public_key = p_public_key, rebound_at = now()
   where store_id = p_store and phone = ph;
  if not found then raise exception 'backup_not_found: لا توجد نسخ لهذه البقالة بهذا الرقم'; end if;
end $$;

revoke execute on function app.backup_register(uuid, text, text, text, text, text), app.backup_check(uuid, text),
  app.backup_put(uuid, jsonb, bytea), app.backup_prune(uuid), app.restore_open(text), app.restore_phone(text),
  app.restore_list(text), app.restore_get(text, uuid), app.restore_key(text, uuid),
  app.restore_rebind(text, uuid, text, text), app.wa_start(text, text)
  from public, anon, authenticated;
