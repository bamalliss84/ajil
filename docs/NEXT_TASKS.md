# المهام القادمة

اعمل بالترتيب. بعد كل مهمة: شغّل الاختبارات، أشّر عليها هنا (✅)، وحدّث «الحالة الحالية» في `CLAUDE.md`.

> **مهم:** كود Flutter و Dart كُتب كاملاً **بدون مترجم** (لم يكن Flutter متاحاً في بيئة الكتابة).
> قاعدة البيانات مختبرة فعلياً (97 اختباراً)، ومنطق Edge Functions المشترك مختبر (6 اختبارات).
> أول مهمة لك: تشغيل `flutter analyze` وإصلاح أي أخطاء ترجمة أو اختلاف في إصدارات الحزم — **بدون تغيير القواعد في CLAUDE.md**.

## ✅ الإضافات، رابط الكشف للمحلية، حذف الحساب، تاريخ الأرصدة، تجهيز Google Play (2026-11-30) — `DECISIONS.md` §8ب §9ج §9د §10
- **migration 26** + `addons_deletion_test.sql` (55 ← **575**): `addon_prices`/`store_addons` (فرع، مستخدم، جهاز، رابط الكشف) تُحسب في `plan_limits` و`my_plan`. `admin_grant_addon`/`admin_cancel_addon`. `statement_snapshots` + `snapshot_put` (الدالة `statement-snapshot` الموقّعة)، و`public_statement` يرجع للقطة إن لم تكن البقالة سحابية (الأصلية صارت `cloud_statement`). `deletion_requests` + `admin_process_deletion` (إخفاء الزبائن، إبطال الروابط، حذف النسخ، إيقاف وحظر الحسابات، تحرير الرقم، السجل المالي يبقى). `store_settings.balance_notice_as_of` (today | month_end).
- **التطبيق:** «حذف الحساب» في الإعدادات (المحلية تمسح البقالة من الجوال)، رابط الكشف للمحلية المرخّصة (يُحدَّث مع كل نسخة احتياطية)، الإضافات في الاستخدام، تاريخ «الرصيد حتى» الافتراضي في «التنبيهات والتحصيل» و«تغيير التاريخ» داخل الدفعة وتنبيه الدفعة القديمة. صفحة المشترك في عمود وسط الشاشة العريضة.
- **لوحة الإدارة:** إعادة تصميم (دخول متدرّج، شريط جانبي/قائمة، الملخص و«يحتاج انتباهك»، شرائح تصفية)، نافذة الإضافات، صفحة الأسعار، صفحة طلبات الحذف.
- **Google Play:** `upload-keystore.jks` + `key.properties` (خارج git)، targetSdk 35، `1.0.0+1`، أُزيل `SCHEDULE_EXACT_ALARM`، `scripts/build-release.ps1` و`scripts/deploy-cloud.ps1`، `privacy.html#delete-account`.
- **الأدلة:** `docs/GUIDE_STORE_APP.md` (للبقالة) و`docs/GUIDE_ADMIN.md` (للإدارة).
- ✅ مُجرَّب على الجوال (بقالة النور): رابط الكشف المحلي (55,500 من اللقطة)، شاشة الحذف (بلا ضغط)، إعداد التاريخ، «تغيير التاريخ» في دفعة 27/11. وفي المتصفح: كل صفحات الإدارة ومنح إضافة.
- [ ] **خطوات المالك قبل الرفع:**
  1. انسخ احتياطياً `app/android/upload-keystore.jks` و`key.properties`. ضياعهما يمنع تحديث التطبيق.
  2. أنشئ مشروع Supabase ← `scripts/deploy-cloud.ps1 -ProjectRef … -NewLicenseKeys` ← نفّذ SQL الذي يطبعه، وفعّل خطّاف التوكن.
  3. املأ `release.env` ← `scripts/build-release.ps1` ← جرّب الـ apk على جوال.
  4. Play Console: البطاقة، رابط الخصوصية، رابط الحذف `privacy.html#delete-account`، Data safety.
  5. OAuth client لـ Android ببصمة SHA-1 الـ release (أو App Signing) لـ Drive، ثم Publish app.
  6. أسرار واتساب (Meta) و OTP في `.env.production`.
- [ ] لم يُبنَ `build-release.ps1` فعلياً (يحتاج قيم الإنتاج) — شغّله بعد الخطوة 2.

## ✅ الإبلاغ عبر الدعم والإنذار المبكر (2026-11-29) — `DECISIONS.md` §9ب
- **migration 25** + `support_report_test.sql` (25 اختباراً ← **520**):
  - `mark_stolen` منطق مشترك (المالك `report_stolen`، الدعم `admin_report_stolen`، الاسترجاع `mark_device_lost`)، و`devices.stolen_by/stolen_reason`.
  - `admin_store_devices(store)` و`admin_report_stolen(device, lost_at, reason)` و`admin_unlock(store, reason)` (`not_locked` إن لم تكن مقفلة)، والسجل `app.admin_actions`. `admin_transfers` يعرض من أبلغ والسبب ورفع القفل.
  - `security_flags(days)` و`activity_log(days)` للمالك فقط.
- **لوحة الإدارة:** البقالات ← ⋮ ← «الأجهزة والإبلاغ عن سرقة» (الأجهزة، إبلاغ بسبب ووقت فقد، رفع القفل). صفحة «النقل» تعرض البلاغ ومن أبلغ ورفع القفل.
- **التطبيق:** الإعدادات ← «تنبيهات الأمان» (`security_alerts_screen.dart`): «حركات غريبة» بأسباب ملوّنة و«نشاط الموظفين»، لفترة اليوم/7/30 يوماً.
- [ ] لا إشعار فوري للمالك بالحركة الغريبة — تظهر عند فتح الشاشة فقط (يحتاج Push أو تنبيه محلي بعد المزامنة).

## ✅ الجوال المسروق أو المفقود (2026-11-29) — `DECISIONS.md` §9ب
- **migration 24** + `stolen_device_test.sql` (35 اختباراً ← **495**):
  - `devices.stolen_at/lost_at/stolen_seq`، `stores.locked_until`، جدول `quarantined_transactions` (للمالك فقط).
  - `report_stolen(device, lost_at)` (المالك): يوقف الجهاز، يحفظ آخر `device_seq`، يحذف كل جلسات مستخدمي البقالة عدا جلسة المبلِّغ (`auth.sessions`)، وقفل 24 ساعة.
  - البوابة تمرر الجهاز المسروق، و`push_transactions` تحجز ما يرفعه (`quarantined`) بلا أثر على الرصيد، ثم `sync-push` يرد `device_invalid` (يمسح الجوال بياناته).
  - `stolen_review` / `quarantine_decide(ids, accept)` / `quarantine_split` (قبول ما كُتب قبل وقت الفقد ورفض ما بعده) / `void_after_loss` (قيد عكسي «جهاز مسروق» لما وصل بعد وقت الفقد، عدا ما قبله المالك من الحجر).
  - القفل (`assert_unlocked`): اعتماد جهاز جديد والنقل الذاتي للمحلية. أذونات الدعم تتجاوزه.
  - المحلية: `local-transfer` يقبل `lost_at` ← `mark_device_lost` (الجوال السابق مسروق + قفل)، و`restore_list` يعلّم النسخ `after_loss` ويُظهر `locked_until`.
  - `admin_transfers` يعرض بلاغات السرقة (وقت الفقد، القفل، عدد المحجوز).
- **التطبيق:** الأجهزة ← ⋮ ← «إبلاغ عن سرقة أو فقد» (`pickLostTime` في `widgets/lost_time.dart`) ← شاشة «مراجعة الجوال المسروق» (`stolen_review_screen.dart`). «استعادة بقالتي»: «جوالك القديم سُرق أو ضاع؟» ← النسخ بعد وقت الفقد ⚠ والمختارة آخر نسخة قبله، ويُرسل `lost_at` مع النقل.
- ✅ مُجرَّب محلياً: `sync-push` كاملاً (قبل البلاغ مقبول، بعده محجوز ثم `device_invalid`، جلسة المسروق لا تتجدد وجلسة المبلِّغ باقية)، والشاشات في نسخة الويب (البلاغ، المراجعة، إلغاء الكل، الرفض).
- [ ] لم يُجرَّب على الجوال: سؤال «فقدت جوالك القديم؟» في «استعادة بقالتي» والنقل مع `lost_at`.
- ✅ الإبلاغ من الدعم: انظر القسم أعلاه (migration 25).
- [ ] مسح بيانات الجهاز المسروق يعتمد على اتصاله؛ والحركات المعلّقة فيه تصل للحجر فقط إن رفعها قبل المسح.

## ✅ النقل عبر الدعم (2026-11-29) — `DECISIONS.md` §6
- **migration 22** + `transfer_support_test.sql` (38 اختباراً ← **443**):
  - `app.transfer_permits`: إذن نقل لمرة واحدة يعطيه مدير المنصة فقط (`admin_grant_transfer(store, reason, skip_password, hours≤168)`، السبب إلزامي، الإذن الجديد يلغي السابق، `admin_revoke_transfer_permit`). للباقة المحلية المدفوعة فقط.
  - `local_transfer`: الإذن الساري يتجاوز حد النقلتين، يُستهلك، ويُسجَّل `via='support'` مع `permit_id` (لا يُحسب من النقلتين). `restore_list` يُظهر `permit`.
  - `admin_change_phone(store, phone, reason)`: فقد الرقم/واتساب — يغيّر `stores.owner_phone` و`backup_owners.phone` ويسجّل في `store_phone_changes`، وإعادته بنفس الرقم آمنة. `admin_transfers()`: سجل النقل والأذونات وتغيير الرقم.
- **Edge Functions:** `local-transfer` يقبل `new_password` بدل `password` مع إذن «نسي كلمة المرور» (يغيّر كلمة مرور المالك قبل النقل). `admin-change-phone` (توكن المدير) يحدّث بريد الدخول المشتق لكل مستخدمي البقالة.
- **التطبيق:** نافذة النقل تقبل الإذن رغم انتهاء النقلتين، وإذن «بلا كلمة مرور» يفتح «نقل الاشتراك بإذن الدعم» (كلمة جديدة + تأكيد، 8 أحرف). النوافذ قابلة للتمرير مع لوحة المفاتيح.
- **لوحة الإدارة:** البقالات ← ⋮ ← «سماح بنقل الاشتراك لجوال جديد» (المحلية فقط) و«تغيير رقم البقالة»، وصفحة «النقل» (السجل + «إلغاء الإذن»).
- ✅ مُجرَّب: نقل بإذن «نسي كلمة المرور» على الجوال (بقالة النور: D نشط)، والإذن والسجل وتغيير الرقم في لوحة الإدارة (بما فيه فشل تحديث البريد ثم إعادته بنفس الرقم).
- ✅ **استعادة كلمة مرور المالك بإذن الدعم** (migration 23 + `password_reset_permit_test.sql`، 17 ← **460**): `reset-password` (وضع المالك) كان يكتفي بواتساب — صار يحتاج إذناً من مدير المنصة (`transfer_permits.kind = 'password'`، `admin_grant_password_reset`، لأي بقالة) يُفحص قبل استهلاك التحقق (`password_permit_check`) ويُستهلك بعده (`password_permit_use`)، وإلا `reset_needs_support`. لوحة الإدارة: ⋮ ← «سماح باستعادة كلمة المرور»، والسجل يُظهر نوع الإذن. شاشة «استعادة كلمة المرور» تشرح أن الموافقة أولاً. مُجرَّب محلياً: بلا إذن مرفوض، بالإذن نجح والدخول بالكلمة الجديدة، والإذن لمرة واحدة.
- [ ] تنسيق التاريخ في لوحة الإدارة بالأرقام الهندية دائماً — يتبع إعداد الأرقام.

## ✅ نقل الاشتراك لجوال آخر (2026-11-27) — `DECISIONS.md` §6
- **migration 21** + `transfer_test.sql` (28 اختباراً ← **405**):
  - `device_transfers` (من، إلى، `self`|`support`، الرقم، الوقت) — لمدير المنصة فقط.
  - `transfers_left` = 2 − نقلات `self` في آخر 365 يوماً (نقل الدعم لا يُحسب).
  - `local_transfer(token, store, device, device_key, public_key)`: رقم جلسة واتساب = رقم البقالة، ليست تجربة ولا سحابية (`transfer_cloud`)، الحد (`transfer_limit`). يوقف الأجهزة النشطة، يسجّل الجديد بحرف تالٍ (B، C…)، ينقل `backup_owners`، ويرجع `license_info` **لبقية المدة نفسها**. إعادة المحاولة بنفس الجهاز ومفتاحه لا تُحسب.
  - `restore_list` يضيف `licensed` و`transfers_left`، و`restore_rebind` يرفض المشتركة (`transfer_required`).
- **`local-transfer`** (طلب موقّع من الجوال الجديد): جلسة الاسترجاع + كلمة مرور البقالة (دخول المستخدم 1، `password_wrong`) ← ترخيص موقّع (reason `transfer`). مُجرَّب محلياً بسكربت Node: كلمة خاطئة 401، صحيحة ← ترخيص وA موقوف وB نشط، إعادة المحاولة لا تُحسب.
- **التطبيق:** «استعادة بقالتي» ← بقالة مشتركة ← نافذة «نقل الاشتراك لهذا الجوال» (كلمة المرور + النقلات المتبقية؛ صفر ← «تواصل مع الوكيل أو الدعم»). `restoreLocal(password:)` ينقل **قبل** كتابة الدفتر، بمعرّف جهاز جديد محفوظ مسبقاً (`ajil.transfer_device.<store>`) ثم `_acceptLicense`. نفس الشيء من «من ملف».
- ✅ **مُجرَّب على الجوال (2026-11-27):** شراء «آجِل جوال» بكود + واتساب (المحاكي) + كلمة المرور ← نسخ الآن ← مسح بيانات التطبيق ← «استعادة بقالتي» ← نافذة النقل (نقلتان) ← كلمة المرور ← PIN ← الدفتر كاملاً والباقة حتى 27 نوفمبر 2027. الخادم: A موقوف، B نشط، نقلة متبقية.
- ✅ إصلاح: بعد «تفعيل» كانت تبقى صفحة الشراء مفتوحة فارغة بلا رسالة (قبول الترخيص يُحدّث الموجّه فيُعاد بناء الصفحة و`mounted` = false) ← الموجّه والرسالة يُؤخذان قبل الانتظار. لم يُجرَّب على الجوال بعد الإصلاح.
- ✅ بعد الاسترجاع: المظهر ينتقل مع النسخة (`owner_theme` عبر `extraKv`)، و«آخر نسخة» (و«آخر رفع» إن كانت من الخادم) = وقت النسخة (`LocalBackup.stampRestored`). اختبار في `local_backup_test.dart` ← `flutter test` 32. وقت Drive يبقى آخر وقت داخل النسخة (لا نعرف إن وصلت تلك النسخة لـ Drive). ✅ مُجرَّب على الجوال (نقل ثانٍ، 2026-11-27): المظهر «فيروزي وكحلي» و«آخر نسخة» 11:29 رجعا. الخادم: A وB موقوفان، C نشط، لا نقلات متبقية.
- ✅ **Drive بعد الاسترجاع/مسح البيانات:** `DriveBackup.stillSignedIn` (فحص صامت عند الفتح؛ بلا نت لا حكم) ← `driveNeedsReconnect`: سطر الإعدادات أحمر «Google Drive متوقف — اضغط لربطه من جديد» + نافذة شرح ← «ربط». حتى يُربط: «نسخ الآن» والنسخة اليومية للخادم فقط. مُتحقَّق على الجوال: السطر الأحمر والنافذة، ثم إعادة الربط ← نسخة 11:49 على الخادم وفي Drive والسطر رجع عادياً.
- [ ] نقل بلا أي نسخة احتياطية (دفتر فارغ بنفس الاشتراك).
- ✅ النقل عبر الدعم وعرضه في لوحة الإدارة (القسم أعلاه).
- ✅ قفل 24 ساعة بعد بلاغ سرقة + الحجر (§9ب) — القسم أعلاه.
- [ ] حرف الجهاز: الجلسة المحلية تفترض 'A' والخادم يعطي B، C… بعد النقل — يهم عند الترقية للسحابة.

## ✅ النسخ الاحتياطي والاسترجاع للباقة المحلية (2026-11-25) — `DECISIONS.md` §5
- **الملف** (`ajil_core/BackupFile`، امتداد `.ajil`):
  - غلاف مكشوف يُقرأ بلا مفتاح: التاريخ، عدد الزبائن والحركات، صافي الأرصدة لكل عملة، اسم الجوال، نسخة المخطط.
  - المحتوى مشفّر AES-256-GCM (pointycastle)، والغلاف موثَّق (AAD) فتعديله يُفسد الفك.
  - +3 اختبارات ← ajil_core 60.
- **المحتوى** (`services/local_backup.dart`): صفوف الزبائن والحركات والوعود والإشعارات وkv + ملف البقالة.
  - **لا تنتقل:** الترخيص (مربوط بالجوال القديم) ومؤشرات المزامنة.
  - **تنتقل:** التجربة وعدّاد الجهاز.
  - الاسترجاع يأخذ الأعمدة المشتركة فقط (نسخة قديمة تعمل على تطبيق أحدث)، ويرفض الكتابة فوق دفتر موجود.
- **المفتاح:** 32 بايت يولَّد على الجوال (الخزنة الآمنة + القاعدة المشفّرة)، ويُرسل للخادم مع أول نسخة. لا يُعطى إلا بعد التحقق عبر واتساب.
- **migration 20** + `backup_test.sql` (36 اختباراً ← 377):
  - `backup_owners`: البقالة (حتى في التجربة، غير مسجلة في stores)، الرقم، مفتاح الجهاز العام، مفتاح النسخ.
    - أول نسخة تسجّل، وبعدها نفس الجهاز فقط.
    - بقالة مفعّلة: الرقم يجب أن يطابق رقمها.
    - 5 بقالات لكل رقم كحد أقصى.
  - `backups`: الاحتفاظ بآخر 7 أيام (نسخة لكل يوم) + نسخة لكل شهر (12 شهراً)، والحد الأقصى 20MB.
  - `restore_sessions` (30 دقيقة) و`restore_list` / `restore_get` / `restore_key` / `restore_rebind`.
  - غرض واتساب `restore` (رقم بقالة مسجلة أو له نسخ).
- **الدوال:**
  - `backup-upload`: طلب موقّع بمفتاح الجهاز، و`x-ajil-device` = البقالة.
  - `backup-restore`: الإجراءات open (واتساب فقط) / download / key / rebind.
  - مُجرَّبة محلياً بسكربت Node:
    - رفعتان (تبقى نسخة لليوم)، وجوال آخر مرفوض، والفتح بلا واتساب مرفوض.
    - بعد واتساب: البقالة والمفتاح والنسخ صحيحة، والتنزيل مطابق بايتاً ببايت.
    - بعد rebind: القديم لا يرفع والجديد يرفع.
- **التطبيق:**
  - نسخة يومية تلقائية على الخادم عند توفر النت (بعد الفتح بـ 15 ثانية، إن مرّت 20 ساعة).
  - الإعدادات: «نسخ احتياطي الآن» و«أرسل نسخة لنفسك (واتساب)».
  - شريط «دفترك غير محمي» فقط إن لم توجد نسخة أو مرّ 7 أيام، وزره «نسخ الآن».
  - `/restore` «استعادة بقالتي» (من شاشة الدخول وشاشة البدء): واتساب ← النسخ الأحدث أولاً (الأحدث مختارة)، ثم «استرجاع» أو «من ملف» (`file_picker`) ← PIN.
  - `flutter test` 31 (+2 للنسخ والاسترجاع).
- [ ] **لم يُجرَّب على الجوال:** نسخ الآن، أرسل لنفسك، استعادة بقالتي (يحتاج جوالاً ثانياً أو مسح بيانات التطبيق).
- ✅ **Google Drive (الكود):** `services/drive_backup.dart` بـ `google_sign_in` وصلاحية `drive.file` (يرى ملفات التطبيق فقط). الإعدادات ← «ربط Google Drive» يختار الحساب، والبريد المسجل يصير بريد الحساب المختار. نسخة يومية تلقائية في مجلد «آجِل — نسخ احتياطية» (أحدث 14، الأقدم للسلة). الاسترجاع منه: تنزيل الملف ثم «من ملف».
- ✅ «نسخ الآن» بنافذة تقدّم مثل التحميل: نسبة مئوية + مراحل (تجهيز ← خادم آجِل ← Drive بنسبة البايتات الفعلية)، ثم نتيجة كل وجهة.
- ✅ **Google Cloud مُعدّ (2026-11-26):** المشروع `ajil-515919` على حساب المالك، Google Drive API مفعّل، شاشة الموافقة «آجِل» (External، وضع Testing، المختبِر bamalliss84.2@gmail.com)، والصلاحية `drive.file` **غير حساسة** (لا تحتاج مراجعة Google). OAuth client «Ajil Android (debug)»: `app.ajil.ajil` + SHA-1 الـ debug لهذا الكمبيوتر. لا ملف في المشروع.
- ✅ **مُجرَّب على الجوال (2026-11-26):** ربط bamalliss84.2@gmail.com ← نافذة التقدّم (تجهيز ← خادم آجِل ← Drive) ← المجلد «آجِل — نسخ احتياطية» ظهر في Drive. Google يعرض خانة Drive **غير مُعلَّمة** في الموافقة: التطبيق يطلبها بـ `requestScopes` ويشرح للمالك إن لم يعلّمها (`drive_scope_denied`). في وضع Testing تظهر شاشة «لم تثبت Google ملكية التطبيق» ← «متابعة»؛ تختفي بعد النشر.
- ✅ **سياسة الخصوصية** `web/landing/privacy.html` (عربي، RTL، فاتح/داكن): ما يُحفظ وأين، النسخ والمفتاح عند المنصة، Google Drive (`drive.file` + بيان Limited Use المطلوب من Google)، واتساب، رابط الكشف، الحذف خلال 30 يوماً بطلب عبر الدعم. القيم `__SITE_URL__` و`__SUPPORT_WHATSAPP__` و`__SUPPORT_EMAIL__` تُستبدل عند النشر. **راجع نص الحذف (30 يوماً) — التزام قانوني منك.**
- [ ] **نشر تطبيق Google (Publish app):** بعد رفع الموقع على الدومين ← Google Cloud ← Branding: الصفحة الرئيسية `__SITE_URL__/` ورابط الخصوصية `__SITE_URL__/privacy.html` والدومين المعتمد (Authorized domains) ← Audience ← Publish app. حتى ذلك: أضف بريد كل عميل تجريبي في Test users (حد 100).
- [ ] قبل النشر: OAuth client ثانٍ ببصمة release (أو بصمة Google Play App Signing)، ثم «Publish app» في Audience ليعمل مع كل البقالات لا المختبِرين فقط.
- ✅ البقالة المسترجعة المفعّلة سابقاً: تُنقل باشتراكها (القسم أعلاه).
- ✅ تعليم النسخ «⚠ بعد وقت الفقد» (migration 24). نسخ الجوال المسروق تُرفض لأن النقل ينقل مفتاح الرفع للجوال الجديد.
- [ ] نص سياسة الخصوصية: المنصة تستطيع فك النسخ المحفوظة عندها (⏳ في DECISIONS).

## ✅ التحقق العكسي عبر واتساب (2026-11-25) — `DECISIONS.md` §7
- **الفكرة:** العميل يرسل لنا رسالة جاهزة («تفعيل آجل 482913») بضغطة منه. لا نرسل له شيئاً ولا مكتبات غير رسمية.
- **migration 19** + `whatsapp_verify_test.sql` (30 اختباراً ← 341):
  - `app.wa_start(phone, purpose)`: رمز 6 أرقام وسرّ للجوال الطالب (يُحفظ مجزّأً sha256)، صالح 10 دقائق، ونفس حدود OTP. الطلب الجديد يُبطل المعلّق.
  - `app.wa_inbound(from, body)`: يطابق رقم المُرسِل والرمز (الأرقام العربية مقبولة). مرة واحدة. سجل `wa_inbound_log` بلا نص الرسالة.
  - `app.wa_status(id, secret)`: يسأل بها الجوال الطالب فقط.
  - `app.wa_consume(id, secret, phone, purpose)`: نفس الرقم والغرض، خلال 15 دقيقة من التحقق، مرة واحدة.
  - الأغراض: `register`، `reset_owner`، `transfer` (للنقل لاحقاً). كلها لمفتاح الخدمة فقط.
- **الدوال** (`verify_jwt = false`):
  - `wa-verify-start` ← الرسالة ورابط wa.me لرقم المنصة (`WA_PLATFORM_NUMBER` من الإعدادات).
  - `wa-verify-status`.
  - `wa-webhook`: GET لتأكيد الاشتراك (`WA_VERIFY_TOKEN`)، وPOST موقّع `X-Hub-Signature-256` (`WA_APP_SECRET`)، بلا توقيع ← 401.
  - `_shared/phone_proof.ts`: `register-store` و`reset-password` (المالك) و`local-activate` تقبل `{wa_request, wa_secret}`، والـ OTP يبقى احتياطاً.
  - `_shared/whatsapp.ts` + 3 اختبارات TS (`run_node_tests.sh` 10/10).
- **المحاكي:** `scripts/wa-simulate.ps1 -From 777123456` يأخذ آخر رمز ينتظر لهذا الرقم ويرسل جسماً بشكل Meta موقّعاً بسر التطوير (`-Text` لنص محدد). `dev-up.ps1` يولّد السرين.
  - مُجرَّب محلياً: البدء، رسالة خاطئة لا تطابق، الصحيحة تطابق ← verified، التسجيل السحابي واستعادة كلمة المرور بإثبات واتساب، الإثبات لا يُستخدم مرتين، الـ webhook بلا توقيع مرفوض.
- **التطبيق:** `widgets/phone_verify.dart` — `PhoneVerifyBox`: «تحقق عبر واتساب» يفتح واتساب برسالة جاهزة، ثم «بانتظار رسالتك…» ويسأل كل 3 ثوانٍ، ثم «تم التحقق». و«واتساب لا يعمل؟ استخدم رمز SMS» بديلاً. في: تفعيل «آجِل جوال»، إنشاء بقالة سحابية، استعادة كلمة مرور المالك. `PhoneProof` في `remote_api.dart`. `flutter test` 29.
- [ ] **لم يُجرَّب على الجوال بعد:** تحقق عبر واتساب ← ارجع للتطبيق ← على الكمبيوتر `scripts\wa-simulate.ps1 -From <الرقم>`.
- [ ] عند الإطلاق (§10): رقم المنصة الحقيقي، WhatsApp Cloud API، ضبط webhook في Meta على `/functions/v1/wa-webhook` بنفس `WA_VERIFY_TOKEN`، و`WA_APP_SECRET` من تطبيق Meta.
- [ ] التحقق عبر الوكيل (الاحتياط الثاني) لم يُبنَ.

## ✅ ترخيص الباقة المحلية الموقّع (2026-11-25) — `DECISIONS.md` §4
- **الصيغة:** `base64url(JSON).base64url(توقيع)` — ECDSA P-256/SHA-256 (r||s). المحتوى: البقالة، `devices.id`، مفتاح الجهاز، بصمة مفتاحه العام (sha256)، الباقة، الانتهاء، وقت الإصدار.
  - الخادم يوقّع: `_shared/license.ts`.
  - التطبيق يتحقق بلا نت: `services/license_verifier.dart` (webcrypto) و`License` في `ajil_core`.
  - المفتاح الخاص في سر الدوال `AJIL_LICENSE_PRIVATE_KEY`. العام يُبنى في التطبيق `--dart-define=LICENSE_PUBLIC_KEY`.
  - `dev-up.ps1` يولّد زوجاً للتطوير في `supabase/functions/.env`، و`run-phone.ps1`/`run-web.ps1` تمرر العام.
  - **في الإنتاج مفتاح ثابت لا يتغير أبداً.**
- **migration 18** + `license_test.sql` (28 اختباراً ← 311):
  - `app.claim_local_store`: البقالة والفرع والمالك والجهاز بمعرّفات الجوال، والاشتراك من كود الوكيل (يبدأ الآن)، ولا تجربة على الخادم.
  - `app.take_local_code`: كود سحابي أو تجربة يُرفض (`code_not_local`).
  - `app.license_check`: nonce لمنع الإعادة، ثم الحالة.
  - `app.local_renew`: التجديد يبدأ من نهاية الحالي.
  - `app.license_info` و`app.licenses` (سجل للإدارة).
  - كلها لمفتاح الخدمة فقط.
  - الباقة المحلية لا تقبل جهازاً ثانياً ولا صفحة ويب (`plan_device_limit`)، فلا يُرفع دفترها.
- **الدوال** (`verify_jwt = false`؛ الطلب موقّع بمفتاح الجهاز بنفس رؤوس sync-push — `_shared/device_request.ts`):
  - `local-activate`: OTP الحالي لرقم البقالة + كلمة مرور البقالة (حساب Auth للمالك u1) + الكود ← `{license}`.
  - `license`: تحديث، أو تجديد بـ `{code}` ← `{license}` | `{revoked}` | `{cloud}`.
  - مُجرَّبة محلياً بسكربت Node: الشراء، التحقق، التحديث، الإعادة مرفوضة، الكود المستخدم مرفوض، تعديل الانتهاء يُبطل التوقيع. اختبار TS للتوقيع (`run_node_tests.sh` 7/7).
- **التطبيق:**
  - الترخيص في القاعدة المشفّرة (`kv: license`، `license_revoked`). يُقبل فقط إن صح توقيعه وكان لهذه البقالة وهذا الجهاز ومفتاحه.
  - الوقت المعتمد لا يرجع للوراء، ويُرفع لوقت إصدار الترخيص.
  - ساري ← مهلة 7 أيام ← «قراءة فقط». الجهاز الموقوف «قراءة فقط» بلا حذف.
  - يُحدَّث بصمت عند الفتح إن مرّ أسبوع أو بقي أقل من 30 يوماً.
  - الشاشات:
    - `/activate`: الرقم ورمز التحقق وكود الوكيل وكلمة مرور البقالة، بلا أسعار.
    - الإعدادات: «تفعيل» قبل الشراء، و«تجديد بكود» بعده.
    - الأشرطة: بقي N يوماً (آخر 14)، المهلة، الانتهاء، الجهاز الموقوف.
  - `ajil_core` 57، `flutter test` 27 (+4 متخطاة، منها اختباران للتحقق من التوقيع يحتاجان webcrypto الأصلي: cmake غير مثبت، فيُختبر على الجوال).
- [ ] **التحقق من التوقيع في Dart لم يُرَ يعمل بعد** (لا cmake للاختبار على الكمبيوتر) — التجربة على الجوال: «تفعيل» بكود تطوير.
- [ ] الاشتراك يبدأ من لحظة الشراء (ما بقي من التجربة لا يُضاف) — قرار للمراجعة.
- [ ] Android ID لم يُضف للربط؛ الربط بمفتاح الجهاز في الخزنة الآمنة (يضيع بالفورمات وإعادة التثبيت ← نقل §6).
- [ ] لوحة الإدارة: عرض البقالات المحلية وتراخيصها (`app.licenses`) والأجهزة.

## ✅ إنشاء بقالة بدون إنترنت والتجربة (2026-11-25) — `DECISIONS.md` §3
- **ajil_core:** `LocalTrial` (30 يوماً، `effectiveNow` = أحدث وقت شوهد فلا يمدد إرجاعُ التاريخ التجربة، `daysLeft`، `clockMovedBack`) و`WorkSession.local`. +4 اختبارات ← 53.
- **التطبيق:**
  - `state/local_store.dart` — `LocalStoreProfile` في الخزنة الآمنة: معرّفات البقالة والفرع والمالك والجهاز تُولَّد على الجوال (UUID) **وتبقى نفسها عند الشراء/الترقية**، والاسم والرقم والعملة وبريد Google (اختياري).
  - `SessionController.createLocalStore` / `_openLocal`: بلا Supabase ولا مزامنة (`online = false`)، ثم رمز PIN. التجربة في **القاعدة المشفّرة** (`trial_started_at`، `clock_last_seen` يُحدَّث عند الفتح وكل 5 دقائق). `restore()` يفتح البقالة المحلية أولاً.
  - بعد التجربة: `subscriptionExpired` ← «قراءة فقط» فوراً (بلا مهلة 7 أيام)، والخطأ `trial_expired`.
  - الحركات في المحلية تُحفظ `synced` بلا `server_seq` (لا «بانتظار المزامنة»). **عند الترقية لسحابية:** أعد كل حركة بلا server_seq إلى `pending`، والزبائن والوعود ما زالت `dirty`.
  - القفل: لا كلمة مرور، فبعد 5 أخطاء PIN انتظار يزيد (دقيقة، دقيقتان…) بدل الخروج. «خروج» صار «قفل التطبيق الآن».
  - الشاشات: `/start` «ابدأ دفترك» (الجوال؛ الويب يبقى `/register`) ومنها رابط للحساب السحابي. شريط «بقي N أيام» (آخر 7 أيام) و«انتهت التجربة المجانية — للاشتراك تواصل مع الوكيل» (بلا أسعار)، وشريط ثابت «دفترك غير محمي» مع زر «البريد». الإعدادات تُخفي ما يحتاج الخادم (الكود، الموظفون، الأجهزة، الفروع، كلمة المرور، المزامنة، رابط الكشف) وتعرض «بريد Google».
  - لا طلبات للخادم من المحلية: رسائل الأرصدة وأسماء المستخدمين في التقارير ورابط الكشف.
- مُتحقَّق: `flutter analyze` (تنبيه anonKey فقط)، `flutter test` 27 (+1 للمحلية)، ajil_core 53. **لم يُجرَّب على جوال أو محاكٍ** (طلب صاحب المشروع ألا نربط بالمحاكي): إنشاء البقالة، PIN، فتح التطبيق بعد إغلاقه، انتهاء التجربة.
- [ ] نسيان PIN في البقالة المحلية لا حل له بعد — يُحل بالتحقق عبر واتساب (القسم 7) مع النقل والاسترجاع.
- [ ] العملات في المحلية ثابتة (عملة البقالة + اليمني والسعودي) — شاشة تعديلها لاحقاً.

## ✅ الباقات الجديدة بالفروع والمستخدمين (2026-11-25) — `DECISIONS.md` §8
- **القاعدة:** `migrations/…17_plans_by_branches_users.sql`
  - الباقات (فروع / مستخدمون / أجهزة / سحابة): `trial` 3/5/5/نعم، `local` «آجِل جوال» 1/1/1/لا، `cloud` 1/2/2، `business` 3/5/5، `enterprise` بلا حد. القديمة (basic/advanced/premium) موقوفة للسجل فقط.
  - `plans.branches_included` = حد الفروع (null بلا حد) + `subscriptions.extra_branches`. `plans.is_cloud` (يُطبَّق مع نسخة الأوفلاين). حُذف `customers_limit` و`monthly_price/price_currency`.
  - **حُذف حد الزبائن** من `customer_before_write`. الحدود تُفحص عند الإضافة فقط: `add_branch` ← `plan_branch_limit`، `add_employee` و**إعادة تفعيل موظف** ← `plan_user_limit`، `register_device` ← `plan_device_limit`. النزول لباقة أصغر لا يحذف شيئاً.
  - الأسعار: جدول `app.plan_prices (plan_code, currency, monthly_price, yearly_price)` لمدير المنصة فقط (RLS). بذور بالريال السعودي: محلية 100/سنة، سحابة 15/150، تجاري 30/300، مؤسسات 60/600.
  - `app.current_subscription` = **آخر تفعيل بدأ** (لا الأبعد انتهاءً). التجديد ما زال يمدد من نهاية الحالي، والترقية من المحلية لسحابية تبدأ فوراً (`app.subscription_start`)، في `activate_subscription` و`redeem_code`.
  - `app.upgrade_credit(store, currency)`: السعر السنوي للمحلية × الأيام المتبقية / 365 (لا يتجاوز السعر) — لمدير المنصة. `app.plan_check`: التفعيل والأكواد للباقات المفعّلة فقط (`plan_invalid`)، والتجربة لا تُفعَّل يدوياً.
  - `app.my_plan()` للتطبيق: الاسم والحدود والمستخدم منها بلا أسعار. `admin_summary`: `mrr` بالريال السعودي من الأسعار السنوية/12 + `by_plan`.
  - بقالة بلا تجربة تُنشأ على `local` منتهية. `plans_test.sql` (44) + تحديث ledger/services/isolation ← **283 ✓**.
- **التطبيق:** الإعدادات تعرض «الفروع 1 من 3 · المستخدمون … · الأجهزة …» (متصل فقط)، وأُزيل «X من 200 في باقتك» من قائمة الزبائن. الاشتراك المحفوظ يُقرأ بنفس ترتيب الخادم. `plan_branch_limit` و`plan_invalid` في الأخطاء المعروفة.
- **لوحة الإدارة:** الباقات الجديدة في التفعيل والأكواد (الافتراضي سحابة سنة)، ونافذة التفعيل تعرض السعر وخصم ما بقي من المحلية والمطلوب، والدخل الشهري بالريال السعودي.
- مُتحقَّق: SQL 283، `flutter analyze` للتطبيق والإدارة (تنبيه anonKey فقط)، `flutter test` 26، ajil_core 49. لم يُشغَّل `shared.test.ts` (Deno غير مثبت؛ تغيّر نص المثال فقط).
- [ ] افتراضات تحتاج تأكيداً: حدود التجربة = تجاري (3/5/5)، مستخدمان في سحابة، والأسعار بالريال السعودي فقط (أضف اليمني من لوحة الإدارة).
- [ ] كود التفعيل من المحلية لسحابية يبدأ فوراً بلا خصم آلي — المندوب يطبّق الخصم في السعر.
- [ ] شاشة لتعديل الأسعار في لوحة الإدارة (الجدول جاهز)، و«جهاز واحد لكل مستخدم» ربطاً فعلياً للجهاز بالمستخدم (الآن: حد عددي + موافقة المالك على جهاز الموظف).
- [ ] منع رفع الدفتر للخادم في الباقة المحلية (`is_cloud = false`) — مع نسخة الأوفلاين.

## ✅ الزبون في كل الفروع (2026-11-25) — `DECISIONS.md` §9
- **القاعدة:** `migrations/…16_shared_customers.sql`
  - `store_settings.shared_customers` (الافتراضي نعم) و`app.set_shared_customers(bool)` للمالك؛ الإيقاف يُرفض بـ `shared_in_use` إذا كان لزبون حركات أو وعود خارج فرع إنشائه.
  - `customers.branch_id` = فرع الإنشاء فقط. الحركة والوعد في أي فرع إذا كانت مشتركة (`customer_mismatch` بغير ذلك)، والإلغاء من فرع الحركة الأصلية فقط (`void_other_branch`).
  - `customer_balances`: PK صار (customer_id, branch_id, currency) + `server_seq` يتجدد مع كل تغيير. سلسلة البصمات بقيت لكل فرع.
  - RLS: `app.can_see_branch_row(store, branch)` = فرعي، أو أي فرع في بقالتي إن كانت مشتركة وأنا نشط (`app.in_store()`). تُطبَّق على قراءة/تعديل الزبائن والأرصدة وصفوف رابط الكشف. **إضافة** زبون لفروعي فقط، و**الحركات تبقى لفروعي فقط** (الموظف يرى إجمالي الفرع الآخر لا حركاته).
  - `pull_changes` يرجع زبائن البقالة كلها + `balances` (لكل فرع) + `branches` (`app.branch_names()`) + `shared_customers`. Realtime على `customer_balances`.
  - `tx_mark_promises` بالرصيد الكلي، `due_today` برصيد الفرع، `balance_mismatches` لكل فرع، و`statement_link` لمن يرى الزبون.
  - `public_statement`: الرصيد لكل عملة = مجموع الفروع + `branches` (تفصيل إن تعدد)، واسم الفرع في كل حركة، و`branch_name` في الرأس null إن تعددت الفروع.
  - الملفات القديمة (ledger/isolation/statement_link) تختبر الوضع المعزول (`shared_customers = false` في أولها). `shared_customers_test.sql` (49) ← **237 ✓**.
- **التطبيق:** drift schemaVersion 3: جدول `LocalBranchBalances`، والترقية تمسح مؤشرات السحب (سحب كامل يجلب زبائن الفروع الأخرى). المزامنة: ترفع كل زبون معدّل، وتحفظ الأرصدة والأسماء والإعداد، وتعيد السحب من الصفر إذا تغيّر الإعداد.
  - `CustomerWithBalance`: `balances` لهذا الفرع (محلياً) + `others` + `totals`/`totalBalances`. القائمة تعرض الإجمالي («· كل الفروع»)، وشاشة الزبون فيها بطاقة «كل الفروع» (هنا، كل فرع، الإجمالي — «حسب آخر مزامنة»). حركات الشاشة لهذا الفرع فقط.
  - سقف الدين على الرصيد الكلي مع تنبيه «حسب آخر مزامنة». رسالة واتساب بالرصيد الكلي. رسائل الأرصدة الجماعية والتحصيل برصيد الفرع.
  - الإعدادات ← الفروع والعملات ← «الزبون في كل الفروع» (للمالك، يحتاج اتصالاً).
  - الصفحة العامة: تفصيل الرصيد لكل فرع تحت الإجمالي، واسم الفرع بجانب تاريخ الحركة.
- مُتحقَّق: SQL 237، `flutter analyze` (تنبيه anonKey القديم فقط)، `flutter test` 26 (+2 تخطٍّ؛ +3 للفروع)، ajil_core 49، وفحص صياغة JS للصفحة.
- [ ] لم يُجرَّب بصرياً: بطاقة «كل الفروع» على الجوال، ومفتاح الإعداد، والصفحة العامة بزبون في فرعين.
- [ ] كشف PDF وتقارير الفرع ما زالت لحركات الفرع فقط (مقصود) — قرّر لاحقاً هل يحتاج المالك كشفاً موحداً لكل الفروع.
- [ ] `customer_before_write` ما زال يعدّ حد الزبائن لكل فرع — يُزال مع الباقات الجديدة (المهمة التالية).

## ✅ كشف الزبون بأسلوب «رصيد مُرحَّل» (2026-11-23)
السبب: زبون يتعامل منذ سنين كان رأسه يعرض «ديون 38,000,000 · مسدد 37,950,000» والباقي 50,000 فيتشتت صاحب البقالة. المعيار (Khatabook/OkCredit، QuickBooks/Xero، كشوف البنوك): الصافي في الرأس، والكشف لفترة يبدأ برصيد مُرحَّل.
- **ajil_core:** `Statement.forPeriod(customer, txs, ReportPeriod?)` (null = الكل)، `to` في `Statement.build` صار غير شامل، `CurrencyStatement.net`، و`LastPayment.of(txs)` (آخر سداد غير ملغى لكل عملة). +3 اختبارات ← 49.
- **شاشة الزبون:** بطاقة الرصيد «عليه/له» + «آخر سداد X · قبل N أيام». شريط فترة (يوم · شهر · سنة · فترة · الكل) مع ‹ › والنقر على الاسم يفتح `showPeriodPicker` من التقارير؛ الافتراضي الشهر الحالي. ملخص لكل عملة: رصيد سابق (مُرحَّل) ← ديون الفترة ← سداد الفترة ← صافي الحركة ← الرصيد النهائي، ثم الحركات (الأحدث أولاً) وفي أسفلها سطر «مُرحَّل» أساس الرصيد الجاري. «إجمالي» يعرض نفس الملخص + عدد الحركات.
- **PDF:** سطر «الفترة: …»، جدول رصيد سابق/ديون/سداد/صافي/نهائي، والتحليلي يبدأ بالرصيد المُرحَّل وينتهي بحركة الفترة والرصيد النهائي (أُصلح خطأ قديم: «إجمالي الديون» كان يجمع الرصيد الافتتاحي).
- **القاعدة:** `migrations/…15_statement_period.sql` — `app.public_statement(p_token, p_from timestamptz default null, p_to timestamptz default null)` (from شامل، to غير شامل، `period_invalid` إن انعكست). لكل عملة: balance (الحالي)، opening، debit، credit، closing، count؛ الحركات داخل الفترة فقط (حتى 200 + `tx_count`) ومع كل حركة `balance` بعدها. الملغاة وقيودها خارج كل شيء. أُزيل `total_debit/total_credit`. `statement_period_test.sql` (8) ← **188 ✓**.
- **الصفحة:** الرأس الصافي فقط، بطاقة فترة (اليوم · الشهر · السنة · الكل + ‹ ›، بتوقيت جهاز الزبون، الافتراضي الشهر)، «ملخص الفترة»، و«حركات الفترة» مع الرصيد بعد كل حركة وسطر «رصيد سابق» في الأسفل.
- مُتحقَّق: `flutter analyze` (فقط تنبيه anonKey القديم)، `flutter test` 23 (+2 تخطٍّ)، ajil_core 49، SQL 188، واستدعاء RPC كـ anon عبر PostgREST (فترة 5 أيام: رصيد سابق 50,000 بدل الملايين).
- [ ] لم تُجرَّب الواجهة بصرياً بعد: شاشة الزبون على الجوال، والصفحة العامة في المتصفح (`scripts/run-statement.ps1`).

## ✅ رابط كشف الحساب العام للزبون (2026-11-19)
- **القاعدة:** `migrations/…13_statement_links.sql` — جدول `app.statement_links` (رابط واحد لكل زبون: customer_id PK، token فريد 128 بت base64url، revoked_at، last_viewed_at، view_count). القراءة بـ RLS لمن له `has_branch`، ولا insert/update مباشر.
  - `app.statement_link(p_customer, p_regenerate)`: يرجع الـ token أو ينشئه؛ التجديد (وإعادة تفعيل رابط ملغى) للمالك أو للموظف إن كان `employees_can_send_notices`. `app.revoke_statement_link(p_customer)` للإلغاء بدون بديل (غير مستخدمة في التطبيق بعد).
  - `app.public_statement(p_token)`: لـ anon فقط (`grant usage on schema app to anon`، بلا أي صلاحية على الجداول). ترجع اسم البقالة والفرع والزبون، الأرصدة لكل عملة (الإجماليات بدون الملغاة وقيودها)، آخر 50 حركة بدون الملغاة، الوعود المفتوحة (تاريخ ومبلغ فقط)، ووقت الاستعلام — بلا جوال ولا ملاحظات ولا سقف ولا معرّفات. `null` موحّد لأي رابط غير صالح/ملغى/زبون مؤرشف/بقالة موقوفة. تحدّث المشاهدات.
  - `statement_link_test.sql` (33) + تحديث `isolation_test.sql` (anon مسموح له `public_statement` فقط، ولا صلاحية لـ anon/public على جداول app) ← **166 ✓**. `_helpers.sql` يمنح anon مخطط `test` (للاختبارات فقط).
- **الصفحة:** `web/statement/index.html` ملف واحد بلا framework (RTL، خط Tajawal، ألوان DESIGN.md، للجوال أولاً). الـ token في `location.hash` فلا يصل للخادم. `noindex` و `referrer=no-referrer` و CSP. عند النشر استبدل `__SUPABASE_URL__` و `__SUPABASE_ANON_KEY__` و `__LANDING_URL__`، وأضف ترويستي `Referrer-Policy: no-referrer` و `X-Robots-Tag: noindex` في الاستضافة.
  - محلياً: `scripts/run-statement.ps1` (أو preview «statement») ← http://localhost:8092/statement/#token. جُرّبت: الكشف، و«الرابط غير صالح»، وبعرض 375px.
- **التطبيق:** `services/statement_links.dart` (الـ token يُحفظ في `KeyValues` بعد أول جلب)، `features/customers/statement_link_sheet.dart` (نسخ، مشاركة، تجديد بتأكيد؛ رسالة واضحة بدون نت)، المدخل: شاشة الزبون ← «الكشف والمزيد» ← «رابط كشف الحساب».
  - `Whatsapp.remind` يستخدم الآن قالب البقالة `reminder_template` ويملأ `{الرابط}`؛ بدون رابط تُحذف جملة الرابط كاملة (`whatsapp_fill_test.dart`، 3 اختبارات).
  - `balance_notices_screen`: شريحة `{الرابط}` مفعّلة، والرابط يُجلب لكل زبون قبل المعاينة/الإرسال (المحفوظ أو من الخادم، وإلا بدون سطر الرابط).
  - `STATEMENT_BASE_URL`: `run-web.ps1` يضبطه على http://localhost:8092/statement/، و `run-phone.ps1` على http://127.0.0.1:8092/statement/ مع `adb reverse tcp:8092` (أو `-StatementUrl`).
  - جُرّب في الويب (بناء منفصل): القائمة ← الرابط يُنشأ ← التجديد يبطل القديم ← الرابط الجديد يفتح الكشف. `flutter analyze` بلا أخطاء، `flutter test` 12/12.
- [ ] لم يُجرَّب على الجوال: المشاركة الأصلية، ورسالة «لا يوجد اتصال» في نافذة الرابط، ورسالة واتساب بالرابط من جوال حقيقي.
- [ ] الدومين النهائي لـ STATEMENT_BASE_URL والاستضافة (قرار معلّق مع اسم الشركة والدومين).
- [ ] زر «إلغاء الرابط» في التطبيق (الدالة جاهزة)، وعرض عدد المشاهدات وآخرها للمالك.

## ✅ تقوية العزل بين البقالات (2026-11-18) — `supabase/migrations/20261118000012_isolation_hardening.sql`
- `app.promises`: trigger `promises_customer_check` يرفض `customer_mismatch` إن لم يتبع الزبون نفس البقالة والفرع.
- `created_by` في `customers` و `promises` يفرضه الخادم `:= app.app_user_id()` لطلبات API (authenticated/anon)؛ مفتاح الخدمة والاتصال المباشر يحتفظان بالقيمة.
- `app.has_branch` تشترط أن المستخدم الحالي `is_active` في نفس البقالة ← إيقاف الموظف يقطع وصوله فوراً رغم أن توكنه ساري.
- فحص المالك `is distinct from 'owner'` في redeem_code / add_employee / add_branch / set_device_state / set_employee (توكن بلا `app_role` كان يمر).
- EXECUTE: مسحوبة من public و anon لكل دوال `app`، و authenticated يأخذ قائمة صريحة (دوال RLS + التطبيق + الإدارة)، و service_role كل الدوال (+ صلاحية افتراضية للقادمة). خطّاف التوكن لـ supabase_auth_admin فقط.
  **مهم:** PostgreSQL يمنح public تنفيذ كل دالة جديدة؛ أي migration تضيف دالة في `app` يجب أن تسحبها (`revoke execute on function app.x(...) from public, anon`) وإلا يفشل `isolation_test.sql`.
- `app.current_subscription` صارت security invoker وترفض `store_mismatch` لبقالة أخرى، إلا لمدير المنصة و service_role والاتصال المباشر (والاستدعاء من دوال security definer مثل الـ triggers).
- `otp_issue` و `generate_codes` بـ `gen_random_bytes` (pgcrypto في مخطط `extensions`).
- الاختبارات: `isolation_test.sql` (34) ← المجموع **132 ✓** (ledger 43، services 54، cron 1، isolation 34). جُرّب حياً: send-otp ← register-store ← الدخول (claims من الخطّاف) ← RLS و `pull_changes`، و authenticated مرفوض من `otp_issue`، و anon مرفوض من مخطط app.
- تشغيل كل الاختبارات (بعد `npx supabase db reset`، لأن إعادة الضبط تعيد تشغيل الحاوية وتمسح /tmp):
  `docker cp supabase/tests supabase_db_ajil:/tmp/ajtests && for t in ledger services cron isolation statement_link; do docker exec supabase_db_ajil psql -U postgres -v ON_ERROR_STOP=1 -f /tmp/ajtests/${t}_test.sql; done`

## ✅ شاشة التقارير الجديدة (2026-11-17) — `docs/REPORTS_SPEC.md`
- المنطق في `packages/ajil_core/lib/src/reports.dart` (`ReportPeriod`، `PeriodReport.build`) + 19 اختباراً (ajil_core: 44/44). الشاشة عرض فقط.
- الشاشة: `app/lib/features/reports/` (reports_screen، report_sections، report_views، period_picker، report_state). الافتراضي الشهر الحالي، يوم/شهر/سنة/من–إلى، الفترة تبقى طوال الجلسة. السنة أو >3000 حركة تُحسب في isolate.
- التصدير PDF و Excel (`services/report_export.dart`، حزمة `excel`) ومشاركة ملخص اليوم نصاً.
- قورنت لقطات الجوال بـ Reports / ReportsDay / ReportsYear / ReportsPicker.
- أيقونات الأسهم (chevron) كانت معكوسة في RTL في كل التطبيق — صُحّحت.
- [ ] شريط «إغلاق السنة» في تصميم السنة غير منفّذ (لا توجد ميزة إغلاق سنة بعد).
- [ ] «حسب المستخدم» بدون اتصال يعرض اسم المستخدم الحالي فقط (الأسماء من الخادم).

## 🟡 جلسة مطابقة التصميم (2026-11-17)
- الخط IBM Plex Sans Arabic مضمّن كأصل (`fonts:` في pubspec، أُزيل google_fonts) و`core/theme.dart` يحوي كل رموز `docs/DESIGN.md`.
- مكوّنات مشتركة في `app/lib/widgets/ui.dart` (هيدر، مقطّع، شرائح، خيارات، صفوف اختيار، بطاقات) مطابقة لـ `docs/design/*.dc.html`.
- أُعيد بناء واجهات: الرئيسية (مع حالة فارغة)، الزبون، تسجيل الحركة، الزبائن، القفل، الدخول، الوعد، التنبيهات — وبنفس الهوية: إضافة زبون، التقارير، الإعدادات، الإشعار، إرسال الأرصدة، وبقية الشاشات (هيدر موحّد).
- لوحة الأرقام في تسجيل الحركة تختفي عند فتح لوحة المفاتيح (حقل الوصف).
- debug فقط: لا FLAG_SECURE ← `adb exec-out screencap -p` يعمل للمقارنة.
- المزامنة العالقة سببها انقطاع adb اللاسلكي (يضيع `adb reverse`)، لا منطق التطبيق. الحل: `scripts/open-firewall.ps1` مرة واحدة كمسؤول ← `run-phone.ps1` يستخدم IP الكمبيوتر تلقائياً.
- [x] لقطات من الجوال (Infinix) قورنت بـ `docs/design/png/`: الرئيسية، الزبائن، الزبون، تسجيل الدين، الوعد، التنبيهات، القفل + التقارير والإعدادات وإضافة زبون. أُصلحت: شرائح موعد السداد كانت بعرض كامل، التواريخ كانت بأرقام هندية رغم إعداد 123، عنوان/زر شاشة الحركة، عرض الحد الأدنى 1000.0.
- [ ] شاشة الدخول (Main) لم تُصوَّر على الجوال (تتطلب خروجاً وإدخال كلمة المرور). قسم «مواعيد ووعود السداد» في تصميم التنبيهات بلا إعدادات خلفية — غير منفّذ.
- [ ] زر البصمة في شاشة الدخول (موجود في التصميم) يحتاج منطق دخول بالبصمة — غير منفّذ.

## ✅ جلسة التجهيز (2026-11-16)
- البيئة: Flutter 3.24.5 (Dart 3.5.4)، Supabase CLI 3.2، Docker. git + `.gitignore` + `.gitattributes`.
- سكربتان: `scripts/dev-up.ps1` (Supabase + بصمة سر البوابة + functions serve + adb reverse) و`scripts/run-phone.ps1` (`-Apk` للتثبيت فقط، `-Lan` لاستخدام IP الشبكة بدل adb reverse).
- القاعدة: 11 migration (الجديدة `…11_enable_pg_cron.sql` تفعّل pg_cron وتجدول الفحص اليومي) و**98 اختبار SQL ناجح** (أضيف `cron_test.sql`). psql غير مثبت على Windows ← الاختبارات تُشغَّل داخل الحاوية:
  `docker cp supabase/tests/. supabase_db_ajil:/tmp/tests/ && docker exec supabase_db_ajil psql -U postgres -v ON_ERROR_STOP=1 -f /tmp/tests/ledger_test.sql`
- Edge Functions: send-otp ← register-store ← الدخول (JWT فيه store_id/app_user_id/app_role) ← add-employee — كلها تعمل محلياً. اختبارات المنطق المشترك 6/6.
- ajil_core: 25/25 (أصلح `AjilError.parse` — كان «message:» يبتلع رمز الخطأ).
- التطبيق: `flutter analyze` بلا أخطاء، `flutter test` 9/9. إصلاحات توافق Flutter 3.24: `drift_flutter <0.2.5`، و`dependency_overrides: app_links: 6.3.3`.
- debug فقط: رمز OTP الراجع من الخادم يظهر في SnackBar (30 ثانية + نسخ) ويُعبّأ في حقل الرمز (`showDevOtp`). `usesCleartextTraffic` في `src/debug` فقط.
- **جوال حقيقي (Infinix X6840، Android 16) لاسلكياً:** `adb connect` + `adb reverse tcp:54321` يعمل عبر Wireless debugging. التطبيق يفتح ← «إنشاء بقالة جديدة» ← send-otp (الرمز في SnackBar ويُعبّأ تلقائياً) ← register-store ← **شاشة PIN** ✅ (تحقق آلي بـ uiautomator لأن FLAG_SECURE يمنع لقطات الشاشة).
- `compileSdk = 35` في `android/app/build.gradle` (تطلبه الإضافات). أول بناء ينزّل NDK 25.1 (~1.4GB).
- ملاحظة: `npx supabase db reset` يمسح بصمة سر البوابة ← أعد تشغيل `dev-up.ps1` بعده.
- لاحقاً: ترقية Flutter لإصدار حديث ثم رفع الحزم (122 حزمة لها إصدارات أحدث) وإزالة الـ overrides، واستبدال `anonKey` بـ `publishableKey`.

## 1. الخادم محلياً
- [x] ✅ `npx supabase init` ثم انسخ محتوى `supabase/config.additions.toml` إلى `supabase/config.toml`
- [x] ✅ `npx supabase start && npx supabase db reset` — يجب أن تُطبَّق 10 migrations بلا خطأ
- [x] ✅ شغّل الاختبارات على قاعدة Supabase المحلية:
  `for f in supabase/tests/*_test.sql; do psql "postgresql://postgres:postgres@127.0.0.1:54322/postgres" -v ON_ERROR_STOP=1 -f $f; done`
  ← 97 ✓ (ثم `npx supabase db reset` للتنظيف). بديل بدون Supabase: `bash supabase/tests/run_local.sh`
- [x] ✅ فعّل pg_cron من لوحة Supabase (Database → Extensions) ثم `npx supabase db reset` لجدولة الفحص اليومي

## 2. Edge Functions
- [x] ✅ `cp supabase/functions/.env.example supabase/functions/.env` واضبط `AJIL_GATEWAY_SECRET` بقيمة عشوائية طويلة
- [x] ✅ خزّن بصمة السر في القاعدة (وفي الإنتاج فعّل البوابة):
  ```sql
  update app.platform_config set value = encode(sha256(convert_to('<السر>', 'UTF8')), 'hex') where key = 'gateway_secret_sha256';
  update app.platform_config set value = 'true' where key = 'require_gateway';  -- في الإنتاج
  ```
- [x] ✅ `npx supabase functions serve --env-file supabase/functions/.env`
- [x] ✅ `deno test supabase/functions/_shared/deno_test.ts` (أو `bash supabase/functions/_shared/run_node_tests.sh`)
- [x] ✅ جرّب بالترتيب بـ curl: `send-otp` (الرمز يظهر في الرد لأن OTP_DEV_ECHO=true) ← `register-store` ← الدخول ← `add-employee`

## 3. الحزمة المشتركة
- [x] ✅ `cd packages/ajil_core && dart pub get && dart test` — كل الاختبارات يجب أن تنجح (أرقامها مطابقة لاختبارات الخادم)

## 4. تطبيق Flutter
- [x] ✅ `cd app && flutter create --org app.ajil --project-name ajil --platforms android,web .`
- [x] ✅ اتبع `app/android-overrides/README.md` (MainActivity بـ FLAG_SECURE + الصلاحيات + desugaring)
- [x] ✅ ضع ملفات خط IBM Plex Sans Arabic في `app/assets/fonts/` (Regular, Medium, SemiBold)
- [x] ✅ `flutter pub get && dart run build_runner build --delete-conflicting-outputs` (يولّد `db.g.dart`)
- [x] ✅ `flutter analyze` ← أصلح كل الأخطاء
- [x] ✅ `flutter test` ← اختبارات محرك المزامنة (8) يجب أن تنجح
- [x] ✅ شغّل على جوال حقيقي: `scripts/run-phone.ps1 -Phone <ip:port>` (أو على المحاكي:
  `flutter run --dart-define=SUPABASE_URL=http://10.0.2.2:54321 --dart-define=SUPABASE_ANON_KEY=<من supabase status>`)
- [x] ✅ **فتح التطبيق بدون نت بعد إغلاقه** كان يعلق على شاشة البداية (Supabase يعيد تجديد التوكن المنتهي بلا نهاية). الآن: `WorkSession` + الاشتراك + الإعدادات تُحفظ في التخزين الآمن بعد كل فتح ناجح (`ajil.session_cache`)، و `restore()` يفتح منها إن فشل الوصول أو تجاوز `AppConfig.openTimeout` (6 ث)، وأول مزامنة ناجحة تحدّثها. رفض حقيقي من الخادم (لا خطأ اتصال) يبقى ← شاشة الدخول. مُتحقَّق على الجوال: فتح بلا اتصال ← الرئيسية بالبيانات وشريط «غير متصل»، ثم عودة الاتصال تلقائياً. الويب لا يستخدم النسخة المحفوظة
- [ ] سيناريو كامل يدوياً: تسجيل بقالة ← PIN ← زبون برصيد افتتاحي ← دين بموعد ← اقطع النت وسجّل ← أرجعه وتأكد من ✓ ← وعد ← كشف PDF ← واتساب ← موظف بجهاز ثانٍ (اعتماد) ← إلغاء من الموظف بعد المهلة يُرفض

## 5. الويب
- [x] صفحة المشترك: التشغيل `scripts/run-web.ps1` (http://localhost:8091). جُرّب كاملاً: الدخول، إنشاء بقالة برمز OTP التطوير، PIN، الرئيسية، زبون برصيد افتتاحي (متزامن)، تسجيل دين متصل ← الإشعار + الرصيد على الخادم، ثم قطع الخادم: شريط «غير متصل — التسجيل متوقف»، أزرار الدين/السداد وإضافة زبون تختفي، والحفظ المباشر يُرفض برسالة، وعند عودة الاتصال يرجع كل شيء
  - `app/web/sqlite3.wasm` من إصدار sqlite3 2.9.4 الرسمي. أما `drift_worker.js` فيُترجم من حزم التطبيق (الجاهز من drift 2.23.1 بُني بـ sqlite3 أقدم فكان يفشل بـ `Import "dart" "localtime"` عند أول حفظ):
    `cd app && dart compile js -O4 -o web/drift_worker.js tool/drift_worker.dart`
  - عند تحديث الحزم: نزّل `sqlite3.wasm` المطابق لإصدار sqlite3 في pubspec.lock وأعد ترجمة العامل
  - فتح صفحة الويب وهي بلا اتصال يعيدك لشاشة الدخول (الويب متصل فقط — مقبول، لكن الرسالة يمكن تحسينها)
- [x] لوحة الإدارة: تُترجم (analyze 0 أخطاء، اختبار 1/1) وجُرّبت في المتصفح على Supabase المحلي: الدخول، الملخص، تفعيل/تجديد (يمدد من تاريخ الانتهاء)، إيقاف/إعادة تفعيل بتأكيد، توليد أكواد، تنبيهات السلامة. التشغيل `scripts/run-admin.ps1`، ومدير محلي بـ `scripts/create-platform-admin.ps1`
  - [ ] لم يُجرَّب: استخدام كود التفعيل من التطبيق، ودخول مستخدم غير مدير (يُفترض أن ترفضه دوال `platform_admin_only`)
- [ ] صفحة التعريف: `web/landing/index.html` — ضع رابط المتجر ورقم الدعم

## 6. ميزات لم تُنفّذ بعد (حسب الأولوية)
- [x] ✅ **رابط كشف الحساب العام للزبون** — نُفّذ بدالة `app.public_statement` (anon) وصفحة ثابتة `web/statement` بدل Edge Function (انظر القسم أعلاه)
- ✅ **قائمة التحصيل الشهرية** (2026-11-29): شاشة «إرسال الأرصدة» بوضع المطالبة (`/notices?claim=1`) تبدأ بحد `monthly_claim_min` من إعدادات التنبيهات. يفتحها تنبيه يوم المطالبة، وزر «ابدأ التحصيل» في الرئيسية يوم المطالبة. الدور وواتساب لكل زبون وتسجيل من استلم من نفس الشاشة
- [ ] **استيراد الزبائن** من جهات الاتصال أو Excel مع الرصيد الافتتاحي
- [x] **تشفير القاعدة المحلية** بـ SQLCipher — انظر «🔐 تشفير القاعدة المحلية» آخر الملف
- [ ] **الطابعة الحرارية بلوتوث مباشرة** (حالياً عبر نافذة الطباعة بمقاس 57mm)
- [ ] **التحديث الإجباري**: قيمة `min_app_version` في `platform_config` يقرؤها التطبيق عند الدخول
- [ ] **Play Integrity** + نقل مفتاح الجهاز إلى Android Keystore عبر قناة Kotlin
- [ ] **دمج زبونين مكررين** (نفس رقم الجوال من جوالين أوفلاين)
- [ ] **نقل زبون بين الفروع** (قيد إغلاق + رصيد افتتاحي)
- [ ] **مراقبة الأعطال** Crashlytics أو Sentry
- [ ] **متطلبات Google Play**: سياسة الخصوصية، وحذف الحساب (تصدير ثم حذف بعد مهلة بطلب المالك)
- [ ] **مزوّد OTP حقيقي** (واتساب أو SMS) — نفّذه في `supabase/functions/_shared/otp_provider.ts`

## قرارات معلّقة عند المبرمج
كل القرارات المعتمدة والمعلّقة في **`docs/DECISIONS.md`** (الباقة المحلية، التجربة، النقل، التحقق العكسي عبر واتساب، الباقات، الزبون في كل الفروع، متطلبات الإطلاق).
- ~~مزوّد OTP في اليمن~~ ← حُسم: التحقق العكسي عبر واتساب (DECISIONS §7)
- اسم الشركة والدومين ورقم واتساب المنصة وحساب Meta Business (DECISIONS §10)

## إضافة: الإشعار/السند والمشاركة (2026-11-16)
- ملفات جديدة: `app/lib/features/receipt/{receipt_data,receipt_card,receipt_screen}.dart`، `app/lib/services/receipt_pdf.dart`، و`ArabicWords` (التفقيط) في ajil_core.
- تبعيات جديدة: `share_plus` و`qr_flutter` → شغّل `flutter pub get`.
- بعد حفظ أي حركة أو إلغاء قيد ينتقل التطبيق إلى `/customers/:id/receipt/:txId`؛ زر المشاركة يفتح نافذة الجوال الأصلية (واتساب، رسائل، بريد…) بـ PDF أو صورة.
- تحقق: `withOpacity` قد يظهر كتحذير deprecated في Flutter الحديث — استبدله بـ `withValues(alpha:)` إن رغبت.
- اختبر على جهاز حقيقي: مشاركة PDF في واتساب، والصورة (pixelRatio 3)، والطباعة الحرارية 58mm.

## إضافة: إرسال الأرصدة لكل الزبائن حتى تاريخ (2026-11-16)
**الآلية:** شاشة `/notices` ← يختار التاريخ والشروط والنص ← قائمة دور مرتبة (الأكبر ديناً أولاً) ← «إرسال عبر واتساب» يفتح واتساب برقم الزبون والرسالة جاهزة ← عند الرجوع «نعم أُرسلت — التالي» أو «تخطي». الدفعة محفوظة على الجوال وتُستأنف لو أُغلق التطبيق. لا إرسال آلي (مجاني ولا يُحظر الرقم).

- **ajil_core:** `Ledger.balancesAsOf` (الحركات حتى آخر اليوم فقط؛ إلغاء بعد التاريخ لا يؤثر)، و`src/balance_notice.dart`: `NoticeFilter`، `BalanceNotices.select/render`، `NoticeBatch`. + 5 اختبارات.
- **الخادم:** `migrations/…10_balance_notices.sql` — جدول `app.balance_notices` (سجل لا يُعدّل ولا يُحذف)، RLS، `app.can_send_notices()`، وفي `store_settings`: `employees_can_send_notices` و`balance_notice_template`. + 9 اختبارات (الإجمالي 97).
- **التطبيق:**
  - جدول drift جديد `LocalNotices` و**schemaVersion = 2** مع `onUpgrade` ← شغّل `dart run build_runner build --delete-conflicting-outputs`.
  - `repository.dart`: selectForNotices، start/load/save/clearNoticeBatch، markNoticeSent/Skipped، refreshNotices (يجلب ما أرسلته الأجهزة الأخرى خلال 60 يوماً لمنع التكرار)، noticesOf.
  - `sync_engine.dart`: `_pushNotices` يرفع السجل (فشله لا يوقف المزامنة). `RemoteApi` فيه `saveNotice` و`recentNotices`.
  - `features/notices/balance_notices_screen.dart` + المسار `/notices`.
  - المداخل: بطاقة في الرئيسية، زر في «التنبيهات والتحصيل» (مع مفتاح صلاحية الموظفين)، و**تنبيه يوم المطالبة الشهري يفتح الشاشة مباشرة** (payload `/notices` عبر `Notifications.tapRoute`).
  - صفحة الزبون ← القائمة ← «رسائل الرصيد المرسلة» (مرجع عند الخلاف).
  - اختبار مزامنة جديد في `test/sync_engine_test.dart` (استئناف الدفعة + عدم تكرار الإرسال من جوال ثانٍ).
- ✅ `{الرابط}` لكشف الحساب العام مفعّل (2026-11-19). **لاحقاً (غير منفّذ):** قنوات مدفوعة SMS/WhatsApp API للباقة الأعلى.
- **تحقق يدوي على جهاز حقيقي:** الرجوع من واتساب يُظهر «هل وصلت الرسالة؟»، والضغط على تنبيه المطالبة وهو مقفل يفتح الشاشة بعد إدخال PIN.

## 🔤 توحيد الخط على Tajawal (2026-11-19)
اعتُمد **Tajawal** بدل IBM Plex Sans Arabic في كل المنتج. تجوال لا يملك الوزن **600**، فكل 600 يصير **700**.
- ✅ منفَّذ: `docs/DESIGN.md`، `CLAUDE.md`، `docs/DESIGN_FIDELITY.md`، `docs/design/*.dc.html` (12)، `web/statement/index.html`، `web/landing/index.html`
- ✅ التطبيق والإدارة (2026-11-19): `assets/fonts/Tajawal-{Regular,Medium,Bold}.ttf` + `OFL.txt` (من google/fonts، حُذفت IBM Plex)،
  `family: Tajawal` بأوزان 400/500/700 في pubspec الاثنين، `ajilFont = 'Tajawal'`، كل `w600` ← `w700`، وملفات PDF على Tajawal
  (احتياطياً `PdfGoogleFonts.tajawalRegular/Bold`). مُتحقَّق على محاكي Android (لقطة لوحة التحكم) وبناء الويب.

## 🎨 تصاميم الشاشات المتبقية (2026-11-19)
صُمِّمت ونُشرت في `docs/design/`، واعتُمد **النموذج أ** لكل شاشة بعد مقارنة نموذجين:
- `Payment.dc.html` — تسجيل السداد. المبلغ هو بطل الشاشة بخط 46px، وتحته شريحة حيّة:
  «المتبقي بعده …» وتتحول خضراء «✓ يصير الحساب صافياً» عند تساوي المبلغ مع الدين.
  مبالغ سريعة (كل الدين · النصف · 10,000 · 5,000) ومبدّل العملة في الهيدر.
- `PaymentFx.dc.html` — نفس الشاشة بعملة مختلفة: بطاقة زرقاء بسعر الصرف وما ينقص من الدين.
- `AddCustomer.dc.html` + `AddCustomerOpening.dc.html` — خطوتان مع **معاينة حية** لبطاقة الزبون
  (الحرف الأول والرصيد وشارة «رصيد افتتاحي» تتغير أثناء الإدخال). الرصيد السابق في خطوة مستقلة
  ببطاقة بخطوط دفتر، وتاريخه (اليوم/أمس/تاريخ آخر)، وسطر يشرح أنه يُسجَّل كحركة ويُصحَّح بالإلغاء.
- `Settings.dc.html` — بطاقة الاشتراك أولاً بشريط المدة المتبقية وزر تجديد، ثم البقالة
  (الموظفون/الأجهزة بشارة «1 بانتظار»/الفروع)، ثم العملات والعرض بمفاتيح مباشرة.

**التقارير لم تُعَد تصميمها** — موجودة ومنفّذة (`Reports*.dc.html` + `REPORTS_SPEC.md`).
إضافة مقترحة اختيارية عليها: بطاقة «أكثر المدينين» بشريط نسبي لكل زبون، وإظهار قيمة العمود عند الضغط.

### عند البناء
- الوزن 700 بدل 600 (تجوال)، وكل هدف ضغط ≥ 44px والأزرار الرئيسية 54px.
- لوحة الأرقام في أسفل الشاشة دائماً (استخدام بإبهام واحد)، و`00` مفتاح مستقل.
- سطر «المتبقي بعده» يُحسب محلياً للعرض فقط؛ الرصيد المعتمد من الخادم بعد المزامنة (قاعدة 3).

## ✅ مظهران قابلان للتبديل — لكل مستخدم (2026-11-19)
رمزان لكل لون (الجدول الكامل في `docs/DESIGN.md`): **أ · الأخضر الكلاسيكي** (الافتراضي) و**ب · فيروزي وكحلي**.
القاعدة: **ممنوع كتابة قيمة لون مباشرة في أي شاشة** — تُستخدم الرموز وإلا لن يتبدّل المظهر.
`#16A085` (تباين 3.28 مع الأبيض) للأيقونات والرسوم فقط (`accent`)، و`#11856F` للأسطح التي تحمل نصاً أبيض؛ الكحلي `#16324F` للهيدر.

- **القاعدة:** `migrations/…14_user_theme.sql` — `app_users.theme text not null default 'classic' check (theme in ('classic','ocean'))`.
  `app.set_my_theme(p_theme)` security definer تحدّث صف `app.app_user_id()` فقط (وفي نفس `store_id` ونشط)،
  `theme_invalid` لغير classic/ocean، `not_authenticated` بلا مستخدم في التوكن. EXECUTE لـ authenticated فقط، ولا update مباشر على الجدول.
  `app.public_statement` ترجع `theme` من **المالك** (`user_no = 1`) لا من مرسل الرابط.
  `theme_test.sql` (14): الصف نفسه فقط، رفض القيم، رفض UPDATE المباشر وanon، الكشف بمظهر المالك، بقالة أخرى لا تتأثر ← **180 ✓**.
- **Flutter:** `core/theme.dart` — `AjilTheme extends ThemeExtension` (`classic` و`ocean`، ومعهما `header` و`accent` و`headerMid`
  وبقية رموز الشاشات والرسوم)، والوصول `context.ajil.<رمز>`؛ `buildTheme(t)` يسجّل الامتداد. لا `Color(0x…)` ولا `Colors.*`
  خارج `theme.dart` (عدا `transparent`). ملفات PDF (الإشعار، الكشف، التقرير) تأخذ `theme:` وتحوّله عبر `services/pdf_palette.dart`.
  - الهيدر الملوّن (لوحة التحكم، بطاقات التقارير) = `header`، وأعمدة الرسوم المميزة = `accent`.
  - `state/theme_controller.dart`: `ajil.theme.<app_user_id>` في التخزين الآمن + `ajil.theme.last_user` ← يُطبَّق في `main()` قبل أول إطار (حتى شاشة القفل بدون نت).
    الاختيار بدون اتصال يُعلَّم `dirty` ويُرفع عبر `set_my_theme` بعد أول مزامنة ناجحة؛ قيمة الخادم (`me()` يقرأ `theme`) تُعتمد فقط إن لم يكن هناك تغيير معلّق.
    `test/theme_controller_test.dart` (5): لكل مستخدم، بدون نت، الفتح من المحفوظ، قيمة خادم لمستخدم آخر.
  - الإعدادات ← قسم «المظهر» ← «مظهر التطبيق» (`features/settings/theme_screen.dart`) حسب `SettingsTheme.dc.html`: بطاقتا اختيار بالعيّنات، ملاحظة المالك عن صفحة الكشف، ومعاينة مصغرة بالمظهرين. التبديل فوري.
- **web/admin:** `lib/theme.dart` (`AdminTheme` بالمظهرين)، `?theme=ocean` في الرابط أو زر المظهر في الشريط الجانبي (الشريط بلون `header`).
- `flutter analyze` بلا أخطاء (app و web/admin)، `flutter test` 17/17. لقطات بالمظهرين من بناء الويب.
- [ ] لم يُجرَّب على الجوال الحقيقي: التبديل ثم إغلاق التطبيق وفتحه بدون نت، ورفع الاختيار المعلّق بعد عودة الاتصال.
- [ ] ملفات PDF تتبع مظهر **المستخدم** الذي أنشأها؛ إن أردنا أن تتبع مظهر المالك (كصفحة الكشف) نحتاج حفظ مظهر المالك في الجلسة.
- [ ] اختيار المظهر في `web/admin` لا يُحفظ بين الزيارات (الرابط فقط).

## ✅ 🔐 تشفير القاعدة المحلية بـ SQLCipher (2026-11-19)
- **الحزم:** حُذف `drift_flutter` (يجلب `sqlite3_flutter_libs` العادي ويتعارض مع SQLCipher) وأُضيف `sqlcipher_flutter_libs` + `sqlite3` + `path`.
  **لا تُرجع `drift_flutter` ولا `sqlite3_flutter_libs`** — الـ APK يجب أن يحوي `libsqlcipher.so` فقط.
- `data/local/connection/`: `connection_native.dart` (الجوال) و`connection_web.dart` (الويب، `WasmDatabase` كما كان) باستيراد شرطي.
  - المسار نفسه كما كان (`Documents/ajil_<store>.sqlite`)؛ القاعدة القديمة غير المشفّرة تُحوَّل في مكانها (`sqlcipher_export` ثم تحقق ثم rename) مع `user_version`.
  - `PRAGMA key` بمفتاح خام 256 بت (بلا KDF في كل فتح). المفتاح من `data/local/db_key.dart`: `Random.secure`، مرة للجهاز، في التخزين الآمن (`ajil.db_key`).
  - **يفشل مغلقاً:** إن لم تكن المكتبة المحمّلة SQLCipher (`PRAGMA cipher_version` فارغ) يرفض الفتح والتحويل — sqlite العادي يتجاهل `KEY` بصمت ويكتب ملفاً مكشوفاً (اكتشفه الاختبار).
  - ملف لا يفتحه المفتاح (مُسح التخزين الآمن) يُعزل `*.unreadable-<ts>` ولا يُحذف، وتُنشأ قاعدة جديدة تُسحب من الخادم.
  - إغلاق `setup` المُرسل لعزل drift يلتقط نص المفتاح فقط (التقاط كائن storage/FFI كان يكسر `Isolate.spawn`).
- **الويب:** بلا تشفير (لا SQLCipher لـ wasm) — مقبول لأن الويب متصل فقط ويُمسح عند الخروج.
- **الاختبارات:** `test/db_encryption_test.dart` (المفتاح، كشف الترويسة، الفشل المغلق؛ اختباران يحتاجان SQLCipher يُتخطّيان على الكمبيوتر)،
  و`integration_test/db_encryption_test.dart` على محاكي Android (`ajil_test`): 5/5 — الملف مشفّر ولا تُقرأ أسماء الجداول، تحويل القديمة مع بياناتها، عزل الملف عند مفتاح مختلف، ومخطط التطبيق فوقها.
  شغّلها: `flutter test integration_test/db_encryption_test.dart -d <device>`.
- مُتحقَّق يدوياً على المحاكي: دخول ← مزامنة ← الملف على الجهاز بترويسة عشوائية، ثم إغلاق التطبيق وفتحه **بدون نت** ← القفل ← لوحة التحكم بالبيانات.
- [ ] جوال حقيقي قديم (Android 7–8) للتحقق من `applyWorkaroundToOpenSqlCipherOnOldAndroidVersions`، وقياس زمن التحويل لقاعدة كبيرة.
- [ ] Android Auto Backup: إن استُعيدت القاعدة بدون المفتاح ستُعزل — فكّر في استثناء `app_flutter/*.sqlite` من النسخ الاحتياطي.

