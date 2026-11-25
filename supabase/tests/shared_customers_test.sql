-- =====================================================================
-- الزبون في كل الفروع (migration 16 — docs/DECISIONS.md)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/shared_customers_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

-- ---------------------------------------------------------------------
-- التجهيز: بقالة S بفرعين (B1 الرئيسي، B2) وموظف على B2 فقط، وبقالة T أخرى
-- ---------------------------------------------------------------------
select app.create_store('بقالة الوادي', '777660001', 'نبيل', '00000000-0000-0000-0000-0000000660a1', 'dev-SH1') as s \gset
select app.create_store('بقالة الساحل', '777660002', 'وليد', '00000000-0000-0000-0000-0000000660b1', 'dev-SH3') as t \gset
select id as os from app.app_users where store_id = :'s' and user_no = 1 \gset
select id as ot from app.app_users where store_id = :'t' and user_no = 1 \gset
select id as b1 from app.branches where store_id = :'s' \gset
select id as bt from app.branches where store_id = :'t' \gset

select test.ok((select shared_customers from app.store_settings where store_id = :'s'),
  'الزبائن مشتركة بين الفروع افتراضياً');

select test.login(:'s', :'os', 'owner');
set role authenticated;
select (app.register_device('dev-SH1', 'جوال المالك')).id as dos \gset
select (app.add_branch('فرع الديس')).id as b2 \gset
select (app.add_employee('سعيد', '00000000-0000-0000-0000-0000000660e1', array[:'b2']::uuid[])).id as e2 \gset

insert into app.customers (id, store_id, branch_id, name, default_currency)
values ('66666666-0000-0000-0000-000000000001', :'s', :'b1', 'عبدالله الفرع الرئيسي', 'YER');
insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, created_by, device_id, device_seq, created_at)
values ('67000000-0000-0000-0000-000000000001', :'s', :'b1', '66666666-0000-0000-0000-000000000001', 'debt', 10000, 'YER', 0, :'os', :'dos', 1, now());

-- جهاز الموظف ويعتمده المالك
reset role;
select test.login(:'s', :'e2', 'employee');
set role authenticated;
select (app.register_device('dev-SH2', 'جوال سعيد')).id as de2 \gset
reset role;
select test.login(:'s', :'os', 'owner');
set role authenticated;
select app.set_device_state(:'de2', true, false) \g /dev/null

-- ---------------------------------------------------------------------
-- 1) الموظف في فرع آخر: يرى الزبون ورصيده في كل فرع، لا حركاته
-- ---------------------------------------------------------------------
reset role;
select test.login(:'s', :'e2', 'employee');
set role authenticated;
select test.ok((select count(*) from app.customers) = 1, 'موظف الفرع الثاني يرى زبون الفرع الرئيسي');
select test.ok((select balance from app.customer_balances
                 where customer_id = '66666666-0000-0000-0000-000000000001' and branch_id = :'b1') = 10000,
  'ويرى رصيده في الفرع الرئيسي');
select test.ok((select count(*) from app.transactions) = 0, 'ولا يرى حركات الفرع الرئيسي');
select test.ok((select count(*) from app.branch_names()) = 2, 'branch_names ترجع أسماء فروع بقالتي كلها');
select test.ok((select count(*) from app.branches) = 1, 'جدول الفروع نفسه يبقى لفروعه فقط');

-- يسجّل عليه ديناً في فرعه
insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, created_by, device_id, device_seq, created_at)
values ('67000000-0000-0000-0000-000000000002', :'s', :'b2', '66666666-0000-0000-0000-000000000001', 'debt', 3000, 'YER', 0, :'e2', :'de2', 1, now());
select test.ok((select count(*) from app.customer_balances where customer_id = '66666666-0000-0000-0000-000000000001') = 2,
  'الحركة في فرع آخر تُنشئ رصيداً منفصلاً لذلك الفرع');
select test.ok((select balance from app.customer_balances
                 where customer_id = '66666666-0000-0000-0000-000000000001' and branch_id = :'b2') = 3000,
  'رصيد الفرع الثاني = 3,000');
select test.ok((select sum(balance) from app.customer_balances
                 where customer_id = '66666666-0000-0000-0000-000000000001' and currency = 'YER') = 13000,
  'الرصيد الكلي = 13,000');
select test.ok((select count(*) from app.transactions) = 1, 'الموظف يرى حركة فرعه فقط');

-- السحب
select app.pull_changes(:'b2', 0) as p \gset
select test.ok((:'p'::jsonb ->> 'shared_customers')::boolean, 'السحب يرجع إعداد المشاركة');
select test.ok(jsonb_array_length(:'p'::jsonb -> 'customers') = 1, 'السحب يرجع زبائن البقالة كلها');
select test.ok(jsonb_array_length(:'p'::jsonb -> 'transactions') = 1, 'السحب يرجع حركات هذا الفرع فقط');
select test.ok(jsonb_array_length(:'p'::jsonb -> 'balances') = 2, 'السحب يرجع رصيد الزبون في كل فرع');
select test.ok(jsonb_array_length(:'p'::jsonb -> 'branches') = 2, 'السحب يرجع أسماء الفروع');
select (:'p'::jsonb ->> 'max_seq') as seq2 \gset
select test.ok(jsonb_array_length(app.pull_changes(:'b2', :'seq2') -> 'balances') = 0, 'لا شيء جديد بعد المؤشر');

-- الوعد في فرعه لزبون فرع آخر
insert into app.promises (id, store_id, branch_id, customer_id, promised_date)
values ('68000000-0000-0000-0000-000000000001', :'s', :'b2', '66666666-0000-0000-0000-000000000001', current_date);
select test.ok((select count(*) from app.promises) = 1, 'الموظف يسجّل وعداً لزبون فرع آخر');

-- تعديل بيانات الزبون مسموح، وإضافة زبون في فرع ليس له ممنوعة
update app.customers set phone = '777123456' where id = '66666666-0000-0000-0000-000000000001';
select test.ok((select phone from app.customers where id = '66666666-0000-0000-0000-000000000001') = '777123456',
  'الموظف يعدّل جوال الزبون المشترك');
select test.ok((select branch_id from app.customers where id = '66666666-0000-0000-0000-000000000001') = :'b1',
  'فرع الإنشاء لا يتغير');
select test.fails($$insert into app.customers (id, store_id, branch_id, name, default_currency)
  values (gen_random_uuid(), '$$ || :'s' || $$', '$$ || :'b1' || $$', 'في فرع غيري', 'YER')$$,
  'row-level security', 'الموظف لا يضيف زبوناً في فرع ليس له');

-- الإلغاء من فرع الأصل فقط
select test.fails($$insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, voided_id, void_reason, created_by, device_id, device_seq, created_at)
  values (gen_random_uuid(), '$$ || :'s' || $$', '$$ || :'b2' || $$', '66666666-0000-0000-0000-000000000001', 'void', 1, 'YER', 0,
          '67000000-0000-0000-0000-000000000001', 'خطأ', '$$ || :'e2' || $$', '$$ || :'de2' || $$', 2, now())$$,
  'void_other_branch', 'لا تُلغى حركة فرع آخر');

-- الإعداد للمالك فقط
select test.fails($$select app.set_shared_customers(false)$$, 'owner_only', 'الموظف لا يغيّر إعداد المشاركة');

-- ---------------------------------------------------------------------
-- 2) المالك
-- ---------------------------------------------------------------------
reset role;
select test.login(:'s', :'os', 'owner');
set role authenticated;
select test.ok((select count(*) from app.transactions) = 2, 'المالك يرى حركات كل الفروع');
select test.fails($$insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, voided_id, void_reason, created_by, device_id, device_seq, created_at)
  values (gen_random_uuid(), '$$ || :'s' || $$', '$$ || :'b1' || $$', '66666666-0000-0000-0000-000000000001', 'void', 1, 'YER', 0,
          '67000000-0000-0000-0000-000000000002', 'خطأ', '$$ || :'os' || $$', '$$ || :'dos' || $$', 2, now())$$,
  'void_other_branch', 'المالك أيضاً يلغي من فرع الحركة الأصلية');
select test.fails($$select app.set_shared_customers(false)$$, 'shared_in_use',
  'لا يُفصل الفروع وزبون له حركات في أكثر من فرع');

-- الوعد يُنفَّذ بالرصيد الكلي لا رصيد الفرع
insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, created_by, device_id, device_seq, created_at)
values ('67000000-0000-0000-0000-000000000003', :'s', :'b1', '66666666-0000-0000-0000-000000000001', 'payment', 10000, 'YER', 0, :'os', :'dos', 3, now());
select test.ok((select status from app.promises where id = '68000000-0000-0000-0000-000000000001') = 'open',
  'سداد الفرع الرئيسي كله لا يغلق الوعد وعليه 3,000 في فرع آخر');
insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, created_by, device_id, device_seq, created_at)
values ('67000000-0000-0000-0000-000000000004', :'s', :'b2', '66666666-0000-0000-0000-000000000001', 'payment', 3000, 'YER', 0, :'os', :'dos', 4, now());
select test.ok((select status from app.promises where id = '68000000-0000-0000-0000-000000000001') = 'kept',
  'الرصيد الكلي صفر ← الوعد منفّذ');

-- الكشف العام: إجمالي مع تفصيل الفروع
insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, created_by, device_id, device_seq, created_at)
values ('67000000-0000-0000-0000-000000000005', :'s', :'b1', '66666666-0000-0000-0000-000000000001', 'debt', 2500, 'YER', 0, :'os', :'dos', 5, now()),
       ('67000000-0000-0000-0000-000000000006', :'s', :'b2', '66666666-0000-0000-0000-000000000001', 'debt', 1500, 'YER', 0, :'os', :'dos', 6, now());
reset role;
select test.login(:'s', :'e2', 'employee');
set role authenticated;
select app.statement_link('66666666-0000-0000-0000-000000000001') as tok \gset
select test.ok(length(:'tok') = 22, 'موظف فرع آخر ينشئ رابط كشف للزبون المشترك');
select test.ok((select count(*) from app.statement_links) = 1, 'ويرى صف الرابط');
reset role;
set role anon;
select app.public_statement(:'tok') as ps \gset
reset role;
select test.ok((:'ps'::jsonb -> 'balances' -> 0 ->> 'balance')::numeric = 4000, 'الكشف العام: الرصيد = مجموع الفروع (4,000)');
select test.ok(jsonb_array_length(:'ps'::jsonb -> 'balances' -> 0 -> 'branches') = 2, 'الكشف العام: تفصيل الرصيد لكل فرع');
select test.ok((select bool_and(x ? 'branch' and x ->> 'branch' is not null)
                  from jsonb_array_elements(:'ps'::jsonb -> 'transactions') x), 'كل حركة في الكشف تحمل اسم فرعها');
select test.ok(:'ps'::jsonb ->> 'branch_name' is null, 'اسم الفرع في الرأس يُترك إذا تعددت الفروع');
select test.ok((:'ps'::jsonb -> 'transactions' -> 0 ->> 'balance')::numeric = 4000, 'الرصيد بعد آخر حركة = الإجمالي');

-- سلامة الأرصدة وقائمة اليوم
select test.ok((select count(*) from app.balance_mismatches()) = 0, 'الرصيد المخزّن لكل فرع يطابق مجموع حركاته');
select test.ok((select ok from app.verify_chain(:'b1')) and (select ok from app.verify_chain(:'b2')),
  'سلسلة البصمات سليمة في كل فرع');

-- ---------------------------------------------------------------------
-- 3) العزل بين البقالات ما زال قائماً
-- ---------------------------------------------------------------------
select test.login(:'t', :'ot', 'owner');
set role authenticated;
select (app.register_device('dev-SH3', 'جوال وليد')).id as dot \gset
select test.ok((select count(*) from app.customers) = 0, 'بقالة أخرى لا ترى الزبائن المشتركة');
select test.ok((select count(*) from app.customer_balances) = 0, 'ولا أرصدتهم');
select test.ok((select count(*) from app.branch_names()) = 1, 'branch_names لا ترجع فروع بقالة أخرى');
select test.fails($$insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, created_by, device_id, device_seq, created_at)
  values (gen_random_uuid(), '$$ || :'t' || $$', '$$ || :'bt' || $$', '66666666-0000-0000-0000-000000000001', 'debt', 1, 'YER', 0,
          '$$ || :'ot' || $$', '$$ || :'dot' || $$', 1, now())$$,
  'customer_mismatch', 'لا حركة على زبون بقالة أخرى');
select test.ok(jsonb_array_length(app.pull_changes(:'b1', 0) -> 'customers') = 0, 'سحب فرع بقالة أخرى لا يرجع شيئاً');

-- ---------------------------------------------------------------------
-- 4) إيقاف المشاركة (بقالة T بلا حركات بين الفروع) يعيد العزل
-- ---------------------------------------------------------------------
select (app.add_branch('فرع ثانٍ')).id as bt2 \gset
insert into app.customers (id, store_id, branch_id, name, default_currency)
values ('66666666-0000-0000-0000-000000000002', :'t', :'bt', 'زبون الساحل', 'YER');
select test.ok(app.set_shared_customers(false) = false, 'المالك يوقف المشاركة إذا لم تُستخدم');
select test.fails($$insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, created_by, device_id, device_seq, created_at)
  values (gen_random_uuid(), '$$ || :'t' || $$', '$$ || :'bt2' || $$', '66666666-0000-0000-0000-000000000002', 'debt', 1, 'YER', 0,
          '$$ || :'ot' || $$', '$$ || :'dot' || $$', 2, now())$$,
  'customer_mismatch', 'بعد الإيقاف: لا حركة على زبون فرع آخر');
select test.ok(jsonb_array_length(app.pull_changes(:'bt2', 0) -> 'customers') = 0, 'بعد الإيقاف: السحب يرجع زبائن الفرع فقط');
select test.ok(app.set_shared_customers(true), 'وإعادة تفعيلها');

-- ---------------------------------------------------------------------
-- 5) الموظف الموقوف لا يرى الزبائن المشتركة
-- ---------------------------------------------------------------------
reset role;
select test.login(:'s', :'os', 'owner');
set role authenticated;
select app.set_employee(:'e2', false) \g /dev/null
reset role;
select test.login(:'s', :'e2', 'employee');
set role authenticated;
select test.ok((select count(*) from app.customers) = 0, 'الموظف الموقوف لا يرى الزبائن المشتركة');
select test.ok((select count(*) from app.customer_balances) = 0, 'ولا أرصدتهم');
select test.ok((select count(*) from app.branch_names()) = 0, 'ولا أسماء الفروع');
reset role;

-- ---------------------------------------------------------------------
-- 6) الصلاحيات: الدوال الجديدة ليست لـ anon
-- ---------------------------------------------------------------------
select test.ok(not has_function_privilege('anon', 'app.set_shared_customers(boolean)', 'execute')
           and not has_function_privilege('anon', 'app.branch_names()', 'execute')
           and not has_function_privilege('anon', 'app.can_see_branch_row(uuid, uuid)', 'execute'),
  'anon لا ينفّذ دوال المشاركة');
