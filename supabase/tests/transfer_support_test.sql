-- =====================================================================
-- النقل عبر الدعم: إذن النقل وتغيير رقم البقالة (migration 22)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/transfer_support_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

\set st '00000000-0000-0000-0000-0000000cc001'
\set br '00000000-0000-0000-0000-0000000cc002'
\set ow '00000000-0000-0000-0000-0000000cc003'
\set d1 '00000000-0000-0000-0000-0000000cc011'
\set d2 '00000000-0000-0000-0000-0000000cc012'
\set d3 '00000000-0000-0000-0000-0000000cc013'
\set d4 '00000000-0000-0000-0000-0000000cc014'
\set d5 '00000000-0000-0000-0000-0000000cc015'
\set adm '00000000-0000-0000-0000-0000000ccad1'
\set key 'q2C7c3uY0Kq8w1bq4Q9Yw2x9mJ5p0r7t3v6y8z1A2B4='

select substr(c, 1, 4) || substr(c, 6, 4) || substr(c, 11, 4) as code1
  from app.generate_codes('local', 12, 1, 'وكيل') c \gset
select app.claim_local_store(:'st', :'br', :'ow', :'d1', 'بقالة الدعم', '777794001', 'هادي', 'YER',
  '00000000-0000-0000-0000-0000000cc005', 'sdk-1', 'spk-1', :'code1') \gset
select app.backup_register(:'st', '777794001', 'بقالة الدعم', 'sdk-1', 'spk-1', :'key');
select app.restore_open('777794001') as tok \gset

-- استُخدمت النقلتان
select app.local_transfer(:'tok', :'st', :'d2', 'sdk-2', 'spk-2') \gset
select app.local_transfer(:'tok', :'st', :'d3', 'sdk-3', 'spk-3') \gset
select test.ok(app.transfers_left(:'st') = 0, 'استُخدمت النقلتان');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'st' || $$', '$$ || :'d4' || $$', 'sdk-4', 'spk-4')$$,
  'transfer_limit', 'الثالثة بلا إذن مرفوضة');
select test.ok(app.transfer_permit_for(:'tok', :'st') is null, 'لا إذن بعد');

-- ---------------------------------------------------------------------
-- 1) الإذن من لوحة الإدارة فقط
-- ---------------------------------------------------------------------
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select test.fails($$select app.admin_grant_transfer('$$ || :'st' || $$', 'جوال خرب')$$,
  'platform_admin_only', 'المالك لا يعطي نفسه إذناً');
select test.fails($$select app.admin_transfers()$$, 'platform_admin_only', 'المالك لا يرى سجل النقل');
reset role;

select set_config('request.jwt.claims',
  jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select test.fails($$select app.admin_grant_transfer('$$ || :'st' || $$', '')$$, 'reason_required', 'السبب إلزامي');
select test.fails($$select app.admin_grant_transfer('$$ || :'st' || $$', 'سبب', false, 500)$$, 'permit_hours', 'المدة حتى 7 أيام');
select app.admin_grant_transfer(:'st', 'جوال ثالث خرب — تأكد الوكيل منه') as p1 \gset
select app.admin_grant_transfer(:'st', 'نسي كلمة المرور — تأكدنا بالبطاقة', true, 24) as p2 \gset
reset role;
select set_config('request.jwt.claims', '', false);

select test.ok((select count(*) from app.transfer_permits where store_id = :'st' and revoked_at is null) = 1,
  'إذن واحد ساري: الجديد ألغى السابق');
select test.ok((select granted_by from app.transfer_permits where id = (:'p2'::jsonb ->> 'id')::bigint) = :'adm',
  'الإذن يسجّل من أعطاه');

-- سحابية/تجربة لا تحتاج إذناً
select app.create_store('بقالة سحابية', '777794002', 'سعيد', '00000000-0000-0000-0000-0000000cc0a1', 'sdk-cl') as cl \gset
insert into app.subscriptions (store_id, plan_code, starts_at, expires_at, activated_by)
values (:'cl', 'cloud', now(), now() + interval '1 year', 'test');
select set_config('request.jwt.claims',
  jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
select test.fails($$select app.admin_grant_transfer('$$ || :'cl' || $$', 'سبب ما')$$, 'transfer_cloud', 'السحابية لا تحتاج إذن نقل');
select set_config('request.jwt.claims', '', false);

-- ---------------------------------------------------------------------
-- 2) الإذن في قائمة الاسترجاع وفي local-transfer
-- ---------------------------------------------------------------------
select app.restore_list(:'tok') as lst \gset
select test.ok((:'lst'::jsonb -> 0 -> 'permit' ->> 'skip_password')::boolean, 'القائمة تُظهر الإذن (بلا كلمة مرور)');
select test.ok((app.transfer_permit_for(:'tok', :'st') ->> 'skip_password')::boolean, 'local-transfer يعرف الإذن');
select app.restore_open('777794002') as cl_tok \gset
select test.ok(app.transfer_permit_for(:'cl_tok', :'st') is null, 'رقم آخر لا يرى إذن البقالة');

select app.local_transfer(:'tok', :'st', :'d4', 'sdk-4', 'spk-4') as info \gset
select test.ok((:'info'::jsonb ->> 'device_id')::uuid = :'d4', 'النقل بالإذن رغم استنفاد النقلتين');
select test.ok((select via = 'support' and permit_id = (:'p2'::jsonb ->> 'id')::bigint
                  from app.device_transfers where to_device = :'d4'), 'مسجّل نقلاً عبر الدعم مع الإذن');
select test.ok((select used_at is not null and used_device = :'d4' from app.transfer_permits
                 where id = (:'p2'::jsonb ->> 'id')::bigint), 'الإذن استُخدم');
select test.ok(app.transfers_left(:'st') = 0, 'نقل الدعم لا يُحسب ولا يعيد النقلتين');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'st' || $$', '$$ || :'d5' || $$', 'sdk-5', 'spk-5')$$,
  'transfer_limit', 'الإذن لمرة واحدة');

-- إذن منتهٍ أو ملغى لا يعمل
select set_config('request.jwt.claims',
  jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
select app.admin_grant_transfer(:'st', 'إذن سيُلغى') as p3 \gset
select app.admin_revoke_transfer_permit((:'p3'::jsonb ->> 'id')::bigint);
select set_config('request.jwt.claims', '', false);
select test.ok(app.transfer_permit_for(:'tok', :'st') is null, 'الإذن الملغى لا يعمل');
insert into app.transfer_permits (store_id, reason, granted_by, expires_at) values (:'st', 'منتهٍ', :'adm', now() - interval '1 minute');
select test.ok(app.transfer_permit_for(:'tok', :'st') is null, 'الإذن المنتهي لا يعمل');

-- ---------------------------------------------------------------------
-- 3) تغيير رقم البقالة (فقد الرقم أو واتساب)
-- ---------------------------------------------------------------------
select app.restore_open('777794009') as new_tok \gset
select test.ok(jsonb_array_length(app.restore_list(:'new_tok')) = 0, 'الرقم الجديد لا يرى البقالة قبل التغيير');

select set_config('request.jwt.claims',
  jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select test.fails($$select app.admin_change_phone('$$ || :'st' || $$', '777794002', 'فقد الشريحة')$$,
  'phone_taken', 'رقم بقالة أخرى مرفوض');
select test.fails($$select app.admin_change_phone('$$ || :'st' || $$', '12', 'فقد الشريحة')$$,
  'phone_invalid', 'رقم غير صحيح');
select test.fails($$select app.admin_change_phone('$$ || :'st' || $$', '777794009', '')$$,
  'reason_required', 'سبب التغيير إلزامي');
select app.admin_change_phone(:'st', '+777 794 009', 'فقد الشريحة — تأكد الوكيل منه') as ch \gset
select test.ok(:'ch'::jsonb ->> 'phone' = '777794009' and jsonb_array_length(:'ch'::jsonb -> 'users') = 1,
  'يرجع الرقم الجديد ومستخدمي البقالة لتحديث بريد الدخول');
select app.admin_change_phone(:'st', '777794009', '') as ch2 \gset
select test.ok(:'ch2'::jsonb ->> 'phone' = '777794009', 'إعادة الاستدعاء بنفس الرقم آمنة');
select app.admin_transfers() as log \gset
reset role;
select set_config('request.jwt.claims', '', false);

select test.ok((select owner_phone from app.stores where id = :'st') = '777794009', 'رقم البقالة تغيّر');
select test.ok((select phone from app.backup_owners where store_id = :'st') = '777794009', 'النسخ تتبع الرقم الجديد');
select test.ok((select count(*) from app.store_phone_changes where store_id = :'st' and old_phone = '777794001'
                  and changed_by = :'adm') = 1, 'التغيير مسجّل مرة واحدة مع من غيّره');
select test.ok((app.restore_list(:'new_tok') -> 0 ->> 'licensed')::boolean, 'الرقم الجديد يرى البقالة مشتركة');
select test.ok(jsonb_array_length(app.restore_list(:'tok')) = 0, 'الرقم القديم لم يعد يرى البقالة');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'st' || $$', '$$ || :'d5' || $$', 'sdk-5', 'spk-5')$$,
  'transfer_not_found', 'جلسة الرقم القديم لا تنقل');

-- السجل: النقل والأذونات وتغيير الرقم، الأحدث أولاً
select test.ok((select count(*) from jsonb_array_elements(:'log'::jsonb) e where e ->> 'store_id' = :'st' and e ->> 'kind' = 'transfer') = 3
           and (select count(*) from jsonb_array_elements(:'log'::jsonb) e where e ->> 'store_id' = :'st' and e ->> 'kind' = 'permit') = 4
           and (select count(*) from jsonb_array_elements(:'log'::jsonb) e where e ->> 'store_id' = :'st' and e ->> 'kind' = 'phone') = 1,
  'السجل فيه النقلات والأذونات وتغيير الرقم');
select test.ok((:'log'::jsonb -> 0 ->> 'kind') = 'phone', 'الأحدث أولاً');
select test.ok((select e ->> 'reason' from jsonb_array_elements(:'log'::jsonb) e
                 where e ->> 'store_id' = :'st' and e ->> 'kind' = 'transfer' and e ->> 'via' = 'support') like 'نسي كلمة المرور%',
  'نقل الدعم يُظهر سبب الإذن');

-- ---------------------------------------------------------------------
-- 4) الصلاحيات
-- ---------------------------------------------------------------------
select test.ok(not has_function_privilege('anon', 'app.admin_grant_transfer(uuid, text, boolean, int)', 'execute'), 'الإذن ليس لـ anon');
select test.ok(not has_function_privilege('authenticated', 'app.transfer_permit_for(text, uuid)', 'execute')
           and not has_function_privilege('authenticated', 'app.active_permit(uuid)', 'execute'), 'فحص الإذن لمفتاح الخدمة فقط');
select test.ok(not has_function_privilege('authenticated', 'app.local_transfer(text, uuid, uuid, text, text)', 'execute'),
  'النقل ما زال لمفتاح الخدمة فقط');
