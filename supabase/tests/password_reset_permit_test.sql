-- =====================================================================
-- استعادة كلمة مرور المالك بإذن الدعم (migration 23، DECISIONS §9ب)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/password_reset_permit_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

\set adm '00000000-0000-0000-0000-0000000ddad1'

select app.create_store('بقالة الاستعادة', '777795001', 'نادر', '00000000-0000-0000-0000-0000000dd0a1', 'rdk-1') as st \gset
select test.ok(app.create_store('بقالة أخرى', '777795002', 'سالم', '00000000-0000-0000-0000-0000000dd0a2', 'rdk-2') is not null,
  'بقالة ثانية');

-- بلا إذن: لا استعادة (واتساب وحده لا يكفي)
select test.fails($$select app.password_permit_check('777795001')$$, 'reset_needs_support', 'بلا إذن من الدعم مرفوضة');
select test.fails($$select app.password_permit_use('777795001')$$, 'reset_needs_support', 'لا استهلاك بلا إذن');
select test.fails($$select app.password_permit_check('777795999')$$, 'phone_unknown', 'رقم غير مسجل');

-- الإذن من مدير المنصة فقط
select test.login(:'st', (select id from app.app_users where store_id = :'st' and role = 'owner'), 'owner');
set role authenticated;
select test.fails($$select app.admin_grant_password_reset('$$ || :'st' || $$', 'نسيت')$$,
  'platform_admin_only', 'المالك لا يعطي نفسه إذناً');
reset role;

select set_config('request.jwt.claims',
  jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select test.fails($$select app.admin_grant_password_reset('$$ || :'st' || $$', '')$$, 'reason_required', 'السبب إلزامي');
select test.fails($$select app.admin_grant_password_reset('$$ || :'st' || $$', 'سبب', 0)$$, 'permit_hours', 'المدة من ساعة');
select app.admin_grant_password_reset(:'st', 'نسي كلمة المرور — تأكد الوكيل منه') as p1 \gset
select app.admin_grant_password_reset(:'st', 'نسي كلمة المرور — تأكدنا بالبطاقة', 24) as p2 \gset
select app.admin_transfers() as log \gset
reset role;
select set_config('request.jwt.claims', '', false);

select test.ok((select count(*) from app.transfer_permits where store_id = :'st' and kind = 'password' and revoked_at is null) = 1,
  'إذن واحد ساري: الجديد ألغى السابق');
select test.ok((select e ->> 'purpose' from jsonb_array_elements(:'log'::jsonb) e
                 where (e ->> 'id')::bigint = (:'p2'::jsonb ->> 'id')::bigint) = 'password', 'السجل يُظهر نوع الإذن');
select test.ok(app.active_permit(:'st') is null or (app.active_permit(:'st')).id is null,
  'إذن كلمة المرور لا يسمح بالنقل');

-- الاستخدام
select app.password_permit_check('777795001');
select test.fails($$select app.password_permit_check('777795002')$$, 'reset_needs_support', 'الإذن لبقالته فقط');
select test.ok(app.password_permit_use('777795001') =
               (select auth_user_id from app.app_users where store_id = :'st' and role = 'owner'), 'يرجع حساب المالك');
select test.ok((select used_at is not null from app.transfer_permits where id = (:'p2'::jsonb ->> 'id')::bigint), 'الإذن استُخدم');
select test.fails($$select app.password_permit_use('777795001')$$, 'reset_needs_support', 'الإذن لمرة واحدة');

-- منتهٍ لا يعمل
insert into app.transfer_permits (store_id, kind, reason, granted_by, expires_at)
values (:'st', 'password', 'منتهٍ', :'adm', now() - interval '1 minute');
select test.fails($$select app.password_permit_check('777795001')$$, 'reset_needs_support', 'الإذن المنتهي لا يعمل');

-- الصلاحيات
select test.ok(not has_function_privilege('authenticated', 'app.password_permit_use(text)', 'execute')
           and not has_function_privilege('anon', 'app.password_permit_check(text)', 'execute'), 'الاستهلاك لمفتاح الخدمة فقط');
select test.ok(not has_function_privilege('anon', 'app.admin_grant_password_reset(uuid, text, int)', 'execute'), 'الإذن ليس لـ anon');
