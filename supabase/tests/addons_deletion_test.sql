-- =====================================================================
-- الإضافات المدفوعة، رابط الكشف للمحلية، تاريخ الأرصدة الافتراضي، وطلب حذف الحساب (migration 26)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/addons_deletion_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

\set au '00000000-0000-0000-0000-0000000ad0a1'
\set lu '00000000-0000-0000-0000-0000000ad0a2'
\set adm '00000000-0000-0000-0000-0000000adad1'
\set c1 '00000000-0000-0000-0000-0000000ad0c1'
\set lc '00000000-0000-0000-0000-0000000ad0c9'
\set tok 'AbCdEfGhIjKlMnOpQrStUv'

insert into auth.users (id, instance_id, aud, role, email) values
  (:'au', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'u1.777795901@users.ajil.app'),
  (:'lu', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'u1.777795902@users.ajil.app');
insert into auth.sessions (id, user_id) values ('00000000-0000-0000-0000-0000000ad5a1', :'au');

-- بقالة سحابية (تجربة: 3 فروع، 5 مستخدمين، 5 أجهزة)
select app.create_store('بقالة الإضافات', '777795901', 'سالم', :'au', 'adk-1') as st \gset
select id as ow from app.app_users where store_id = :'st' and user_no = 1 \gset
select id as br from app.branches where store_id = :'st' \gset

-- بقالة محلية (آجِل جوال): جهاز واحد
select app.create_store('بقالة محلية', '777795902', 'هادي', :'lu', 'adk-2') as ls \gset
select id as low from app.app_users where store_id = :'ls' and user_no = 1 \gset
insert into app.subscriptions (store_id, plan_code, starts_at, expires_at, activated_by)
values (:'ls', 'local', now(), now() + interval '1 year', 'test');
insert into app.devices (store_id, device_key, label, device_letter, approved)
values (:'ls', 'adk-2', 'جوال هادي', 'A', true) returning id as ld \gset

-- ---------------------------------------------------------------------
-- 1) تاريخ الأرصدة الافتراضي
-- ---------------------------------------------------------------------
select test.ok((select balance_notice_as_of from app.store_settings where store_id = :'st') = 'today',
               'الافتراضي: اليوم');
select test.login(:'st', :'ow', 'owner');
set role authenticated;
update app.store_settings set balance_notice_as_of = 'month_end' where store_id = :'st';
select test.fails($$update app.store_settings set balance_notice_as_of = 'tomorrow'$$, 'check', 'قيمة غير مسموحة');
reset role;
select test.ok((select balance_notice_as_of from app.store_settings where store_id = :'st') = 'month_end', 'المالك يغيّره');

-- ---------------------------------------------------------------------
-- 2) الإضافات: للمدير فقط، والحدود تزيد
-- ---------------------------------------------------------------------
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select app.my_plan() as p0 \gset
select test.fails($$select app.admin_grant_addon('$$ || :'st' || $$', 'user', 2, 12)$$, 'platform_admin_only', 'المالك لا يمنح نفسه إضافة');
select test.fails($$insert into app.store_addons (store_id, kind, qty, expires_at, granted_by) values ('$$ || :'st' || $$', 'user', 5, now() + interval '1 year', gen_random_uuid())$$,
                  'permission denied', 'لا كتابة مباشرة في الإضافات');
select test.ok(not exists (select 1 from app.addon_prices), 'المالك لا يرى أسعار الإضافات');
reset role;
select test.ok((:'p0'::jsonb -> 'limits' ->> 'users')::int = 5 and (:'p0'::jsonb ->> 'statement_link')::boolean
               and jsonb_array_length(:'p0'::jsonb -> 'addons') = 0, 'قبل الإضافة: 5 مستخدمين ورابط الكشف مشمول');

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select test.ok((select count(*) from app.addon_prices) >= 4, 'المدير يرى الأسعار');
select test.fails($$select app.admin_grant_addon('$$ || :'st' || $$', 'printer', 1, 12)$$, 'addon_invalid', 'نوع غير معروف');
select test.fails($$select app.admin_grant_addon('$$ || :'st' || $$', 'user', 0, 12)$$, 'addon_qty_invalid', 'كمية صفر');
select test.fails($$select app.admin_grant_addon('$$ || :'st' || $$', 'user', 1, 0)$$, 'addon_months_invalid', 'مدة صفر');
select test.fails($$select app.admin_grant_addon('$$ || :'st' || $$', 'statement_link', 1, 12)$$, 'addon_not_needed', 'الرابط مشمول في السحابية');
select test.fails($$select app.admin_grant_addon('$$ || :'ls' || $$', 'device', 1, 12)$$, 'addon_needs_cloud', 'لا أجهزة إضافية للمحلية');
select (app.admin_grant_addon(:'st', 'user', 2, 12, 'إيصال 55', 'دفع نقداً')).id as a1 \gset
select (app.admin_grant_addon(:'st', 'branch', 1, 6)).id as a2 \gset
select (app.admin_grant_addon(:'st', 'device', 3, 12)).id as a3 \gset
select app.admin_store_addons(:'st') as sa \gset
reset role;
select test.ok(jsonb_array_length(:'sa'::jsonb -> 'items') = 3 and (:'sa'::jsonb -> 'limits' ->> 'users')::int = 7,
               'الدعم يرى الإضافات والحد الجديد');
select test.ok((select granted_by from app.store_addons where id = :'a1') = :'adm'::uuid, 'المانح مسجل');

select test.login(:'st', :'ow', 'owner');
set role authenticated;
select app.my_plan() as p1 \gset
select test.ok((select count(*) from app.store_addons) = 3, 'المالك يرى إضافات بقالته');
reset role;
select test.ok((:'p1'::jsonb -> 'limits' ->> 'users')::int = 7 and (:'p1'::jsonb -> 'limits' ->> 'branches')::int = 4
               and (:'p1'::jsonb -> 'limits' ->> 'devices')::int = 8 and jsonb_array_length(:'p1'::jsonb -> 'addons') = 3,
               'الحدود = الباقة + الإضافات');
select test.ok(not (:'p1'::jsonb::text like '%price%'), 'لا أسعار في my_plan');

-- الفروع: 3 + 1 = 4 فروع
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select app.add_branch('فرع 2'); select app.add_branch('فرع 3'); select app.add_branch('فرع 4');
select test.fails($$select app.add_branch('فرع 5')$$, 'plan_branch_limit', 'الحد الخامس يُرفض');
reset role;

-- الإضافة المنتهية لا تُحسب، والملغاة كذلك
update app.store_addons set starts_at = now() - interval '2 years', expires_at = now() - interval '1 day' where id = :'a3';
select test.ok((select devices from app.plan_limits(:'st')) = 5, 'الإضافة المنتهية لا تُحسب');
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select test.fails($$select app.admin_cancel_addon('$$ || :'a1' || $$', '')$$, 'reason_required', 'سبب الإلغاء إلزامي');
select app.admin_cancel_addon(:'a1', 'استرداد المبلغ');
select test.fails($$select app.admin_cancel_addon('$$ || :'a1' || $$', 'مرة ثانية')$$, 'addon_not_found', 'لا إلغاء مرتين');
reset role;
select test.ok((select users from app.plan_limits(:'st')) = 5, 'الإضافة الملغاة لا تُحسب');

-- ---------------------------------------------------------------------
-- 3) رابط الكشف للمحلية: صورة من الجوال
-- ---------------------------------------------------------------------
select test.ok(not app.has_statement_link(:'ls'), 'المحلية بلا رابط كشف قبل الإضافة');
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
select test.fails($$select app.snapshot_put('$$ || :'ld' || $$', '[]'::jsonb)$$, 'addon_required', 'رفع الصورة يحتاج الإضافة');
reset role;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select app.admin_grant_addon(:'ls', 'statement_link', 1, 12);
reset role;
select test.ok(app.has_statement_link(:'ls'), 'بعد الإضافة: رابط الكشف متاح');

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'store_id', :'ls', 'app_user_id', :'low', 'app_role', 'owner')::text, false);
set role authenticated;
select test.fails($$select app.snapshot_put('$$ || :'ld' || $$', '[]'::jsonb)$$, 'permission denied', 'الرفع عبر الدالة الموقّعة فقط');
reset role;

select set_config('request.jwt.claims', '{"role":"service_role"}', false);
select test.fails($$select app.snapshot_put('$$ || :'ld' || $$', '[{"token":"short"}]'::jsonb)$$, 'snapshot_invalid', 'رمز غير صالح');
select test.ok(app.snapshot_put(:'ld', jsonb_build_array(jsonb_build_object(
  'token', :'tok', 'customer_key', :'lc', 'customer_name', 'زبون محلي', 'branch_name', 'الرئيسي',
  'data', jsonb_build_object(
    'balances', jsonb_build_array(jsonb_build_object('currency', 'YER', 'balance', 7000)),
    'transactions', jsonb_build_array(
      jsonb_build_object('date', '2026-10-05T10:00:00Z', 'kind', 'debt', 'amount', 10000, 'currency', 'YER', 'signed', 10000, 'description', 'مواد'),
      jsonb_build_object('date', '2026-11-10T10:00:00Z', 'kind', 'payment', 'amount', 5000, 'currency', 'YER', 'signed', -5000),
      jsonb_build_object('date', '2026-11-20T10:00:00Z', 'kind', 'debt', 'amount', 2000, 'currency', 'YER', 'signed', 2000)),
    'promises', '[]'::jsonb)))) = 1, 'رفع صورة كشف زبون');
reset role;

set role anon;
select app.public_statement(:'tok') as ps \gset
select app.public_statement(:'tok', '2026-11-01T00:00:00Z', '2026-12-01T00:00:00Z') as pp \gset
select test.fails($$select * from app.statement_snapshots$$, 'permission denied', 'anon لا يقرأ الصور مباشرة');
select test.fails($$select app.snapshot_statement('x', null, null)$$, 'permission denied', 'anon يستعمل public_statement فقط');
reset role;
select test.ok((:'ps'::jsonb ->> 'customer_name') = 'زبون محلي' and (:'ps'::jsonb ->> 'snapshot')::boolean
               and (:'ps'::jsonb -> 'balances' -> 0 ->> 'balance')::numeric = 7000
               and jsonb_array_length(:'ps'::jsonb -> 'transactions') = 3, 'الكشف العام من صورة المحلية');
select test.ok((:'pp'::jsonb -> 'balances' -> 0 ->> 'opening')::numeric = 10000
               and (:'pp'::jsonb -> 'balances' -> 0 ->> 'credit')::numeric = 5000
               and (:'pp'::jsonb -> 'balances' -> 0 ->> 'debit')::numeric = 2000
               and (:'pp'::jsonb -> 'balances' -> 0 ->> 'closing')::numeric = 7000
               and (:'pp'::jsonb ->> 'tx_count')::int = 2, 'الصورة: رصيد مُرحَّل لفترة نوفمبر');
select test.ok((select (:'pp'::jsonb -> 'transactions' -> 0 ->> 'balance')::numeric) = 7000, 'الرصيد بعد كل حركة');
select test.ok((select view_count from app.statement_snapshots where token = :'tok') = 2, 'عدّاد المشاهدة');

-- إعادة الرفع بنفس الزبون تستبدل، والإلغاء يوقف الرابط
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
select app.snapshot_put(:'ld', jsonb_build_array(jsonb_build_object(
  'token', :'tok', 'customer_key', :'lc', 'customer_name', 'زبون محلي', 'revoked', true, 'data', '{}'::jsonb)));
reset role;
set role anon;
select test.ok(app.public_statement(:'tok') is null, 'الرابط الملغى لا يفتح');
reset role;
select test.ok((select count(*) from app.statement_snapshots where store_id = :'ls') = 1, 'صورة واحدة لكل زبون');

-- الجهاز الملغى لا يرفع
update app.devices set revoked_at = now() where id = :'ld';
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
select test.fails($$select app.snapshot_put('$$ || :'ld' || $$', '[]'::jsonb)$$, 'device_invalid', 'الجهاز الملغى لا يرفع');
reset role;

-- ---------------------------------------------------------------------
-- 4) طلب حذف الحساب
-- ---------------------------------------------------------------------
insert into app.customers (id, store_id, branch_id, name, phone, default_currency, created_by)
values (:'c1', :'st', :'br', 'أحمد', '777000111', 'YER', :'ow');
insert into app.statement_links (customer_id, store_id, branch_id, token) values (:'c1', :'st', :'br', 'ZZCdEfGhIjKlMnOpQrStUv');

select test.login(:'st', :'ow', 'owner');
set role authenticated;
select (app.request_account_deletion('سأغلق المحل')).id as dr \gset
select test.ok((app.request_account_deletion()).id = :'dr'::uuid, 'طلب واحد قيد المعالجة');
select test.ok((app.my_deletion_request() ->> 'status') = 'pending', 'المالك يرى حالة طلبه');
select app.cancel_account_deletion();
select test.fails($$select app.cancel_account_deletion()$$, 'no_request', 'لا إلغاء بلا طلب');
select (app.request_account_deletion('نهائي')).id as dr2 \gset
reset role;

select test.login(:'st', gen_random_uuid(), 'employee');
set role authenticated;
select test.fails($$select app.request_account_deletion()$$, 'owner_only', 'الموظف لا يطلب الحذف');
reset role;

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select app.admin_deletion_requests() as dl \gset
select test.fails($$select app.admin_process_deletion('$$ || :'dr2' || $$', true, '')$$, 'reason_required', 'ملاحظة التنفيذ إلزامية');
select app.admin_process_deletion(:'dr2', true, 'اتصلنا بالمالك وأكد');
select test.fails($$select app.admin_process_deletion('$$ || :'dr2' || $$', true, 'مرة ثانية')$$, 'no_request', 'لا تنفيذ مرتين');
reset role;
select test.ok((select count(*) from jsonb_array_elements(:'dl'::jsonb) e where e ->> 'status' = 'pending') = 1, 'الدعم يرى الطلبات');
select test.ok((select status = 'deleted' and owner_phone like 'deleted:%' from app.stores where id = :'st'), 'البقالة محذوفة والرقم محرَّر');
select test.ok((select name = 'زبون محذوف' and phone is null and status = 'archived' from app.customers where id = :'c1'), 'بيانات الزبون مُحيت');
select test.ok((select revoked_at is not null from app.statement_links where customer_id = :'c1'), 'روابط الكشف أُلغيت');
select test.ok(not exists (select 1 from auth.sessions where user_id = :'au')
               and (select banned_until > now() and email like 'deleted+%' from auth.users where id = :'au'), 'الدخول مقفل');
select test.ok((select count(*) from app.devices where store_id = :'st' and revoked_at is null) = 0, 'الأجهزة أُلغيت');
set role anon;
select test.ok(app.public_statement('ZZCdEfGhIjKlMnOpQrStUv') is null, 'الكشف العام لا يفتح بعد الحذف');
reset role;

-- الرفض
select test.login(:'ls', :'low', 'owner');
set role authenticated;
select (app.request_account_deletion()).id as dr3 \gset
reset role;
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select app.admin_process_deletion(:'dr3', false, 'لم نتأكد من المالك');
reset role;
select test.ok((select status from app.deletion_requests where id = :'dr3') = 'rejected'
               and (select status from app.stores where id = :'ls') = 'active', 'الرفض لا يحذف شيئاً');

-- ---------------------------------------------------------------------
-- 5) الصلاحيات
-- ---------------------------------------------------------------------
select test.ok(not has_function_privilege('anon', 'app.admin_grant_addon(uuid, text, int, int, text, text)', 'execute')
               and not has_function_privilege('anon', 'app.request_account_deletion(text)', 'execute')
               and not has_function_privilege('anon', 'app.snapshot_put(uuid, jsonb)', 'execute'), 'لا شيء لـ anon');
select test.ok(not has_function_privilege('authenticated', 'app.snapshot_put(uuid, jsonb)', 'execute')
               and not has_function_privilege('authenticated', 'app.addon_qty(uuid, text)', 'execute')
               and not has_function_privilege('authenticated', 'app.cloud_statement(text, timestamptz, timestamptz)', 'execute'),
               'الدوال الداخلية محجوبة');
select test.ok(has_function_privilege('anon', 'app.public_statement(text, timestamptz, timestamptz)', 'execute'), 'الكشف العام لـ anon');

\echo 'addons_deletion_test: كل الاختبارات نجحت'
