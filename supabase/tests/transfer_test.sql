-- =====================================================================
-- نقل اشتراك الباقة المحلية لجوال آخر (migration 21)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/transfer_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

\set st '00000000-0000-0000-0000-0000000bb001'
\set br '00000000-0000-0000-0000-0000000bb002'
\set ow '00000000-0000-0000-0000-0000000bb003'
\set d1 '00000000-0000-0000-0000-0000000bb011'
\set d2 '00000000-0000-0000-0000-0000000bb012'
\set d3 '00000000-0000-0000-0000-0000000bb013'
\set d4 '00000000-0000-0000-0000-0000000bb014'
\set key 'q2C7c3uY0Kq8w1bq4Q9Yw2x9mJ5p0r7t3v6y8z1A2B4='

select substr(c, 1, 4) || substr(c, 6, 4) || substr(c, 11, 4) as code1
  from app.generate_codes('local', 12, 1, 'وكيل') c \gset

-- بقالة محلية مشتراة على الجوال الأول، ولها نسخة على الخادم
select app.claim_local_store(:'st', :'br', :'ow', :'d1', 'بقالة النقل', '777792001', 'ناصر', 'YER',
  '00000000-0000-0000-0000-0000000bb005', 'dk-1', 'pk-1', :'code1') \gset
select app.backup_register(:'st', '777792001', 'بقالة النقل', 'dk-1', 'pk-1', :'key');
select (app.current_subscription(:'st')).expires_at as exp \gset

select app.restore_open('777792001') as tok \gset
select app.restore_open('777792999') as other_tok \gset

-- ---------------------------------------------------------------------
-- 1) قائمة الاسترجاع تعرف أن البقالة مشتركة
-- ---------------------------------------------------------------------
select app.restore_list(:'tok') as lst \gset
select test.ok((:'lst'::jsonb -> 0 ->> 'licensed')::boolean, 'البقالة المشتراة: licensed');
select test.ok((:'lst'::jsonb -> 0 ->> 'transfers_left')::int = 2, 'نقلتان متاحتان');

-- إعادة الربط وحدها لا تكفي لبقالة مشتركة
select test.fails($$select app.restore_rebind('$$ || :'tok' || $$', '$$ || :'st' || $$', 'dk-x', 'pk-x')$$,
  'transfer_required', 'المشتركة تحتاج نقلاً بكلمة المرور');

-- ---------------------------------------------------------------------
-- 2) الرفض
-- ---------------------------------------------------------------------
select test.fails($$select app.local_transfer('$$ || :'other_tok' || $$', '$$ || :'st' || $$', '$$ || :'d2' || $$', 'dk-2', 'pk-2')$$,
  'transfer_not_found', 'رقم آخر لا ينقل البقالة');
select test.fails($$select app.local_transfer('wrong', '$$ || :'st' || $$', '$$ || :'d2' || $$', 'dk-2', 'pk-2')$$,
  'restore_expired', 'بلا تحقق عبر واتساب');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'st' || $$', '$$ || :'d2' || $$', 'dk-2', '')$$,
  'device_key_required', 'مفتاح الجهاز مطلوب');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'st' || $$', '$$ || :'d2' || $$', 'dk-1', 'pk-2')$$,
  'device_bound_elsewhere', 'جهاز مسجل ونشط لا يُسجَّل مرة ثانية');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'d1' || $$', '$$ || :'d2' || $$', 'dk-2', 'pk-2')$$,
  'transfer_not_found', 'بقالة غير موجودة');

-- بقالة سحابية (create_store) لا تُنقل من هنا
select app.create_store('بقالة سحابية', '777792002', 'سعيد', '00000000-0000-0000-0000-0000000bb0a1', 'dk-cl') as cl \gset
insert into app.subscriptions (store_id, plan_code, starts_at, expires_at, activated_by)
values (:'cl', 'cloud', now(), now() + interval '1 year', 'test');
select app.restore_open('777792002') as cl_tok \gset
select test.fails($$select app.local_transfer('$$ || :'cl_tok' || $$', '$$ || :'cl' || $$', '$$ || :'d3' || $$', 'dk-c2', 'pk-c2')$$,
  'transfer_cloud', 'السحابية لا تُنقل بهذه الطريقة');

-- ---------------------------------------------------------------------
-- 3) النقل
-- ---------------------------------------------------------------------
select app.local_transfer(:'tok', :'st', :'d2', 'dk-2', 'pk-2') as info \gset
select test.ok((:'info'::jsonb ->> 'device_id')::uuid = :'d2' and not (:'info'::jsonb ->> 'revoked')::boolean,
  'الترخيص للجهاز الجديد');
select test.ok((:'info'::jsonb ->> 'expires_at')::timestamptz = :'exp'::timestamptz, 'لبقية مدة الاشتراك نفسها');
select test.ok((select revoked_at is not null from app.devices where id = :'d1'), 'الجهاز القديم موقوف');
select test.ok((app.license_info(:'d1') ->> 'revoked')::boolean, 'القديم يرى «موقوف» عند اتصاله ← قراءة فقط');
select test.ok((select approved and device_letter = 'B' and public_key = 'pk-2' from app.devices where id = :'d2'),
  'الجديد معتمد بحرف جهاز جديد');
select test.ok((select public_key from app.backup_owners where store_id = :'st') = 'pk-2', 'الجديد صار صاحب رفع النسخ');
select test.ok((select count(*) from app.device_transfers where store_id = :'st' and from_device = :'d1'
                  and to_device = :'d2' and via = 'self' and phone = '777792001') = 1, 'النقل مسجل للوحة الإدارة');
select test.ok(exists (select 1 from app.customers where store_id = :'st') is false, 'الخادم لا يحفظ زبائن الباقة المحلية');

-- إعادة المحاولة بعد انقطاع (نفس الجهاز ومفتاحه): لا نقلة جديدة
select app.local_transfer(:'tok', :'st', :'d2', 'dk-2', 'pk-2') \gset
select test.ok(app.transfers_left(:'st') = 1, 'إعادة المحاولة لا تُحسب نقلة');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'st' || $$', '$$ || :'d2' || $$', 'dk-9', 'pk-9')$$,
  'device_invalid', 'معرّف جهاز مستخدم بمفتاح آخر');

-- سبب الترخيص «transfer» مقبول
insert into app.licenses (store_id, device_id, plan_code, expires_at, reason)
values (:'st', :'d2', 'local', :'exp', 'transfer');
select test.ok(true, 'سجل ترخيص النقل');

-- ---------------------------------------------------------------------
-- 4) الحد: نقلتان في السنة، ثم الدعم فقط
-- ---------------------------------------------------------------------
select app.local_transfer(:'tok', :'st', :'d3', 'dk-3', 'pk-3') \gset
select test.ok(app.transfers_left(:'st') = 0, 'استُخدمت النقلتان');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'st' || $$', '$$ || :'d4' || $$', 'dk-4', 'pk-4')$$,
  'transfer_limit', 'الثالثة في نفس السنة مرفوضة');
select test.ok((select revoked_at is null from app.devices where id = :'d3'), 'رفض الثالثة لا يوقف الجهاز الحالي');

-- النقل عبر الدعم لا يُحسب، والنقلات الأقدم من سنة تسقط
update app.device_transfers set via = 'support' where store_id = :'st' and to_device = :'d3';
select test.ok(app.transfers_left(:'st') = 1, 'نقل الدعم لا يُحسب من النقلتين');
update app.device_transfers set at = now() - interval '366 days', via = 'self' where store_id = :'st';
select test.ok(app.transfers_left(:'st') = 2, 'بعد سنة تعود النقلتان');

-- ---------------------------------------------------------------------
-- 5) الصلاحيات
-- ---------------------------------------------------------------------
select test.ok(not has_function_privilege('anon', 'app.local_transfer(text, uuid, uuid, text, text)', 'execute')
           and not has_function_privilege('authenticated', 'app.local_transfer(text, uuid, uuid, text, text)', 'execute'),
  'النقل لمفتاح الخدمة فقط');
select test.ok(not has_function_privilege('anon', 'app.transfers_left(uuid)', 'execute'), 'عدّاد النقل ليس عاماً');
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select test.ok((select count(*) from app.device_transfers) = 0, 'المالك لا يرى سجل النقل (للإدارة فقط)');
reset role;
select set_config('request.jwt.claims', '', false);
