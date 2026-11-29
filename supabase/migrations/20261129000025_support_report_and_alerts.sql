-- =====================================================================
-- §9ب (تكملة): الإبلاغ عبر الدعم، رفع القفل، والإنذار المبكر
--   1) الدعم يبلّغ عن جهاز مسروق من لوحة الإدارة (صاحب البقالة بلا جهاز آخر يتصل بالوكيل أو الدعم)
--   2) الدعم يرفع قفل الـ 24 ساعة بعد التأكد من صاحب البقالة
--   3) الإنذار المبكر للمالك: سجل نشاط الأجهزة، ودفعة كبيرة بعد انقطاع، وحركات غريبة
-- كل إجراء من الدعم مسجّل في admin_actions مع السبب ومن نفّذه.
-- =====================================================================

alter table app.devices
  add column stolen_by     text check (stolen_by in ('owner', 'support', 'restore')),
  add column stolen_reason text;

create table app.admin_actions (
  id         bigint generated always as identity primary key,
  store_id   uuid not null references app.stores(id),
  action     text not null check (action in ('report_stolen', 'unlock')),
  device_id  uuid references app.devices(id),
  reason     text not null check (length(trim(reason)) >= 3),
  done_by    uuid not null,
  at         timestamptz not null default now()
);
create index on app.admin_actions (store_id, at desc);
alter table app.admin_actions enable row level security;
create policy admin_actions_admin on app.admin_actions for select to authenticated using (app.is_platform_admin());
grant select on app.admin_actions to authenticated;

-- ---------------------------------------------------------------------
-- 1) الإبلاغ: منطق واحد للمالك والدعم
-- ---------------------------------------------------------------------
create or replace function app.mark_stolen(p_device uuid, p_lost_at timestamptz, p_keep_session uuid,
                                           p_by text, p_reason text default null) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  d    app.devices;
  lost timestamptz := least(coalesce(p_lost_at, now()), now());
  lk   timestamptz;
  n    int;
begin
  if lost < now() - interval '90 days' then raise exception 'lost_at_invalid: وقت الفقد قديم جداً'; end if;
  update app.devices set
    revoked_at    = coalesce(revoked_at, now()),
    stolen_at     = coalesce(stolen_at, now()),
    lost_at       = lost,
    stolen_seq    = coalesce(stolen_seq, (select max(device_seq) from app.transactions where device_id = p_device)),
    stolen_by     = coalesce(stolen_by, p_by),
    stolen_reason = coalesce(p_reason, stolen_reason)
   where id = p_device returning * into d;
  if d.id is null then raise exception 'device_not_found: الجهاز غير موجود'; end if;
  lk := app.lock_store(d.store_id);

  -- كل جلسات البقالة عدا جلسة المبلِّغ (الدعم: كلها)
  delete from auth.sessions s
   where s.user_id in (select auth_user_id from app.app_users where store_id = d.store_id and auth_user_id is not null)
     and s.id is distinct from p_keep_session;
  get diagnostics n = row_count;

  return jsonb_build_object('device_id', d.id, 'lost_at', d.lost_at, 'stolen_seq', d.stolen_seq,
    'locked_until', lk, 'signed_out', n,
    'after_loss', (select count(*) from app.transactions t
                    where t.device_id = d.id and t.received_at > d.lost_at and t.kind <> 'void'
                      and not exists (select 1 from app.transactions v where v.voided_id = t.id)));
end $$;

create or replace function app.report_stolen(p_device uuid, p_lost_at timestamptz default null) returns jsonb
language plpgsql security definer set search_path = app, public as $$
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  if not exists (select 1 from app.devices where id = p_device and store_id = app.store_id()) then
    raise exception 'device_not_found: الجهاز غير موجود';
  end if;
  return app.mark_stolen(p_device, p_lost_at, nullif(app.claims() ->> 'session_id', '')::uuid, 'owner');
end $$;

-- المحلية من «استعادة بقالتي»: نفس الأثر (بلا جلسات — لا حسابات دخول في المحلية غالباً)
create or replace function app.mark_device_lost(p_token text, p_store uuid, p_lost_at timestamptz) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  ph   text := app.restore_phone(p_token);
  prev uuid;
  r    jsonb;
begin
  perform app.service_only();
  if not exists (select 1 from app.stores where id = p_store and owner_phone = ph) then
    raise exception 'transfer_not_found: لا يوجد اشتراك لهذه البقالة بهذا الرقم';
  end if;
  select from_device into prev from app.device_transfers where store_id = p_store order by at desc limit 1;
  if prev is null then return jsonb_build_object('marked', false); end if;
  r := app.mark_stolen(prev, p_lost_at, null, 'restore');
  return r || jsonb_build_object('marked', true);
end $$;

-- لوحة الإدارة: أجهزة البقالة وحالة القفل
create or replace function app.admin_store_devices(p_store uuid) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  return jsonb_build_object(
    'locked_until', (select case when locked_until > now() then locked_until end from app.stores where id = p_store),
    'devices', coalesce((select jsonb_agg(jsonb_build_object(
        'id', d.id, 'letter', d.device_letter, 'label', d.label, 'approved', d.approved,
        'revoked_at', d.revoked_at, 'stolen_at', d.stolen_at, 'lost_at', d.lost_at, 'stolen_by', d.stolen_by,
        'last_sync_at', d.last_sync_at, 'created_at', d.created_at,
        'quarantined', (select count(*) from app.quarantined_transactions q where q.device_id = d.id and q.decision is null))
        order by d.created_at)
      from app.devices d where d.store_id = p_store), '[]'::jsonb));
end $$;

create or replace function app.admin_report_stolen(p_device uuid, p_lost_at timestamptz, p_reason text) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  st uuid;
  r  jsonb;
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'reason_required: اكتب السبب وكيف تأكدت من صاحب البقالة'; end if;
  select store_id into st from app.devices where id = p_device;
  if st is null then raise exception 'device_not_found: الجهاز غير موجود'; end if;
  r := app.mark_stolen(p_device, p_lost_at, null, 'support', trim(p_reason));
  insert into app.admin_actions (store_id, action, device_id, reason, done_by)
  values (st, 'report_stolen', p_device, trim(p_reason), auth.uid());
  return r;
end $$;

-- ---------------------------------------------------------------------
-- 2) رفع القفل (الدعم فقط)
-- ---------------------------------------------------------------------
create or replace function app.admin_unlock(p_store uuid, p_reason text) returns void
language plpgsql security definer set search_path = app, public as $$
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'reason_required: اكتب السبب وكيف تأكدت من صاحب البقالة'; end if;
  update app.stores set locked_until = null where id = p_store and locked_until > now();
  if not found then raise exception 'not_locked: البقالة غير مقفلة'; end if;
  insert into app.admin_actions (store_id, action, reason, done_by) values (p_store, 'unlock', trim(p_reason), auth.uid());
end $$;

-- السجل: + من أبلغ، ورفع القفل
create or replace function app.admin_transfers(p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  return coalesce((
    select jsonb_agg(x.e order by x.at desc) from (
      select t.at, jsonb_build_object(
               'kind', 'transfer', 'at', t.at, 'store_id', t.store_id, 'store_name', s.name, 'phone', t.phone,
               'via', t.via, 'from_letter', f.device_letter, 'to_letter', d.device_letter,
               'reason', p.reason)
        from app.device_transfers t
        join app.stores s on s.id = t.store_id
        join app.devices d on d.id = t.to_device
        left join app.devices f on f.id = t.from_device
        left join app.transfer_permits p on p.id = t.permit_id
      union all
      select p.created_at, jsonb_build_object(
               'kind', 'permit', 'purpose', p.kind, 'at', p.created_at, 'id', p.id, 'store_id', p.store_id,
               'store_name', s.name, 'phone', s.owner_phone, 'reason', p.reason, 'skip_password', p.skip_password,
               'expires_at', p.expires_at,
               'state', case when p.used_at is not null then 'used' when p.revoked_at is not null then 'revoked'
                             when p.expires_at <= now() then 'expired' else 'active' end)
        from app.transfer_permits p join app.stores s on s.id = p.store_id
      union all
      select c.at, jsonb_build_object(
               'kind', 'phone', 'at', c.at, 'store_id', c.store_id, 'store_name', s.name,
               'phone', c.new_phone, 'old_phone', c.old_phone, 'reason', c.reason)
        from app.store_phone_changes c join app.stores s on s.id = c.store_id
      union all
      select d.stolen_at, jsonb_build_object(
               'kind', 'stolen', 'at', d.stolen_at, 'store_id', d.store_id, 'store_name', s.name,
               'phone', s.owner_phone, 'letter', d.device_letter, 'lost_at', d.lost_at,
               'by', d.stolen_by, 'reason', d.stolen_reason,
               'locked_until', case when s.locked_until > now() then s.locked_until end,
               'quarantined', (select count(*) from app.quarantined_transactions q
                                where q.device_id = d.id and q.decision is null))
        from app.devices d join app.stores s on s.id = d.store_id
       where d.stolen_at is not null
      union all
      select a.at, jsonb_build_object(
               'kind', 'unlock', 'at', a.at, 'store_id', a.store_id, 'store_name', s.name,
               'phone', s.owner_phone, 'reason', a.reason)
        from app.admin_actions a join app.stores s on s.id = a.store_id
       where a.action = 'unlock'
      order by 1 desc limit greatest(1, least(coalesce(p_limit, 200), 1000))
    ) x(at, e)), '[]'::jsonb);
end $$;

-- ---------------------------------------------------------------------
-- 3) الإنذار المبكر (المالك)
-- ---------------------------------------------------------------------
-- حركات غريبة في آخر p_days يوماً، لكل حركة أسبابها:
--   old_date      تاريخ الجوال أقدم من وصولها بأكثر من 3 أيام
--   out_of_order  تاريخها أقدم بساعة من حركة سبقتها في تسلسل نفس الجهاز (تاريخ يعاكس التسلسل)
--   big_payment   سداد/خصم/مرتجع أكبر من 5 أضعاف متوسط السدادات الأخرى بالعملة نفسها (90 يوماً، 5 على الأقل)
--   batch         ضمن دفعة من 20 حركة أو أكثر وصلت من جهاز في دقيقة واحدة بعد انقطاع يوم أو أكثر
--   stolen_device من جهاز مُبلَّغ عنه
create or replace function app.security_flags(p_days int default 7) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare st uuid := app.store_id();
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
    )
    select jsonb_agg(jsonb_build_object(
             'id', f.id, 'kind', f.kind, 'amount', f.amount, 'currency', f.currency, 'customer_name', f.customer_name,
             'created_at', f.created_at, 'received_at', f.received_at, 'device_letter', f.device_letter,
             'device_label', f.device_label, 'user_name', f.display_name, 'user_role', f.role, 'reasons', to_jsonb(f.reasons),
             'voided', exists (select 1 from app.transactions v where v.voided_id = f.id))
           order by f.received_at desc)
      from flagged f where cardinality(f.reasons) > 0), '[]'::jsonb);
end $$;

-- سجل النشاط: كل حركة من أجهزة الموظفين في آخر p_days يوماً (الأحدث أولاً)
create or replace function app.activity_log(p_days int default 7, p_limit int default 300) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  return coalesce((
    select jsonb_agg(x.e order by x.at desc) from (
      select t.received_at at, jsonb_build_object(
               'id', t.id, 'kind', t.kind, 'amount', t.amount, 'currency', t.currency, 'customer_name', c.name,
               'created_at', t.created_at, 'received_at', t.received_at, 'void_reason', t.void_reason,
               'user_name', u.display_name, 'device_letter', d.device_letter, 'device_label', d.label) e
        from app.transactions t
        join app.app_users u on u.id = t.created_by and u.role = 'employee'
        join app.customers c on c.id = t.customer_id
        left join app.devices d on d.id = t.device_id
       where t.store_id = app.store_id()
         and t.received_at > now() - make_interval(days => greatest(1, least(coalesce(p_days, 7), 90)))
       order by t.received_at desc
       limit greatest(1, least(coalesce(p_limit, 300), 1000))
    ) x), '[]'::jsonb);
end $$;

revoke execute on function app.mark_stolen(uuid, timestamptz, uuid, text, text), app.report_stolen(uuid, timestamptz),
  app.mark_device_lost(text, uuid, timestamptz), app.admin_store_devices(uuid),
  app.admin_report_stolen(uuid, timestamptz, text), app.admin_unlock(uuid, text), app.admin_transfers(int),
  app.security_flags(int), app.activity_log(int, int)
  from public, anon, authenticated;
grant execute on function app.report_stolen(uuid, timestamptz), app.admin_store_devices(uuid),
  app.admin_report_stolen(uuid, timestamptz, text), app.admin_unlock(uuid, text), app.admin_transfers(int),
  app.security_flags(int), app.activity_log(int, int)
  to authenticated;
