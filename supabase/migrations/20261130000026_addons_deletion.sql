-- =====================================================================
-- 26: الإضافات المدفوعة، رابط الكشف للباقة المحلية، تاريخ «الرصيد حتى» الافتراضي، وطلب حذف الحساب
--   (docs/DECISIONS.md §10، §11، §12)
--   * store_settings.balance_notice_as_of: 'today' (افتراضي) أو 'month_end' (نهاية الشهر الماضي)
--   * app.addon_prices: سعر سنوي لكل إضافة وعملة — لمدير المنصة فقط، لا أسعار في التطبيق
--   * app.store_addons: إضافة لبقالة (فرع/مستخدم/جهاز/رابط كشف للمحلية) بكمية ومدة، يمنحها مدير المنصة
--   * app.plan_limits: حد الباقة + الإضافات السارية (بلا حد يبقى بلا حد)
--   * app.statement_snapshots: الجوال المحلي يرفع صورة كشف الزبون (طلب موقّع) ← public_statement يقرؤها
--   * app.deletion_requests: المالك يطلب حذف حسابه (متطلب Google Play)، والدعم ينفّذ:
--     تُمحى البيانات الشخصية ويُقفل الدخول، ويبقى السجل المالي مجهول الهوية (يُضاف فقط)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) تاريخ «الرصيد حتى» الافتراضي لإرسال الأرصدة
-- ---------------------------------------------------------------------
alter table app.store_settings
  add column balance_notice_as_of text not null default 'today'
    check (balance_notice_as_of in ('month_end', 'today'));
grant update (balance_notice_as_of) on app.store_settings to authenticated;

-- ---------------------------------------------------------------------
-- 2) الإضافات
-- ---------------------------------------------------------------------
create table app.addon_prices (
  kind         text not null check (kind in ('branch', 'user', 'device', 'statement_link')),
  currency     text not null,
  yearly_price numeric(14,2) not null check (yearly_price >= 0),
  updated_at   timestamptz not null default now(),
  primary key (kind, currency)
);
alter table app.addon_prices enable row level security;
grant select, insert, update, delete on app.addon_prices to authenticated;
create policy addon_prices_admin on app.addon_prices for all to authenticated
  using (app.is_platform_admin()) with check (app.is_platform_admin());

insert into app.addon_prices (kind, currency, yearly_price) values
  ('branch', 'SAR', 60), ('user', 'SAR', 30), ('device', 'SAR', 30), ('statement_link', 'SAR', 40);

create table app.store_addons (
  id           uuid primary key default gen_random_uuid(),
  store_id     uuid not null references app.stores(id),
  kind         text not null check (kind in ('branch', 'user', 'device', 'statement_link')),
  qty          int not null check (qty between 1 and 100),
  starts_at    timestamptz not null default now(),
  expires_at   timestamptz not null,
  granted_by   uuid not null,
  payment_ref  text,
  note         text,
  cancelled_at timestamptz,
  cancelled_by uuid,
  cancel_reason text,
  created_at   timestamptz not null default now(),
  check (expires_at > starts_at)
);
create index on app.store_addons (store_id, kind);
alter table app.store_addons enable row level security;
grant select on app.store_addons to authenticated;
create policy store_addons_read on app.store_addons for select to authenticated
  using (app.is_platform_admin() or (store_id = app.store_id() and app.user_role() = 'owner'));

do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant all on app.addon_prices, app.store_addons to service_role;
  end if;
end $$;

-- كمية إضافة سارية الآن
create or replace function app.addon_qty(p_store uuid, p_kind text) returns int
language sql stable security definer set search_path = app, public as $$
  select coalesce(sum(qty), 0)::int from app.store_addons
   where store_id = p_store and kind = p_kind and cancelled_at is null
     and starts_at <= now() and expires_at > now()
$$;

-- الحدود = الباقة + الإضافات (لا تغيير لتوقيع الدالة: add_branch/add_employee/register_device تستعملها)
create or replace function app.plan_limits(p_store uuid)
returns table (plan_code text, branches int, users int, devices int, is_cloud boolean)
language sql stable security definer set search_path = app, public as $$
  select p.code,
         case when p.branches_included is null then null
              else p.branches_included + coalesce(s.extra_branches, 0) + app.addon_qty(p_store, 'branch') end,
         case when p.users_limit is null then null else p.users_limit + app.addon_qty(p_store, 'user') end,
         case when p.devices_limit is null then null else p.devices_limit + app.addon_qty(p_store, 'device') end,
         p.is_cloud
    from app.current_subscription(p_store) s
    join app.plans p on p.code = s.plan_code
$$;

-- رابط الكشف: مجاني في السحابية، وإضافة في المحلية
create or replace function app.has_statement_link(p_store uuid) returns boolean
language sql stable security definer set search_path = app, public as $$
  select coalesce((select is_cloud from app.plan_limits(p_store)), false)
      or app.addon_qty(p_store, 'statement_link') > 0
$$;

-- للتطبيق: باقتي + الإضافات السارية (بلا أسعار)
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
      'devices',  (select count(*) from app.devices where store_id = app.store_id() and revoked_at is null)),
    'statement_link', app.has_statement_link(app.store_id()),
    'addons', coalesce((
      select jsonb_agg(jsonb_build_object('kind', a.kind, 'qty', a.qty, 'expires_at', a.expires_at)
                       order by a.expires_at)
        from app.store_addons a
       where a.store_id = app.store_id() and a.cancelled_at is null
         and a.starts_at <= now() and a.expires_at > now()), '[]'::jsonb));
end $$;

-- مدير المنصة يمنح إضافة (بعد الدفع). المدة بالأشهر، تبدأ الآن
create or replace function app.admin_grant_addon(p_store uuid, p_kind text, p_qty int, p_months int,
                                                 p_payment_ref text default null, p_note text default null)
returns app.store_addons
language plpgsql security definer set search_path = app, public as $$
declare
  l record;
  a app.store_addons;
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  if p_kind not in ('branch', 'user', 'device', 'statement_link') then
    raise exception 'addon_invalid: نوع الإضافة غير معروف';
  end if;
  if coalesce(p_qty, 0) < 1 or p_qty > 100 then raise exception 'addon_qty_invalid: الكمية من 1 إلى 100'; end if;
  if coalesce(p_months, 0) < 1 or p_months > 36 then raise exception 'addon_months_invalid: المدة من 1 إلى 36 شهراً'; end if;
  if not exists (select 1 from app.stores where id = p_store) then raise exception 'store_not_found: البقالة غير موجودة'; end if;
  select * into l from app.plan_limits(p_store);
  if l.plan_code is null then raise exception 'no_subscription: لا اشتراك ساري لهذه البقالة'; end if;
  if p_kind = 'statement_link' and l.is_cloud then
    raise exception 'addon_not_needed: رابط الكشف مشمول في الباقات السحابية';
  end if;
  if p_kind in ('branch', 'user', 'device') and not l.is_cloud then
    raise exception 'addon_needs_cloud: الفروع والمستخدمون والأجهزة الإضافية للباقات السحابية — الباقة المحلية لجوال واحد';
  end if;
  if p_kind = 'branch' and l.branches is null or p_kind = 'user' and l.users is null
     or p_kind = 'device' and l.devices is null then
    raise exception 'addon_not_needed: الباقة بلا حد لهذا البند';
  end if;
  insert into app.store_addons (store_id, kind, qty, expires_at, granted_by, payment_ref, note)
  values (p_store, p_kind, p_qty, now() + make_interval(months => p_months), auth.uid(),
          nullif(trim(coalesce(p_payment_ref, '')), ''), nullif(trim(coalesce(p_note, '')), ''))
  returning * into a;
  return a;
end $$;

-- إلغاء إضافة (خطأ أو استرداد) بسبب إلزامي. ما أُضيف بها لا يُحذف (الحدود تُفحص عند الإضافة فقط)
create or replace function app.admin_cancel_addon(p_id uuid, p_reason text) returns void
language plpgsql security definer set search_path = app, public as $$
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'reason_required: اكتب سبب الإلغاء'; end if;
  update app.store_addons set cancelled_at = now(), cancelled_by = auth.uid(), cancel_reason = trim(p_reason)
   where id = p_id and cancelled_at is null;
  if not found then raise exception 'addon_not_found: الإضافة غير موجودة أو ملغاة'; end if;
end $$;

-- إضافات بقالة (للوحة الإدارة): السارية والمنتهية والملغاة
create or replace function app.admin_store_addons(p_store uuid) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  return jsonb_build_object(
    'limits', (select to_jsonb(l) from app.plan_limits(p_store) l),
    'statement_link', app.has_statement_link(p_store),
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', a.id, 'kind', a.kind, 'qty', a.qty, 'starts_at', a.starts_at, 'expires_at', a.expires_at,
               'payment_ref', a.payment_ref, 'note', a.note, 'cancelled_at', a.cancelled_at,
               'cancel_reason', a.cancel_reason,
               'active', a.cancelled_at is null and a.starts_at <= now() and a.expires_at > now())
             order by a.created_at desc)
        from app.store_addons a where a.store_id = p_store), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------------
-- 3) رابط الكشف للباقة المحلية: صورة يرفعها الجوال
-- ---------------------------------------------------------------------
create table app.statement_snapshots (
  token          text primary key check (token ~ '^[A-Za-z0-9_-]{22}$'),
  store_id       uuid not null references app.stores(id),
  customer_key   uuid not null,                 -- معرّف الزبون في الجوال (لا زبائن للمحلية على الخادم)
  customer_name  text not null,
  branch_name    text,
  data           jsonb not null,                -- {balances:[{currency,balance}], transactions:[...], promises:[...]}
  uploaded_at    timestamptz not null default now(),
  revoked_at     timestamptz,
  last_viewed_at timestamptz,
  view_count     int not null default 0,
  unique (store_id, customer_key)
);
alter table app.statement_snapshots enable row level security;  -- لا وصول مباشر: عبر الدوال فقط
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant all on app.statement_snapshots to service_role;
  end if;
end $$;

-- رفع/تحديث صور كشوف (من الدالة statement-snapshot بعد التحقق من توقيع الجهاز)
--   p_items: [{token, customer_key, customer_name, branch_name, revoked?, data}]
create or replace function app.snapshot_put(p_device uuid, p_items jsonb) returns int
language plpgsql security definer set search_path = app, public as $$
declare
  d   app.devices;
  st  app.stores;
  it  jsonb;
  n   int := 0;
  tx  int;
begin
  perform app.service_only();
  select * into d from app.devices where id = p_device;
  if d.id is null or d.revoked_at is not null or d.stolen_at is not null then
    raise exception 'device_invalid: الجهاز غير معتمد أو ملغى';
  end if;
  select * into st from app.stores where id = d.store_id;
  if st.status <> 'active' then raise exception 'store_suspended: البقالة موقوفة'; end if;
  if not app.has_statement_link(d.store_id) then
    raise exception 'addon_required: رابط الكشف إضافة مدفوعة للباقة المحلية — اطلبها من الدعم';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 500 then
    raise exception 'snapshot_invalid: حتى 500 زبون في الطلب';
  end if;
  for it in select * from jsonb_array_elements(p_items) loop
    if coalesce(it ->> 'token', '') !~ '^[A-Za-z0-9_-]{22}$' then
      raise exception 'snapshot_invalid: رمز الرابط غير صالح';
    end if;
    tx := coalesce(jsonb_array_length(it -> 'data' -> 'transactions'), 0);
    if tx > 2000 then raise exception 'snapshot_invalid: حتى 2000 حركة لكل زبون'; end if;
    insert into app.statement_snapshots as s (token, store_id, customer_key, customer_name, branch_name, data, revoked_at)
    values (it ->> 'token', d.store_id, (it ->> 'customer_key')::uuid, left(coalesce(it ->> 'customer_name', ''), 120),
            left(it ->> 'branch_name', 120), coalesce(it -> 'data', '{}'::jsonb),
            case when (it ->> 'revoked')::boolean then now() end)
    on conflict (store_id, customer_key) do update set
      token = excluded.token, customer_name = excluded.customer_name, branch_name = excluded.branch_name,
      data = excluded.data, uploaded_at = now(), revoked_at = excluded.revoked_at;
    n := n + 1;
  end loop;
  return n;
end $$;

-- الكشف العام: رابط السحابية كما هو، وإلا صورة المحلية بنفس الشكل والحساب (رصيد مُرحَّل لفترة)
create or replace function app.snapshot_statement(p_token text, p_from timestamptz, p_to timestamptz) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  s  app.statement_snapshots;
  st app.stores;
  r  jsonb;
begin
  select * into s from app.statement_snapshots where token = p_token and revoked_at is null;
  if s.token is null then return null; end if;
  select * into st from app.stores where id = s.store_id;
  if st.status <> 'active' or not app.has_statement_link(s.store_id) then return null; end if;
  update app.statement_snapshots set last_viewed_at = now(), view_count = view_count + 1 where token = p_token;

  with clean as (
    select (t ->> 'date')::timestamptz as created_at, t ->> 'kind' as kind, (t ->> 'amount')::numeric as amount,
           t ->> 'currency' as currency, t ->> 'description' as description,
           (t ->> 'signed')::numeric as signed_amount, ord
      from jsonb_array_elements(coalesce(s.data -> 'transactions', '[]'::jsonb)) with ordinality as x(t, ord)
  ), run as (
    select c.*, sum(c.signed_amount) over (partition by c.currency order by c.created_at, c.ord
                                           rows between unbounded preceding and current row) as running
      from clean c
  ), inp as (
    select * from run
     where (p_from is null or created_at >= p_from) and (p_to is null or created_at < p_to)
  ), cur as (
    select distinct currency from clean
    union
    select b ->> 'currency' from jsonb_array_elements(coalesce(s.data -> 'balances', '[]'::jsonb)) b
  ), per as (
    select cu.currency,
           coalesce((select sum(k.signed_amount) from clean k where k.currency = cu.currency), 0) as balance,
           coalesce((select sum(k.signed_amount) from clean k
                      where k.currency = cu.currency and p_from is not null and k.created_at < p_from), 0) as opening,
           coalesce((select sum(greatest(i.signed_amount, 0)) from inp i where i.currency = cu.currency), 0) as debit,
           coalesce((select sum(greatest(-i.signed_amount, 0)) from inp i where i.currency = cu.currency), 0) as credit,
           (select count(*) from inp i where i.currency = cu.currency) as cnt
      from cur cu where cu.currency is not null
  )
  select jsonb_build_object(
    'store_name',    st.name,
    'branch_name',   s.branch_name,
    'customer_name', s.customer_name,
    'generated_at',  s.uploaded_at,
    'snapshot',      true,
    'period',        jsonb_build_object('from', p_from, 'to', p_to),
    'theme',         coalesce((select u.theme from app.app_users u
                               where u.store_id = s.store_id and u.user_no = 1), 'classic'),
    'balances', coalesce((
      select jsonb_agg(jsonb_build_object(
               'currency', p.currency, 'balance', p.balance, 'opening', p.opening, 'debit', p.debit,
               'credit', p.credit, 'closing', p.opening + p.debit - p.credit, 'count', p.cnt)
             order by p.currency)
      from per p), '[]'::jsonb),
    'tx_count', (select count(*) from inp),
    'transactions', coalesce((
      select jsonb_agg(jsonb_build_object(
               'date', t.created_at, 'kind', t.kind, 'amount', t.amount,
               'currency', t.currency, 'description', t.description, 'balance', t.running)
             order by t.created_at desc, t.ord desc)
      from (select * from inp order by created_at desc, ord desc limit 200) t), '[]'::jsonb),
    'promises', coalesce(s.data -> 'promises', '[]'::jsonb)
  ) into r;
  return r;
end $$;

-- public_statement: نفس التوقيع (anon)، ويرجع لصورة المحلية إن لم يجد رابطاً سحابياً
-- (الجسم الأصلي من migration 15 يُعاد تسميته وتُستدعى قبله الصورة)
alter function app.public_statement(text, timestamptz, timestamptz) rename to cloud_statement;
revoke execute on function app.cloud_statement(text, timestamptz, timestamptz) from public, anon, authenticated;

create function app.public_statement(p_token text, p_from timestamptz default null, p_to timestamptz default null)
returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare r jsonb;
begin
  r := app.cloud_statement(p_token, p_from, p_to);
  if r is not null then return r; end if;
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{22}$' then return null; end if;
  return app.snapshot_statement(p_token, p_from, p_to);
end $$;

-- ---------------------------------------------------------------------
-- 4) طلب حذف الحساب (Google Play: حذف الحساب من داخل التطبيق ومن رابط ويب)
-- ---------------------------------------------------------------------
alter table app.stores drop constraint stores_status_check;
alter table app.stores add constraint stores_status_check check (status in ('active', 'suspended', 'deleted'));

create table app.deletion_requests (
  id           uuid primary key default gen_random_uuid(),
  store_id     uuid not null references app.stores(id),
  requested_by uuid references app.app_users(id),
  phone        text not null,
  reason       text,
  status       text not null default 'pending' check (status in ('pending', 'cancelled', 'done', 'rejected')),
  requested_at timestamptz not null default now(),
  processed_by uuid,
  processed_at timestamptz,
  note         text
);
create unique index deletion_requests_one_pending on app.deletion_requests (store_id) where status = 'pending';
alter table app.deletion_requests enable row level security;
grant select on app.deletion_requests to authenticated;
create policy deletion_requests_read on app.deletion_requests for select to authenticated
  using (app.is_platform_admin() or (store_id = app.store_id() and app.user_role() = 'owner'));
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant all on app.deletion_requests to service_role;
  end if;
end $$;

create or replace function app.request_account_deletion(p_reason text default null) returns app.deletion_requests
language plpgsql security definer set search_path = app, public as $$
declare r app.deletion_requests;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: لمالك البقالة فقط'; end if;
  select * into r from app.deletion_requests where store_id = app.store_id() and status = 'pending';
  if r.id is not null then return r; end if;
  insert into app.deletion_requests (store_id, requested_by, phone, reason)
  values (app.store_id(), app.app_user_id(), (select owner_phone from app.stores where id = app.store_id()),
          nullif(left(trim(coalesce(p_reason, '')), 500), ''))
  returning * into r;
  return r;
end $$;

create or replace function app.cancel_account_deletion() returns void
language plpgsql security definer set search_path = app, public as $$
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: لمالك البقالة فقط'; end if;
  update app.deletion_requests set status = 'cancelled', processed_at = now()
   where store_id = app.store_id() and status = 'pending';
  if not found then raise exception 'no_request: لا يوجد طلب حذف قيد المعالجة'; end if;
end $$;

create or replace function app.my_deletion_request() returns jsonb
language sql stable security definer set search_path = app, public as $$
  select to_jsonb(r) - 'processed_by' from app.deletion_requests r
   where r.store_id = app.store_id() and app.user_role() = 'owner'
   order by r.requested_at desc limit 1
$$;

create or replace function app.admin_deletion_requests() returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', r.id, 'store_id', r.store_id, 'store_name', s.name, 'phone', r.phone, 'reason', r.reason,
             'status', r.status, 'requested_at', r.requested_at, 'processed_at', r.processed_at, 'note', r.note)
           order by (r.status = 'pending') desc, r.requested_at desc)
      from app.deletion_requests r join app.stores s on s.id = r.store_id), '[]'::jsonb);
end $$;

-- التنفيذ: محو البيانات الشخصية وقفل الدخول. السجل المالي يبقى (يُضاف فقط) بلا أسماء ولا أرقام.
create or replace function app.admin_process_deletion(p_id uuid, p_approve boolean, p_note text) returns void
language plpgsql security definer set search_path = app, public as $$
declare r app.deletion_requests;
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  if length(trim(coalesce(p_note, ''))) < 3 then raise exception 'reason_required: اكتب ملاحظة (كيف تأكدت من المالك)'; end if;
  select * into r from app.deletion_requests where id = p_id for update;
  if r.id is null or r.status <> 'pending' then raise exception 'no_request: الطلب غير موجود أو عولج'; end if;

  if not p_approve then
    update app.deletion_requests set status = 'rejected', processed_by = auth.uid(), processed_at = now(),
           note = trim(p_note) where id = p_id;
    return;
  end if;

  -- الزبائن: أرشفة ومحو الاسم والجوال والعنوان والملاحظات
  update app.customers set name = 'زبون محذوف', phone = null, address = null, notes = null,
         status = 'archived', updated_at = now()
   where store_id = r.store_id;
  update app.statement_links set revoked_at = coalesce(revoked_at, now()) where store_id = r.store_id;
  delete from app.statement_snapshots where store_id = r.store_id;
  delete from app.backups where store_id = r.store_id;
  delete from app.backup_owners where store_id = r.store_id;
  update app.devices set revoked_at = coalesce(revoked_at, now()) where store_id = r.store_id;
  update app.app_users set display_name = 'مستخدم محذوف', is_active = false where store_id = r.store_id;
  -- الدخول: حذف الجلسات وتعطيل الحسابات (البريد الداخلي يُحرَّر ليمكن التسجيل بالرقم مجدداً)
  delete from auth.sessions where user_id in (select auth_user_id from app.app_users where store_id = r.store_id);
  update auth.users set banned_until = 'infinity', email = 'deleted+' || id::text || '@users.ajil.app'
   where id in (select auth_user_id from app.app_users where store_id = r.store_id);
  update app.stores set status = 'deleted', name = 'بقالة محذوفة',
         owner_phone = 'deleted:' || id::text where id = r.store_id;
  update app.deletion_requests set status = 'done', processed_by = auth.uid(), processed_at = now(),
         note = trim(p_note) where id = p_id;
end $$;

-- ---------------------------------------------------------------------
-- الصلاحيات
-- ---------------------------------------------------------------------
revoke execute on function
  app.addon_qty(uuid, text), app.plan_limits(uuid), app.has_statement_link(uuid), app.my_plan(),
  app.admin_grant_addon(uuid, text, int, int, text, text), app.admin_cancel_addon(uuid, text),
  app.admin_store_addons(uuid), app.snapshot_put(uuid, jsonb), app.snapshot_statement(text, timestamptz, timestamptz),
  app.public_statement(text, timestamptz, timestamptz),
  app.request_account_deletion(text), app.cancel_account_deletion(), app.my_deletion_request(),
  app.admin_deletion_requests(), app.admin_process_deletion(uuid, boolean, text)
from public, anon, authenticated;

grant execute on function app.public_statement(text, timestamptz, timestamptz) to anon;
-- تتحقق داخلياً من المالك أو مدير المنصة
grant execute on function
  app.my_plan(), app.admin_grant_addon(uuid, text, int, int, text, text), app.admin_cancel_addon(uuid, text),
  app.admin_store_addons(uuid), app.request_account_deletion(text), app.cancel_account_deletion(),
  app.my_deletion_request(), app.admin_deletion_requests(), app.admin_process_deletion(uuid, boolean, text)
to authenticated;
do $$
begin
  if exists (select 1 from pg_roles where rolname = 'service_role') then
    grant execute on function app.snapshot_put(uuid, jsonb) to service_role;
  end if;
end $$;
