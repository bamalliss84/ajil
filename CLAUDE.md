# CLAUDE.md — مشروع «آجِل» (Ajil)

هذا الملف يقرؤه Claude Code تلقائياً عند فتح المشروع. اقرأه كاملاً قبل أي عمل، ثم `docs/NEXT_TASKS.md`.

## ما هو المشروع
منصة اشتراكات (Multi-Tenant SaaS) لإدارة البيع الآجل والديون في البقالات. السوق الأول اليمن (المكلا مدينة التجربة)، والنظام مبني ليعمل في أي دولة.
- تطبيق Android لصاحب البقالة وموظفيه — **يعمل بدون إنترنت** ويتزامن لاحقاً
- صفحة ويب للمشترك (نفس محتوى التطبيق، تحتاج اتصالاً)
- لوحة إدارة المنصة (الاشتراكات والتفعيل)
- صفحة تعريف تسويقية (HTML بسيط)

التحليل الكامل: `docs/SPEC.md` — التصميم: `docs/DESIGN.md` و `docs/design/*.dc.html`
القرارات (الأحدث، تتقدّم على SPEC عند التعارض): `docs/DECISIONS.md`

## التقنيات
| الجزء | التقنية |
| --- | --- |
| الخادم | Supabase (PostgreSQL 15 + Auth + Realtime + Edge Functions). محلياً: Supabase CLI + Docker |
| التطبيق | Flutter (Android + Web)، قاعدة محلية drift — **مشفّرة بـ SQLCipher على الجوال** (`data/local/connection/`)، و sqlite3.wasm على الويب |
| الويب | صفحة المشترك = تطبيق `app/` مبنياً للويب (متصل فقط). لوحة الإدارة مشروع منفصل `web/admin`. يشتركان في `packages/ajil_core` |
| الحالة | Riverpod |
| التنبيهات | flutter_local_notifications (محلية، تعمل بدون نت) |

## الهيكل
```
supabase/migrations/   مخطط قاعدة البيانات — لا تعدّل ملفاً قديماً، أضف migration جديدة دائماً
supabase/functions/    Edge Functions (Deno/TypeScript)
supabase/tests/        اختبارات SQL — يجب أن تبقى كلها ناجحة
app/                   تطبيق Flutter
web/admin/             لوحة إدارة المنصة (Flutter Web)
web/landing/           صفحة التعريف (HTML)
packages/ajil_core/    النماذج، الاتصال بالخادم، منطق المزامنة المشترك
docs/                  التحليل والتصميم والمهام
```

## قواعد لا تُكسر
1. **العزل:** كل جدول فيه `store_id`، والتشغيلية فيها `branch_id`. الحماية بـ RLS في قاعدة البيانات، لا في التطبيق فقط. المطالبات من JWT: `store_id`, `app_user_id`, `app_role` (يضيفها `public.ajil_access_token_hook`).
2. **السجل المالي يُضاف فقط:** لا UPDATE ولا DELETE على `app.transactions` أبداً. التصحيح بحركة `void` (قيد عكسي) بسبب إلزامي.
3. **الإشارة والرصيد يحسبهما الخادم:** `signed_amount` و `customer_balances` من الـ triggers. التطبيق يحسب محلياً للعرض فقط ويعتمد قيمة الخادم بعد المزامنة.
4. **المبالغ `numeric` في PostgreSQL و `Decimal` في Dart** — ممنوع `double` للمال.
5. **كل حركة تُنشأ في الجوال بـ UUID + `device_seq` متزايد** (عدّاد واحد للجهاز)، تُحفظ محلياً بحالة `pending`، وتُرفع عبر `sync-push` الموقّعة فقط، ولا تصبح `synced` إلا بعد تأكيد الخادم.
6. **عملة لكل حركة**، والرصيد منفصل لكل (زبون، عملة)، بدون تحويل تلقائي.
7. **الحذف ممنوع للزبائن** — أرشفة فقط. والبيانات لا تُحذف عند انتهاء الاشتراك (قراءة فقط بعد 7 أيام).
8. **الفرع يُختار في شاشة الدخول** ولا يُبدَّل من داخل التطبيق (خروج ثم دخول).
9. **رسائل واتساب لا تُرسل آلياً** — تُفتح من جوال صاحب البقالة بضغطة (wa.me).

## اصطلاحات
- واجهة عربية كاملة RTL، خط Tajawal (400/500/700 — لا وزن 600)، الألوان في `docs/DESIGN.md`.
- أخطاء قاعدة البيانات: `رمز_إنجليزي: رسالة عربية` (مثل `plan_customer_limit: …`). التطبيق يعرض الجزء العربي ويتصرف حسب الرمز.
- الأرقام: إعداد للاختيار بين الهندية (١٢٣) والعادية (123). أرقام الجوال تُعرض LTR.
- الدخول في Supabase Auth ببريد داخلي مشتق: `u{user_no}.{store_phone}@users.ajil.app` + كلمة المرور.

## الأوامر
```bash
powershell -ExecutionPolicy Bypass -File scripts/dev-up.ps1     # Supabase + الدوال + adb reverse
powershell -ExecutionPolicy Bypass -File scripts/run-phone.ps1  # بناء وتثبيت على الجوال الموصول
npx supabase start && npx supabase db reset           # تشغيل وتطبيق المخطط
psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v ON_ERROR_STOP=1 -f supabase/tests/ledger_test.sql
npx supabase db reset                                  # تنظيف بعد الاختبارات
cd app && flutter pub get && flutter test && flutter run
```
**بعد أي تغيير في قاعدة البيانات شغّل الاختبارات، وأضف اختباراً لكل قاعدة جديدة.**

## الحالة الحالية
- ✅ المرحلة 0: التحليل والتصميم (8 شاشات)
- ✅ المرحلة 1: قاعدة البيانات — 27 migrations و **603 اختبارات ناجحة** (`supabase/tests/`، تُشغَّل داخل حاوية `supabase_db_ajil` لأن psql غير مثبت على Windows)، pg_cron مفعّل ومجدول
- ✅ تقوية العزل (migration 12 + `isolation_test.sql`): الوعد يتحقق من الزبون، `created_by` من التوكن، الموظف الموقوف يفقد الوصول فوراً، EXECUTE مسحوبة من public/anon (كل دالة جديدة في `app` تحتاج `revoke execute … from public, anon`)، `current_subscription` لبقالتي فقط، OTP والأكواد بـ `gen_random_bytes`
- ✅ المرحلة 2.1: Edge Functions — send-otp, register-store, add-employee, reset-password, sync-push — مجرّبة محلياً بـ curl + 6 اختبارات للمنطق المشترك
- ✅ المرحلة 2.2: `packages/ajil_core` — 49 اختباراً ناجحاً
- ✅ المرحلة 2.3–2.4: تطبيق Flutter يُترجم: `flutter analyze` بلا أخطاء، `flutter test` 12/12. البيئة Flutter 3.24.5 (لهذا `drift_flutter <0.2.5` و override لـ `app_links`)
- ✅ التجربة على جوال حقيقي (لاسلكياً): `scripts/dev-up.ps1 -Phone ip:port` ثم `scripts/run-phone.ps1 -Phone ip:port` (adb reverse ← `SUPABASE_URL=http://127.0.0.1:54321`). مُتحقَّق حتى شاشة PIN؛ بقية السيناريو يدوي
- 🟡 مطابقة التصميم: الثيم والخط وكل الشاشات أُعيد بناؤها حسب `docs/design` (`widgets/ui.dart`)، وقورنت لقطات الجوال بالتصميم (عدا شاشة الدخول)
- ✅ شاشة التقارير (يوم/شهر/سنة/فترة + PDF/Excel) حسب `docs/REPORTS_SPEC.md` — منطقها في `ajil_core/src/reports.dart` (ajil_core 46 اختباراً)
- ✅ لوحة الإدارة (`web/admin`): تُترجم وجُرّبت في المتصفح محلياً — `scripts/run-admin.ps1` (http://localhost:8090)، مدير محلي `scripts/create-platform-admin.ps1`
- 🟡 المرحلة 3: صفحة التعريف (`web/landing`) لم تكتمل؛ صفحة المشترك = التطبيق نفسه على الويب — ✅ جُرّبت كاملة (`scripts/run-web.ps1`، http://localhost:8091): زبون، حركة متصلة، ومنع الكتابة بدون اتصال. `drift_worker.js` يُترجم من `app/tool/drift_worker.dart`
- ✅ فتح تطبيق الجوال بدون نت بعد إغلاقه: يفتح من آخر جلسة محفوظة (كان يعلق على شاشة البداية) — مُتحقَّق على الجوال
- ✅ رابط كشف الحساب العام: `app.statement_links` + `app.public_statement` (الدالة الوحيدة لـ anon)، الصفحة `web/statement/index.html` (`scripts/run-statement.ps1`، http://localhost:8092/statement/#token)، وفي التطبيق: الزبون ← الكشف والمزيد ← «رابط كشف الحساب»، و`{الرابط}` في التذكير ورسائل الأرصدة (`STATEMENT_BASE_URL`)
- ✅ كشف الزبون بأسلوب «رصيد مُرحَّل» (Balance Forward): رأس شاشة الزبون = **الصافي فقط + آخر سداد** (لا إجماليات تاريخية)، والكشف لفترة يوم/شهر/سنة/فترة/الكل (الافتراضي الشهر الحالي): رصيد سابق ← حركات الفترة ← حركة الفترة ← الرصيد النهائي — `Statement.forPeriod` و`LastPayment` في `ajil_core`، وPDF بنفس الترتيب. الكشف العام: `app.public_statement(token, from, to)` (migration 15 + `statement_period_test.sql`) والصفحة فيها اختيار الفترة
- ✅ مظهران قابلان للتبديل **لكل مستخدم** (migration 14 + `theme_test.sql`): `app_users.theme` (`classic`|`ocean`) و`app.set_my_theme` (صف المستخدم الحالي فقط)، والكشف العام يتبع مظهر **المالك**. في Flutter: `AjilTheme` (ThemeExtension) عبر `context.ajil.<رمز>` — **ممنوع أي لون ثابت خارج `core/theme.dart`** (حتى ملفات PDF عبر `services/pdf_palette.dart`). `state/theme_controller.dart`: محلياً لكل `app_user_id` ويُطبَّق قبل أول إطار بدون نت، والتغيير بدون اتصال يُرفع بعد أول مزامنة ناجحة. الإعدادات ← «مظهر التطبيق». `web/admin` يدعم `?theme=ocean` وزر تبديل. **180 اختبار SQL**، `flutter test` 17/17 (وقتها)
- ✅ الخط **Tajawal** في التطبيق والإدارة وملفات PDF (400/500/700، لا 600) — مُتحقَّق على محاكي Android
- ✅ تشفير القاعدة المحلية بـ SQLCipher: مفتاح 256 بت للجهاز في التخزين الآمن، تحويل القاعدة القديمة في مكانها، ويرفض العمل بلا SQLCipher. **لا تُرجع `drift_flutter` أو `sqlite3_flutter_libs`**. `flutter test` 23 (+2 على الجوال فقط)، و`integration_test/db_encryption_test.dart` 5/5 على المحاكي
- ✅ **الزبون في كل الفروع** (migration 16 + `shared_customers_test.sql`): إعداد `store_settings.shared_customers` (افتراضي نعم، `app.set_shared_customers` للمالك). `customers.branch_id` = فرع الإنشاء، الحركة في أي فرع، الإلغاء من فرع الأصل. الرصيد لكل **(زبون، فرع، عملة)**. الموظف يرى الزبائن وإجمالي كل فرع، والحركات لفروعه فقط (`app.can_see_branch_row`). في التطبيق: `LocalBranchBalances` (drift v3)، `CustomerWithBalance.others/totals`، بطاقة «كل الفروع»، وسقف الدين على الإجمالي. `flutter test` 26
- ✅ **الباقات الجديدة** (migration 17 + `plans_test.sql`): trial · local «آجِل جوال» · cloud · business · enterprise بحدود فروع/مستخدمين/أجهزة (`app.plan_limits`)، والزبائن بلا حد (حُذف `plan_customer_limit`). الأسعار في `app.plan_prices` لمدير المنصة فقط — **لا أسعار في التطبيق**. الاشتراك الساري = آخر تفعيل بدأ، والترقية من المحلية تبدأ فوراً مع `app.upgrade_credit`. التطبيق يقرأ `app.my_plan()`
- ✅ **بقالة بدون إنترنت + تجربة 30 يوماً** (التطبيق فقط): `/start` ← `SessionController.createLocalStore` (معرّفات UUID من الجوال في `LocalStoreProfile`، الخزنة الآمنة) ← PIN. التجربة `LocalTrial` في القاعدة المشفّرة ولا تمددها إعادة التاريخ، وبعدها «قراءة فقط». `WorkSession.local` ← لا خادم ولا مزامنة، والحركات `synced` بلا server_seq (تُعاد pending عند الترقية). `flutter test` 27، ajil_core 53. لم تُجرَّب على جوال
- ✅ **ترخيص الباقة المحلية الموقّع** (migration 18 + `license_test.sql`، **311 اختبار SQL**): الشراء بالنت مرة واحدة عبر `local-activate` (OTP + كود الوكيل + كلمة مرور البقالة) يسجّل البقالة **بمعرّفات الجوال** ويرجع ترخيصاً ECDSA (البقالة، الجهاز، بصمة مفتاحه، الباقة، الانتهاء). التطبيق يتحقق منه بلا نت (`LicenseVerifier` + `License` في ajil_core) ويحدّثه أو يجدده بكود عبر `license` (طلب موقّع من الجهاز). المفتاح الخاص `AJIL_LICENSE_PRIVATE_KEY` في `supabase/functions/.env` والعام `--dart-define=LICENSE_PUBLIC_KEY` (السكربتات تمرره). ajil_core 57، `flutter test` 27
- ✅ **التحقق العكسي عبر واتساب** (migration 19 + `whatsapp_verify_test.sql`، **341 اختبار SQL**): `wa-verify-start` (رمز + سرّ للجوال الطالب + رابط wa.me لرقم المنصة `WA_PLATFORM_NUMBER`) ← العميل يضغط «إرسال» ← `wa-webhook` (توقيع Meta `WA_APP_SECRET`) يطابق رقم المُرسِل والرمز ← `wa-verify-status`. الإثبات `{wa_request, wa_secret}` بدل OTP في `register-store` و`reset-password` و`local-activate` (`_shared/phone_proof.ts`)، والـ OTP احتياط. التطبيق: `PhoneVerifyBox`. محلياً: `scripts/wa-simulate.ps1 -From <الرقم>`. `flutter test` 29
- ✅ **النسخ الاحتياطي والاسترجاع للباقة المحلية** (migration 20 + `backup_test.sql`، **377 اختبار SQL**): ملف `.ajil` مشفّر AES-256-GCM (`BackupFile` في ajil_core، الغلاف مكشوف وموثَّق) من `services/local_backup.dart`. المفتاح من الجوال ويُحفظ في الخادم (`backup_owners`) ولا يُعطى إلا بعد التحقق عبر واتساب (غرض `restore`). `backup-upload` (موقّع من الجهاز، نسخة يومية تلقائية، احتفاظ 7 أيام + شهرية) و`backup-restore`. «أرسل نسخة لنفسك» عبر share_plus، و`/restore` «استعادة بقالتي» (من الخادم أو من ملف). Google Drive (`services/drive_backup.dart`، `drive.file`) نسخة يومية للبريد المسجل — **يعمل بعد إنشاء OAuth client لـ Android في Google Cloud** (`docs/NEXT_TASKS.md`). «نسخ الآن» بنافذة تقدّم. ajil_core 60، `flutter test` 31
- ✅ **نقل الاشتراك لجوال آخر** (migration 21 + `transfer_test.sql`، **405 اختبار SQL**): من «استعادة بقالتي» ← واتساب + كلمة مرور البقالة ← `local-transfer` (موقّع من الجوال الجديد) يوقف القديم («قراءة فقط» عند اتصاله) ويصدر ترخيصاً لبقية المدة. نقلتان في السنة (`app.transfers_left`)، والزيادة عبر الدعم، وكل نقل في `app.device_transfers`. `restore_rebind` للتجربة فقط. مُجرَّب على الجوال. المظهر وأوقات النسخ تنتقل مع الاسترجاع. `flutter test` 32
- ✅ **النقل عبر الدعم** (migration 22 + `transfer_support_test.sql`، **443 اختبار SQL**): إذن نقل لمرة واحدة من لوحة الإدارة (`app.transfer_permits`، `admin_grant_transfer`) يتجاوز النقلتين ويُسجَّل `via='support'`، وخيار «نسي كلمة المرور» (`new_password` في `local-transfer`). تغيير رقم البقالة `admin-change-phone` (يحدّث بريد الدخول). صفحة «النقل» في `web/admin`. مُجرَّب على الجوال وفي المتصفح
- ✅ **استعادة كلمة مرور المالك بإذن الدعم** (migration 23 + `password_reset_permit_test.sql`، **460 اختبار SQL**): `reset-password` (وضع المالك) لا يكفيه واتساب — يحتاج إذناً لمرة واحدة من لوحة الإدارة (`admin_grant_password_reset`)، وإلا `reset_needs_support` (§9ب)
- ✅ **الجوال المسروق أو المفقود** (migration 24 + `stolen_device_test.sql`، **495 اختبار SQL**): المالك يبلّغ من «الأجهزة» مع وقت الفقد (`report_stolen`: إيقاف، خروج الجلسات الأخرى، قفل 24 ساعة) ← ما يرفعه الجهاز يُحجز في `quarantined_transactions` (قبول/رفض) و«إلغاء الكل» قيد عكسي لما وصل بعد الفقد. المحلية: وقت الفقد في «استعادة بقالتي» يعلّم النسخ ويقفل النقل الذاتي (`mark_device_lost`)
- ✅ **الإبلاغ عبر الدعم والإنذار المبكر** (migration 25 + `support_report_test.sql`، **520 اختبار SQL**): لوحة الإدارة ← البقالات ← «الأجهزة والإبلاغ عن سرقة» (`admin_report_stolen` و`admin_unlock` بسبب إلزامي، سجل `admin_actions`). التطبيق: الإعدادات ← «تنبيهات الأمان» (`security_flags`: تاريخ قديم، يعاكس التسلسل، مبلغ كبير، دفعة بعد انقطاع، جهاز مسروق؛ و`activity_log` لأجهزة الموظفين)
- ✅ **الإضافات المدفوعة، رابط الكشف للمحلية، حذف الحساب، تاريخ الأرصدة** (migration 26 + `addons_deletion_test.sql`، **575 اختبار SQL**): `app.addon_prices`/`store_addons` تُحسب في `plan_limits`، `statement-snapshot` (موقّع) ← `app.statement_snapshots`، `deletion_requests` (الإعدادات ← «حذف الحساب»، والإدارة ← «طلبات الحذف»)، `balance_notice_as_of` و«تغيير التاريخ» داخل الدفعة. لوحة الإدارة أُعيد تصميمها (شريط جانبي، ملخص، الأسعار). صفحة المشترك في عمود وسط الشاشة العريضة. مُجرَّب على الجوال. `flutter test` 32، ajil_core 62
- ✅ **تجهيز Google Play**: مفتاح الرفع `app/android/upload-keystore.jks` + `key.properties` (خارج git — احفظ نسخة)، targetSdk 35، 1.0.0+1، `scripts/build-release.ps1` (من `release.env`) و`scripts/deploy-cloud.ps1 -ProjectRef … -NewLicenseKeys`
- ✅ **نسخ الواتساب تتحدّث من المتجر والعكس** (`docs/NEXT_TASKS.md` §التوزيع): `applicationId` ثابت `app.ajil.ajil`، ونسخة release **تفشل** برسالة واضحة إن نقص `key.properties` أو المفتاح (لا رجوع لمفتاح debug)، والنسخ الاحتياطي ونقل الجهاز لأندرويد معطّلان (`data_extraction_rules.xml`) لأن الخزنة والقاعدة المشفّرة مربوطة بـ Keystore الجوال. **لا تغيّر أسماء مفاتيح التخزين** (`ajil.db_key`، `ajil.device_key`، `ajil.session_cache`، `ajil.login_memory`…) ولا تخزين المظهر (`FlutterSecureStorage()` بلا encryptedSharedPreferences) — وإلا يخرج العميل أو تضيع قاعدته بعد التحديث
- ✅ **دليل النشر `docs/PLAY_STORE.md`**: توقيع Play، البطاقة، Data safety، حساب المراجع، والصورة المميزة (`app/assets/branding/`)
- ✅ **أيقونة التطبيق وشاشة البداية** بشعار آجِل (بدل شعار Flutter): `python app/tool/make_icons.py` يولّد كل المقاسات وأيقونة المتجر 512 (`app/assets/branding/`)
- ✅ **PDF:** كل ملفات PDF تأخذ الخط من `services/pdf_fonts.dart` (`PdfFonts.theme()`) — يصلح الياء المنفصلة («شاي») الناقصة في Tajawal. `flutter test` 35
- ✅ **«الباقات والترقية»** (الإعدادات): الباقات بحدودها ومميزاتها بلا أسعار (`PlanCatalog` في ajil_core)، «اطلب هذه الباقة» عبر واتساب الدعم، و«عندي كود». زر «الباقات» في أخطاء حدود الباقة. صفحة التعريف بالباقات الأربع. ajil_core 67
- ✅ **الترقية لسحابية من التطبيق** (migration 27 + `cloud_upgrade_test.sql`، **603 اختبار SQL**): الإعدادات ← «الترقية لسحابية»: كلمة مرور البقالة + كود سحابة (أو تفعيل الدعم ← `cloudReady`)، أو من التجربة بالتحقق + كود (`local-activate` بـ `cloud: true`). `app.start_cloud_upgrade` ثم `_convertToCloud`: الحركات المحلية تُرقَّم باسم هذا الجهاز (`CloudUpgrade.uploadOrder`) وتُرفع بالمزامنة العادية على القاعدة نفسها. دفتر ما قبل الترقية لا يظهر في تنبيهات الأمان. مُجرَّب على الجوال (من التجربة). ajil_core 71
- ⏭️ التفاصيل والخطوات: `docs/NEXT_TASKS.md`

حدّث هذا القسم و `docs/NEXT_TASKS.md` في نهاية كل جلسة عمل.

## ملاحظة للعمل
المبرمج يعمل على مشاريع أخرى بالتوازي (توصيل السيارات، منصة المدارس). هذا المشروع مستقل تماماً: لا تستورد أو تخلط كوداً أو إعدادات من مجلدات أخرى.
