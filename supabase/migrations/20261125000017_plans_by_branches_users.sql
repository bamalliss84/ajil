-- =====================================================================
-- 17: الباقات الجديدة (docs/DECISIONS.md §8): تُحسب بالفروع والمستخدمين والأجهزة، والزبائن بلا حد
--   تجربة · آجِل جوال (محلية، سنوية) · سحابة · تجاري · مؤسسات
--   * plans.branches_included = حد الفروع (null = بلا حد) + subscriptions.extra_branches
--   * plans.is_cloud: الباقة المحلية لا تحفظ الدفتر على الخادم (يُطبَّق مع نسخة الأوفلاين)
--   * الأسعار جدول app.plan_prices لكل عملة يعدّله مدير المنصة — لا أسعار في التطبيق
--   * حذف حد الزبائن (plan_customer_limit) نهائياً
--   * الترقية من المحلية لسحابية تبدأ فوراً، وما بقي من سنتها يُخصم (app.upgrade_credit)
--   * الاشتراك الحالي = آخر تفعيل بدأ (لا الأبعد انتهاءً) حتى تسري الترقية فوراً
--   * الحدود تُفحص عند الإضافة فقط: النزول لباقة أصغر لا يحذف فرعاً ولا مستخدماً ولا جهازاً
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) الباقات
-- ---------------------------------------------------------------------
alter table app.plans alter column branches_included drop not null;
alter table app.plans add column is_cloud   boolean not null default true;
alter table app.plans add column sort_order int not null default 0;
alter table app.plans drop column customers_limit;

-- الباقات القديمة تبقى للسجل فقط (اشتراكات وأكواد قديمة) ولا تُفعَّل بعد الآن
update app.plans set is_active = false where code in ('basic', 'advanced', 'premium');

-- التجربة: كل الميزات بحدود «تجاري» ليجرّب الفروع والموظفين
update app.plans set name_ar = 'تجربة مجانية', branches_included = 3, users_limit = 5, devices_limit = 5,
       is_cloud = true, sort_order = 0 where code = 'trial';

insert into app.plans (code, name_ar, branches_included, users_limit, devices_limit, is_cloud, sort_order) values
  --                                  فروع  مستخدمون أجهزة  سحابة
  ('local',      'آجِل جوال (محلية)', 1,    1,    1,    false, 1),
  ('cloud',      'سحابة',             1,    2,    2,    true,  2),
  ('business',   'تجاري',             3,    5,    5,    true,  3),
  ('enterprise', 'مؤسسات',            null, null, null, true,  4)
on conflict (code) do nothing;

-- السعر صار في plan_prices
alter table app.plans drop column monthly_price;
alter table app.plans drop column price_currency;

-- ---------------------------------------------------------------------
-- 2) الأسعار لكل عملة (تقريبية، يعدّلها مدير المنصة). monthly_price null = سنوي فقط
-- ---------------------------------------------------------------------
create table app.plan_prices (
  plan_code     text not null references app.plans(code),
  currency      text not null,
  monthly_price numeric(14,2) check (monthly_price is null or monthly_price >= 0),
  yearly_price  numeric(14,2) not null check (yearly_price >= 0),
  updated_at    timestamptz not null default now(),
  primary key (plan_code, currency)
);
alter table app.plan_prices enable row level security;
grant select, insert, update, delete on app.plan_prices to authenticated;
create policy plan_prices_admin on app.plan_prices for all to authenticated
  using (app.is_platform_admin()) with check (app.is_platform_admin());
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant all on app.plan_prices to service_role;
  end if;
end $$;

insert into app.plan_prices (plan_code, currency, monthly_price, yearly_price) values
  ('local',      'SAR', null, 100),
  ('cloud',      'SAR', 15,   150),
  ('business',   'SAR', 30,   300),
  ('enterprise', 'SAR', 60,   600);

-- ---------------------------------------------------------------------
-- 3) الاشتراك الحالي: آخر تفعيل بدأ (التجديد يمدد من نهاية السابق فلا يضيع شيء)
-- ---------------------------------------------------------------------
create or replace function app.current_subscription(p_store uuid)
returns app.subscriptions
language plpgsql stable security invoker set search_path = app, public as $$
declare
  s app.subscriptions;
begin
  if current_user in ('authenticated', 'anon')
     and p_store is distinct from app.store_id()
     and not app.is_platform_admin()
     and coalesce(app.claims() ->> 'role', '') <> 'service_role'
     and app.claims() <> '{}'::jsonb then
    raise exception 'store_mismatch: لا يمكن قراءة اشتراك بقالة أخرى';
  end if;
  select x.* into s from app.subscriptions x
   where x.store_id = p_store and x.starts_at <= now()
   order by x.starts_at desc, x.created_at desc, x.expires_at desc limit 1;
  return s;
end $$;

-- حدود باقة البقالة الآن (null = بلا حد)
create or replace function app.plan_limits(p_store uuid)
returns table (plan_code text, branches int, users int, devices int, is_cloud boolean)
language sql stable security definer set search_path = app, public as $$
  select p.code,
         case when p.branches_included is null then null else p.branches_included + coalesce(s.extra_branches, 0) end,
         p.users_limit, p.devices_limit, p.is_cloud
    from app.current_subscription(p_store) s
    join app.plans p on p.code = s.plan_code
$$;

-- للتطبيق: باقتي وحدودها والمستخدم منها (لا أسعار)
create or replace function app.my_plan() returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare
  l record;
  s app.subscriptions;
begin
  if not app.in_store() then raise exception 'not_authenticated'; end if;
  select * into l from app.plan_limits(app.store_id());
  s := app.current_subscription(app.store_id());
  return jsonb_build_object(
    'plan_code', l.plan_code,
    'name_ar', (select name_ar from app.plans where code = l.plan_code),
    'expires_at', s.expires_at,
    'is_cloud', l.is_cloud,
    'limits', jsonb_build_object('branches', l.branches, 'users', l.users, 'devices', l.devices),
    'used', jsonb_build_object(
      'branches', (select count(*) from app.branches where store_id = app.store_id() and is_active),
      'users',    (select count(*) from app.app_users where store_id = app.store_id() and is_active),
      'devices',  (select count(*) from app.devices where store_id = app.store_id() and revoked_at is null)));
end $$;

-- ---------------------------------------------------------------------
-- 4) الحدود: الفروع والمستخدمون والأجهزة
-- ---------------------------------------------------------------------
create or replace function app.add_branch(p_name text)
returns app.branches
language plpgsql security definer set search_path = app, public as $$
declare
  br  app.branches;
  nxt int;
  lim int;
  cnt int;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only'; end if;
  select branches into lim from app.plan_limits(app.store_id());
  select count(*) into cnt from app.branches where store_id = app.store_id() and is_active;
  if lim is not null and cnt >= lim then
    raise exception 'plan_branch_limit: وصلت لحد الفروع في باقتك (%) — رقِّ الباقة', lim;
  end if;
  select count(*) + 1 into nxt from app.branches where store_id = app.store_id();
  insert into app.branches (store_id, code, name) values (app.store_id(), 'B' || nxt, p_name)
  returning * into br;
  insert into app.user_branches (user_id, branch_id) values (app.app_user_id(), br.id);
  return br;
end $$;

create or replace function app.add_employee(p_name text, p_auth_user_id uuid, p_branches uuid[])
returns app.app_users
language plpgsql security definer set search_path = app, public as $$
declare
  u app.app_users;
  lim int;
  cnt int;
  nxt int;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only'; end if;
  select users into lim from app.plan_limits(app.store_id());
  select count(*) into cnt from app.app_users where store_id = app.store_id() and is_active;
  if lim is not null and cnt >= lim then
    raise exception 'plan_user_limit: وصلت لحد المستخدمين في باقتك (%) — رقِّ الباقة', lim;
  end if;
  select coalesce(max(user_no), 1) + 1 into nxt from app.app_users where store_id = app.store_id();
  insert into app.app_users (store_id, user_no, auth_user_id, display_name, role)
  values (app.store_id(), nxt, p_auth_user_id, p_name, 'employee') returning * into u;
  insert into app.user_branches (user_id, branch_id)
  select u.id, b from unnest(p_branches) b
  where exists (select 1 from app.branches where id = b and store_id = app.store_id());
  return u;
end $$;

-- إعادة تفعيل موظف موقوف تُحسب ضمن حد المستخدمين
create or replace function app.set_employee(p_user uuid, p_active boolean, p_branches uuid[] default null)
returns app.app_users
language plpgsql security definer set search_path = app, public as $$
declare
  u   app.app_users;
  lim int;
  cnt int;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only'; end if;
  select * into u from app.app_users where id = p_user and store_id = app.store_id() and role = 'employee';
  if u.id is null then raise exception 'user_not_found'; end if;
  if p_active and not u.is_active then
    select users into lim from app.plan_limits(app.store_id());
    select count(*) into cnt from app.app_users where store_id = app.store_id() and is_active;
    if lim is not null and cnt >= lim then
      raise exception 'plan_user_limit: وصلت لحد المستخدمين في باقتك (%) — رقِّ الباقة', lim;
    end if;
  end if;
  update app.app_users set is_active = p_active where id = u.id returning * into u;
  if p_branches is not null then
    delete from app.user_branches where user_id = u.id;
    insert into app.user_branches (user_id, branch_id)
    select u.id, b from unnest(p_branches) b
    where exists (select 1 from app.branches where id = b and store_id = app.store_id());
  end if;
  return u;
end $$;

create or replace function app.register_device(p_device_key text, p_label text default null)
returns app.devices
language plpgsql security definer set search_path = app, public as $$
declare
  d app.devices;
  other_store uuid;
  lim int;
  cnt int;
  letter text;
begin
  if app.store_id() is null then raise exception 'not_authenticated'; end if;

  select store_id into other_store from app.devices
   where device_key = p_device_key and revoked_at is null;
  if other_store is not null and other_store <> app.store_id() then
    raise exception 'device_bound_elsewhere: هذا الجهاز مسجل لبقالة أخرى — يجب إلغاؤه من حسابها أولاً';
  end if;

  select * into d from app.devices
   where device_key = p_device_key and store_id = app.store_id() and revoked_at is null;
  if d.id is not null then return d; end if;

  select devices into lim from app.plan_limits(app.store_id());
  select count(*) into cnt from app.devices where store_id = app.store_id() and revoked_at is null;
  if lim is not null and cnt >= lim then
    raise exception 'plan_device_limit: وصلت لحد الأجهزة في باقتك (%) — ألغِ جهازاً قديماً أو رقِّ الباقة', lim;
  end if;

  select chr(65 + count(*)::int) into letter from app.devices where store_id = app.store_id();
  insert into app.devices (store_id, device_key, label, device_letter, approved)
  values (app.store_id(), p_device_key, p_label, letter, app.user_role() = 'owner')
  returning * into d;
  return d;
end $$;

-- الزبائن بلا حد: الـ trigger يبقى لقاعدة النقل ومؤشر المزامنة فقط
create or replace function app.customer_before_write() returns trigger
language plpgsql security definer set search_path = app, public as $$
begin
  if tg_op = 'UPDATE' then
    if new.store_id <> old.store_id or new.branch_id <> old.branch_id or new.id <> old.id then
      raise exception 'customer_move_forbidden: نقل الزبون بين الفروع يكون بقيد إغلاق ورصيد افتتاحي';
    end if;
    new.created_at := old.created_at;
    new.created_by := old.created_by;
  end if;
  new.updated_at := now();
  new.server_seq := nextval('app.sync_seq');
  return new;
end $$;

-- ---------------------------------------------------------------------
-- 5) التفعيل: الباقات المفعّلة فقط، والترقية من المحلية تبدأ فوراً
-- ---------------------------------------------------------------------
create or replace function app.plan_check(p_plan text) returns void
language plpgsql stable security definer set search_path = app, public as $$
begin
  if not exists (select 1 from app.plans where code = p_plan and is_active and code <> 'trial') then
    raise exception 'plan_invalid: الباقة غير متاحة للتفعيل';
  end if;
end $$;

-- أكواد التفعيل: الباقات المفعّلة فقط
create or replace function app.generate_codes(p_plan text, p_months int, p_count int, p_agent text default null)
returns setof text
language plpgsql security definer set search_path = app, public, extensions as $$
declare
  alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';  -- 32 حرفاً بدون المتشابهة (0/O، 1/I)
  i int;
  j int;
  b bytea;
  c text;
begin
  if not (app.is_platform_admin() or app.claims() ->> 'role' = 'service_role' or app.claims() = '{}'::jsonb) then
    raise exception 'platform_admin_only';
  end if;
  perform app.plan_check(p_plan);
  for i in 1..p_count loop
    -- 12 حرفاً؛ 256 من مضاعفات 32 فالتوزيع منتظم تماماً
    b := gen_random_bytes(12);
    c := '';
    for j in 0..11 loop
      c := c || substr(alphabet, 1 + get_byte(b, j) % 32, 1);
    end loop;
    insert into app.activation_codes (code, plan_code, months, agent) values (c, p_plan, p_months, p_agent);
    return next substr(c, 1, 4) || '-' || substr(c, 5, 4) || '-' || substr(c, 9, 4);
  end loop;
end $$;

-- بقالة بلا تجربة (رقم أو جهاز أخذها سابقاً): اشتراك منتهٍ على الباقة المحلية حتى تُفعَّل
create or replace function app.create_store(
  p_name text, p_owner_phone text, p_owner_name text, p_auth_user_id uuid,
  p_device_key text default null, p_currency text default 'YER')
returns uuid
language plpgsql security definer set search_path = app, public as $$
declare
  s_id uuid;
  b_id uuid;
  u_id uuid;
  trial_ok boolean;
begin
  if exists (select 1 from app.stores where owner_phone = p_owner_phone) then
    raise exception 'phone_taken: هذا الرقم مسجل لبقالة أخرى';
  end if;

  insert into app.stores (name, owner_phone, default_currency)
  values (p_name, p_owner_phone, p_currency) returning id into s_id;

  insert into app.branches (store_id, code, name) values (s_id, 'B1', 'الفرع الرئيسي')
  returning id into b_id;

  insert into app.app_users (store_id, user_no, auth_user_id, display_name, role)
  values (s_id, 1, p_auth_user_id, p_owner_name, 'owner') returning id into u_id;

  insert into app.user_branches (user_id, branch_id) values (u_id, b_id);
  insert into app.store_settings (store_id) values (s_id);

  -- التجربة المجانية مرة واحدة لكل رقم ولكل جهاز
  trial_ok := not exists (select 1 from app.trial_claims
                          where phone = p_owner_phone
                             or (p_device_key is not null and device_key = p_device_key));
  if trial_ok then
    insert into app.trial_claims (phone, device_key) values (p_owner_phone, p_device_key);
    insert into app.subscriptions (store_id, plan_code, expires_at, activated_by)
    values (s_id, 'trial', now() + interval '30 days', 'auto_trial');
  else
    -- بدون تجربة: البقالة تُنشأ لكن تحتاج تفعيلاً قبل تسجيل الحركات
    insert into app.subscriptions (store_id, plan_code, expires_at, activated_by)
    values (s_id, 'local', now() - interval '8 days', 'no_trial');
  end if;
  return s_id;
end $$;

-- يبدأ الاشتراك الجديد: فوراً عند الترقية من المحلية لسحابية، وإلا من نهاية الحالي
create or replace function app.subscription_start(p_store uuid, p_plan text) returns timestamptz
language plpgsql stable security definer set search_path = app, public as $$
declare
  cur app.subscriptions;
  was_local boolean;
  to_cloud  boolean;
begin
  cur := app.current_subscription(p_store);
  select not p.is_cloud into was_local from app.plans p where p.code = cur.plan_code;
  select p.is_cloud into to_cloud from app.plans p where p.code = p_plan;
  if coalesce(was_local, false) and coalesce(to_cloud, false) and cur.expires_at > now() then
    return now();
  end if;
  return greatest(now(), coalesce(cur.expires_at, now()));
end $$;

create or replace function app.activate_subscription(
  p_store uuid, p_plan text, p_months int, p_payment_ref text default null, p_extra_branches int default 0)
returns app.subscriptions
language plpgsql security definer set search_path = app, public as $$
declare
  s app.subscriptions;
begin
  if not (app.is_platform_admin() or app.claims() ->> 'role' = 'service_role' or app.claims() = '{}'::jsonb) then
    raise exception 'platform_admin_only';
  end if;
  perform app.plan_check(p_plan);
  if p_months is null or p_months < 1 then raise exception 'months_invalid: المدة شهر على الأقل'; end if;
  insert into app.subscriptions (store_id, plan_code, starts_at, expires_at, extra_branches, activated_by, payment_ref)
  values (p_store, p_plan, now(), app.subscription_start(p_store, p_plan) + make_interval(months => p_months),
          coalesce(p_extra_branches, 0), coalesce(app.claims() ->> 'sub', current_user), p_payment_ref)
  returning * into s;
  return s;
end $$;

-- كود التفعيل: نفس قاعدة البداية (خصم ما بقي من المحلية يطبّقه المندوب في السعر)
create or replace function app.redeem_code(p_code text) returns app.subscriptions
language plpgsql security definer set search_path = app, public as $$
declare
  ac app.activation_codes;
  s app.subscriptions;
  clean text := upper(replace(replace(p_code, '-', ''), ' ', ''));
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: التفعيل للمالك فقط'; end if;
  select * into ac from app.activation_codes where code = clean for update;
  if ac.code is null then raise exception 'code_invalid: الكود غير صحيح'; end if;
  if ac.redeemed_at is not null then raise exception 'code_used: الكود مستخدم مسبقاً'; end if;
  insert into app.subscriptions (store_id, plan_code, starts_at, expires_at, activated_by, payment_ref)
  values (app.store_id(), ac.plan_code, now(),
          app.subscription_start(app.store_id(), ac.plan_code) + make_interval(months => ac.months),
          'code:' || coalesce(ac.agent, '-'), ac.code)
  returning * into s;
  update app.activation_codes set redeemed_store = app.store_id(), redeemed_at = now() where code = clean;
  return s;
end $$;

-- خصم ما بقي من سنة المحلية عند الترقية: السعر السنوي × الأيام المتبقية / 365 (بعملة السعر)
create or replace function app.upgrade_credit(p_store uuid, p_currency text) returns numeric
language plpgsql stable security definer set search_path = app, public as $$
declare
  cur   app.subscriptions;
  price numeric;
  days  numeric;
begin
  if not (app.is_platform_admin() or app.claims() ->> 'role' = 'service_role' or app.claims() = '{}'::jsonb) then
    raise exception 'platform_admin_only';
  end if;
  cur := app.current_subscription(p_store);
  if cur.id is null or cur.expires_at <= now()
     or exists (select 1 from app.plans p where p.code = cur.plan_code and p.is_cloud) then
    return 0;
  end if;
  select yearly_price into price from app.plan_prices where plan_code = cur.plan_code and currency = p_currency;
  if price is null then return 0; end if;
  days := extract(epoch from (cur.expires_at - now())) / 86400.0;
  return round(least(price, price * days / 365), 2);
end $$;

-- ---------------------------------------------------------------------
-- 6) لوحة الإدارة: الدخل الشهري المتوقع بالريال السعودي من plan_prices
-- ---------------------------------------------------------------------
create or replace function app.admin_summary()
returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare r jsonb;
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only'; end if;
  with cur as (
    select s.id, cs.plan_code, cs.expires_at
    from app.stores s left join lateral app.current_subscription(s.id) cs on true
  )
  select jsonb_build_object(
    'stores', (select count(*) from cur),
    'trial', (select count(*) from cur where plan_code = 'trial' and expires_at > now()),
    'paying', (select count(*) from cur where plan_code <> 'trial' and expires_at > now()),
    'expired', (select count(*) from cur where expires_at <= now()),
    'expiring_7d', (select count(*) from cur where expires_at between now() and now() + interval '7 days'),
    'mrr', (select coalesce(sum(round(pp.yearly_price / 12, 2)), 0) from cur
              join app.plan_prices pp on pp.plan_code = cur.plan_code and pp.currency = 'SAR'
            where cur.expires_at > now() and cur.plan_code <> 'trial'),
    'mrr_currency', 'SAR',
    'by_plan', (select coalesce(jsonb_object_agg(plan_code, n), '{}'::jsonb)
                  from (select plan_code, count(*) n from cur where expires_at > now() group by 1) x),
    'open_alerts', (select count(*) from app.integrity_alerts where not resolved),
    'tx_today', (select count(*) from app.transactions where received_at >= date_trunc('day', now()))
  ) into r;
  return r;
end $$;

-- ---------------------------------------------------------------------
-- 7) الصلاحيات
-- ---------------------------------------------------------------------
revoke execute on function app.plan_limits(uuid), app.my_plan(), app.plan_check(text),
  app.subscription_start(uuid, text), app.upgrade_credit(uuid, text) from public, anon, authenticated;
grant execute on function app.my_plan(), app.upgrade_credit(uuid, text) to authenticated;  -- upgrade_credit يتحقق من مدير المنصة
