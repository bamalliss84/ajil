-- =====================================================================
-- النقل عبر الدعم (docs/DECISIONS.md §6): باب احتياطي حين لا يكفي النقل الذاتي
--   1) استُخدمت النقلتان هذه السنة        ← «إذن نقل» يتجاوز الحد
--   2) نسي كلمة مرور البقالة              ← إذن نقل بلا كلمة المرور، وتُختار كلمة جديدة عند النقل
--   3) فقد رقمه أو واتساب                 ← الدعم يغيّر رقم البقالة (الدالة admin-change-phone) ثم نقل عادي
-- الدعم لا ينقل الاشتراك إلى جوال بنفسه (لا يملك الجوال الجديد ولا مفتاحه): يعطي إذناً لمرة واحدة،
-- وصاحب البقالة يكمل من جواله عبر «استعادة بقالتي» (واتساب على رقم البقالة يبقى شرطاً دائماً).
-- كل إذن وكل تغيير رقم مسجّل: من أعطاه ولماذا. النقل بإذن يُسجَّل via = 'support' ولا يُحسب من النقلتين.
-- =====================================================================

create table app.transfer_permits (
  id             bigint generated always as identity primary key,
  store_id       uuid not null references app.stores(id),
  reason         text not null check (length(trim(reason)) >= 3),
  skip_password  boolean not null default false,
  granted_by     uuid not null,                       -- auth.users.id لمدير المنصة
  created_at     timestamptz not null default now(),
  expires_at     timestamptz not null,
  used_at        timestamptz,
  used_device    uuid references app.devices(id),
  revoked_at     timestamptz
);
create index on app.transfer_permits (store_id, created_at desc);
alter table app.transfer_permits enable row level security;
create policy transfer_permits_admin on app.transfer_permits for select to authenticated using (app.is_platform_admin());
grant select on app.transfer_permits to authenticated;

create table app.store_phone_changes (
  id          bigint generated always as identity primary key,
  store_id    uuid not null references app.stores(id),
  old_phone   text not null,
  new_phone   text not null,
  reason      text not null,
  changed_by  uuid not null,
  at          timestamptz not null default now()
);
alter table app.store_phone_changes enable row level security;
create policy store_phone_changes_admin on app.store_phone_changes for select to authenticated using (app.is_platform_admin());
grant select on app.store_phone_changes to authenticated;

-- من أعطى إذن النقل (يظهر في السجل)
alter table app.device_transfers add column permit_id bigint references app.transfer_permits(id);

-- الإذن الساري للبقالة (لم يُستخدم، لم يُلغَ، لم ينتهِ)
create or replace function app.active_permit(p_store uuid) returns app.transfer_permits
language sql stable security definer set search_path = app, public as $$
  select * from app.transfer_permits
   where store_id = p_store and used_at is null and revoked_at is null and expires_at > now()
   order by created_at desc limit 1
$$;

-- الباقة المحلية المشتراة فقط (لا تجربة ولا سحابية)
create or replace function app.assert_local_paid(p_store uuid) returns void
language plpgsql stable security definer set search_path = app, public as $$
declare cur app.subscriptions := app.current_subscription(p_store);
begin
  if not exists (select 1 from app.stores where id = p_store) then
    raise exception 'store_not_found: البقالة غير موجودة';
  end if;
  if cur.plan_code is null or cur.plan_code = 'trial' then
    raise exception 'transfer_not_found: لا يوجد اشتراك لهذه البقالة';
  end if;
  if exists (select 1 from app.plans where code = cur.plan_code and is_cloud) then
    raise exception 'transfer_cloud: البقالة سحابية — تدخل من أي جهاز بكلمة المرور، لا تحتاج نقلاً';
  end if;
end $$;

-- ---------------------------------------------------------------------
-- لوحة الإدارة
-- ---------------------------------------------------------------------
create or replace function app.admin_grant_transfer(
  p_store uuid, p_reason text, p_skip_password boolean default false, p_hours int default 48)
returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare p app.transfer_permits;
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'reason_required: اكتب سبب السماح بالنقل'; end if;
  if p_hours is null or p_hours < 1 or p_hours > 168 then raise exception 'permit_hours: المدة من ساعة إلى 7 أيام'; end if;
  perform app.assert_local_paid(p_store);
  -- إذن واحد ساري: الجديد يُلغي السابق
  update app.transfer_permits set revoked_at = now()
   where store_id = p_store and used_at is null and revoked_at is null;
  insert into app.transfer_permits (store_id, reason, skip_password, granted_by, expires_at)
  values (p_store, trim(p_reason), coalesce(p_skip_password, false), auth.uid(), now() + make_interval(hours => p_hours))
  returning * into p;
  return jsonb_build_object('id', p.id, 'expires_at', p.expires_at, 'skip_password', p.skip_password);
end $$;

create or replace function app.admin_revoke_transfer_permit(p_id bigint) returns void
language plpgsql security definer set search_path = app, public as $$
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  update app.transfer_permits set revoked_at = now() where id = p_id and used_at is null and revoked_at is null;
end $$;

-- سجل النقل والأذونات وتغييرات الرقم (الأحدث أولاً)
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
               'kind', 'permit', 'at', p.created_at, 'id', p.id, 'store_id', p.store_id, 'store_name', s.name,
               'phone', s.owner_phone, 'reason', p.reason, 'skip_password', p.skip_password, 'expires_at', p.expires_at,
               'state', case when p.used_at is not null then 'used' when p.revoked_at is not null then 'revoked'
                             when p.expires_at <= now() then 'expired' else 'active' end)
        from app.transfer_permits p join app.stores s on s.id = p.store_id
      union all
      select c.at, jsonb_build_object(
               'kind', 'phone', 'at', c.at, 'store_id', c.store_id, 'store_name', s.name,
               'phone', c.new_phone, 'old_phone', c.old_phone, 'reason', c.reason)
        from app.store_phone_changes c join app.stores s on s.id = c.store_id
      order by 1 desc limit greatest(1, least(coalesce(p_limit, 200), 1000))
    ) x(at, e)), '[]'::jsonb);
end $$;

-- تغيير رقم البقالة (فقد الرقم أو واتساب). تستدعيها الدالة admin-change-phone بتوكن المدير،
-- ثم تحدّث بريد الدخول المشتق لكل مستخدم: u{user_no}.{الرقم الجديد}@users.ajil.app
-- إعادة الاستدعاء بنفس الرقم الجديد آمنة (ترجع المستخدمين فقط) ليكمل تحديث البريد إن انقطع.
create or replace function app.admin_change_phone(p_store uuid, p_new_phone text, p_reason text) returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  st app.stores;
  ph text := regexp_replace(coalesce(p_new_phone, ''), '\D', '', 'g');
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  select * into st from app.stores where id = p_store for update;
  if st.id is null then raise exception 'store_not_found: البقالة غير موجودة'; end if;
  if length(ph) < 6 or length(ph) > 15 then raise exception 'phone_invalid: رقم الجوال غير صحيح'; end if;
  if st.owner_phone <> ph then
    if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'reason_required: اكتب سبب تغيير الرقم'; end if;
    if exists (select 1 from app.stores where owner_phone = ph) then
      raise exception 'phone_taken: هذا الرقم مسجل لبقالة أخرى';
    end if;
    update app.stores set owner_phone = ph where id = p_store;
    -- النسخ الاحتياطية تُسترجع بالرقم الجديد
    update app.backup_owners set phone = ph where store_id = p_store;
    insert into app.store_phone_changes (store_id, old_phone, new_phone, reason, changed_by)
    values (p_store, st.owner_phone, ph, trim(p_reason), auth.uid());
  end if;
  return jsonb_build_object('phone', ph, 'users', coalesce((
    select jsonb_agg(jsonb_build_object('auth_user_id', u.auth_user_id, 'user_no', u.user_no))
      from app.app_users u where u.store_id = p_store and u.auth_user_id is not null), '[]'::jsonb));
end $$;

-- ---------------------------------------------------------------------
-- النقل: الإذن يتجاوز الحد، ويُسجَّل نقلاً عبر الدعم
-- ---------------------------------------------------------------------
-- يحتاجها local-transfer قبل التحقق من كلمة المرور
create or replace function app.transfer_permit_for(p_token text, p_store uuid) returns jsonb
language plpgsql stable security definer set search_path = app, public as $$
declare
  ph text := app.restore_phone(p_token);
  p app.transfer_permits;
begin
  perform app.service_only();
  if not exists (select 1 from app.stores where id = p_store and owner_phone = ph) then return null; end if;
  p := app.active_permit(p_store);
  if p.id is null then return null; end if;
  return jsonb_build_object('id', p.id, 'skip_password', p.skip_password, 'expires_at', p.expires_at);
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

  -- نفس الجهاز ومفتاحه (إعادة المحاولة بعد انقطاع): لا نقلة جديدة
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
  if pm.id is null and app.transfers_left(p_store) <= 0 then
    raise exception 'transfer_limit: استخدمت نقلتين هذه السنة — للنقل مرة أخرى تواصل مع الوكيل أو الدعم';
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

-- قائمة الاسترجاع: + إذن النقل الساري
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
             'backups', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'created_at', b.created_at,
                                                                      'meta', b.meta, 'size', b.size)
                                                   order by b.created_at desc)
                                    from app.backups b where b.store_id = o.store_id), '[]'::jsonb))
           order by (select max(created_at) from app.backups b where b.store_id = o.store_id) desc nulls last)
      from app.backup_owners o
      left join app.stores s on s.id = o.store_id and s.owner_phone = ph
     where o.phone = ph), '[]'::jsonb);
end $$;

revoke execute on function app.active_permit(uuid), app.assert_local_paid(uuid),
  app.admin_grant_transfer(uuid, text, boolean, int), app.admin_revoke_transfer_permit(bigint),
  app.admin_transfers(int), app.admin_change_phone(uuid, text, text),
  app.transfer_permit_for(text, uuid), app.local_transfer(text, uuid, uuid, text, text), app.restore_list(text)
  from public, anon, authenticated;
-- لوحة الإدارة (تتحقق من platform_admin داخلياً)
grant execute on function app.admin_grant_transfer(uuid, text, boolean, int), app.admin_revoke_transfer_permit(bigint),
  app.admin_transfers(int), app.admin_change_phone(uuid, text, text)
  to authenticated;
