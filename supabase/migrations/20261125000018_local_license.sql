-- =====================================================================
-- الترخيص الموقّع للباقة المحلية (docs/DECISIONS.md §4)
-- البقالة أُنشئت على الجوال بدون نت بمعرّفات من الجوال. عند الشراء (مرة واحدة بالنت):
--   تُسجَّل على الخادم بنفس المعرّفات + جهازها + الاشتراك من كود الوكيل،
--   والدالة local-activate توقّع ترخيصاً (البقالة، الجهاز، الباقة، الانتهاء) يتحقق منه التطبيق بلا نت.
-- الخادم لا يحفظ زبائن الباقة المحلية ولا حركاتها.
-- كل الدوال هنا لمفتاح الخدمة فقط (Edge Functions) — لا جلسة مستخدم للبقالة المحلية.
-- =====================================================================

-- سجل التراخيص الصادرة (للتدقيق ولوحة الإدارة)
create table app.licenses (
  id          bigint generated always as identity primary key,
  store_id    uuid not null references app.stores(id),
  device_id   uuid not null references app.devices(id),
  plan_code   text not null references app.plans(code),
  expires_at  timestamptz not null,
  reason      text not null check (reason in ('activate', 'refresh', 'renew')),
  issued_at   timestamptz not null default now()
);
create index on app.licenses (store_id, issued_at desc);
alter table app.licenses enable row level security;
create policy licenses_admin on app.licenses for select to authenticated using (app.is_platform_admin());

create or replace function app.service_only() returns void
language plpgsql stable set search_path = app, public as $$
begin
  if not (app.claims() ->> 'role' = 'service_role' or app.claims() = '{}'::jsonb) then
    raise exception 'service_only: غير مسموح';
  end if;
end $$;

-- حالة ترخيص الجهاز: ما يحتاجه التوقيع، والإيقاف، والاشتراك الساري
create or replace function app.license_info(p_device uuid) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare
  d   app.devices;
  st  app.stores;
  cur app.subscriptions;
  cloud boolean;
begin
  perform app.service_only();
  select * into d from app.devices where id = p_device;
  if d.id is null then raise exception 'device_invalid: الجهاز غير مسجل'; end if;
  select * into st from app.stores where id = d.store_id;
  cur := app.current_subscription(d.store_id);
  select is_cloud into cloud from app.plans where code = cur.plan_code;
  return jsonb_build_object(
    'store_id', d.store_id,
    'device_id', d.id,
    'device_key', d.device_key,
    'public_key', d.public_key,
    'revoked', d.revoked_at is not null or st.status <> 'active',
    'plan_code', cur.plan_code,
    'is_cloud', coalesce(cloud, false),
    'expires_at', cur.expires_at);
end $$;

-- كود الوكيل للباقة المحلية فقط (الترقية لسحابية مهمة منفصلة: ترفع الدفتر)
create or replace function app.take_local_code(p_code text, p_store uuid) returns app.activation_codes
language plpgsql security definer set search_path = app, public as $$
declare
  ac app.activation_codes;
  clean text := upper(replace(replace(coalesce(p_code, ''), '-', ''), ' ', ''));
begin
  select * into ac from app.activation_codes where code = clean for update;
  if ac.code is null then raise exception 'code_invalid: الكود غير صحيح'; end if;
  if ac.redeemed_at is not null then raise exception 'code_used: الكود مستخدم مسبقاً'; end if;
  perform app.plan_check(ac.plan_code);
  if exists (select 1 from app.plans where code = ac.plan_code and is_cloud) or ac.plan_code = 'trial' then
    raise exception 'code_not_local: هذا الكود لباقة سحابية — الترقية تكون من «الترقية لسحابية»';
  end if;
  update app.activation_codes set redeemed_store = p_store, redeemed_at = now() where code = clean;
  return ac;
end $$;

-- الشراء: تسجيل البقالة المحلية بمعرّفات الجوال + الجهاز + الاشتراك من الكود
create or replace function app.claim_local_store(
  p_store uuid, p_branch uuid, p_owner uuid, p_device uuid,
  p_name text, p_phone text, p_owner_name text, p_currency text,
  p_auth_user_id uuid, p_device_key text, p_public_key text, p_code text)
returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  ac app.activation_codes;
begin
  perform app.service_only();
  if p_store is null or p_branch is null or p_owner is null or p_device is null then
    raise exception 'ids_required: معرّفات البقالة ناقصة';
  end if;
  if coalesce(length(trim(p_name)), 0) < 2 then raise exception 'store_name_required: اكتب اسم البقالة'; end if;
  if coalesce(length(trim(p_owner_name)), 0) < 2 then raise exception 'owner_name_required: اكتب اسمك'; end if;
  if p_public_key is null or p_device_key is null then raise exception 'device_key_required: مفتاح الجهاز مطلوب'; end if;
  if exists (select 1 from app.stores where owner_phone = p_phone) then
    raise exception 'phone_taken: هذا الرقم مسجل لبقالة أخرى';
  end if;
  if exists (select 1 from app.stores where id = p_store)
     or exists (select 1 from app.branches where id = p_branch)
     or exists (select 1 from app.app_users where id = p_owner)
     or exists (select 1 from app.devices where id = p_device) then
    raise exception 'store_exists: هذه البقالة مسجلة مسبقاً';
  end if;
  if exists (select 1 from app.devices where device_key = p_device_key and revoked_at is null) then
    raise exception 'device_bound_elsewhere: هذا الجهاز مسجل لبقالة أخرى';
  end if;

  insert into app.stores (id, name, owner_phone, default_currency, enabled_currencies)
  values (p_store, trim(p_name), p_phone, coalesce(p_currency, 'YER'),
          array(select distinct c from unnest(array[coalesce(p_currency, 'YER'), 'YER', 'SAR']) c));
  insert into app.branches (id, store_id, code, name) values (p_branch, p_store, 'B1', 'الفرع الرئيسي');
  insert into app.app_users (id, store_id, user_no, auth_user_id, display_name, role)
  values (p_owner, p_store, 1, p_auth_user_id, trim(p_owner_name), 'owner');
  insert into app.user_branches (user_id, branch_id) values (p_owner, p_branch);
  insert into app.store_settings (store_id) values (p_store);
  insert into app.devices (id, store_id, device_key, public_key, label, device_letter, approved)
  values (p_device, p_store, p_device_key, p_public_key, 'جوال المالك', 'A', true);

  ac := app.take_local_code(p_code, p_store);
  insert into app.subscriptions (store_id, plan_code, starts_at, expires_at, activated_by, payment_ref)
  values (p_store, ac.plan_code, now(), now() + make_interval(months => ac.months),
          'code:' || coalesce(ac.agent, '-'), ac.code);
  return app.license_info(p_device);
end $$;

-- طلب موقّع من الجهاز: يسجل الـ nonce (منع الإعادة) ويرجع حالته
create or replace function app.license_check(p_device uuid, p_nonce text) returns jsonb
language plpgsql security definer set search_path = app, public as $$
begin
  perform app.service_only();
  if not exists (select 1 from app.devices where id = p_device) then
    raise exception 'device_invalid: الجهاز غير مسجل';
  end if;
  insert into app.device_nonces (device_id, nonce) values (p_device, p_nonce);
  delete from app.device_nonces where device_id = p_device and at < now() - interval '1 day';
  update app.devices set last_sync_at = now() where id = p_device;
  return app.license_info(p_device);
exception when unique_violation then
  raise exception 'replay_detected: طلب مكرر';
end $$;

-- التجديد من الجوال بكود جديد: يبدأ من نهاية الاشتراك الحالي
create or replace function app.local_renew(p_device uuid, p_code text) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  d  app.devices;
  ac app.activation_codes;
begin
  perform app.service_only();
  select * into d from app.devices where id = p_device;
  if d.id is null or d.revoked_at is not null then
    raise exception 'device_invalid: الجهاز غير معتمد أو ملغى';
  end if;
  ac := app.take_local_code(p_code, d.store_id);
  insert into app.subscriptions (store_id, plan_code, starts_at, expires_at, activated_by, payment_ref)
  values (d.store_id, ac.plan_code, now(),
          app.subscription_start(d.store_id, ac.plan_code) + make_interval(months => ac.months),
          'code:' || coalesce(ac.agent, '-'), ac.code);
  return app.license_info(p_device);
end $$;

-- تسجيل ترخيص صدر (تستدعيها الدالة بعد التوقيع)
create or replace function app.license_issued(p_device uuid, p_reason text) returns void
language plpgsql security definer set search_path = app, public as $$
declare
  i jsonb;
begin
  perform app.service_only();
  i := app.license_info(p_device);
  if i ->> 'expires_at' is null then return; end if;
  insert into app.licenses (store_id, device_id, plan_code, expires_at, reason)
  values ((i ->> 'store_id')::uuid, p_device, i ->> 'plan_code', (i ->> 'expires_at')::timestamptz, p_reason);
end $$;

revoke execute on function app.service_only(), app.license_info(uuid), app.take_local_code(text, uuid),
  app.claim_local_store(uuid, uuid, uuid, uuid, text, text, text, text, uuid, text, text, text),
  app.license_check(uuid, text), app.local_renew(uuid, text), app.license_issued(uuid, text)
  from public, anon, authenticated;
