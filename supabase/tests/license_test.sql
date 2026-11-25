-- =====================================================================
-- ترخيص الباقة المحلية: الشراء بمعرّفات الجوال، التجديد، الإيقاف (migration 18)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/license_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

-- أكواد: محلية لسنة، محلية لسنة ثانية (تجديد)، سحابية
select substr(c, 1, 4) || substr(c, 6, 4) || substr(c, 11, 4) as code1
  from app.generate_codes('local', 12, 1, 'وكيل المكلا') c \gset
select substr(c, 1, 4) || substr(c, 6, 4) || substr(c, 11, 4) as code2
  from app.generate_codes('local', 12, 1, 'وكيل المكلا') c \gset
select c as cloud_code from app.generate_codes('cloud', 12, 1, null) c \gset

\set st '00000000-0000-0000-0000-000000088001'
\set br '00000000-0000-0000-0000-000000088002'
\set ow '00000000-0000-0000-0000-000000088003'
\set dv '00000000-0000-0000-0000-000000088004'

-- ---------------------------------------------------------------------
-- 1) الشراء
-- ---------------------------------------------------------------------
select test.fails($$select app.claim_local_store('00000000-0000-0000-0000-000000088101', '00000000-0000-0000-0000-000000088102',
  '00000000-0000-0000-0000-000000088103', '00000000-0000-0000-0000-000000088104', 'بقالة س', '777780009', 'سالم', 'YER',
  '00000000-0000-0000-0000-000000088105', 'dev-LC9', 'pk9', '$$ || :'cloud_code' || $$')$$,
  'code_not_local', 'كود السحابة لا يفعّل الباقة المحلية');
select test.ok(not exists (select 1 from app.stores where id = '00000000-0000-0000-0000-000000088101'),
  'فشل التفعيل لا يترك بقالة ناقصة');

select test.fails($$select app.claim_local_store('00000000-0000-0000-0000-000000088101', '00000000-0000-0000-0000-000000088102',
  '00000000-0000-0000-0000-000000088103', '00000000-0000-0000-0000-000000088104', 'بقالة س', '777780009', 'سالم', 'YER',
  '00000000-0000-0000-0000-000000088105', 'dev-LC9', 'pk9', 'AAAABBBBCCCC')$$,
  'code_invalid', 'كود غير موجود');

select app.claim_local_store(:'st', :'br', :'ow', :'dv', 'بقالة الترخيص', '777780001', 'خالد', 'SAR',
  '00000000-0000-0000-0000-000000088005', 'dev-LC1', 'pk-LC1', :'code1') as info \gset

select test.ok((select id from app.stores where id = :'st' and owner_phone = '777780001') is not null,
  'البقالة سُجلت بمعرّف الجوال نفسه');
select test.ok((select default_currency = 'SAR' and enabled_currencies @> array['SAR', 'YER']
                  from app.stores where id = :'st'), 'العملة والعملات المفعّلة');
select test.ok(exists (select 1 from app.branches where id = :'br' and store_id = :'st' and code = 'B1'),
  'الفرع بمعرّف الجوال');
select test.ok(exists (select 1 from app.app_users where id = :'ow' and store_id = :'st' and user_no = 1 and role = 'owner'),
  'المالك بمعرّف الجوال');
select test.ok(exists (select 1 from app.devices where id = :'dv' and store_id = :'st' and approved
                         and public_key = 'pk-LC1' and device_letter = 'A'), 'الجهاز معتمد بمفتاحه العام');
select test.ok((:'info'::jsonb ->> 'plan_code') = 'local' and not (:'info'::jsonb ->> 'is_cloud')::boolean
               and not (:'info'::jsonb ->> 'revoked')::boolean, 'الترخيص: الباقة المحلية، غير موقوف');
select test.ok((:'info'::jsonb ->> 'expires_at')::timestamptz between now() + interval '364 days' and now() + interval '367 days',
  'الانتهاء بعد سنة من الشراء');
select test.ok((select redeemed_store = :'st'::uuid from app.activation_codes where code = :'code1'), 'الكود صار مستخدماً');
select test.ok(not exists (select 1 from app.subscriptions where store_id = :'st' and plan_code = 'trial'),
  'لا تجربة على الخادم (التجربة كانت على الجوال)');

-- التكرار
select test.fails($$select app.claim_local_store('$$ || :'st' || $$', gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  'بقالة', '777780002', 'خالد', 'YER', gen_random_uuid(), 'dev-LC2', 'pk', '$$ || :'code2' || $$')$$,
  'store_exists', 'نفس معرّف البقالة لا يُسجل مرتين');
select test.fails($$select app.claim_local_store(gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  'بقالة', '777780001', 'خالد', 'YER', gen_random_uuid(), 'dev-LC2', 'pk', '$$ || :'code2' || $$')$$,
  'phone_taken', 'الرقم مسجل لبقالة أخرى');
select test.fails($$select app.claim_local_store(gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  'بقالة', '777780003', 'خالد', 'YER', gen_random_uuid(), 'dev-LC1', 'pk', '$$ || :'code2' || $$')$$,
  'device_bound_elsewhere', 'الجهاز مسجل لبقالة أخرى');
select test.fails($$select app.claim_local_store(gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid(),
  'بقالة', '777780003', 'خالد', 'YER', gen_random_uuid(), 'dev-LC3', 'pk', '$$ || :'code1' || $$')$$,
  'code_used', 'الكود لا يُستخدم مرتين');
select test.ok((select redeemed_at is null from app.activation_codes where code = :'code2'),
  'الكود الثاني لم يُستهلك في المحاولات الفاشلة');

-- ---------------------------------------------------------------------
-- 2) التحقق الدوري والتجديد
-- ---------------------------------------------------------------------
select test.ok((app.license_check(:'dv', 'n-1') ->> 'store_id')::uuid = :'st', 'التحقق يرجع حالة الجهاز');
select test.fails($$select app.license_check('$$ || :'dv' || $$', 'n-1')$$, 'replay_detected', 'نفس الـ nonce مرفوض');
select test.fails($$select app.license_check(gen_random_uuid(), 'n-2')$$, 'device_invalid', 'جهاز غير مسجل');

select test.fails($$select app.local_renew('$$ || :'dv' || $$', '$$ || :'cloud_code' || $$')$$, 'code_not_local',
  'التجديد بكود سحابي مرفوض');
select (app.local_renew(:'dv', :'code2') ->> 'expires_at')::timestamptz as renewed \gset
select test.ok(:'renewed'::timestamptz between now() + interval '729 days' and now() + interval '733 days',
  'التجديد يبدأ من نهاية السنة الحالية');

select app.license_issued(:'dv', 'renew');
select test.ok((select count(*) = 1 and max(expires_at) = :'renewed'::timestamptz
                  from app.licenses where device_id = :'dv'), 'سجل التراخيص');

-- ---------------------------------------------------------------------
-- 3) الإيقاف والحدود
-- ---------------------------------------------------------------------
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select test.fails($$select app.register_device('dev-LC-web', 'متصفح')$$, 'plan_device_limit',
  'الباقة المحلية: لا جهاز ثانٍ (ولا صفحة ويب)');
select test.fails($$select app.license_info('$$ || :'dv' || $$')$$, 'permission denied', 'المستخدم لا يقرأ معلومات الترخيص');
reset role;
select set_config('request.jwt.claims', '', false);

update app.devices set revoked_at = now() where id = :'dv';
select test.ok((app.license_check(:'dv', 'n-3') ->> 'revoked')::boolean, 'الجهاز الملغى: الترخيص موقوف');
select test.fails($$select app.local_renew('$$ || :'dv' || $$', 'X')$$, 'device_invalid', 'الجهاز الملغى لا يجدد');

select test.ok(not has_function_privilege('anon', 'app.claim_local_store(uuid, uuid, uuid, uuid, text, text, text, text, uuid, text, text, text)', 'execute')
           and not has_function_privilege('authenticated', 'app.license_check(uuid, text)', 'execute')
           and not has_function_privilege('authenticated', 'app.local_renew(uuid, text)', 'execute')
           and not has_function_privilege('anon', 'app.license_info(uuid)', 'execute'),
  'دوال الترخيص لمفتاح الخدمة فقط');
