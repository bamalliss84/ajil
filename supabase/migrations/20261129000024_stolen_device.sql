-- =====================================================================
-- الجوال المسروق أو المفقود (docs/DECISIONS.md §9ب)
-- السحابية: المالك يبلّغ عن جهاز من «الأجهزة» مع «متى فقدته؟»:
--   - يُوقف الجهاز ويُحفظ آخر device_seq استُلم منه، وتُسجَّل خروج كل جلسات البقالة عدا جلسة المبلِّغ
--   - الحجر: ما يرفعه بعدها يُحفظ في quarantined_transactions ولا يغيّر رصيداً، والمالك يقبل أو يرفض
--   - الحركات التي وصلت منه بعد «وقت الفقد» تُعرض، و«إلغاء الكل» قيد عكسي بسبب «جهاز مسروق» (القاعدة 2)
--   - قفل 24 ساعة على التغييرات الذاتية (النقل الذاتي واعتماد الأجهزة)، وما عبر الدعم (الأذونات) يمر
-- المحلية: عند النقل من «استعادة بقالتي» يُسأل «متى فقدت الجوال القديم؟» ← الجهاز القديم مسروق،
--   والنسخ بعد وقت الفقد تُعلَّم، وقفل 24 ساعة على النقل الذاتي
-- =====================================================================

alter table app.devices
  add column stolen_at  timestamptz,      -- وقت الإبلاغ (من الخادم)
  add column lost_at    timestamptz,      -- «متى فقدته؟» كما قاله المالك
  add column stolen_seq bigint;           -- آخر device_seq استُلم قبل الإبلاغ

alter table app.stores add column locked_until timestamptz;

create table app.quarantined_transactions (
  id           uuid primary key,                                 -- معرّف الحركة من الجوال
  store_id     uuid not null references app.stores(id),
  branch_id    uuid references app.branches(id),
  device_id    uuid not null references app.devices(id),
  device_seq   bigint,
  payload      jsonb not null,                                   -- الصف كما رُفع
  pushed_by    uuid references app.app_users(id),
  received_at  timestamptz not null default now(),
  decision     text check (decision in ('accepted', 'rejected')),
  decided_by   uuid references app.app_users(id),
  decided_at   timestamptz,
  error        text                                              -- سبب تعذّر القبول
);
create index on app.quarantined_transactions (store_id, device_id, received_at);
alter table app.quarantined_transactions enable row level security;
create policy quarantine_owner on app.quarantined_transactions for select to authenticated
  using (store_id = app.store_id() and app.user_role() = 'owner');
grant select on app.quarantined_transactions to authenticated;

-- ---------------------------------------------------------------------
-- القفل
-- ---------------------------------------------------------------------
create or replace function app.assert_unlocked(p_store uuid) returns void
language plpgsql stable security definer set search_path = app, public as $$
declare u timestamptz;
begin
  select locked_until into u from app.stores where id = p_store;
  if u is not null and u > now() then
    raise exception 'account_locked: الحساب مقفل 24 ساعة بعد الإبلاغ عن جوال مسروق (حتى % بتوقيت غرينتش) — للتغيير الآن تواصل مع الدعم',
      to_char(u at time zone 'UTC', 'YYYY-MM-DD HH24:MI');
  end if;
end $$;

create or replace function app.lock_store(p_store uuid) returns timestamptz
language sql security definer set search_path = app, public as $$
  update app.stores set locked_until = greatest(coalesce(locked_until, now()), now() + interval '24 hours')
   where id = p_store returning locked_until
$$;

-- ---------------------------------------------------------------------
-- الإبلاغ (السحابية، المالك)
-- ---------------------------------------------------------------------
create or replace function app.report_stolen(p_device uuid, p_lost_at timestamptz default null) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  d    app.devices;
  lost timestamptz := least(coalesce(p_lost_at, now()), now());
  lk   timestamptz;
  n    int;
  sess uuid := nullif(app.claims() ->> 'session_id', '')::uuid;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  select * into d from app.devices where id = p_device and store_id = app.store_id() for update;
  if d.id is null then raise exception 'device_not_found: الجهاز غير موجود'; end if;
  if lost < now() - interval '90 days' then raise exception 'lost_at_invalid: وقت الفقد قديم جداً'; end if;

  update app.devices set
    revoked_at = coalesce(revoked_at, now()),
    stolen_at  = coalesce(stolen_at, now()),
    lost_at    = lost,
    stolen_seq = coalesce(stolen_seq, (select max(device_seq) from app.transactions where device_id = p_device))
   where id = p_device returning * into d;
  lk := app.lock_store(d.store_id);

  -- كل جلسات البقالة عدا جلسة المبلِّغ: من على الجوال المسروق يحتاج كلمة المرور من جديد
  delete from auth.sessions s
   where s.user_id in (select auth_user_id from app.app_users where store_id = d.store_id and auth_user_id is not null)
     and s.id is distinct from sess;
  get diagnostics n = row_count;

  return jsonb_build_object('device_id', d.id, 'lost_at', d.lost_at, 'stolen_seq', d.stolen_seq,
    'locked_until', lk, 'signed_out', n,
    'after_loss', (select count(*) from app.transactions t
                    where t.device_id = d.id and t.received_at > d.lost_at and t.kind <> 'void'
                      and not exists (select 1 from app.transactions v where v.voided_id = t.id)));
end $$;

-- ---------------------------------------------------------------------
-- البوابة والحجر
-- ---------------------------------------------------------------------
-- الجهاز المسروق يمر من التوقيع (ليُحجز ما يرفعه)، والملغى العادي لا
create or replace function app.gateway_device_key(p_device uuid, p_nonce text) returns text
language plpgsql security definer set search_path = app, public as $$
declare
  k text;
begin
  select public_key into k from app.devices
   where id = p_device and store_id = app.store_id() and approved and (revoked_at is null or stolen_at is not null);
  if k is null then raise exception 'device_invalid: الجهاز غير معتمد أو ملغى'; end if;
  insert into app.device_nonces (device_id, nonce) values (p_device, p_nonce);
  delete from app.device_nonces where device_id = p_device and at < now() - interval '1 day';
  return k;
exception when unique_violation then
  raise exception 'replay_detected: طلب مكرر';
end $$;

create or replace function app.device_is_stolen(p_device uuid) returns boolean
language sql stable security definer set search_path = app, public as $$
  select exists (select 1 from app.devices where id = p_device and store_id = app.store_id() and stolen_at is not null)
$$;

create or replace function app.quarantine_push(p_device uuid, r jsonb) returns text
language plpgsql security definer set search_path = app, public as $$
begin
  if not app.via_gateway() or not app.device_is_stolen(p_device) then
    raise exception 'device_invalid: الجهاز غير معتمد أو ملغى';
  end if;
  insert into app.quarantined_transactions (id, store_id, branch_id, device_id, device_seq, payload, pushed_by)
  values ((r ->> 'id')::uuid, app.store_id(),
          (select b.id from app.branches b where b.id = (r ->> 'branch_id')::uuid and b.store_id = app.store_id()),
          p_device, (r ->> 'device_seq')::bigint, r, app.app_user_id())
  on conflict (id) do nothing;
  return 'quarantined';
end $$;

create or replace function app.push_transactions(p_device uuid, p_rows jsonb)
returns table (id uuid, status text, server_seq bigint, error text)
language plpgsql security invoker set search_path = app, public as $$
declare
  r      jsonb;
  tx     app.transactions;
  stolen boolean := app.device_is_stolen(p_device);
begin
  for r in select * from jsonb_array_elements(p_rows) loop
    select * into tx from app.transactions t where t.id = (r->>'id')::uuid;
    if tx.id is not null then
      id := tx.id; status := 'duplicate'; server_seq := tx.server_seq; error := null;
      return next; continue;
    end if;
    -- جهاز مُبلَّغ عنه: لا شيء يدخل الدفتر تلقائياً
    if stolen then
      id := (r->>'id')::uuid; status := app.quarantine_push(p_device, r); server_seq := null; error := null;
      return next; continue;
    end if;
    begin
      insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency,
        signed_amount, fx_paid_amount, fx_paid_currency, fx_rate, voided_id, void_reason,
        description, invoice_no, due_date, created_by, device_id, device_seq, created_at)
      values ((r->>'id')::uuid, app.store_id(), (r->>'branch_id')::uuid, (r->>'customer_id')::uuid,
        r->>'kind', (r->>'amount')::numeric, r->>'currency', 0,
        (r->>'fx_paid_amount')::numeric, r->>'fx_paid_currency', (r->>'fx_rate')::numeric,
        (r->>'voided_id')::uuid, r->>'void_reason', r->>'description', r->>'invoice_no',
        (r->>'due_date')::date, app.app_user_id(), p_device, (r->>'device_seq')::bigint,
        coalesce((r->>'created_at')::timestamptz, now()))
      returning * into tx;
      id := tx.id; status := 'accepted'; server_seq := tx.server_seq; error := null;
    exception when others then
      id := (r->>'id')::uuid; status := 'rejected'; server_seq := null; error := sqlerrm;
    end;
    return next;
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- المراجعة (المالك)
-- ---------------------------------------------------------------------
create or replace function app.stolen_review(p_device uuid) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare d app.devices;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  select * into d from app.devices where id = p_device and store_id = app.store_id() and stolen_at is not null;
  if d.id is null then raise exception 'device_not_found: الجهاز غير مُبلَّغ عنه'; end if;
  return jsonb_build_object(
    'device', jsonb_build_object('id', d.id, 'label', d.label, 'letter', d.device_letter,
                                 'lost_at', d.lost_at, 'stolen_at', d.stolen_at, 'stolen_seq', d.stolen_seq),
    'quarantined', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', q.id, 'kind', q.payload ->> 'kind', 'amount', q.payload ->> 'amount',
               'currency', q.payload ->> 'currency', 'customer_name', c.name,
               'created_at', q.payload ->> 'created_at', 'received_at', q.received_at,
               'device_seq', q.device_seq, 'decision', q.decision, 'error', q.error)
             order by q.device_seq nulls last, q.received_at)
        from app.quarantined_transactions q
        left join app.customers c on c.id = (q.payload ->> 'customer_id')::uuid and c.store_id = q.store_id
       where q.device_id = d.id), '[]'::jsonb),
    'after_loss', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', t.id, 'kind', t.kind, 'amount', t.amount, 'currency', t.currency, 'customer_name', c.name,
               'created_at', t.created_at, 'received_at', t.received_at, 'device_seq', t.device_seq)
             order by t.server_seq)
        from app.transactions t join app.customers c on c.id = t.customer_id
       where t.device_id = d.id and t.received_at > d.lost_at and t.kind <> 'void'
         and not exists (select 1 from app.transactions v where v.voided_id = t.id)
         and not exists (select 1 from app.quarantined_transactions q where q.id = t.id)), '[]'::jsonb));
end $$;

-- قبول (تدخل الدفتر كما رُفعت) أو رفض (تبقى للتدقيق). المعلّقة فقط.
create or replace function app.quarantine_decide(p_ids uuid[], p_accept boolean) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  q  app.quarantined_transactions;
  r  jsonb;
  ok int := 0;
  no int := 0;
  bad int := 0;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  for q in select * from app.quarantined_transactions
            where id = any (p_ids) and store_id = app.store_id() and decision is null
            order by device_seq nulls last, received_at loop
    if not p_accept then
      update app.quarantined_transactions set decision = 'rejected', decided_by = app.app_user_id(),
             decided_at = now(), error = null where id = q.id;
      no := no + 1; continue;
    end if;
    r := q.payload;
    begin
      insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency,
        signed_amount, fx_paid_amount, fx_paid_currency, fx_rate, voided_id, void_reason,
        description, invoice_no, due_date, created_by, device_id, device_seq, created_at)
      values (q.id, q.store_id, q.branch_id, (r->>'customer_id')::uuid,
        r->>'kind', (r->>'amount')::numeric, r->>'currency', 0,
        (r->>'fx_paid_amount')::numeric, r->>'fx_paid_currency', (r->>'fx_rate')::numeric,
        (r->>'voided_id')::uuid, r->>'void_reason', r->>'description', r->>'invoice_no',
        (r->>'due_date')::date, coalesce(q.pushed_by, app.app_user_id()), q.device_id, q.device_seq,
        coalesce((r->>'created_at')::timestamptz, q.received_at));
      update app.quarantined_transactions set decision = 'accepted', decided_by = app.app_user_id(),
             decided_at = now(), error = null where id = q.id;
      ok := ok + 1;
    exception when others then
      update app.quarantined_transactions set error = sqlerrm where id = q.id;
      bad := bad + 1;
    end;
  end loop;
  return jsonb_build_object('accepted', ok, 'rejected', no, 'failed', bad);
end $$;

-- زر سريع: قبول ما كُتب قبل وقت الفقد ورفض ما بعده (تاريخ الجوال — قد يُزوَّر، فالمراجعة أولاً)
create or replace function app.quarantine_split(p_device uuid) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  d  app.devices;
  a  jsonb;
  b  jsonb;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  select * into d from app.devices where id = p_device and store_id = app.store_id() and stolen_at is not null;
  if d.id is null then raise exception 'device_not_found: الجهاز غير مُبلَّغ عنه'; end if;
  a := app.quarantine_decide(array(
         select id from app.quarantined_transactions where device_id = d.id and decision is null
            and coalesce((payload ->> 'created_at')::timestamptz, received_at) < d.lost_at), true);
  b := app.quarantine_decide(array(
         select id from app.quarantined_transactions where device_id = d.id and decision is null and error is null
            and coalesce((payload ->> 'created_at')::timestamptz, received_at) >= d.lost_at), false);
  return jsonb_build_object('accepted', (a ->> 'accepted')::int, 'rejected', (b ->> 'rejected')::int,
                            'failed', (a ->> 'failed')::int);
end $$;

-- «إلغاء الكل»: قيد عكسي لكل حركة وصلت من الجهاز بعد وقت الفقد (لا UPDATE ولا DELETE)
create or replace function app.void_after_loss(p_device uuid) returns int
language plpgsql security definer set search_path = app, public as $$
declare
  d app.devices;
  t app.transactions;
  n int := 0;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only: للمالك فقط'; end if;
  select * into d from app.devices where id = p_device and store_id = app.store_id() and stolen_at is not null;
  if d.id is null then raise exception 'device_not_found: الجهاز غير مُبلَّغ عنه'; end if;
  for t in select * from app.transactions x
            where x.device_id = d.id and x.received_at > d.lost_at and x.kind <> 'void'
              and not exists (select 1 from app.transactions v where v.voided_id = x.id)
              and not exists (select 1 from app.quarantined_transactions q where q.id = x.id)  -- قبله المالك من الحجر
            order by x.server_seq loop
    insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount,
      voided_id, void_reason, created_by, created_at)
    values (gen_random_uuid(), t.store_id, t.branch_id, t.customer_id, 'void', t.amount, t.currency, 0,
      t.id, 'جهاز مسروق', app.app_user_id(), now());
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------------
-- القفل على التغييرات الذاتية
-- ---------------------------------------------------------------------
create or replace function app.set_device_state(p_device uuid, p_approve boolean, p_revoke boolean)
returns app.devices
language plpgsql security definer set search_path = app, public as $$
declare d app.devices;
begin
  if app.user_role() is distinct from 'owner' then raise exception 'owner_only'; end if;
  if p_approve then perform app.assert_unlocked(app.store_id()); end if;
  update app.devices set
    approved   = case when p_approve then true else approved end,
    revoked_at = case when p_revoke then now() else revoked_at end
  where id = p_device and store_id = app.store_id()
  returning * into d;
  if d.id is null then raise exception 'device_not_found'; end if;
  return d;
end $$;

create or replace function app.local_transfer(
  p_token text, p_store uuid, p_device uuid, p_device_key text, p_public_key text)
returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  ph    text := app.restore_phone(p_token);
  st    app.stores;
  cur   app.subscriptions;
  old   app.devices;
  pm    app.transfer_permits;
  n     int;
begin
  perform app.service_only();
  if p_device is null or coalesce(p_device_key, '') = '' or coalesce(p_public_key, '') = '' then
    raise exception 'device_key_required: مفتاح الجهاز مطلوب';
  end if;
  select * into st from app.stores where id = p_store for update;
  if st.id is null or st.owner_phone <> ph then
    raise exception 'transfer_not_found: لا يوجد اشتراك لهذه البقالة بهذا الرقم';
  end if;
  if st.status <> 'active' then raise exception 'store_suspended: البقالة موقوفة — تواصل مع الدعم'; end if;
  cur := app.current_subscription(p_store);
  if cur.plan_code is null or cur.plan_code = 'trial' then
    raise exception 'transfer_not_found: لا يوجد اشتراك لهذه البقالة بهذا الرقم';
  end if;
  if exists (select 1 from app.plans where code = cur.plan_code and is_cloud) then
    raise exception 'transfer_cloud: هذه بقالة سحابية — ادخل برقم البقالة وكلمة المرور من شاشة الدخول';
  end if;

  select * into old from app.devices where id = p_device;
  if old.id is not null then
    if old.store_id = p_store and old.public_key = p_public_key and old.revoked_at is null then
      return app.license_info(p_device);
    end if;
    raise exception 'device_invalid: معرّف الجهاز مستخدم';
  end if;
  if exists (select 1 from app.devices where device_key = p_device_key and revoked_at is null) then
    raise exception 'device_bound_elsewhere: هذا الجوال مسجل لبقالة أخرى';
  end if;
  pm := app.active_permit(p_store);
  if pm.id is null then
    perform app.assert_unlocked(p_store);   -- بعد بلاغ سرقة: النقل الذاتي مقفل 24 ساعة
    if app.transfers_left(p_store) <= 0 then
      raise exception 'transfer_limit: استخدمت نقلتين هذه السنة — للنقل مرة أخرى تواصل مع الوكيل أو الدعم';
    end if;
  end if;

  select * into old from app.devices
   where store_id = p_store and revoked_at is null order by created_at desc limit 1;
  update app.devices set revoked_at = now() where store_id = p_store and revoked_at is null;

  select count(*) into n from app.devices where store_id = p_store;
  insert into app.devices (id, store_id, device_key, public_key, label, device_letter, approved)
  values (p_device, p_store, p_device_key, p_public_key, 'جوال المالك',
          case when n < 26 then chr(65 + n) else 'D' || n end, true);

  update app.backup_owners set device_key = p_device_key, public_key = p_public_key, rebound_at = now()
   where store_id = p_store;

  if pm.id is not null then
    update app.transfer_permits set used_at = now(), used_device = p_device where id = pm.id;
  end if;
  insert into app.device_transfers (store_id, from_device, to_device, via, phone, permit_id)
  values (p_store, old.id, p_device, case when pm.id is null then 'self' else 'support' end, ph, pm.id);
  return app.license_info(p_device);
end $$;

-- المحلية: بعد النقل، الجوال السابق مفقود أو مسروق (local-transfer مع lost_at). إعادة الاستدعاء آمنة.
create or replace function app.mark_device_lost(p_token text, p_store uuid, p_lost_at timestamptz) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  ph   text := app.restore_phone(p_token);
  prev uuid;
  lost timestamptz := least(coalesce(p_lost_at, now()), now());
begin
  perform app.service_only();
  if not exists (select 1 from app.stores where id = p_store and owner_phone = ph) then
    raise exception 'transfer_not_found: لا يوجد اشتراك لهذه البقالة بهذا الرقم';
  end if;
  select from_device into prev from app.device_transfers
   where store_id = p_store order by at desc limit 1;
  if prev is null then return jsonb_build_object('marked', false); end if;
  update app.devices set stolen_at = coalesce(stolen_at, now()), lost_at = lost,
         revoked_at = coalesce(revoked_at, now())
   where id = prev;
  return jsonb_build_object('marked', true, 'device_id', prev, 'lost_at', lost, 'locked_until', app.lock_store(p_store));
end $$;

-- قائمة الاسترجاع: + after_loss لكل نسخة رُفعت بعد وقت فقد مُبلَّغ عنه
create or replace function app.restore_list(p_token text) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare ph text := app.restore_phone(p_token);
begin
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'store_id', o.store_id,
             'store_name', o.store_name,
             'backup_key', o.backup_key,
             'licensed', s.id is not null,
             'transfers_left', case when s.id is null then null else app.transfers_left(o.store_id) end,
             'permit', case when s.id is null then null else (
                 select jsonb_build_object('skip_password', p.skip_password, 'expires_at', p.expires_at)
                   from app.active_permit(o.store_id) p where p.id is not null) end,
             'locked_until', case when s.locked_until > now() then s.locked_until end,
             'backups', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'created_at', b.created_at,
                                                                      'meta', b.meta, 'size', b.size,
                                                                      'after_loss', b.created_at > lo.lost_at)
                                                   order by b.created_at desc)
                                    from app.backups b where b.store_id = o.store_id), '[]'::jsonb))
           order by (select max(created_at) from app.backups b where b.store_id = o.store_id) desc nulls last)
      from app.backup_owners o
      left join app.stores s on s.id = o.store_id and s.owner_phone = ph
      left join lateral (select max(d.lost_at) lost_at from app.devices d
                          where d.store_id = o.store_id and d.stolen_at is not null) lo on true
     where o.phone = ph), '[]'::jsonb);
end $$;

-- سجل لوحة الإدارة: + بلاغات السرقة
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
               'locked_until', s.locked_until,
               'quarantined', (select count(*) from app.quarantined_transactions q
                                where q.device_id = d.id and q.decision is null))
        from app.devices d join app.stores s on s.id = d.store_id
       where d.stolen_at is not null
      order by 1 desc limit greatest(1, least(coalesce(p_limit, 200), 1000))
    ) x(at, e)), '[]'::jsonb);
end $$;

revoke execute on function app.assert_unlocked(uuid), app.lock_store(uuid), app.report_stolen(uuid, timestamptz),
  app.gateway_device_key(uuid, text), app.device_is_stolen(uuid), app.quarantine_push(uuid, jsonb),
  app.push_transactions(uuid, jsonb), app.stolen_review(uuid), app.quarantine_decide(uuid[], boolean),
  app.quarantine_split(uuid), app.void_after_loss(uuid), app.set_device_state(uuid, boolean, boolean),
  app.local_transfer(text, uuid, uuid, text, text), app.mark_device_lost(text, uuid, timestamptz),
  app.restore_list(text), app.admin_transfers(int)
  from public, anon, authenticated;
-- المالك والبوابة (الدوال تتحقق من الدور والبقالة داخلياً)
grant execute on function app.report_stolen(uuid, timestamptz), app.gateway_device_key(uuid, text),
  app.device_is_stolen(uuid), app.quarantine_push(uuid, jsonb), app.push_transactions(uuid, jsonb),
  app.stolen_review(uuid), app.quarantine_decide(uuid[], boolean), app.quarantine_split(uuid),
  app.void_after_loss(uuid), app.set_device_state(uuid, boolean, boolean), app.admin_transfers(int)
  to authenticated;
