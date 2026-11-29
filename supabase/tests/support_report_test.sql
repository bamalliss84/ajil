-- =====================================================================
-- الإبلاغ عبر الدعم، رفع القفل، والإنذار المبكر (migration 25، DECISIONS §9ب)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/support_report_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

\set au '00000000-0000-0000-0000-0000000ff0a1'
\set eu '00000000-0000-0000-0000-0000000ff0a2'
\set c1 '00000000-0000-0000-0000-0000000ff0c1'
\set adm '00000000-0000-0000-0000-0000000ffad1'

insert into auth.users (id, instance_id, aud, role, email) values
  (:'au', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'u1.777797001@users.ajil.app'),
  (:'eu', '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', 'u2.777797001@users.ajil.app');
insert into auth.sessions (id, user_id) values
  ('00000000-0000-0000-0000-0000000ff5a1', :'au'), ('00000000-0000-0000-0000-0000000ff5a2', :'eu');

select app.create_store('بقالة الإنذار', '777797001', 'فهد', :'au', 'ffk-1') as st \gset
select id as ow from app.app_users where store_id = :'st' and user_no = 1 \gset
select id as br from app.branches where store_id = :'st' \gset
insert into app.app_users (store_id, user_no, auth_user_id, display_name, role)
values (:'st', 2, :'eu', 'الموظف سامي', 'employee') returning id as emp \gset
insert into app.user_branches (user_id, branch_id) values (:'emp', :'br');

select test.login(:'st', :'ow', 'owner');
set role authenticated;
select (app.register_device_v2('ffk-1', 'FPK-1', 'جوال المالك')).id as d1 \gset
insert into app.customers (id, store_id, branch_id, name, default_currency, created_by)
values (:'c1', :'st', :'br', 'زبون الإنذار', 'YER', :'ow');
reset role;

-- جهاز الموظف معتمد
select test.login(:'st', :'emp', 'employee');
set role authenticated;
select (app.register_device_v2('ffk-2', 'FPK-2', 'جوال سامي')).id as d2 \gset
reset role;
update app.devices set approved = true where id = :'d2';

-- ---------------------------------------------------------------------
-- 1) الإنذار المبكر
-- ---------------------------------------------------------------------
-- المالك: 5 سدادات عادية ثم سداد كبير
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select count(*) from app.push_transactions(:'d1', (
  select jsonb_agg(jsonb_build_object('id', ('00000000-0000-0000-0000-0000000ff1' || lpad(g::text, 2, '0'))::uuid,
         'branch_id', :'br', 'customer_id', :'c1', 'kind', 'payment', 'amount', 100, 'currency', 'YER', 'device_seq', g))
    from generate_series(1, 5) g));
select count(*) from app.push_transactions(:'d1', jsonb_build_array(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ff199', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'payment', 'amount', 2000, 'currency', 'YER', 'device_seq', 6)));
reset role;

-- الموظف: تاريخ قديم، وتاريخ يعاكس التسلسل
select test.login(:'st', :'emp', 'employee');
set role authenticated;
select count(*) from app.push_transactions(:'d2', jsonb_build_array(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ff201', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'debt', 'amount', 50, 'currency', 'YER', 'device_seq', 1, 'created_at', now()::text),
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ff202', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'debt', 'amount', 60, 'currency', 'YER', 'device_seq', 2, 'created_at', (now() - interval '5 hours')::text),
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ff203', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'debt', 'amount', 70, 'currency', 'YER', 'device_seq', 3, 'created_at', (now() - interval '10 days')::text)));
select test.fails($$select app.security_flags()$$, 'owner_only', 'الإنذار للمالك فقط');
select test.fails($$select app.activity_log()$$, 'owner_only', 'سجل النشاط للمالك فقط');
reset role;

select test.login(:'st', :'ow', 'owner');
set role authenticated;
select app.security_flags(7) as fl \gset
select app.activity_log(7) as al \gset
reset role;

select test.ok((select e -> 'reasons' ? 'big_payment' from jsonb_array_elements(:'fl'::jsonb) e
                 where (e ->> 'id') = '00000000-0000-0000-0000-0000000ff199'), 'سداد كبير (أكثر من 5 أضعاف المتوسط) مُعلَّم');
select test.ok(not exists (select 1 from jsonb_array_elements(:'fl'::jsonb) e where (e ->> 'id') = '00000000-0000-0000-0000-0000000ff101'),
  'السداد العادي غير مُعلَّم');
select test.ok((select e -> 'reasons' ? 'out_of_order' from jsonb_array_elements(:'fl'::jsonb) e
                 where (e ->> 'id') = '00000000-0000-0000-0000-0000000ff202'), 'تاريخ يعاكس التسلسل مُعلَّم');
select test.ok((select e -> 'reasons' ? 'old_date' from jsonb_array_elements(:'fl'::jsonb) e
                 where (e ->> 'id') = '00000000-0000-0000-0000-0000000ff203'), 'تاريخ قديم جداً مُعلَّم');
select test.ok((select e ->> 'user_name' from jsonb_array_elements(:'fl'::jsonb) e
                 where (e ->> 'id') = '00000000-0000-0000-0000-0000000ff203') = 'الموظف سامي', 'التنبيه يذكر المستخدم');
select test.ok(jsonb_array_length(:'al'::jsonb) = 3 and (select bool_and(e ->> 'user_name' = 'الموظف سامي') from jsonb_array_elements(:'al'::jsonb) e),
  'سجل النشاط: حركات أجهزة الموظفين فقط');

-- دفعة كبيرة بعد انقطاع: 20 حركة في دقيقة من جهاز (أول وصول له = بعد انقطاع)
select test.login(:'st', :'emp', 'employee');
set role authenticated;
select count(*) from app.push_transactions(:'d2', (
  select jsonb_agg(jsonb_build_object('id', ('00000000-0000-0000-0000-0000000ff3' || lpad(g::text, 2, '0'))::uuid,
         'branch_id', :'br', 'customer_id', :'c1', 'kind', 'debt', 'amount', 10, 'currency', 'YER', 'device_seq', 3 + g))
    from generate_series(1, 18) g));
reset role;
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select app.security_flags(7) as fl2 \gset
reset role;
select test.ok((select count(*) from jsonb_array_elements(:'fl2'::jsonb) e where e -> 'reasons' ? 'batch') >= 20,
  'دفعة من 20 حركة أو أكثر في دقيقة بعد انقطاع مُعلَّمة');

-- ---------------------------------------------------------------------
-- 2) الإبلاغ عبر الدعم
-- ---------------------------------------------------------------------
select test.login(:'st', :'ow', 'owner');
set role authenticated;
select test.fails($$select app.admin_store_devices('$$ || :'st' || $$')$$, 'platform_admin_only', 'أجهزة البقالة للدعم فقط');
select test.fails($$select app.admin_report_stolen('$$ || :'d2' || $$', now(), 'سبب')$$, 'platform_admin_only', 'إبلاغ الدعم للدعم فقط');
reset role;

select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select app.admin_store_devices(:'st') as dv \gset
select test.fails($$select app.admin_report_stolen('$$ || :'d2' || $$', now(), '')$$, 'reason_required', 'السبب إلزامي');
select test.fails($$select app.admin_unlock('$$ || :'st' || $$', 'سبب كافٍ')$$, 'not_locked', 'لا رفع لقفل غير موجود');
select app.admin_report_stolen(:'d2', now() - interval '2 hours', 'اتصل المالك بالوكيل — سُرق جوال الموظف') as rp \gset
select app.admin_store_devices(:'st') as dv2 \gset
reset role;
select set_config('request.jwt.claims', '', false);

select test.ok(jsonb_array_length(:'dv'::jsonb -> 'devices') = 2 and (:'dv'::jsonb ->> 'locked_until') is null, 'الدعم يرى الأجهزة وحالة القفل');
select test.ok((select stolen_by = 'support' and stolen_reason like 'اتصل المالك%' from app.devices where id = :'d2'), 'الجهاز مسروق بإبلاغ الدعم');
select test.ok((:'dv2'::jsonb ->> 'locked_until') is not null, 'القفل ظاهر للدعم');
select test.ok((:'rp'::jsonb ->> 'signed_out')::int = 2 and not exists (select 1 from auth.sessions where user_id in (:'au', :'eu')),
  'إبلاغ الدعم يخرج كل جلسات البقالة');
select test.ok((select count(*) from app.admin_actions where store_id = :'st' and action = 'report_stolen' and done_by = :'adm') = 1,
  'إبلاغ الدعم مسجّل مع من نفّذه');

-- الحجر يعمل مع إبلاغ الدعم أيضاً
select test.login(:'st', :'emp', 'employee');
set role authenticated;
select string_agg(status, ',') as q from app.push_transactions(:'d2', jsonb_build_array(
  jsonb_build_object('id', '00000000-0000-0000-0000-0000000ff401', 'branch_id', :'br', 'customer_id', :'c1',
                     'kind', 'payment', 'amount', 5, 'currency', 'YER', 'device_seq', 40))) \gset
reset role;
select test.ok(:'q' = 'quarantined', 'ما يرفعه بعد إبلاغ الدعم محجوز');

-- ---------------------------------------------------------------------
-- 3) رفع القفل
-- ---------------------------------------------------------------------
select set_config('request.jwt.claims', jsonb_build_object('role', 'authenticated', 'platform_admin', true, 'sub', :'adm')::text, false);
set role authenticated;
select test.fails($$select app.admin_unlock('$$ || :'st' || $$', '')$$, 'reason_required', 'سبب رفع القفل إلزامي');
select app.admin_unlock(:'st', 'تأكدنا من المالك بالبطاقة');
select app.admin_transfers() as log \gset
reset role;
select set_config('request.jwt.claims', '', false);
select test.ok((select locked_until from app.stores where id = :'st') is null, 'القفل رُفع');
select test.ok((select count(*) from jsonb_array_elements(:'log'::jsonb) e where e ->> 'store_id' = :'st' and e ->> 'kind' = 'unlock') = 1
           and (select e ->> 'by' from jsonb_array_elements(:'log'::jsonb) e where e ->> 'store_id' = :'st' and e ->> 'kind' = 'stolen') = 'support',
  'السجل: رفع القفل، والبلاغ من الدعم');

select test.login(:'st', :'ow', 'owner');
set role authenticated;
select (app.register_device_v2('ffk-3', 'FPK-3', 'جوال جديد')).id as d3 \gset
select test.ok((app.set_device_state(:'d3', true, false)).approved, 'بعد رفع القفل يُعتمد الجهاز الجديد');
reset role;

-- ---------------------------------------------------------------------
-- 4) الصلاحيات
-- ---------------------------------------------------------------------
select test.ok(not has_function_privilege('authenticated', 'app.mark_stolen(uuid, timestamptz, uuid, text, text)', 'execute'),
  'المنطق الداخلي للإبلاغ غير متاح مباشرة');
select test.ok(not has_function_privilege('anon', 'app.security_flags(int)', 'execute')
           and not has_function_privilege('anon', 'app.admin_unlock(uuid, text)', 'execute'), 'لا شيء لـ anon');
