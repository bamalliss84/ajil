-- =====================================================================
-- استعادة كلمة مرور المالك بإذن الدعم (docs/DECISIONS.md §9ب)
-- كانت reset-password (وضع المالك) تغيّر كلمة المرور بالتحقق عبر واتساب وحده، فسارق معه الشريحة
-- وواتساب يستولي على البقالة. القاعدة: تغيير كلمة المرور = واتساب + كلمة المرور، ومن نسيها يمر عبر الدعم.
-- الآن: مدير المنصة يعطي «إذن استعادة كلمة المرور» لمرة واحدة بعد التأكد من صاحب البقالة،
-- وصاحب البقالة يكمل من «نسيت كلمة المرور» بالتحقق عبر واتساب. الإذن يُستهلك ويُسجَّل.
-- نفس جدول أذونات النقل (migration 22) بعمود kind.
-- =====================================================================

alter table app.transfer_permits
  add column kind text not null default 'transfer' check (kind in ('transfer', 'password'));

-- إذن النقل الساري فقط (إذن كلمة المرور لا يسمح بالنقل)
create or replace function app.active_permit(p_store uuid) returns app.transfer_permits
language sql stable security definer set search_path = app, public as $$
  select * from app.transfer_permits
   where store_id = p_store and kind = 'transfer' and used_at is null and revoked_at is null and expires_at > now()
   order by created_at desc limit 1
$$;

-- الإذن الجديد يلغي السابق من نفس النوع فقط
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
  update app.transfer_permits set revoked_at = now()
   where store_id = p_store and kind = 'transfer' and used_at is null and revoked_at is null;
  insert into app.transfer_permits (store_id, kind, reason, skip_password, granted_by, expires_at)
  values (p_store, 'transfer', trim(p_reason), coalesce(p_skip_password, false), auth.uid(),
          now() + make_interval(hours => p_hours))
  returning * into p;
  return jsonb_build_object('id', p.id, 'expires_at', p.expires_at, 'skip_password', p.skip_password);
end $$;

-- إذن استعادة كلمة المرور: لأي بقالة على الخادم (سحابية أو محلية)
create or replace function app.admin_grant_password_reset(p_store uuid, p_reason text, p_hours int default 48)
returns jsonb
language plpgsql security definer set search_path = app, public as $$
declare p app.transfer_permits;
begin
  if not app.is_platform_admin() then raise exception 'platform_admin_only: لمدير المنصة فقط'; end if;
  if not exists (select 1 from app.stores where id = p_store) then raise exception 'store_not_found: البقالة غير موجودة'; end if;
  if length(trim(coalesce(p_reason, ''))) < 3 then raise exception 'reason_required: اكتب سبب السماح'; end if;
  if p_hours is null or p_hours < 1 or p_hours > 168 then raise exception 'permit_hours: المدة من ساعة إلى 7 أيام'; end if;
  update app.transfer_permits set revoked_at = now()
   where store_id = p_store and kind = 'password' and used_at is null and revoked_at is null;
  insert into app.transfer_permits (store_id, kind, reason, granted_by, expires_at)
  values (p_store, 'password', trim(p_reason), auth.uid(), now() + make_interval(hours => p_hours))
  returning * into p;
  return jsonb_build_object('id', p.id, 'expires_at', p.expires_at);
end $$;

-- reset-password (مفتاح الخدمة): للبقالة بهذا الرقم إذن ساري؟ يُفحص قبل استهلاك التحقق عبر واتساب
create or replace function app.password_permit_check(p_phone text) returns void
language plpgsql stable security definer set search_path = app, public as $$
begin
  perform app.service_only();
  if not exists (select 1 from app.stores where owner_phone = p_phone) then
    raise exception 'phone_unknown: لا توجد بقالة بهذا الرقم';
  end if;
  if not exists (select 1 from app.transfer_permits p join app.stores s on s.id = p.store_id
                  where s.owner_phone = p_phone and p.kind = 'password'
                    and p.used_at is null and p.revoked_at is null and p.expires_at > now()) then
    raise exception 'reset_needs_support: لحماية بقالتك، استعادة كلمة المرور تحتاج موافقة الدعم — تواصل مع الوكيل أو الدعم ثم ارجع هنا';
  end if;
end $$;

-- بعد التحقق عبر واتساب: يستهلك الإذن ويرجع auth_user_id للمالك
create or replace function app.password_permit_use(p_phone text) returns uuid
language plpgsql security definer set search_path = app, public as $$
declare
  pm app.transfer_permits;
  au uuid;
begin
  perform app.service_only();
  select p.* into pm from app.transfer_permits p join app.stores s on s.id = p.store_id
   where s.owner_phone = p_phone and p.kind = 'password'
     and p.used_at is null and p.revoked_at is null and p.expires_at > now()
   order by p.created_at desc limit 1 for update of p;
  if pm.id is null then
    raise exception 'reset_needs_support: لحماية بقالتك، استعادة كلمة المرور تحتاج موافقة الدعم — تواصل مع الوكيل أو الدعم ثم ارجع هنا';
  end if;
  select auth_user_id into au from app.app_users where store_id = pm.store_id and role = 'owner';
  if au is null then raise exception 'owner_missing: حساب المالك غير موجود — تواصل مع الدعم'; end if;
  update app.transfer_permits set used_at = now() where id = pm.id;
  return au;
end $$;

-- السجل: + نوع الإذن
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
      order by 1 desc limit greatest(1, least(coalesce(p_limit, 200), 1000))
    ) x(at, e)), '[]'::jsonb);
end $$;

revoke execute on function app.active_permit(uuid), app.admin_grant_transfer(uuid, text, boolean, int),
  app.admin_grant_password_reset(uuid, text, int), app.password_permit_check(text), app.password_permit_use(text),
  app.admin_transfers(int)
  from public, anon, authenticated;
grant execute on function app.admin_grant_transfer(uuid, text, boolean, int),
  app.admin_grant_password_reset(uuid, text, int), app.admin_transfers(int)
  to authenticated;
