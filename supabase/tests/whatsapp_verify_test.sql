-- =====================================================================
-- التحقق العكسي عبر واتساب (migration 19)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/whatsapp_verify_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

select app.create_store('بقالة واتساب', '777790001', 'نبيل', '00000000-0000-0000-0000-0000000990a1', 'dev-WA1') as s \gset

-- ---------------------------------------------------------------------
-- 1) بدء الطلب
-- ---------------------------------------------------------------------
select request_id as r1, code as c1, secret as k1, expires_at as e1 from app.wa_start('777790002', 'register') \gset
select test.ok(:'c1' ~ '^\d{6}$', 'الرمز 6 أرقام');
select test.ok((select bool_and(code ~ '^\d{6}$') from (select (app.wa_start('7777910' || lpad(i::text, 2, '0'), 'register')).code
                  from generate_series(1, 40) i) x), 'كل الرموز 6 أرقام موجبة (40 طلباً)');
select test.ok(length(:'k1') = 48, 'السر 24 بايت');
select test.ok(:'e1'::timestamptz between now() + interval '9 minutes' and now() + interval '11 minutes', 'صالح 10 دقائق');
select test.ok((select secret_hash <> :'k1' from app.wa_verifications where id = :'r1'), 'السر لا يُحفظ كما هو');
select test.ok(app.wa_status(:'r1', :'k1') = 'pending', 'الحالة: بانتظار الرسالة');
select test.fails($$select app.wa_status('$$ || :'r1' || $$', 'wrong')$$, 'wa_request_invalid', 'السر الخطأ لا يكشف الحالة');

select test.fails($$select * from app.wa_start('777790001', 'register')$$, 'phone_taken', 'التسجيل برقم مسجل مرفوض');
select test.fails($$select * from app.wa_start('777790009', 'reset_owner')$$, 'phone_unknown', 'الاستعادة لرقم غير مسجل مرفوضة');
select test.fails($$select * from app.wa_start('777790002', 'login')$$, 'purpose_invalid', 'غرض غير معروف');

-- ---------------------------------------------------------------------
-- 2) الرسالة الواردة
-- ---------------------------------------------------------------------
select test.ok(app.wa_inbound('777790003', 'تفعيل آجل ' || :'c1') is null, 'الرمز من رقم آخر لا يطابق');
select test.ok(app.wa_inbound('777790002', 'تفعيل آجل 000000') is null or :'c1' = '000000', 'رمز خاطئ لا يطابق');
select test.ok(app.wa_inbound('777790002', 'مرحبا') is null, 'رسالة بلا رمز');
select test.ok(app.wa_status(:'r1', :'k1') = 'pending', 'ما زال بانتظار الرسالة الصحيحة');

select test.fails($$select app.wa_consume('$$ || :'r1' || $$', '$$ || :'k1' || $$', '777790002', 'register')$$,
  'wa_not_verified', 'لا استهلاك قبل وصول الرسالة');

-- الأرقام العربية في الرسالة (لوحة مفاتيح عربية)
select translate(:'c1', '0123456789', '٠١٢٣٤٥٦٧٨٩') as c1_ar \gset
select test.ok(app.wa_inbound('777790002', 'تفعيل آجل ' || :'c1_ar') = :'r1'::uuid, 'رقم المُرسِل والرمز (بأرقام عربية) يطابقان');
select test.ok(app.wa_status(:'r1', :'k1') = 'verified', 'الحالة: تم التحقق');
select test.ok(app.wa_inbound('777790002', 'تفعيل آجل ' || :'c1') is null, 'الرسالة المكررة لا تطابق مرة ثانية');
select test.ok((select count(*) >= 5 from app.wa_inbound_log where from_phone in ('777790002', '777790003')), 'سجل الرسائل الواردة');

-- ---------------------------------------------------------------------
-- 3) الاستهلاك
-- ---------------------------------------------------------------------
select test.fails($$select app.wa_consume('$$ || :'r1' || $$', '$$ || :'k1' || $$', '777790004', 'register')$$,
  'wa_request_invalid', 'الإثبات لرقم آخر مرفوض');
select test.fails($$select app.wa_consume('$$ || :'r1' || $$', '$$ || :'k1' || $$', '777790002', 'reset_owner')$$,
  'wa_request_invalid', 'الإثبات لغرض آخر مرفوض');
select test.fails($$select app.wa_consume('$$ || :'r1' || $$', 'wrong', '777790002', 'register')$$,
  'wa_request_invalid', 'الإثبات بلا السر مرفوض');
select test.ok(app.wa_consume(:'r1', :'k1', '777790002', 'register'), 'الإثبات يُستهلك');
select test.fails($$select app.wa_consume('$$ || :'r1' || $$', '$$ || :'k1' || $$', '777790002', 'register')$$,
  'wa_used', 'مرة واحدة فقط');

-- ---------------------------------------------------------------------
-- 4) الانتهاء والطلب الجديد
-- ---------------------------------------------------------------------
select request_id as r2, code as c2, secret as k2 from app.wa_start('777790001', 'reset_owner') \gset
select request_id as r3, code as c3, secret as k3 from app.wa_start('777790001', 'reset_owner') \gset
select test.ok(app.wa_status(:'r2', :'k2') = 'expired', 'الطلب الجديد يُبطل القديم');
select test.ok(app.wa_inbound('777790001', 'استعادة آجل ' || :'c3') = :'r3'::uuid, 'الطلب الجديد يطابق');
update app.wa_verifications set verified_at = now() - interval '16 minutes' where id = :'r3';
select test.fails($$select app.wa_consume('$$ || :'r3' || $$', '$$ || :'k3' || $$', '777790001', 'reset_owner')$$,
  'otp_expired', 'الإثبات القديم (أكثر من 15 دقيقة) منتهٍ');

select request_id as r4 from app.wa_start('777790001', 'reset_owner') \gset
select test.fails($$select * from app.wa_start('777790001', 'reset_owner')$$, 'otp_rate_limited', '3 طلبات كل 10 دقائق');

update app.wa_verifications set expires_at = now() - interval '1 second' where id = :'r4';
select code as c4 from app.wa_verifications where id = :'r4' \gset
select test.ok(app.wa_inbound('777790001', :'c4') is null, 'الطلب المنتهي لا يطابق');

select test.ok(not has_function_privilege('anon', 'app.wa_start(text, text)', 'execute')
           and not has_function_privilege('authenticated', 'app.wa_inbound(text, text)', 'execute')
           and not has_function_privilege('anon', 'app.wa_status(uuid, text)', 'execute')
           and not has_function_privilege('authenticated', 'app.wa_consume(uuid, text, text, text)', 'execute'),
  'دوال التحقق لمفتاح الخدمة فقط');
