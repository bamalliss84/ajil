-- =====================================================================
-- نقل اشتراك الباقة المحلية لجوال آخر (docs/DECISIONS.md §6)
-- خراب، ضياع، جوال جديد، فورمات. يتم من «استعادة بقالتي» على الجوال الجديد:
--   1) تحقق عبر واتساب (جلسة الاسترجاع restore_sessions)  2) كلمة مرور البقالة (تتحقق منها الدالة local-transfer)
--   3) هنا: يُوقف الجهاز القديم ويُسجَّل الجديد لبقية مدة الاشتراك نفسها، ويصير صاحب رفع النسخ
--   4) الترخيص الجديد يوقّعه local-transfer.
-- نقلتان في السنة تلقائياً (365 يوماً متحركة)؛ ما زاد عبر الدعم أو الوكيل (via = 'support').
-- الجوال القديم: عند اتصاله يرجع له license_info بـ revoked ← «قراءة فقط» بلا حذف (موجود في migration 18).
-- =====================================================================

create table app.device_transfers (
  id           bigint generated always as identity primary key,
  store_id     uuid not null references app.stores(id),
  from_device  uuid references app.devices(id),
  to_device    uuid not null references app.devices(id),
  via          text not null default 'self' check (via in ('self', 'support')),
  phone        text not null,
  at           timestamptz not null default now()
);
create index on app.device_transfers (store_id, at desc);
alter table app.device_transfers enable row level security;
-- كل عملية نقل تظهر في لوحة الإدارة
create policy device_transfers_admin on app.device_transfers for select to authenticated using (app.is_platform_admin());
grant select on app.device_transfers to authenticated;

-- سبب صدور الترخيص يشمل النقل
alter table app.licenses drop constraint licenses_reason_check;
alter table app.licenses add constraint licenses_reason_check
  check (reason in ('activate', 'refresh', 'renew', 'transfer'));

create or replace function app.transfer_limit() returns int language sql immutable as $$ select 2 $$;

-- النقلات الذاتية المتبقية هذه السنة
create or replace function app.transfers_left(p_store uuid) returns int
language sql stable security definer set search_path = app, public as $$
  select greatest(app.transfer_limit() - (
    select count(*)::int from app.device_transfers
     where store_id = p_store and via = 'self' and at > now() - interval '365 days'), 0)
$$;

-- النقل: بعد التحقق عبر واتساب (p_token) وكلمة المرور (في الدالة). يرجع license_info للجهاز الجديد.
create or replace function app.local_transfer(
  p_token text, p_store uuid, p_device uuid, p_device_key text, p_public_key text)
returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare
  ph    text := app.restore_phone(p_token);
  st    app.stores;
  cur   app.subscriptions;
  old   app.devices;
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
  if app.transfers_left(p_store) <= 0 then
    raise exception 'transfer_limit: استخدمت نقلتين هذه السنة — للنقل مرة أخرى تواصل مع الوكيل أو الدعم';
  end if;

  select * into old from app.devices
   where store_id = p_store and revoked_at is null order by created_at desc limit 1;
  update app.devices set revoked_at = now() where store_id = p_store and revoked_at is null;

  select count(*) into n from app.devices where store_id = p_store;
  insert into app.devices (id, store_id, device_key, public_key, label, device_letter, approved)
  values (p_device, p_store, p_device_key, p_public_key, 'جوال المالك',
          case when n < 26 then chr(65 + n) else 'D' || n end, true);

  -- الجوال الجديد يرفع النسخ (والقديم يُرفض)
  update app.backup_owners set device_key = p_device_key, public_key = p_public_key, rebound_at = now()
   where store_id = p_store;

  insert into app.device_transfers (store_id, from_device, to_device, via, phone)
  values (p_store, old.id, p_device, 'self', ph);
  return app.license_info(p_device);
end $$;

-- قائمة الاسترجاع: هل للبقالة اشتراك (يحتاج نقلاً بكلمة المرور) وكم نقلة متبقية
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
             'backups', coalesce((select jsonb_agg(jsonb_build_object('id', b.id, 'created_at', b.created_at,
                                                                      'meta', b.meta, 'size', b.size)
                                                   order by b.created_at desc)
                                    from app.backups b where b.store_id = o.store_id), '[]'::jsonb))
           order by (select max(created_at) from app.backups b where b.store_id = o.store_id) desc nulls last)
      from app.backup_owners o
      left join app.stores s on s.id = o.store_id and s.owner_phone = ph
     where o.phone = ph), '[]'::jsonb);
end $$;

-- بقالة مفعّلة لا تُسترجع بلا نقل: إعادة الربط وحدها للتجربة فقط
create or replace function app.restore_rebind(p_token text, p_store uuid, p_device_key text, p_public_key text)
returns void
language plpgsql security definer set search_path = app, public as $$
declare ph text := app.restore_phone(p_token);
begin
  if exists (select 1 from app.stores where id = p_store) then
    raise exception 'transfer_required: هذه البقالة مشتركة — النقل يحتاج كلمة مرور البقالة';
  end if;
  update app.backup_owners set device_key = p_device_key, public_key = p_public_key, rebound_at = now()
   where store_id = p_store and phone = ph;
  if not found then raise exception 'backup_not_found: لا توجد نسخ لهذه البقالة بهذا الرقم'; end if;
end $$;

revoke execute on function app.transfer_limit(), app.transfers_left(uuid),
  app.local_transfer(text, uuid, uuid, text, text), app.restore_list(text),
  app.restore_rebind(text, uuid, text, text)
  from public, anon, authenticated;
