-- =====================================================================
-- اختبارات الكشف العام لفترة بأسلوب «رصيد مُرحَّل» (migration 15)
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned
\ir _helpers.sql

reset role;
select set_config('request.jwt.claims', '', false);

-- التجهيز: زبون بثلاث حركات ريال (قبل 10 أيام، قبل 3 أيام، اليوم) + حركة ملغاة داخل الفترة + سداد بالسعودي
select app.create_store('بقالة المرحّل', '777500001', 'سعيد', '00000000-0000-0000-0000-0000000005a1', 'dev-P1') as s1 \gset
select id as o1 from app.app_users where store_id = :'s1' and user_no = 1 \gset
select id as b1 from app.branches where store_id = :'s1' \gset
select test.login(:'s1', :'o1', 'owner');
set role authenticated;
select (app.register_device('dev-P1')).id as d1 \gset
insert into app.customers (id, store_id, branch_id, name, default_currency)
values ('dddddddd-0000-0000-0000-000000000001', :'s1', :'b1', 'زبون قديم', 'YER');
insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, description, created_by, device_id, device_seq, created_at)
values ('eeeeeeee-0000-0000-0000-000000000001', :'s1', :'b1', 'dddddddd-0000-0000-0000-000000000001', 'debt', 38000000, 'YER', 0, 'قديم', :'o1', :'d1', 1, now() - interval '10 days'),
       ('eeeeeeee-0000-0000-0000-000000000002', :'s1', :'b1', 'dddddddd-0000-0000-0000-000000000001', 'payment', 37950000, 'YER', 0, null, :'o1', :'d1', 2, now() - interval '9 days'),
       ('eeeeeeee-0000-0000-0000-000000000003', :'s1', :'b1', 'dddddddd-0000-0000-0000-000000000001', 'debt', 12000, 'YER', 0, 'خضار', :'o1', :'d1', 3, now() - interval '3 days'),
       ('eeeeeeee-0000-0000-0000-000000000004', :'s1', :'b1', 'dddddddd-0000-0000-0000-000000000001', 'debt', 555, 'YER', 0, 'خطأ', :'o1', :'d1', 4, now() - interval '2 days'),
       ('eeeeeeee-0000-0000-0000-000000000005', :'s1', :'b1', 'dddddddd-0000-0000-0000-000000000001', 'payment', 7000, 'YER', 0, null, :'o1', :'d1', 5, now() - interval '1 day'),
       ('eeeeeeee-0000-0000-0000-000000000006', :'s1', :'b1', 'dddddddd-0000-0000-0000-000000000001', 'debt', 100, 'SAR', 0, null, :'o1', :'d1', 6, now() - interval '20 days');
insert into app.transactions (id, store_id, branch_id, customer_id, kind, amount, currency, signed_amount, voided_id, void_reason, created_by, device_id, device_seq, created_at)
values ('eeeeeeee-0000-0000-0000-000000000007', :'s1', :'b1', 'dddddddd-0000-0000-0000-000000000001', 'void', 1, 'YER', 0,
        'eeeeeeee-0000-0000-0000-000000000004', 'خطأ', :'o1', :'d1', 7, now() - interval '1 day');
select app.statement_link('dddddddd-0000-0000-0000-000000000001') as tok \gset
reset role;

select (now() - interval '5 days')::text as f5, (now() - interval '2 days 12 hours')::text as t25 \gset

select set_config('request.jwt.claims', '{"role": "anon"}', false);
set role anon;
select app.public_statement(:'tok', :'f5'::timestamptz, null)::text as p1 \gset
select app.public_statement(:'tok', :'f5'::timestamptz, :'t25'::timestamptz)::text as p2 \gset
select app.public_statement(:'tok')::text as pall \gset
reset role;

select (:'p1'::jsonb -> 'balances') -> 1 ->> 'currency' as yer_cur \gset
select test.ok(:'yer_cur' = 'YER', 'الأرصدة مرتبة بالعملة (SAR ثم YER)');

select test.ok((:'p1'::jsonb -> 'balances' -> 1 ->> 'opening')::numeric = 50000
               and (:'p1'::jsonb -> 'balances' -> 1 ->> 'debit')::numeric = 12000
               and (:'p1'::jsonb -> 'balances' -> 1 ->> 'credit')::numeric = 7000
               and (:'p1'::jsonb -> 'balances' -> 1 ->> 'closing')::numeric = 55000
               and (:'p1'::jsonb -> 'balances' -> 1 ->> 'balance')::numeric = 55000,
  'فترة حتى الآن: رصيد سابق 50,000 + ديون 12,000 − سداد 7,000 = 55,000 (= الرصيد الحالي) بلا ملايين تاريخية');
select test.ok(jsonb_array_length(:'p1'::jsonb -> 'transactions') = 2
               and (:'p1'::jsonb ->> 'tx_count')::int = 2
               and not (:'p1'::jsonb -> 'transactions')::text ~ '555',
  'حركات الفترة فقط، بدون الملغاة وقيدها');
select test.ok(:'p1'::jsonb -> 'transactions' -> 0 ->> 'kind' = 'payment'
               and (:'p1'::jsonb -> 'transactions' -> 0 ->> 'balance')::numeric = 55000
               and (:'p1'::jsonb -> 'transactions' -> 1 ->> 'balance')::numeric = 62000,
  'كل حركة معها الرصيد بعدها مبنياً على الرصيد المُرحَّل');
select test.ok((:'p1'::jsonb -> 'balances' -> 0 ->> 'opening')::numeric = 100
               and (:'p1'::jsonb -> 'balances' -> 0 ->> 'count')::int = 0
               and (:'p1'::jsonb -> 'balances' -> 0 ->> 'closing')::numeric = 100,
  'عملة بلا حركة في الفترة يبقى رصيدها المُرحَّل والنهائي');

select test.ok((:'p2'::jsonb -> 'balances' -> 1 ->> 'opening')::numeric = 50000
               and (:'p2'::jsonb -> 'balances' -> 1 ->> 'closing')::numeric = 62000
               and (:'p2'::jsonb -> 'balances' -> 1 ->> 'balance')::numeric = 55000
               and jsonb_array_length(:'p2'::jsonb -> 'transactions') = 1,
  'فترة منتهية: الرصيد النهائي للفترة (62,000) منفصل عن الرصيد الحالي (55,000)');

select test.ok((:'pall'::jsonb -> 'balances' -> 1 ->> 'opening')::numeric = 0
               and (:'pall'::jsonb -> 'balances' -> 1 ->> 'closing')::numeric = 55000
               and (:'pall'::jsonb -> 'period' ->> 'from') is null
               and (:'pall'::jsonb ->> 'tx_count')::int = 5,
  'بدون فترة = كل الحركات ورصيد سابق صفر');

set role anon;
select test.fails($$select app.public_statement('$$ || :'tok' || $$', now(), now() - interval '1 day')$$,
  'period_invalid', 'فترة نهايتها قبل بدايتها تُرفض');
reset role;

\echo 'كل اختبارات الكشف لفترة نجحت'
