-- =====================================================================
-- الترقية من «آجِل جوال» إلى سحابية من التطبيق (migration 27)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/cloud_upgrade_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

select replace(c, '-', '') as local_code from app.generate_codes('local', 12, 1, 'وكيل') c \gset
select replace(c, '-', '') as local_code2 from app.generate_codes('local', 12, 1, 'وكيل') c \gset
select replace(c, '-', '') as cloud_code from app.generate_codes('cloud', 12, 1, 'وكيل') c \gset
select replace(c, '-', '') as cloud_code2 from app.generate_codes('business', 12, 1, 'وكيل') c \gset

\set st '00000000-0000-0000-0000-0000000c0001'
\set br '00000000-0000-0000-0000-0000000c0002'
\set ow '00000000-0000-0000-0000-0000000c0003'
\set dv '00000000-0000-0000-0000-0000000c0004'
\set au '00000000-0000-0000-0000-0000000c0005'
\set eu '00000000-0000-0000-0000-0000000c0006'
\set c1 '00000000-0000-0000-0000-0000000c00c1'

insert into auth.users (id, instance_id, aud, role, email) values
  (:'au', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'u1.777733001@users.ajil.app'),
  (:'eu', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'u2.777733001@users.ajil.app');

-- بقالة «آجِل جوال» مفعّلة (مسجّلة بمعرّفات الجوال)
select app.claim_local_store(:'st', :'br', :'ow', :'dv', 'بقالة الترقية', '777733001', 'ناصر', 'YER',
  :'au', 'dev-CU1', 'pk-CU1', :'local_code') as info \gset
select test.ok((:'info'::jsonb ->> 'plan_code') = 'local', 'البداية: الباقة المحلية');
-- الشراء كان قبل يوم (الاختبار كله في معاملة واحدة: now() ثابت)
update app.subscriptions set starts_at = starts_at - interval '1 day', created_at = created_at - interval '1 day'
 where store_id = :'st';

-- ---------------------------------------------------------------------
-- 1) لا ترقية قبل الباقة السحابية
-- ---------------------------------------------------------------------
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select test.fails($$select app.start_cloud_upgrade()$$, 'not_cloud_yet', 'الباقة ما زالت محلية: لا ترقية');
reset role;
select test.ok(not exists (select 1 from app.cloud_upgrades where store_id = :'st'), 'لا سجل ترقية بعد');

-- كود سحابة من المالك بعد الدخول (redeem_code) ← تسري فوراً
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select (app.redeem_code(:'cloud_code')).plan_code as redeemed \gset
select app.start_cloud_upgrade() as up \gset
select app.start_cloud_upgrade() as up2 \gset
reset role;
select test.ok(:'redeemed' = 'cloud', 'كود السحابة فُعّل للبقالة المحلية');
select test.ok((:'up'::jsonb ->> 'plan_code') = 'cloud' and (:'up'::jsonb ->> 'plan_name') is not null
               and (:'up'::jsonb ->> 'expires_at')::timestamptz > now() + interval '360 days', 'الترقية ترجع الباقة والانتهاء');
select test.ok((:'up'::jsonb ->> 'upgraded_at') = (:'up2'::jsonb ->> 'upgraded_at'), 'الإعادة ترجع نفس وقت الترقية');
select test.ok((select from_plan = 'local' and via = 'app' and upgraded_by = :'ow'::uuid
                  from app.cloud_upgrades where store_id = :'st'), 'سجل الترقية: من المحلية عبر التطبيق');
select test.ok((select count(*) = 1 from app.cloud_upgrades where store_id = :'st'), 'سجل واحد لكل بقالة');

-- الجهاز نفسه يُعاد في الجلسة السحابية (بمفتاحه)
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select (app.register_device_v2('dev-CU1', 'pk-CU1', 'جوال ناصر')).id as same_dev \gset
select test.ok(:'same_dev' = :'dv', 'تسجيل الجهاز يعيد جهاز البقالة المحلية نفسه');
select count(*) from app.cloud_upgrades;
select test.ok((select count(*) = 1 from app.cloud_upgrades), 'المالك يرى سجل ترقية بقالته');

-- رفع الدفتر المحلي: زبون + 25 حركة بتواريخ قديمة دفعة واحدة
insert into app.customers (id, store_id, branch_id, name, default_currency, created_by)
values (:'c1', :'st', :'br', 'زبون محلي', 'YER', :'ow');
select count(*) from app.push_transactions(:'dv', (
  select jsonb_agg(jsonb_build_object('id', ('00000000-0000-0000-0000-0000000c1' || lpad(g::text, 3, '0'))::uuid,
         'branch_id', :'br', 'customer_id', :'c1', 'kind', case when g % 5 = 0 then 'payment' else 'debt' end,
         'amount', 100 * g, 'currency', 'YER', 'device_seq', g,
         'created_at', (now() - make_interval(days => 60 - g))::text))
    from generate_series(1, 25) g));
reset role;
select test.ok((select count(*) = 25 from app.transactions where store_id = :'st'), 'الحركات المحلية كلها قُبلت');
select test.ok((select balance = (select sum(case when g % 5 = 0 then -100 * g else 100 * g end) from generate_series(1, 25) g)
                  from app.customer_balances where customer_id = :'c1' and currency = 'YER'), 'الرصيد يحسبه الخادم من الحركات');

-- موظف بعد الترقية يكتب بتاريخ قبلها: يبقى تنبيهاً
insert into app.app_users (store_id, user_no, auth_user_id, display_name, role)
values (:'st', 2, :'eu', 'الموظف علي', 'employee') returning id as emp \gset
insert into app.user_branches (user_id, branch_id) values (:'emp', :'br');
select test.login(:'st', :'emp', 'employee');
set role authenticated;
select (app.register_device_v2('dev-CU2', 'pk-CU2', 'جوال علي')).id as d2 \gset
reset role;
update app.devices set approved = true where id = :'d2';
select test.login(:'st', :'emp', 'employee');
set role authenticated;
select count(*) from app.push_transactions(:'d2', jsonb_build_array(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000c2001', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'debt', 'amount', 70, 'currency', 'YER', 'device_seq', 1,
                     'created_at', (now() - interval '20 days')::text)));
select test.fails($$select app.start_cloud_upgrade()$$, 'owner_only', 'الترقية للمالك فقط');
reset role;

select test.login(:'st', :'ow', 'owner');
set role authenticated;
select app.security_flags(7) as fl \gset
reset role;
select test.ok(not exists (select 1 from jsonb_array_elements(:'fl'::jsonb) e
                            where (e ->> 'id') like '00000000-0000-0000-0000-0000000c1%'),
  'الدفتر المحلي المرفوع لا يظهر في تنبيهات الأمان (تاريخ قديم/دفعة)');
select test.ok((select e -> 'reasons' ? 'old_date' from jsonb_array_elements(:'fl'::jsonb) e
                 where (e ->> 'id') = '00000000-0000-0000-0000-0000000c2001'),
  'حركة الموظف بتاريخ قبل الترقية تبقى تنبيهاً');

-- ---------------------------------------------------------------------
-- 2) بقالة سحابية أصلاً لا تستخدم الترقية (ولا الاستثناء من التنبيهات)
-- ---------------------------------------------------------------------
insert into auth.users (id, instance_id, aud, role, email) values
  ('00000000-0000-0000-0000-0000000c0105', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
   'u1.777733002@users.ajil.app');
select app.create_store('بقالة سحابية', '777733002', 'سعيد', '00000000-0000-0000-0000-0000000c0105', 'dev-CU9') as cst \gset
select id as cow from app.app_users where store_id = :'cst' and user_no = 1 \gset
select test.login(:'cst', :'cow', 'owner');
set role authenticated;
select test.fails($$select app.start_cloud_upgrade()$$, 'not_local_store', 'البقالة السحابية أصلاً: لا ترقية');
reset role;

-- ---------------------------------------------------------------------
-- 3) من التجربة مباشرة إلى سحابية (local-activate بكود سحابة)
-- ---------------------------------------------------------------------
reset role;
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
select test.fails($$select app.claim_phone_store(gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  'بقالة ت', '777733003', 'مراد', 'YER', gen_random_uuid(), 'dev-CU3', 'pk', '$$ || :'local_code2' || $$', true)$$,
  'code_not_cloud', 'كود المحلية لا يرقّي لسحابية');
select test.ok((select redeemed_at is null from app.activation_codes where code = :'local_code2'), 'الكود المحلي لم يُستهلك');
select test.fails($$select app.claim_local_store(gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  'بقالة ت', '777733003', 'مراد', 'YER', gen_random_uuid(), 'dev-CU3', 'pk', '$$ || :'cloud_code2' || $$')$$,
  'code_not_local', 'الشراء المحلي ما زال يرفض كود السحابة');

\set ts '00000000-0000-0000-0000-0000000c0201'
select app.claim_phone_store(:'ts', '00000000-0000-0000-0000-0000000c0202', '00000000-0000-0000-0000-0000000c0203',
  '00000000-0000-0000-0000-0000000c0204', 'بقالة التجربة', '777733003', 'مراد', 'YER', null,
  'dev-CU3', 'pk-CU3', :'cloud_code2', true) as tinfo \gset
select test.ok((:'tinfo'::jsonb ->> 'plan_code') = 'business' and (:'tinfo'::jsonb ->> 'is_cloud')::boolean,
  'التجربة سُجّلت بالباقة السحابية مباشرة');
select test.ok((select from_plan = 'trial' and via = 'activate' from app.cloud_upgrades where store_id = :'ts'),
  'سجل الترقية: من التجربة عبر التفعيل');
select test.ok(exists (select 1 from app.devices where id = '00000000-0000-0000-0000-0000000c0204'
                         and store_id = :'ts' and approved and public_key = 'pk-CU3'), 'جهاز الجوال معتمد بمفتاحه');
select set_config('request.jwt.claims', '', false);

-- المالك بعد الدخول: الترقية تنجح (سجلها موجود)
select test.login(:'ts', '00000000-0000-0000-0000-0000000c0203', 'owner');
set role authenticated;
select app.start_cloud_upgrade() ->> 'plan_code' as tplan \gset
reset role;
select test.ok(:'tplan' = 'business', 'الترقية بعد التسجيل السحابي من التجربة');

-- ---------------------------------------------------------------------
-- 4) الصلاحيات
-- ---------------------------------------------------------------------
select test.ok(not has_function_privilege('anon', 'app.start_cloud_upgrade()', 'execute'), 'anon لا ينفّذ الترقية');
select test.ok(has_function_privilege('authenticated', 'app.start_cloud_upgrade()', 'execute'), 'المستخدم المسجّل ينفّذ الترقية');
select test.ok(not has_function_privilege('authenticated',
  'app.claim_phone_store(uuid, uuid, uuid, uuid, text, text, text, text, uuid, text, text, text, boolean)', 'execute'),
  'التسجيل من الجوال لمفتاح الخدمة فقط');
select test.ok(not has_function_privilege('authenticated', 'app.take_phone_code(text, uuid, boolean)', 'execute'),
  'استهلاك الكود لمفتاح الخدمة فقط');
select test.ok(not has_function_privilege('anon', 'app.security_flags(int)', 'execute'), 'anon لا يقرأ التنبيهات');

select set_config('request.jwt.claims', '', false);
