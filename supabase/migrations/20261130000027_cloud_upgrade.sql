-- =====================================================================
-- الترقية من «آجِل جوال» إلى سحابية من داخل التطبيق
--   • البقالة المحلية المفعّلة مسجّلة على الخادم بمعرّفات الجوال (migration 18)، فالترقية:
--     كود سحابة (redeem_code) أو تفعيل من الدعم ← المالك يدخل بكلمة مرور البقالة ← app.start_cloud_upgrade
--     ← التطبيق يرفع الدفتر المحلي كله بالمزامنة العادية (sync-push).
--   • بقالة التجربة (غير مسجّلة) تُسجَّل مباشرة بكود سحابة عبر local-activate (cloud: true).
--   • حركات الدفتر المحلي تصل بتواريخ قديمة ودفعة واحدة: لا تُعدّ «تنبيهات أمان».
-- =====================================================================

create table app.cloud_upgrades (
  store_id     uuid primary key references app.stores(id),
  from_plan    text references app.plans(code),
  via          text not null check (via in ('app', 'activate')),
  upgraded_by  uuid references app.app_users(id),
  upgraded_at  timestamptz not null default now()
);
alter table app.cloud_upgrades enable row level security;
create policy cloud_upgrades_read on app.cloud_upgrades for select to authenticated
  using (store_id = app.store_id() or app.is_platform_admin());
grant select on app.cloud_upgrades to authenticated;

-- المالك بعد الدخول: يتأكد أن الباقة السارية سحابية ويسجّل وقت الترقية (مرة واحدة؛ الإعادة ترجع نفس الوقت).
-- للبقالات التي كانت «آجِل جوال» فقط (اشتراك بباقة غير سحابية) — حتى لا يُستخدم الاستثناء من التنبيهات في غيرها.
create or replace function app.start_cloud_upgrade() returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  st  uuid := app.store_id();
  cur app.subscriptions;
  pl  app.plans;
  u   app.cloud_upgrades;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  select * into u from app.cloud_upgrades where store_id = st;
  if u.store_id is null and not exists (select 1 from app.subscriptions s join app.plans p on p.code = s.plan_code
                                         where s.store_id = st and not p.is_cloud) then
    raise exception 'not_local_store: البقالة سحابية أصلاً';
  end if;
  cur := app.current_subscription(st);
  select * into pl from app.plans where code = cur.plan_code;
  if cur.id is null or not coalesce(pl.is_cloud, false) then
    raise exception 'not_cloud_yet: باقتك ما زالت «آجِل جوال» — اكتب كود باقة سحابية أو اطلب الترقية من الدعم';
  end if;
  if cur.expires_at <= now() then raise exception 'subscription_expired: الاشتراك السحابي منتهٍ'; end if;
  if u.store_id is null then
    insert into app.cloud_upgrades (store_id, from_plan, via, upgraded_by)
    values (st, (select s.plan_code from app.subscriptions s
                  join app.plans p on p.code = s.plan_code
                  where s.store_id = st and not p.is_cloud order by s.starts_at desc limit 1),
            'app', app.app_user_id())
    returning * into u;
  end if;
  return jsonb_build_object('plan_code', cur.plan_code, 'plan_name', pl.name_ar,
                            'expires_at', cur.expires_at, 'upgraded_at', u.upgraded_at);
end $$;

-- ---------------------------------------------------------------------
-- كود الوكيل عند التسجيل من الجوال: محلي (الشراء) أو سحابي (الترقية من التجربة)
-- ---------------------------------------------------------------------
create or replace function app.take_phone_code(p_code text, p_store uuid, p_cloud boolean) returns app.activation_codes
language plpgsql security definer set search_path = app, public as $$
declare
  ac app.activation_codes;
  clean text := upper(replace(replace(coalesce(p_code, ''), '-', ''), ' ', ''));
  is_cloud boolean;
begin
  select * into ac from app.activation_codes where code = clean for update;
  if ac.code is null then raise exception 'code_invalid: الكود غير صحيح'; end if;
  if ac.redeemed_at is not null then raise exception 'code_used: الكود مستخدم مسبقاً'; end if;
  perform app.plan_check(ac.plan_code);
  select p.is_cloud into is_cloud from app.plans p where p.code = ac.plan_code;
  if ac.plan_code = 'trial' then raise exception 'plan_invalid: الباقة غير متاحة'; end if;
  if coalesce(p_cloud, false) and not is_cloud then
    raise exception 'code_not_cloud: هذا الكود للباقة المحلية «آجِل جوال» — اختر «تفعيل» بدل الترقية';
  end if;
  if not coalesce(p_cloud, false) and is_cloud then
    raise exception 'code_not_local: هذا الكود لباقة سحابية — الترقية تكون من «الترقية لسحابية»';
  end if;
  update app.activation_codes set redeemed_store = p_store, redeemed_at = now() where code = clean;
  return ac;
end $$;

create or replace function app.take_local_code(p_code text, p_store uuid) returns app.activation_codes
language sql security definer set search_path = app, public as $$
  select app.take_phone_code(p_code, p_store, false);
$$;

-- تسجيل البقالة التي أُنشئت على الجوال بمعرّفاتها: الباقة المحلية (p_cloud = false) أو سحابية مباشرة
create or replace function app.claim_phone_store(
  p_store uuid, p_branch uuid, p_owner uuid, p_device uuid,
  p_name text, p_phone text, p_owner_name text, p_currency text,
  p_auth_user_id uuid, p_device_key text, p_public_key text, p_code text, p_cloud boolean)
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

  ac := app.take_phone_code(p_code, p_store, p_cloud);
  insert into app.subscriptions (store_id, plan_code, starts_at, expires_at, activated_by, payment_ref)
  values (p_store, ac.plan_code, now(), now() + make_interval(months => ac.months),
          'code:' || coalesce(ac.agent, '-'), ac.code);
  if coalesce(p_cloud, false) then
    insert into app.cloud_upgrades (store_id, from_plan, via, upgraded_by) values (p_store, 'trial', 'activate', p_owner);
  end if;
  return app.license_info(p_device);
end $$;

create or replace function app.claim_local_store(
  p_store uuid, p_branch uuid, p_owner uuid, p_device uuid,
  p_name text, p_phone text, p_owner_name text, p_currency text,
  p_auth_user_id uuid, p_device_key text, p_public_key text, p_code text)
returns jsonb
language sql security definer set search_path = app, public as $$
  select app.claim_phone_store(p_store, p_branch, p_owner, p_device, p_name, p_phone, p_owner_name, p_currency,
                               p_auth_user_id, p_device_key, p_public_key, p_code, false);
$$;

-- ---------------------------------------------------------------------
-- الإنذار المبكر: حركات الدفتر المحلي (المالك، بتاريخ قبل الترقية) ليست تنبيهات
-- ---------------------------------------------------------------------
create or replace function app.security_flags(p_days int default 7) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare
  st uuid := app.store_id();
  up timestamptz := (select upgraded_at from app.cloud_upgrades where store_id = st);
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  return coalesce((
    with tx as (
      select t.*,
             lag(t.created_at) over (partition by t.device_id order by t.device_seq) prev_written,
             lag(t.received_at) over (partition by t.device_id order by t.received_at, t.device_seq) prev_received,
             count(*) over (partition by t.device_id, date_trunc('minute', t.received_at)) same_minute
        from app.transactions t
       where t.store_id = st and t.received_at > now() - make_interval(days => greatest(1, least(coalesce(p_days, 7), 90))) - interval '1 day'
    ),
    gaps as (   -- أول وصول في كل دقيقة لكل جهاز، وهل سبقه انقطاع يوم
      select device_id, date_trunc('minute', received_at) m, bool_or(prev_received is null or received_at - prev_received >= interval '1 day') after_gap
        from tx group by 1, 2
    ),
    avg_pay as (
      select currency, sum(amount) s, count(*) n from app.transactions
       where store_id = st and kind in ('payment', 'payment_fx') and received_at > now() - interval '90 days'
       group by currency
    ),
    flagged as (
      select tx.*, array_remove(array[
               case when tx.created_at < tx.received_at - interval '3 days' then 'old_date' end,
               case when tx.prev_written is not null and tx.created_at < tx.prev_written - interval '1 hour' then 'out_of_order' end,
               case when (tx.kind in ('payment', 'payment_fx') and ap.n - 1 >= 5 and tx.amount * (ap.n - 1) > 5 * (ap.s - tx.amount))
                      or (tx.kind in ('discount', 'return') and ap.n >= 5 and tx.amount * ap.n > 5 * ap.s)
                    then 'big_payment' end,  -- متوسط السدادات الأخرى (بدون الحركة نفسها)
               case when tx.same_minute >= 20 and g.after_gap then 'batch' end,
               case when d.stolen_at is not null then 'stolen_device' end
             ], null) reasons, d.device_letter, d.label device_label, u.display_name, u.role, c.name customer_name
        from tx
        left join avg_pay ap on ap.currency = tx.currency
        left join gaps g on g.device_id = tx.device_id and g.m = date_trunc('minute', tx.received_at)
        left join app.devices d on d.id = tx.device_id
        join app.app_users u on u.id = tx.created_by
        join app.customers c on c.id = tx.customer_id
       where tx.received_at > now() - make_interval(days => greatest(1, least(coalesce(p_days, 7), 90)))
         -- الدفتر المحلي المرفوع عند الترقية: كتبه المالك قبلها (الموظفون أُضيفوا بعدها)
         and not (up is not null and u.role = 'owner' and tx.created_at <= up)
    )
    select jsonb_agg(jsonb_build_object(
             'id', f.id, 'kind', f.kind, 'amount', f.amount, 'currency', f.currency, 'customer_name', f.customer_name,
             'created_at', f.created_at, 'received_at', f.received_at, 'device_letter', f.device_letter,
             'device_label', f.device_label, 'user_name', f.display_name, 'user_role', f.role, 'reasons', to_jsonb(f.reasons),
             'voided', exists (select 1 from app.transactions v where v.voided_id = f.id))
           order by f.received_at desc)
      from flagged f where cardinality(f.reasons) > 0), '[]'::jsonb);
end $$;

revoke execute on function app.start_cloud_upgrade(), app.take_phone_code(text, uuid, boolean),
  app.take_local_code(text, uuid),
  app.claim_phone_store(uuid, uuid, uuid, uuid, text, text, text, text, uuid, text, text, text, boolean),
  app.claim_local_store(uuid, uuid, uuid, uuid, text, text, text, text, uuid, text, text, text),
  app.security_flags(int)
  from public, anon, authenticated;
grant execute on function app.start_cloud_upgrade(), app.security_flags(int) to authenticated;
