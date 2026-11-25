-- =====================================================================
-- الباقات الجديدة: الفروع والمستخدمون والأجهزة، الأسعار، الترقية من المحلية (migration 17)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/plans_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

-- ---------------------------------------------------------------------
-- 1) جدول الباقات
-- ---------------------------------------------------------------------
select test.ok((select array_agg(code order by sort_order) from app.plans
                 where is_active and code in ('trial', 'local', 'cloud', 'business', 'enterprise'))
               = array['trial', 'local', 'cloud', 'business', 'enterprise'], 'الباقات الجديدة مفعّلة وبالترتيب');
select test.ok((select bool_and(not is_active) from app.plans where code in ('basic', 'advanced', 'premium')),
  'الباقات القديمة موقوفة');
select test.ok(not exists (select 1 from information_schema.columns
                            where table_schema = 'app' and table_name = 'plans' and column_name = 'customers_limit'),
  'لا يوجد حد للزبائن');
select test.ok((select (branches_included, users_limit, devices_limit, is_cloud) = (1, 1, 1, false)
                  from app.plans where code = 'local'), 'المحلية: فرع ومستخدم وجهاز، بلا سحابة');
select test.ok((select (branches_included, users_limit, devices_limit) = (1, 2, 2) from app.plans where code = 'cloud'),
  'سحابة: فرع ومستخدمان وجهازان');
select test.ok((select (branches_included, users_limit, devices_limit) = (3, 5, 5) from app.plans where code = 'business'),
  'تجاري: 3 فروع و5 مستخدمين و5 أجهزة');
select test.ok((select branches_included is null and users_limit is null and devices_limit is null
                  from app.plans where code = 'enterprise'), 'مؤسسات: بلا حد');
select test.ok((select yearly_price from app.plan_prices where plan_code = 'local' and currency = 'SAR') = 100,
  'السعر السنوي للمحلية في جدول الأسعار');

-- ---------------------------------------------------------------------
-- التجهيز
-- ---------------------------------------------------------------------
select app.create_store('بقالة الباقات', '777770001', 'مراد', '00000000-0000-0000-0000-0000000770a1', 'dev-PL1') as s \gset
select id as o from app.app_users where store_id = :'s' and user_no = 1 \gset

select test.login(:'s', :'o', 'owner');
set role authenticated;
select (app.register_device('dev-PL1', 'جوال مراد')).id as d1 \gset
select app.my_plan() as mp \gset
select test.ok(:'mp'::jsonb ->> 'plan_code' = 'trial'
               and (:'mp'::jsonb -> 'limits' ->> 'branches')::int = 3
               and (:'mp'::jsonb -> 'used' ->> 'branches')::int = 1
               and (:'mp'::jsonb -> 'used' ->> 'devices')::int = 1, 'my_plan: التجربة وحدودها والمستخدم منها');
select test.ok(not (:'mp'::jsonb ? 'price'), 'my_plan بلا أسعار');
select test.ok((select count(*) from app.plan_prices) = 0, 'المالك لا يرى جدول الأسعار');
select test.fails($$insert into app.plan_prices (plan_code, currency, yearly_price) values ('cloud', 'YER', 1)$$,
  'row-level security', 'المالك لا يعدّل الأسعار');
select test.fails($$select app.upgrade_credit('$$ || :'s' || $$', 'SAR')$$, 'platform_admin_only', 'الخصم لمدير المنصة فقط');
select test.fails($$select app.plan_limits('$$ || :'s' || $$')$$, 'permission denied', 'plan_limits داخلية');
reset role;

-- ---------------------------------------------------------------------
-- 2) التفعيل: الباقات المتاحة فقط
-- ---------------------------------------------------------------------
select set_config('request.jwt.claims', '{"platform_admin": true, "role": "authenticated"}', false);
set role authenticated;
select test.fails($$select app.activate_subscription('$$ || :'s' || $$', 'basic', 12)$$, 'plan_invalid', 'باقة قديمة لا تُفعَّل');
select test.fails($$select app.activate_subscription('$$ || :'s' || $$', 'trial', 12)$$, 'plan_invalid', 'التجربة لا تُفعَّل يدوياً');
select test.fails($$select app.activate_subscription('$$ || :'s' || $$', 'local', 0)$$, 'months_invalid', 'المدة شهر على الأقل');
select test.fails($$select app.generate_codes('premium', 12, 1)$$, 'plan_invalid', 'لا أكواد لباقة قديمة');
select test.ok((select count(*) from app.plan_prices) = 4, 'مدير المنصة يرى الأسعار');
update app.plan_prices set yearly_price = 120 where plan_code = 'local' and currency = 'SAR';
select test.ok((select yearly_price from app.plan_prices where plan_code = 'local' and currency = 'SAR') = 120,
  'مدير المنصة يعدّل السعر');
update app.plan_prices set yearly_price = 100 where plan_code = 'local' and currency = 'SAR';

-- المحلية سنة: تبدأ بعد نهاية التجربة فلا يضيع منها شيء، وتسري حدودها الآن
select (app.activate_subscription(:'s', 'local', 12)).expires_at as local_exp \gset
select test.ok(:'local_exp'::timestamptz > now() + interval '12 months 29 days', 'المحلية تمدد من نهاية التجربة');
select test.ok((select plan_code from app.current_subscription(:'s')) = 'local', 'آخر تفعيل هو الاشتراك الحالي');
select test.ok(app.upgrade_credit(:'s', 'SAR') = 100, 'خصم الترقية لا يتجاوز سعر السنة');
select test.ok(app.upgrade_credit(:'s', 'YER') = 0, 'بلا سعر بتلك العملة لا خصم');
reset role;

-- ---------------------------------------------------------------------
-- 3) حدود المحلية: فرع ومستخدم وجهاز
-- ---------------------------------------------------------------------
select test.login(:'s', :'o', 'owner');
set role authenticated;
select test.ok((app.my_plan() ->> 'is_cloud')::boolean = false, 'my_plan: المحلية بلا سحابة');
select test.fails($$select app.add_branch('فرع ثانٍ')$$, 'plan_branch_limit', 'المحلية: لا فرع ثانٍ');
select test.fails($$select app.add_employee('موظف', gen_random_uuid(), array[]::uuid[])$$, 'plan_user_limit',
  'المحلية: لا موظفين');
select test.fails($$select app.register_device('dev-PL2', 'جوال ثانٍ')$$, 'plan_device_limit', 'المحلية: جهاز واحد');
select test.ok((app.register_device('dev-PL1', 'جوال مراد')).id = :'d1', 'الجهاز المسجل نفسه يُقبل دائماً');
insert into app.customers (id, store_id, branch_id, name, default_currency)
select gen_random_uuid(), :'s', b.id, 'زبون ' || i, 'YER' from app.branches b, generate_series(1, 250) i where b.store_id = :'s';
select test.ok((select count(*) from app.customers where store_id = :'s') = 250, 'المحلية: الزبائن بلا حد');
reset role;

-- ---------------------------------------------------------------------
-- 4) الترقية من المحلية لسحابية: تبدأ الآن، والخصم بالتناسب
-- ---------------------------------------------------------------------
-- نصف سنة باقٍ من المحلية
update app.subscriptions set starts_at = now() - interval '212 days', expires_at = now() - interval '182 days'
 where store_id = :'s' and plan_code = 'trial';
update app.subscriptions set starts_at = now() - interval '182 days', expires_at = now() + interval '183 days'
 where store_id = :'s' and plan_code = 'local';
select set_config('request.jwt.claims', '{"platform_admin": true, "role": "authenticated"}', false);
set role authenticated;
select app.upgrade_credit(:'s', 'SAR') as credit \gset
select test.ok(:'credit'::numeric between 49.5 and 50.5, 'بقي نصف السنة ← خصم نصف السعر (≈ 50)');
select (app.activate_subscription(:'s', 'business', 12)).expires_at as biz_exp \gset
select test.ok(:'biz_exp'::timestamptz between now() + interval '11 months' and now() + interval '12 months 1 day',
  'الترقية تبدأ الآن لا بعد نهاية المحلية');
select test.ok((select plan_code from app.current_subscription(:'s')) = 'business', 'التجاري ساري فوراً');
select test.ok(app.upgrade_credit(:'s', 'SAR') = 0, 'لا خصم والباقة الحالية سحابية');
-- التجديد يمدد من النهاية
select (app.activate_subscription(:'s', 'business', 12, 'TR-1', 2)).expires_at as biz_exp2 \gset
select test.ok(:'biz_exp2'::timestamptz > now() + interval '23 months', 'تجديد التجاري يمدد من نهايته');
select app.admin_summary() as sm \gset
select test.ok(:'sm'::jsonb ->> 'mrr_currency' = 'SAR' and (:'sm'::jsonb -> 'by_plan' ->> 'business')::int >= 1,
  'ملخص الإدارة: الدخل بالريال السعودي والعدد لكل باقة');
reset role;

-- ---------------------------------------------------------------------
-- 5) حدود التجاري + فرعان إضافيان
-- ---------------------------------------------------------------------
select test.login(:'s', :'o', 'owner');
set role authenticated;
select test.ok((app.my_plan() -> 'limits' ->> 'branches')::int = 5, 'الفروع الإضافية تُضاف لحد الباقة (3 + 2)');
select (app.add_branch('فرع 2')).id as b2 \gset
select app.add_branch('فرع 3') \g /dev/null
select app.add_branch('فرع 4') \g /dev/null
select app.add_branch('فرع 5') \g /dev/null
select test.fails($$select app.add_branch('فرع 6')$$, 'plan_branch_limit', 'الفرع السادس فوق الحد');
select (app.add_employee('م1', '00000000-0000-0000-0000-0000000770e1', array[:'b2']::uuid[])).id as e1 \gset
select app.add_employee('م2', '00000000-0000-0000-0000-0000000770e2', array[:'b2']::uuid[]) \g /dev/null
select app.add_employee('م3', '00000000-0000-0000-0000-0000000770e3', array[:'b2']::uuid[]) \g /dev/null
select app.add_employee('م4', '00000000-0000-0000-0000-0000000770e4', array[:'b2']::uuid[]) \g /dev/null
select test.fails($$select app.add_employee('م5', gen_random_uuid(), array[]::uuid[])$$, 'plan_user_limit',
  'المستخدم السادس فوق الحد (المالك + 4)');
select app.set_employee(:'e1', false) \g /dev/null
select app.add_employee('م5', '00000000-0000-0000-0000-0000000770e5', array[:'b2']::uuid[]) \g /dev/null
select test.ok(true, 'إيقاف موظف يفتح مكاناً');
select test.fails($$select app.set_employee('$$ || :'e1' || $$', true)$$, 'plan_user_limit',
  'إعادة تفعيل موظف فوق الحد تُرفض');
select test.ok((select not is_active from app.app_users where id = :'e1'), 'والموظف يبقى موقوفاً');
reset role;

-- ---------------------------------------------------------------------
-- 6) بلا تجربة: اشتراك منتهٍ على المحلية حتى التفعيل
-- ---------------------------------------------------------------------
select set_config('request.jwt.claims', '', false);
select app.create_store('بقالة بلا تجربة', '777770002', 'س', gen_random_uuid(), 'dev-PL1') as s2 \gset
select test.ok((select plan_code = 'local' and expires_at < now() from app.current_subscription(:'s2')),
  'جهاز أخذ التجربة: البقالة الثانية على المحلية منتهية');

-- ---------------------------------------------------------------------
-- 7) الصلاحيات
-- ---------------------------------------------------------------------
select test.ok(not has_function_privilege('anon', 'app.my_plan()', 'execute')
           and not has_function_privilege('anon', 'app.upgrade_credit(uuid, text)', 'execute')
           and not has_function_privilege('authenticated', 'app.subscription_start(uuid, text)', 'execute')
           and has_function_privilege('authenticated', 'app.my_plan()', 'execute'),
  'my_plan للمستخدمين، والدوال الداخلية مغلقة');
