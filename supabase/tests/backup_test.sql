-- =====================================================================
-- النسخ الاحتياطي والاسترجاع للباقة المحلية (migration 20)
-- التشغيل: psql -v ON_ERROR_STOP=1 -f supabase/tests/backup_test.sql
-- =====================================================================
\set QUIET on
\pset tuples_only on
\pset format unaligned

\ir _helpers.sql

\set st '00000000-0000-0000-0000-0000000aa001'
\set st2 '00000000-0000-0000-0000-0000000aa002'
\set key 'q2C7c3uY0Kq8w1bq4Q9Yw2x9mJ5p0r7t3v6y8z1A2B4='

-- ---------------------------------------------------------------------
-- 1) أول نسخة تسجّل البقالة (تجربة، غير مسجلة في app.stores)
-- ---------------------------------------------------------------------
select app.backup_register(:'st', '777700201', 'بقالة النسخ', 'dev-BK1', 'pub-BK1', :'key');
select test.ok(exists (select 1 from app.backup_owners where store_id = :'st' and phone = '777700201' and public_key = 'pub-BK1'),
  'تسجيل البقالة ومفتاح جهازها');
select test.ok(not exists (select 1 from app.stores where id = :'st'), 'لا بقالة على الخادم (تجربة)');
select app.backup_register(:'st', '777700201', 'بقالة النسخ (معدّلة)', 'dev-BK1', 'pub-BK1', :'key');
select test.ok((select store_name from app.backup_owners where store_id = :'st') = 'بقالة النسخ (معدّلة)',
  'نفس الجهاز يحدّث الاسم');
select test.fails($$select app.backup_register('$$ || :'st' || $$', '777700201', 'x', 'dev-X', 'pub-OTHER', '$$ || :'key' || $$')$$,
  'backup_owner_mismatch', 'جهاز آخر لا يرفع لنفس البقالة');
select test.fails($$select app.backup_register('$$ || :'st' || $$', '777700201', 'x', 'dev-BK1', 'pub-BK1', 'other-key-xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx')$$,
  'backup_key_mismatch', 'مفتاح النسخ لا يتغير');
select test.fails($$select app.backup_register(gen_random_uuid(), '777700201', 'x', 'dev-X', 'pub-X', 'short')$$,
  'backup_key_invalid', 'مفتاح قصير مرفوض');

-- بقالة مفعّلة: الرقم يجب أن يطابق رقمها
select app.create_store('بقالة مفعّلة', '777700202', 'رامي', '00000000-0000-0000-0000-0000000aa0a1', 'dev-BK2') as reg \gset
select test.fails($$select app.backup_register('$$ || :'reg' || $$', '777700299', 'x', 'dev-BK2', 'pub-BK2', '$$ || :'key' || $$')$$,
  'backup_owner_mismatch', 'بقالة مسجلة برقم آخر');

-- حد البقالات لكل رقم
select app.backup_register(gen_random_uuid(), '777700203', 'ب', 'd', 'p', :'key') from generate_series(1, 5);
select test.fails($$select app.backup_register(gen_random_uuid(), '777700203', 'ب', 'd', 'p', '$$ || :'key' || $$')$$,
  'backup_phone_limit', '5 بقالات كحد أقصى لكل رقم');

-- ---------------------------------------------------------------------
-- 2) الرفع والاحتفاظ
-- ---------------------------------------------------------------------
select test.ok(app.backup_check(:'st', 'bn-1') = 'pub-BK1', 'المفتاح العام للتحقق من التوقيع');
select test.fails($$select app.backup_check('$$ || :'st' || $$', 'bn-1')$$, 'replay_detected', 'منع الإعادة');
select test.ok(app.backup_check(gen_random_uuid(), 'bn-2') is null, 'بقالة غير مسجلة: لا مفتاح');

select test.fails($$select app.backup_put('$$ || :'st' || $$', '{"store_id":"other"}', '\x00')$$,
  'backup_meta_mismatch', 'غلاف لبقالة أخرى');
select test.fails($$select app.backup_put(gen_random_uuid(), '{}', '\x00')$$, 'backup_owner_unknown', 'بقالة غير مسجلة');

-- 40 يوماً من النسخ، نسختان في اليوم (مؤرَّخة للخلف)، ثم الاحتفاظ
select test.ok(app.backup_put(:'st', jsonb_build_object('store_id', :'st', 'n', -1, 'j', 0), '\x01020304') is not null,
  'رفع نسخة');
delete from app.backups where store_id = :'st';
insert into app.backups (store_id, created_at, meta, size, data)
select :'st', now() - make_interval(days => i, hours => j) - interval '1 minute',
       jsonb_build_object('store_id', :'st', 'n', i, 'j', j), 4, '\x01020304'
  from generate_series(0, 39) i, generate_series(0, 1) j;
select app.backup_prune(:'st');
select test.ok((select count(distinct created_at::date) from app.backups
                 where store_id = :'st' and created_at > now() - interval '7 days') = 7
               and (select count(*) from app.backups where store_id = :'st' and created_at > now() - interval '6 days 23 hours') <= 7,
  'آخر 7 أيام: نسخة واحدة لكل يوم');
select test.ok((select count(*) = count(distinct date_trunc('month', created_at)) from app.backups
                 where store_id = :'st' and created_at < now() - interval '8 days'), 'الأقدم: نسخة واحدة لكل شهر');
select test.ok((select count(*) = 1 and max(created_at) > date_trunc('month', now()) - interval '1 day'
                  from app.backups where store_id = :'st' and created_at < date_trunc('month', now())),
  'الشهر الماضي: نسخته الأخيرة فقط');
select test.ok((select count(*) from app.backups where store_id = :'st') = 8, 'المجموع: 7 أيام + الشهر الماضي');
select test.ok((select bool_and((meta ->> 'j')::int = 0) from app.backups where store_id = :'st'), 'المحفوظة هي الأحدث في يومها');

-- ---------------------------------------------------------------------
-- 3) الاسترجاع
-- ---------------------------------------------------------------------
select test.ok(exists (select 1 from app.wa_start('777700201', 'restore')), 'واتساب للاسترجاع: رقم له نسخ (بقالة تجربة)');
select test.ok(exists (select 1 from app.wa_start('777700202', 'restore')), 'واتساب للاسترجاع: رقم بقالة مسجلة');
select test.fails($$select * from app.wa_start('777700299', 'restore')$$, 'phone_unknown', 'رقم بلا بقالة ولا نسخ');

select app.restore_open('777700201') as tok \gset
select app.restore_list(:'tok') as lst \gset
select test.ok(jsonb_array_length(:'lst'::jsonb) = 1 and (:'lst'::jsonb -> 0 ->> 'store_id') = :'st'
               and (:'lst'::jsonb -> 0 ->> 'backup_key') = :'key', 'قائمة بقالات الرقم مع مفتاح النسخ');
select test.ok(((:'lst'::jsonb -> 0 -> 'backups' -> 0 ->> 'created_at')::timestamptz)
               > ((:'lst'::jsonb -> 0 -> 'backups' -> 1 ->> 'created_at')::timestamptz), 'النسخ الأحدث أولاً');
select test.ok((:'lst'::jsonb -> 0 -> 'backups' -> 0) ? 'meta' and not ((:'lst'::jsonb -> 0 -> 'backups' -> 0) ? 'data'),
  'القائمة بلا محتوى النسخ');

select (:'lst'::jsonb -> 0 -> 'backups' -> 0 ->> 'id') as bid \gset
select test.ok(app.restore_get(:'tok', :'bid') = '\x01020304'::bytea, 'تنزيل النسخة');
select test.ok(app.restore_key(:'tok', :'st') = :'key', 'مفتاح النسخ للاسترجاع من ملف');

select app.restore_open('777700202') as tok2 \gset
select test.fails($$select app.restore_get('$$ || :'tok2' || $$', '$$ || :'bid' || $$')$$, 'backup_not_found',
  'رقم آخر لا يُنزّل نسخ غيره');
select test.fails($$select app.restore_key('$$ || :'tok2' || $$', '$$ || :'st' || $$')$$, 'backup_not_found',
  'رقم آخر لا يأخذ مفتاح غيره');
select test.ok(app.restore_list(:'tok2') = '[]'::jsonb, 'رقم بلا نسخ: قائمة فارغة');
select test.fails($$select app.restore_list('wrong')$$, 'restore_expired', 'رمز جلسة خطأ');

update app.restore_sessions set expires_at = now() - interval '1 second'
 where token_hash = encode(sha256(convert_to(:'tok2', 'UTF8')), 'hex');
select test.fails($$select app.restore_list('$$ || :'tok2' || $$')$$, 'restore_expired', 'الجلسة تنتهي بعد 30 دقيقة');

-- الجوال الجديد يصير صاحب الرفع
select app.restore_rebind(:'tok', :'st', 'dev-BK1-new', 'pub-BK1-new');
select test.ok((select public_key = 'pub-BK1-new' and rebound_at is not null from app.backup_owners where store_id = :'st'),
  'بعد الاسترجاع: مفتاح الجهاز الجديد');
select test.fails($$select app.backup_register('$$ || :'st' || $$', '777700201', 'x', 'dev-BK1', 'pub-BK1', '$$ || :'key' || $$')$$,
  'backup_owner_mismatch', 'الجوال القديم لا يرفع بعد الاسترجاع');

select test.ok(not has_function_privilege('anon', 'app.restore_list(text)', 'execute')
           and not has_function_privilege('authenticated', 'app.backup_put(uuid, jsonb, bytea)', 'execute')
           and not has_function_privilege('authenticated', 'app.restore_key(text, uuid)', 'execute')
           and not has_function_privilege('anon', 'app.backup_register(uuid, text, text, text, text, text)', 'execute'),
  'دوال النسخ لمفتاح الخدمة فقط');
select test.ok(not exists (select 1 from pg_policies where schemaname = 'app' and tablename in ('backups', 'backup_owners')),
  'لا وصول مباشر لجداول النسخ (RLS بلا سياسات)');
