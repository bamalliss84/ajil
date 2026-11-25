-- =====================================================================
-- 16: الزبون على مستوى البقالة ويظهر في كل الفروع (docs/DECISIONS.md §9)
--   * إعداد للبقالة store_settings.shared_customers (الافتراضي نعم)، ويُغيَّر بـ app.set_shared_customers
--   * customers.branch_id يبقى «فرع الإنشاء»؛ الحركة والوعد يُسجَّلان في أي فرع إذا كانت الزبائن مشتركة
--   * الرصيد المخزّن صف لكل (زبون، فرع، عملة) + server_seq ليُسحب للجوالات
--   * الموظف يرى زبائن البقالة ورصيدهم في كل فرع (الإجمالي)، أما الحركات فلفروعه فقط (RLS على transactions لم تتغير)
--   * الإلغاء من فرع الحركة الأصلية فقط (رصيد الفرع لا يختلط)
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1) الإعداد والدوال المساعدة
-- ---------------------------------------------------------------------
alter table app.store_settings add column shared_customers boolean not null default true;

create or replace function app.customers_shared(p_store uuid) returns boolean
language sql stable security definer set search_path = app, public as $$
  select coalesce((select s.shared_customers from app.store_settings s where s.store_id = p_store), true)
$$;

-- المستخدم الحالي نشط في بقالته (مثل has_branch بدون شرط الفرع)
create or replace function app.in_store() returns boolean
language sql stable security definer set search_path = app, public as $$
  select exists (select 1 from app.app_users u
                  where u.id = app.app_user_id() and u.store_id = app.store_id() and u.is_active)
$$;

-- يرى صفاً (زبون/رصيد) تابعاً لفرع: فرعه، أو أي فرع في بقالته إذا كانت الزبائن مشتركة
create or replace function app.can_see_branch_row(p_store uuid, p_branch uuid) returns boolean
language sql stable security definer set search_path = app, public as $$
  select p_store = app.store_id()
     and (app.has_branch(p_branch) or (app.customers_shared(p_store) and app.in_store()))
$$;

-- أسماء فروع بقالتي فقط (لعرض «رصيده في فرع كذا» للموظف الذي لا يرى الفرع نفسه)
create or replace function app.branch_names() returns table (id uuid, name text)
language sql stable security definer set search_path = app, public as $$
  select b.id, b.name from app.branches b
   where b.store_id = app.store_id() and app.in_store()
   order by b.created_at, b.name
$$;

-- المالك يغيّر الإعداد. الإيقاف ممنوع إذا وُجد زبون له حركات أو وعود في فرع غير فرعه
create or replace function app.set_shared_customers(p_shared boolean) returns boolean
language plpgsql security definer set search_path = app, public as $$
begin
  if app.user_role() is distinct from 'owner' or not app.in_store() then
    raise exception 'owner_only: هذا الإعداد للمالك فقط';
  end if;
  if p_shared is null then raise exception 'value_required: القيمة مطلوبة'; end if;
  if not p_shared and (
       exists (select 1 from app.transactions t join app.customers c on c.id = t.customer_id
                where t.store_id = app.store_id() and t.branch_id <> c.branch_id)
    or exists (select 1 from app.promises p join app.customers c on c.id = p.customer_id
                where p.store_id = app.store_id() and p.branch_id <> c.branch_id)) then
    raise exception 'shared_in_use: يوجد زبائن لهم حركات في أكثر من فرع — لا يمكن فصل الفروع';
  end if;
  update app.store_settings set shared_customers = p_shared where store_id = app.store_id();
  return p_shared;
end $$;

-- ---------------------------------------------------------------------
-- 2) الرصيد المخزّن لكل (زبون، فرع، عملة)
--    الصفوف القديمة صحيحة كما هي: كانت كل حركة في فرع زبونها
-- ---------------------------------------------------------------------
alter table app.customer_balances drop constraint customer_balances_pkey;
alter table app.customer_balances add primary key (customer_id, branch_id, currency);
alter table app.customer_balances add column server_seq bigint not null default nextval('app.sync_seq');
create index customer_balances_store_seq on app.customer_balances (store_id, server_seq);

create or replace function app.tx_after_insert() returns trigger
language plpgsql security definer set search_path = app, public as $$
begin
  insert into app.customer_balances as b
    (customer_id, currency, store_id, branch_id, balance, total_debit, total_credit, last_tx_at)
  values (new.customer_id, new.currency, new.store_id, new.branch_id, new.signed_amount,
          greatest(new.signed_amount, 0), greatest(-new.signed_amount, 0), new.created_at)
  on conflict (customer_id, branch_id, currency) do update set
    balance      = b.balance + excluded.balance,
    total_debit  = b.total_debit + excluded.total_debit,
    total_credit = b.total_credit + excluded.total_credit,
    last_tx_at   = greatest(b.last_tx_at, excluded.last_tx_at),
    server_seq   = nextval('app.sync_seq');

  if new.device_id is not null then
    update app.devices set last_sync_at = now() where id = new.device_id;
  end if;
  return null;
end $$;

-- ---------------------------------------------------------------------
-- 3) قبل إدخال حركة: الزبون من أي فرع إذا كانت مشتركة، والإلغاء من فرع الأصل
--    (نفس migration 2 مع هذين التغييرين فقط)
-- ---------------------------------------------------------------------
create or replace function app.tx_before_insert() returns trigger
language plpgsql security definer set search_path = app, public as $$
declare
  c        app.customers;
  orig     app.transactions;
  st       app.stores;
  sub      app.subscriptions;
  hrs      int;
  prev     text;
begin
  new.received_at := now();
  new.server_seq  := nextval('app.sync_seq');

  select * into c from app.customers where id = new.customer_id;
  if c.id is null or c.store_id <> new.store_id
     or (c.branch_id <> new.branch_id and not app.customers_shared(c.store_id)) then
    raise exception 'customer_mismatch: الزبون لا يتبع هذا الفرع';
  end if;
  if c.status = 'archived' then
    raise exception 'customer_archived: لا تُسجَّل حركات على زبون مؤرشف';
  end if;

  select * into st from app.stores where id = new.store_id;
  if not (new.currency = any (st.enabled_currencies)) then
    raise exception 'currency_not_enabled: العملة % غير مفعلة في البقالة', new.currency;
  end if;

  sub := app.current_subscription(new.store_id);
  if sub.id is null or now() > sub.expires_at + interval '7 days' then
    raise exception 'subscription_expired: الاشتراك منتهٍ — البيانات للقراءة فقط';
  end if;

  if new.kind = 'void' then
    select * into orig from app.transactions where id = new.voided_id;
    if orig.id is null or orig.customer_id <> new.customer_id then
      raise exception 'void_invalid: الحركة الأصلية غير موجودة لهذا الزبون';
    end if;
    if orig.branch_id <> new.branch_id then
      raise exception 'void_other_branch: الإلغاء يكون من فرع الحركة الأصلية';
    end if;
    if orig.kind = 'void' then
      raise exception 'void_of_void: لا يمكن إلغاء إلغاء — سجّل حركة جديدة';
    end if;
    if coalesce(new.void_reason, '') = '' then
      raise exception 'void_reason_required: سبب الإلغاء مطلوب';
    end if;
    if app.user_role() = 'employee' then
      select employee_void_hours into hrs from app.store_settings where store_id = new.store_id;
      hrs := coalesce(hrs, 24);
      if orig.created_by <> app.app_user_id() then
        raise exception 'void_not_owner: الموظف يلغي حركاته فقط';
      end if;
      if now() - orig.received_at > make_interval(hours => hrs) then
        raise exception 'void_too_late: انتهت مهلة الإلغاء للموظف — يحتاج موافقة المالك';
      end if;
    end if;
    new.amount        := orig.amount;
    new.currency      := orig.currency;
    new.signed_amount := -orig.signed_amount;
  elsif new.kind in ('opening','debt') then
    new.signed_amount := new.amount;
  else
    new.signed_amount := -new.amount;
  end if;

  perform pg_advisory_xact_lock(hashtextextended(new.branch_id::text, 0));
  select t.hash into prev from app.transactions t
   where t.branch_id = new.branch_id order by t.server_seq desc limit 1;
  new.prev_hash := coalesce(prev, 'GENESIS');
  new.hash := app.tx_hash(new);
  return new;
end $$;

-- الوعد: الزبون من أي فرع إذا كانت مشتركة
create or replace function app.promise_customer_check() returns trigger
language plpgsql security definer set search_path = app, public as $$
declare
  c app.customers;
begin
  select * into c from app.customers where id = new.customer_id;
  if c.id is null or c.store_id <> new.store_id
     or (c.branch_id <> new.branch_id and not app.customers_shared(c.store_id)) then
    raise exception 'customer_mismatch: الزبون لا يتبع هذا الفرع';
  end if;
  return new;
end $$;

-- الوعد يُعتبر منفّذاً: الرصيد الكلي للزبون بتلك العملة (كل الفروع)
create or replace function app.tx_mark_promises() returns trigger
language plpgsql security definer set search_path = app, public as $$
declare
  bal numeric;
begin
  if new.kind not in ('payment', 'payment_fx', 'discount', 'return') then return null; end if;
  select sum(balance) into bal from app.customer_balances
   where customer_id = new.customer_id and currency = new.currency;
  update app.promises p set status = 'kept'
   where p.customer_id = new.customer_id and p.status = 'open'
     and (coalesce(bal, 0) <= 0
          or (p.amount is not null and coalesce(p.currency, new.currency) = new.currency and new.amount >= p.amount));
  return null;
end $$;

-- ---------------------------------------------------------------------
-- 4) RLS
-- ---------------------------------------------------------------------
drop policy customers_rw on app.customers;
create policy customers_read on app.customers for select to authenticated
  using (app.can_see_branch_row(store_id, branch_id));
create policy customers_insert on app.customers for insert to authenticated
  with check (store_id = app.store_id() and app.has_branch(branch_id));
create policy customers_update on app.customers for update to authenticated
  using (app.can_see_branch_row(store_id, branch_id))
  with check (app.can_see_branch_row(store_id, branch_id));

drop policy balances_read on app.customer_balances;
create policy balances_read on app.customer_balances for select to authenticated
  using (app.can_see_branch_row(store_id, branch_id));

-- سجل رسائل الأرصدة: الزبون من بقالتي ويراه هذا الفرع
drop policy notices_insert on app.balance_notices;
create policy notices_insert on app.balance_notices for insert to authenticated
  with check (
    store_id = app.store_id()
    and app.has_branch(branch_id)
    and sent_by = app.app_user_id()
    and app.can_send_notices()
    and exists (select 1 from app.customers c
                where c.id = customer_id and c.store_id = app.store_id()
                  and (c.branch_id = balance_notices.branch_id or app.customers_shared(c.store_id)))
  );

-- ---------------------------------------------------------------------
-- 5) السحب: زبائن البقالة (إن كانت مشتركة) + الأرصدة لكل فرع + أسماء الفروع
--    الحركات والوعود لهذا الفرع فقط كما كانت
-- ---------------------------------------------------------------------
create or replace function app.pull_changes(p_branch uuid, p_since bigint, p_limit int default 500)
returns jsonb
language plpgsql stable security invoker set search_path = app, public as $$
declare
  upper_seq bigint;
  v_store   uuid;
  v_shared  boolean;
begin
  select store_id into v_store from app.branches where id = p_branch;
  v_shared := app.customers_shared(v_store);

  select s into upper_seq from (
    select server_seq s from app.customers c
     where c.store_id = v_store and (c.branch_id = p_branch or v_shared) and c.server_seq > p_since
    union all
    select server_seq from app.transactions where branch_id = p_branch and server_seq > p_since
    union all
    select server_seq from app.promises     where branch_id = p_branch and server_seq > p_since
    union all
    select server_seq from app.customer_balances b
     where b.store_id = v_store and (b.branch_id = p_branch or v_shared) and b.server_seq > p_since
  ) x order by s offset greatest(p_limit, 1) - 1 limit 1;
  upper_seq := coalesce(upper_seq, 9223372036854775807);

  return jsonb_build_object(
    'shared_customers', v_shared,
    'branches', coalesce((select jsonb_agg(jsonb_build_object('id', n.id, 'name', n.name)) from app.branch_names() n), '[]'),
    'customers', coalesce((select jsonb_agg(c order by c.server_seq) from app.customers c
        where c.store_id = v_store and (c.branch_id = p_branch or v_shared)
          and c.server_seq > p_since and c.server_seq <= upper_seq), '[]'),
    'transactions', coalesce((select jsonb_agg(t order by t.server_seq) from app.transactions t
        where t.branch_id = p_branch and t.server_seq > p_since and t.server_seq <= upper_seq), '[]'),
    'promises', coalesce((select jsonb_agg(p order by p.server_seq) from app.promises p
        where p.branch_id = p_branch and p.server_seq > p_since and p.server_seq <= upper_seq), '[]'),
    'balances', coalesce((select jsonb_agg(jsonb_build_object(
          'customer_id', b.customer_id, 'branch_id', b.branch_id, 'currency', b.currency,
          'balance', b.balance, 'server_seq', b.server_seq) order by b.server_seq)
        from app.customer_balances b
        where b.store_id = v_store and (b.branch_id = p_branch or v_shared)
          and b.server_seq > p_since and b.server_seq <= upper_seq), '[]'),
    'max_seq', (select coalesce(max(m), p_since) from (
        select max(server_seq) m from app.customers c
         where c.store_id = v_store and (c.branch_id = p_branch or v_shared) and c.server_seq > p_since and c.server_seq <= upper_seq
        union all select max(server_seq) from app.transactions where branch_id = p_branch and server_seq > p_since and server_seq <= upper_seq
        union all select max(server_seq) from app.promises where branch_id = p_branch and server_seq > p_since and server_seq <= upper_seq
        union all select max(server_seq) from app.customer_balances b
         where b.store_id = v_store and (b.branch_id = p_branch or v_shared) and b.server_seq > p_since and b.server_seq <= upper_seq) y)
  );
end $$;

-- ---------------------------------------------------------------------
-- 6) دوال تعتمد على صف رصيد واحد لكل (زبون، عملة)
-- ---------------------------------------------------------------------
create or replace function app.due_today(p_branch uuid, p_today date default current_date)
returns table (customer_id uuid, customer_name text, reason text, due_date date,
               amount numeric, currency text, balance numeric)
language sql stable security invoker set search_path = app, public as $$
  select p.customer_id, c.name,
         case when p.promised_date < p_today then 'promise_overdue' else 'promise_today' end,
         p.promised_date, p.amount, coalesce(p.currency, c.default_currency),
         coalesce(b.balance, 0)
  from app.promises p
  join app.customers c on c.id = p.customer_id
  left join app.customer_balances b on b.customer_id = p.customer_id and b.branch_id = p.branch_id
       and b.currency = coalesce(p.currency, c.default_currency)
  where p.branch_id = p_branch and p.status = 'open' and p.promised_date <= p_today
  union all
  select t.customer_id, c.name, 'invoice_due', t.due_date, t.amount, t.currency, b.balance
  from app.transactions t
  join app.customers c on c.id = t.customer_id
  join app.customer_balances b on b.customer_id = t.customer_id and b.branch_id = t.branch_id and b.currency = t.currency
  where t.branch_id = p_branch and t.kind = 'debt' and t.due_date is not null
    and t.due_date <= p_today and b.balance > 0
    and not exists (select 1 from app.transactions v where v.voided_id = t.id)
  order by 4, 2
$$;

create or replace function app.balance_mismatches()
returns table (customer_id uuid, currency text, stored numeric, computed numeric)
language sql stable security definer set search_path = app, public as $$
  select b.customer_id, b.currency, b.balance, coalesce(s.total, 0)
  from app.customer_balances b
  left join (select customer_id, branch_id, currency, sum(signed_amount) total
             from app.transactions group by 1, 2, 3) s
    on s.customer_id = b.customer_id and s.branch_id = b.branch_id and s.currency = b.currency
  where b.balance <> coalesce(s.total, 0)
$$;

-- ---------------------------------------------------------------------
-- 7) رابط الكشف: أي مستخدم يرى الزبون
-- ---------------------------------------------------------------------
create or replace function app.statement_link(p_customer uuid, p_regenerate boolean default false)
returns text
language plpgsql security definer set search_path = app, public as $$
declare
  c  app.customers;
  l  app.statement_links;
begin
  select * into c from app.customers where id = p_customer;
  if c.id is null or not app.can_see_branch_row(c.store_id, c.branch_id) then
    raise exception 'customer_not_found: الزبون غير موجود';
  end if;

  select * into l from app.statement_links where customer_id = p_customer for update;
  if l.customer_id is not null and l.revoked_at is null and not coalesce(p_regenerate, false) then
    return l.token;
  end if;

  if l.customer_id is not null and not app.can_send_notices() then
    raise exception 'statement_link_forbidden: تجديد الرابط للمالك فقط';
  end if;
  if c.status = 'archived' then
    raise exception 'customer_archived: لا يُنشأ رابط لزبون مؤرشف';
  end if;

  insert into app.statement_links (customer_id, store_id, branch_id, token, created_by)
  values (c.id, c.store_id, c.branch_id, app.new_statement_token(), app.app_user_id())
  on conflict (customer_id) do update set
    token = excluded.token, created_by = excluded.created_by, created_at = now(),
    revoked_at = null, last_viewed_at = null, view_count = 0
  returning * into l;
  return l.token;
end $$;

create or replace function app.revoke_statement_link(p_customer uuid) returns void
language plpgsql security definer set search_path = app, public as $$
declare
  c app.customers;
begin
  select * into c from app.customers where id = p_customer;
  if c.id is null or not app.can_see_branch_row(c.store_id, c.branch_id) then
    raise exception 'customer_not_found: الزبون غير موجود';
  end if;
  if not app.can_send_notices() then
    raise exception 'statement_link_forbidden: إلغاء الرابط للمالك فقط';
  end if;
  update app.statement_links set revoked_at = now()
   where customer_id = p_customer and revoked_at is null;
end $$;

drop policy statement_links_read on app.statement_links;
create policy statement_links_read on app.statement_links for select to authenticated
  using (app.can_see_branch_row(store_id, branch_id));

-- ---------------------------------------------------------------------
-- 8) الكشف العام: الرصيد لكل عملة = مجموع الفروع، مع تفصيل لكل فرع واسم الفرع في كل حركة
--    (نفس migration 15 مع هذه الإضافات)
-- ---------------------------------------------------------------------
create or replace function app.public_statement(p_token text, p_from timestamptz default null, p_to timestamptz default null)
returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  l  app.statement_links;
  c  app.customers;
  st app.stores;
  br app.branches;
  r  jsonb;
begin
  if p_token is null or p_token !~ '^[A-Za-z0-9_-]{22}$' then
    return null;
  end if;
  if p_from is not null and p_to is not null and p_to <= p_from then
    raise exception 'period_invalid: نهاية الفترة قبل بدايتها';
  end if;
  select * into l from app.statement_links where token = p_token and revoked_at is null;
  if l.customer_id is null then return null; end if;
  select * into c  from app.customers where id = l.customer_id;
  select * into st from app.stores where id = l.store_id;
  if c.status = 'archived' or st.status <> 'active' then return null; end if;
  select * into br from app.branches where id = l.branch_id;

  update app.statement_links set last_viewed_at = now(), view_count = view_count + 1
   where customer_id = l.customer_id;

  with clean as (
    select x.created_at, x.server_seq, x.kind, x.amount, x.currency, x.description, x.signed_amount, x.branch_id,
           sum(x.signed_amount) over (partition by x.currency order by x.created_at, x.server_seq
                                      rows between unbounded preceding and current row) as running
      from app.transactions x
     where x.customer_id = c.id and x.kind <> 'void'
       and not exists (select 1 from app.transactions v where v.voided_id = x.id)
  ), inp as (
    select * from clean
     where (p_from is null or created_at >= p_from) and (p_to is null or created_at < p_to)
  ), cur as (
    select b.currency, sum(b.balance) as balance,
           jsonb_agg(jsonb_build_object('branch', bn.name, 'balance', b.balance) order by bn.created_at, bn.name) as branches,
           count(*) as nbranches
      from app.customer_balances b join app.branches bn on bn.id = b.branch_id
     where b.customer_id = c.id
     group by b.currency
  ), per as (
    select k.currency, k.balance, k.branches, k.nbranches,
           coalesce((select sum(x.signed_amount) from clean x
                      where x.currency = k.currency and p_from is not null and x.created_at < p_from), 0) as opening,
           coalesce((select sum(greatest(i.signed_amount, 0)) from inp i where i.currency = k.currency), 0) as debit,
           coalesce((select sum(greatest(-i.signed_amount, 0)) from inp i where i.currency = k.currency), 0) as credit,
           (select count(*) from inp i where i.currency = k.currency) as cnt
      from cur k
  )
  select jsonb_build_object(
    'store_name',    st.name,
    'branch_name',   case when (select count(distinct b.branch_id) from app.customer_balances b where b.customer_id = c.id) > 1
                          then null else br.name end,
    'customer_name', c.name,
    'generated_at',  now(),
    'period',        jsonb_build_object('from', p_from, 'to', p_to),
    'theme',         coalesce((select u.theme from app.app_users u
                               where u.store_id = l.store_id and u.user_no = 1), 'classic'),
    'balances', coalesce((
      select jsonb_agg(jsonb_build_object(
               'currency', p.currency,
               'balance',  p.balance,
               'opening',  p.opening,
               'debit',    p.debit,
               'credit',   p.credit,
               'closing',  p.opening + p.debit - p.credit,
               'count',    p.cnt,
               -- تفصيل الرصيد الحالي لكل فرع (فقط إذا كان للزبون حساب في أكثر من فرع)
               'branches', case when p.nbranches > 1 then p.branches else '[]'::jsonb end)
             order by p.currency)
      from per p), '[]'::jsonb),
    'tx_count', (select count(*) from inp),
    'transactions', coalesce((
      select jsonb_agg(jsonb_build_object(
               'date', t.created_at, 'kind', t.kind, 'amount', t.amount,
               'currency', t.currency, 'description', t.description, 'balance', t.running,
               'branch', t.branch_name)
             order by t.created_at desc, t.server_seq desc)
      from (select i.*, bn.name as branch_name from inp i join app.branches bn on bn.id = i.branch_id
             order by i.created_at desc, i.server_seq desc limit 200) t), '[]'::jsonb),
    'promises', coalesce((
      select jsonb_agg(jsonb_build_object(
               'date', p.promised_date, 'amount', p.amount, 'currency', p.currency)
             order by p.promised_date)
      from app.promises p where p.customer_id = c.id and p.status = 'open'), '[]'::jsonb)
  ) into r;
  return r;
end $$;

-- ---------------------------------------------------------------------
-- 9) الصلاحيات (كل دالة جديدة: سحب من public/anon ثم منح authenticated)
-- ---------------------------------------------------------------------
revoke execute on function app.customers_shared(uuid), app.in_store(), app.can_see_branch_row(uuid, uuid),
  app.branch_names(), app.set_shared_customers(boolean) from public, anon;
grant execute on function app.customers_shared(uuid), app.in_store(), app.can_see_branch_row(uuid, uuid),
  app.branch_names(), app.set_shared_customers(boolean) to authenticated;

revoke execute on function app.public_statement(text, timestamptz, timestamptz) from public, authenticated;
grant execute on function app.public_statement(text, timestamptz, timestamptz) to anon;

-- تغيّر رصيد الزبون في أي فرع يصل للجوالات فوراً (Realtime يحترم RLS: balances_read)
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    alter publication supabase_realtime add table app.customer_balances;
  end if;
end $$;
