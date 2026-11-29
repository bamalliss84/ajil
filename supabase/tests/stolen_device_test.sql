-- =====================================================================
-- الجوال المسروق أو المفقود: الإبلاغ، الحجر، الإلغاء، القفل (migration 24، DECISIONS §9ب)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/stolen_device_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

\set au '00000000-0000-0000-0000-0000000ee0a1'
\set s1 '00000000-0000-0000-0000-0000000ee5a1'
\set s2 '00000000-0000-0000-0000-0000000ee5a2'
\set c1 '00000000-0000-0000-0000-0000000ee0c1'

-- حساب دخول حقيقي للمالك بجلستين: هذه (المبلِّغ) وجلسة على الجوال المسروق
insert into auth.users (id, instance_id, aud, role, email)
values (:'au', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'u1.777796001@users.ajil.app');
insert into auth.sessions (id, user_id) values (:'s1', :'au'), (:'s2', :'au');

select app.create_store('بقالة البلاغ', '777796001', 'وليد', :'au', 'stk-1') as st \gset
select id as ow from app.app_users where store_id = :'st' and user_no = 1 \gset
select id as br from app.branches where store_id = :'st' \gset

select set_config('request.jwt.claims', jsonb_build_object('store_id', :'st', 'app_user_id', :'ow', 'app_role', 'owner',
  'role', 'authenticated', 'session_id', :'s1')::text, false);
set role authenticated;
select (app.register_device_v2('stk-1', 'PK-1', 'جوال المالك الجديد')).id as d1 \gset
select (app.register_device_v2('stk-2', 'PK-2', 'الجوال المسروق')).id as d2 \gset
insert into app.customers (id, store_id, branch_id, name, default_currency, created_by)
values (:'c1', :'st', :'br', 'زبون البلاغ', 'YER', :'ow');

-- قبل البلاغ: حركتان من الجوال الذي سيُسرق
select string_agg(status, ',') as p1 from app.push_transactions(:'d2', jsonb_build_array(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ee101', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'debt', 'amount', 1000, 'currency', 'YER', 'device_seq', 1))) \gset
select string_agg(status, ',') as p2 from app.push_transactions(:'d2', jsonb_build_array(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ee102', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'debt', 'amount', 5000, 'currency', 'YER', 'device_seq', 2))) \gset
select test.ok(:'p1' = 'accepted' and :'p2' = 'accepted', 'قبل البلاغ تُقبل الحركات عادياً');
select received_at - interval '1 millisecond' as lost from app.transactions where id = '00000000-0000-0000-0000-0000000ee102' \gset

-- ---------------------------------------------------------------------
-- 1) الإبلاغ
-- ---------------------------------------------------------------------
reset role;
select test.login(:'st', (select id from app.app_users where store_id = :'st' and user_no = 1), 'employee');
set role authenticated;
select test.fails($$select app.report_stolen('$$ || :'d2' || $$')$$, 'owner_only', 'الإبلاغ للمالك فقط');
reset role;

select set_config('request.jwt.claims', jsonb_build_object('store_id', :'st', 'app_user_id', :'ow', 'app_role', 'owner',
  'role', 'authenticated', 'session_id', :'s1')::text, false);
set role authenticated;
select test.fails($$select app.report_stolen('$$ || :'d2' || $$', now() - interval '200 days')$$, 'lost_at_invalid', 'وقت فقد قديم جداً مرفوض');
select app.report_stolen(:'d2', :'lost') as rep \gset
reset role;

select test.ok((:'rep'::jsonb ->> 'stolen_seq')::int = 2, 'يُحفظ آخر تسلسل استُلم من الجهاز');
select test.ok((:'rep'::jsonb ->> 'after_loss')::int = 1, 'حركة واحدة وصلت بعد وقت الفقد');
select test.ok((select revoked_at is not null and stolen_at is not null from app.devices where id = :'d2'), 'الجهاز موقوف ومُعلَّم مسروقاً');
select test.ok((select locked_until > now() + interval '23 hours' from app.stores where id = :'st'), 'قفل 24 ساعة');
select test.ok(exists (select 1 from auth.sessions where id = :'s1') and not exists (select 1 from auth.sessions where id = :'s2'),
  'خروج الجلسات الأخرى، وجلسة المبلِّغ باقية');

-- ---------------------------------------------------------------------
-- 2) الحجر: ما يرفعه بعد البلاغ لا يدخل الدفتر
-- ---------------------------------------------------------------------
select set_config('request.jwt.claims', jsonb_build_object('store_id', :'st', 'app_user_id', :'ow', 'app_role', 'owner',
  'role', 'authenticated', 'session_id', :'s2')::text, false);
set role authenticated;
select test.ok(app.gateway_device_key(:'d2', 'nonce-st-1') = 'PK-2', 'البوابة تمرر المسروق (ليُحجز ما يرفعه)');
select test.ok(app.device_is_stolen(:'d2') and not app.device_is_stolen(:'d1'), 'البوابة تعرف المسروق');
select string_agg(status, ',' order by status) as p3 from app.push_transactions(:'d2', jsonb_build_array(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ee102', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'debt', 'amount', 5000, 'currency', 'YER', 'device_seq', 2),
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ee103', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'payment', 'amount', 300, 'currency', 'YER', 'device_seq', 3,
                     'created_at', (now() - interval '1 day')::text),
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ee104', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'payment', 'amount', 6000, 'currency', 'YER', 'device_seq', 4))) \gset
select string_agg(status, ',') as p4 from app.push_transactions(:'d2', jsonb_build_array(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ee104', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'payment', 'amount', 6000, 'currency', 'YER', 'device_seq', 4))) \gset
reset role;
select test.ok(:'p3' = 'duplicate,quarantined,quarantined', 'ما سبق قبوله مكرر، والجديد محجوز');
select test.ok(:'p4' = 'quarantined', 'إعادة الرفع لا تكرر الحجز');
select test.ok((select count(*) from app.quarantined_transactions where device_id = :'d2') = 2, 'حركتان في الحجر');
select test.ok((select balance from app.customer_balances where customer_id = :'c1' and currency = 'YER') = 6000,
  'الحجر لا يغيّر الرصيد');
select test.ok(not exists (select 1 from app.transactions where id = '00000000-0000-0000-0000-0000000ee104'), 'المحجوز ليس في الدفتر');

-- ---------------------------------------------------------------------
-- 3) المراجعة: قبول ما قبل وقت الفقد ورفض ما بعده، وإلغاء ما وصل بعده
-- ---------------------------------------------------------------------
select set_config('request.jwt.claims', jsonb_build_object('store_id', :'st', 'app_user_id', :'ow', 'app_role', 'owner',
  'role', 'authenticated', 'session_id', :'s1')::text, false);
set role authenticated;
select app.stolen_review(:'d2') as rv \gset
select test.ok(jsonb_array_length(:'rv'::jsonb -> 'quarantined') = 2 and jsonb_array_length(:'rv'::jsonb -> 'after_loss') = 1
           and (:'rv'::jsonb -> 'quarantined' -> 0 ->> 'customer_name') = 'زبون البلاغ', 'المراجعة: المحجوز وما وصل بعد الفقد');
select app.quarantine_split(:'d2') as sp \gset
select test.ok((:'sp'::jsonb ->> 'accepted')::int = 1 and (:'sp'::jsonb ->> 'rejected')::int = 1,
  'الزر السريع: المكتوب قبل الفقد يُقبل، وما بعده يُرفض');
select test.ok((select balance from app.customer_balances where customer_id = :'c1' and currency = 'YER') = 5700,
  'المقبول دخل الدفتر (6000 − 300)');
select test.ok((select count(*) from app.quarantine_decide(array['00000000-0000-0000-0000-0000000ee104'::uuid], true) x
                 where (x ->> 'accepted')::int = 0) = 1, 'المرفوض لا يُقبل لاحقاً بالخطأ');
select app.void_after_loss(:'d2') as nv \gset
select test.ok(:'nv' = '1', '«إلغاء الكل» يلغي ما وصل بعد الفقد');
select test.ok((select void_reason from app.transactions where voided_id = '00000000-0000-0000-0000-0000000ee102') = 'جهاز مسروق',
  'الإلغاء قيد عكسي بسبب «جهاز مسروق»');
select test.ok((select balance from app.customer_balances where customer_id = :'c1' and currency = 'YER') = 700,
  'الرصيد بعد الإلغاء (5700 − 5000)');
select test.ok(app.void_after_loss(:'d2') = 0, 'لا يُلغى مرتين');

-- القفل: اعتماد جهاز جديد ممنوع، الإلغاء مسموح
select (app.register_device('stk-3', 'جوال ثالث')).id as d3 \gset
select test.fails($$select app.set_device_state('$$ || :'d3' || $$', true, false)$$, 'account_locked', 'القفل يمنع اعتماد جهاز');
select test.ok((app.set_device_state(:'d3', false, true)).revoked_at is not null, 'إلغاء جهاز مسموح أثناء القفل');
reset role;
select set_config('request.jwt.claims', '', false);

-- ---------------------------------------------------------------------
-- 4) المحلية: الجوال السابق مفقود عند النقل
-- ---------------------------------------------------------------------
\set lst '00000000-0000-0000-0000-0000000ee201'
\set lbr '00000000-0000-0000-0000-0000000ee202'
\set low '00000000-0000-0000-0000-0000000ee203'
\set ld1 '00000000-0000-0000-0000-0000000ee211'
\set ld2 '00000000-0000-0000-0000-0000000ee212'
\set ld3 '00000000-0000-0000-0000-0000000ee213'
select substr(c, 1, 4) || substr(c, 6, 4) || substr(c, 11, 4) as code1
  from app.generate_codes('local', 12, 1, 'وكيل') c \gset
select app.claim_local_store(:'lst', :'lbr', :'low', :'ld1', 'بقالة المفقود', '777796002', 'رامي', 'YER',
  '00000000-0000-0000-0000-0000000ee205', 'lsk-1', 'lpk-1', :'code1') \gset
select app.backup_register(:'lst', '777796002', 'بقالة المفقود', 'lsk-1', 'lpk-1', 'q2C7c3uY0Kq8w1bq4Q9Yw2x9mJ5p0r7t3v6y8z1A2B4=');
insert into app.backups (store_id, meta, data, size, created_at) values
  (:'lst', '{}'::jsonb, '\x00'::bytea, 1, now() - interval '3 hours'),
  (:'lst', '{}'::jsonb, '\x00'::bytea, 1, now() - interval '30 minutes');
select app.restore_open('777796002') as tok \gset

select app.local_transfer(:'tok', :'lst', :'ld2', 'lsk-2', 'lpk-2') \gset
select app.mark_device_lost(:'tok', :'lst', now() - interval '1 hour') as ml \gset
select test.ok((:'ml'::jsonb ->> 'device_id')::uuid = :'ld1', 'الجوال السابق مُعلَّم مفقوداً');
select test.ok((select stolen_at is not null from app.devices where id = :'ld1'), 'مسروق في الأجهزة');
select app.restore_list(:'tok') as lst2 \gset
select test.ok((:'lst2'::jsonb -> 0 -> 'backups' -> 0 ->> 'after_loss')::boolean
           and not (:'lst2'::jsonb -> 0 -> 'backups' -> 1 ->> 'after_loss')::boolean,
  'النسخة بعد وقت الفقد مُعلَّمة، وما قبلها لا');
select test.ok((:'lst2'::jsonb -> 0 ->> 'locked_until') is not null, 'القائمة تُظهر القفل');
select test.fails($$select app.local_transfer('$$ || :'tok' || $$', '$$ || :'lst' || $$', '$$ || :'ld3' || $$', 'lsk-3', 'lpk-3')$$,
  'account_locked', 'نقل ذاتي آخر مقفل 24 ساعة');
select test.ok((app.local_transfer(:'tok', :'lst', :'ld2', 'lsk-2', 'lpk-2') ->> 'device_id')::uuid = :'ld2',
  'إعادة محاولة نفس النقل تعمل رغم القفل');

-- إذن الدعم يتجاوز القفل
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'platform_admin', true,
  'sub', '00000000-0000-0000-0000-0000000eead1')::text, false);
select app.admin_grant_transfer(:'lst', 'سُرق ثم وجدناه مع الشرطة — تأكد الوكيل') \gset
select app.admin_transfers() as log \gset
select set_config('request.jwt.claims', '', false);
select test.ok((app.local_transfer(:'tok', :'lst', :'ld3', 'lsk-3', 'lpk-3') ->> 'device_id')::uuid = :'ld3', 'إذن الدعم يتجاوز القفل');
select test.ok((select count(*) from jsonb_array_elements(:'log'::jsonb) e where e ->> 'kind' = 'stolen'
                  and e ->> 'store_id' in (:'st', :'lst')) = 2, 'بلاغات السرقة في سجل لوحة الإدارة');

-- ---------------------------------------------------------------------
-- 5) الصلاحيات
-- ---------------------------------------------------------------------
select test.ok(not has_function_privilege('authenticated', 'app.mark_device_lost(text, uuid, timestamptz)', 'execute')
           and not has_function_privilege('authenticated', 'app.lock_store(uuid)', 'execute'), 'المحلية والقفل لمفتاح الخدمة فقط');
select test.ok(not has_function_privilege('anon', 'app.report_stolen(uuid, timestamptz)', 'execute'), 'الإبلاغ ليس لـ anon');
