# نشر «آجِل» على Google Play

دليل لصاحب المشروع: كل ما تُدخله في Play Console، بالترتيب. القيم هنا مطابقة للكود (2026-12-02) — إن تغيّرت الأذونات أو البيانات المرفوعة فحدّث قسم Data safety.

## 0. قبل أي شيء: قواعد التحديث فوق نسخة الواتساب

نسخة APK ترسلها بالواتساب ونسخة المتجر تتحدّثان فوق بعض فقط إذا تحققت الأربعة معاً:

| الشرط | القيمة |
| --- | --- |
| applicationId | `app.ajil.ajil` — لا يتغيّر أبداً |
| مفتاح التوقيع | `app/android/upload-keystore.jks`، بصمة SHA-256: `51:5B:BF:89:8B:CB:64:78:8A:96:B8:A4:F2:A9:7D:CA:AE:41:49:C1:BC:56:1D:5E:8A:AC:D3:80:6C:14:F7:1A` |
| versionCode | الرقم بعد `+` في `app/pubspec.yaml`. يزيد مع **كل** نسخة تخرج (واتساب أو متجر)، ولا يُعاد استخدامه |
| السيرفر | نفس مشروع Supabase الإنتاجي في `release.env` |

- لا تستخدم `--split-per-abi` لنسخ الواتساب (يرفع versionCode إلى 1001/2001… فتُرفض تحديثات المتجر).
- لا تغيّر أسماء مفاتيح التخزين في التطبيق (انظر `CLAUDE.md`)، وإلا يخرج العميل من حسابه بعد التحديث.
- قبل إرسال أي APK تأكد من بصمته (يجب أن تطابق البصمة أعلاه):
  ```
  %LOCALAPPDATA%\Android\Sdk\build-tools\<الإصدار>\apksigner.bat verify --print-certs release\ajil-<version>.apk
  ```

## 1. مفتاح التوقيع في Play Console (قرار لا يتغيّر بعد أول رفع)

اختر **واحداً** قبل أن ترسل أول APK لأي عميل. **المالك اختار الخيار أ (2026-12-02)** — نفّذ خطواته عند إنشاء التطبيق في Play Console، والخيار ب مرجع فقط.

### الخيار أ — مفتاحك أنت («Use existing app signing key») ✅ المختار
تبني APK الواتساب من جهازك متى شئت. **عيبه:** لو ضاع `upload-keystore.jks` أو كلمة مروره لن تستطيع تحديث نسخ الواتساب أبداً — احفظ نسختين في مكانين.

1. Play Console ← **Create app** (الاسم، العربية افتراضية، تطبيق، مجاني).
2. **Test and release ← Testing ← Internal testing ← Create new release.**
3. في قسم «App signing by Google Play» اضغط **Choose signing key** (أو Change app signing key) ← **Use existing app signing key from Java keystore** (قد يظهر باسم «Export and upload a key from Java keystore»).
4. نزّل الأداة **PEPK** (`pepk.jar`) ومفتاح التشفير العام (`encryption_public_key.pem`) من نفس الصفحة. تحتاج Java (موجودة مع Android Studio: `C:\Program Files\Android\Android Studio\jbr\bin\java.exe`).
5. من مجلد `app/android`:
   ```
   "C:\Program Files\Android\Android Studio\jbr\bin\java.exe" -jar pepk.jar --keystore=upload-keystore.jks --alias=upload --output=ajil-app-signing-key.zip --include-cert --rsa-aes-encryption --encryption-key-path=encryption_public_key.pem
   ```
   يطلب كلمتي مرور المخزن والمفتاح (في `key.properties`). **لا ترفع ملف zip الناتج لأي مكان آخر واحذفه بعد الرفع.**
6. ارفع `ajil-app-signing-key.zip` في نفس الصفحة واحفظ.
7. مفتاح الرفع (upload key): يجوز أن يبقى نفس المفتاح. إن طلبت Play Console مفتاح رفع منفصلاً أو أنشأته لاحقاً، فنسخ الواتساب تُوقَّع دائماً بـ `upload-keystore.jks` (مفتاح التوقيع) — لا بمفتاح الرفع الجديد.
8. **تحقّق قبل أي إرسال:** Test and release ← Setup ← **App signing** ← «App signing key certificate» ← SHA-256 يجب أن يساوي البصمة في القسم 0 حرفاً بحرف. إن اختلف فلا ترسل أي APK وتواصل مع دعم Google قبل النشر.

### الخيار ب — مفتاح Google (الافتراضي)
أأمن: لو ضاع مفتاح الرفع يمكن استبداله عبر دعم Google. **عيبه:** كل نسخة واتساب يجب أن تُرفع إلى Play أولاً ثم تُنزَّل منه:
1. ارفع الـ AAB على **Internal testing** (لا يحتاج مراجعة طويلة).
2. **App bundle explorer** ← اختر الإصدار ← **Downloads** ← **Signed, universal APK** ← هذا الملف هو ما ترسله بالواتساب.
3. في هذا الخيار لا تُرسل أبداً APK بنيته على جهازك (`release\ajil-*.apk`)، لأنه موقّع بمفتاح مختلف عن نسخة المتجر.

## 2. بطاقة المتجر (Main store listing)

**التصنيف:** Business (أعمال). **الفئة العمرية:** 18+ (ليس للأطفال). **الإعلانات:** لا. **مشتريات داخل التطبيق:** لا (الاشتراك بكود من الوكيل أو الدعم، والتطبيق لا يعرض أسعاراً ولا يبيع داخله).

### العربية (الأساسية)
- **الاسم (30 حرفاً):** `آجِل — دفتر ديون البقالة`
- **وصف قصير (80):** `سجّل ديون زبائنك وسدادهم، وذكّرهم بالواتساب — يعمل بدون إنترنت`
- **الوصف الكامل:**
```
آجِل دفتر ديون للبقالات والمحلات: بدل الدفتر الورقي، سجّل البيع الآجل والسداد لكل زبون في ثوانٍ، واعرف من عليه دين ومتى وعد بالسداد.

• يعمل بدون إنترنت: الدفتر محفوظ على جوالك ومشفّر، ويتزامن عند توفر الاتصال.
• دين وسداد بضغطة: مبلغ، عملة، وموعد سداد اختياري، مع إشعار يمكن مشاركته صورةً أو PDF.
• أكثر من عملة: رصيد منفصل لكل عملة (ريال يمني، ريال سعودي…) بدون تحويل تلقائي.
• تذكير بالواتساب: رسالة جاهزة بالرصيد وكشف الحساب تُفتح في واتساب جوالك، وأنت من يضغط إرسال.
• كشف حساب لكل زبون لأي فترة، ورابط كشف يفتحه الزبون بدون تطبيق.
• تقارير يومية وشهرية وسنوية مع تصدير PDF وExcel.
• وعود السداد والتنبيهات: تذكير في يوم الوعد وموعد الدين.
• فروع وموظفون (الباقة السحابية): صلاحيات لكل موظف، وكل جهاز يحتاج موافقة المالك.
• سجل موثوق: لا تُحذف الحركات ولا تُعدَّل، والتصحيح بقيد إلغاء بسبب.
• حماية: قفل برمز PIN أو البصمة، ونسخ احتياطي مشفّر يومي، واستعادة البقالة على جوال جديد.

جرّبه مجاناً 30 يوماً بدون حساب ولا إنترنت: «إنشاء بقالة جديدة» من شاشة الدخول.
```

### English
- **Name:** `Ajil – Grocery Credit Book`
- **Short description:** `Track customer credit and payments, remind via WhatsApp. Works offline.`
- **Full description:**
```
Ajil is a credit ledger for grocery stores and small shops. Replace the paper notebook: record credit sales and payments for each customer in seconds, and always know who owes what and when they promised to pay.

• Works offline: your ledger is encrypted on your phone and syncs when you are online.
• Credit and payment in one tap: amount, currency and an optional due date, with a receipt you can share as an image or PDF.
• Multiple currencies: a separate balance per currency, never converted automatically.
• WhatsApp reminders: a ready message with the balance and statement opens in your WhatsApp; you press send.
• Customer statements for any period, plus a statement link customers open without the app.
• Daily, monthly and yearly reports with PDF and Excel export.
• Payment promises and reminders on the promised day and on due dates.
• Branches and employees (cloud plan): per-employee permissions, and every new device needs the owner's approval.
• Trustworthy history: entries are never edited or deleted; corrections are reversal entries with a reason.
• Security: PIN or fingerprint lock, daily encrypted backup, and restore on a new phone.

Try it free for 30 days with no account and no internet: tap “Create a new store” on the sign-in screen.
```
(الواجهة عربية فقط حالياً — اذكر ذلك إن طلبت Play توضيحاً: "The app interface is in Arabic.")

### الصور
| المطلوب | الملف |
| --- | --- |
| أيقونة 512×512 | `app/assets/branding/play-icon-512.png` (من `app/tool/make_icons.py`) |
| صورة مميزة 1024×500 | `app/assets/branding/feature-graphic-1024x500.png` (من `app/tool/feature_graphic.html`) |
| لقطات جوال (2–8، عمودية 9:16، 1080×1920 أو أكبر) | ✅ 8 لقطات 1080×2160 في `app/assets/branding/screenshots/` بالترتيب: الرئيسية، الزبائن، شاشة الزبون والكشف، تسجيل دين، التقارير، الحركة اليومية، التنبيهات ورسالة التذكير، الرئيسية بمظهر «فيروزي وكحلي». بيانات عرض (`supabase/seed_demo.sql`) في نسخة العرض `run-phone.ps1 -Apk -Demo`. الطريقة: `adb shell wm size 1080x2160` + `wm density 420` (نسبة 2:1 المقبولة؛ شاشة Infinix أطول) ووضع العرض لشريط الحالة (`com.android.systemui.demo`، الساعة 10:00)، ثم `adb exec-out screencap -p`، وبعدها `wm size reset` و`wm density reset` |

## 3. App content (أسئلة المحتوى)

- **Privacy policy:** رابط `privacy.html` بعد نشر صفحة التعريف (مثلاً `https://<الدومين>/privacy.html`). الرقم والبريد والدومين من `release.env` (`SUPPORT_WHATSAPP` و`SUPPORT_EMAIL` و`SITE_URL`): `build-release.ps1 -Only pages` يبنيها في `release/landing/` ويفشل إن نقصت قيمة.
- **Ads:** No.
- **App access:** انظر القسم 4.
- **Content rating:** فئة Utility/Productivity. لا عنف، لا محتوى جنسي، لا مقامرة، لا مخدرات، لا تواصل بين المستخدمين داخل التطبيق (رسائل الواتساب تُفتح خارج التطبيق)، لا مشاركة موقع. النتيجة المتوقعة: للجميع (Everyone / PEGI 3).
- **Target audience:** 18 وما فوق فقط. لا يجذب الأطفال.
- **News app:** No. **Government app:** No. **Financial features:** التطبيق دفتر حسابات للمحل فقط — لا يقدّم قروضاً ولا ينقل أموالاً ولا يعالج مدفوعات. إن سُئلت عن الميزات المالية اختر «None of the above / My app doesn't provide any financial features» (هو تسجيل ديون يدوي، لا خدمة مالية).
- **Health:** No.
- **Account deletion:** نعم، للتطبيق حسابات.
  - داخل التطبيق: الإعدادات ← «حذف الحساب».
  - رابط الويب (Delete account URL): `https://<الدومين>/privacy.html#delete-account` — يشرح الخطوات وما يُحذف وما يبقى (السجل المالي بلا أسماء) والمدة (30 يوماً).

## 4. حساب لمراجع Google (App access)

المراجع يجب أن يدخل بدون موافقة جهاز وبدون تحقق واتساب أو SMS:

1. على سيرفر الإنتاج أنشئ بقالة باسم «Google Review» برقم جوال تملكه (من التطبيق: «إنشاء بقالة جديدة» ثم التسجيل السحابي، أو `local-activate` بكود سحابة).
2. من لوحة الإدارة فعّل لها باقة **مؤسسات** (enterprise) لمدة سنة: بلا حد للأجهزة، لأن مراجعي Google يدخلون من أجهزة متعددة (الباقات الأخرى ترفض الجهاز الزائد بـ `plan_device_limit`).
3. المالك (رقم المستخدم 1) أجهزته تُعتمد تلقائياً — لا تعطِ المراجع حساب موظف (جهاز الموظف يحتاج موافقة).
4. أضف 5–10 زبائن وحركات عرض حتى لا تبدو الشاشات فارغة.
5. لا تبلّغ عن أي جهاز لهذه البقالة كمسروق، ولا تغيّر كلمة المرور بعد إرسال النموذج.

**النص الذي تُدخله في Play Console (Instructions):**
```
The app interface is in Arabic.
1. Open the app. On the sign-in screen enter:
   Store phone: <رقم البقالة>
   User number: 1
   Password: <كلمة المرور>
2. Tap «دخول» (Sign in).
3. You will be asked to create a 4–6 digit PIN for this phone — choose any PIN.
No device approval, SMS or WhatsApp code is needed for this account.

Alternative without an account: on the sign-in screen tap «إنشاء بقالة جديدة» (Create a new store) to start a 30-day offline trial on the device.
```

## 5. Data safety (أمان البيانات)

مطابق للأذونات الفعلية في AndroidManifest المدمج: `INTERNET`، `ACCESS_NETWORK_STATE`، `USE_BIOMETRIC`/`USE_FINGERPRINT`، `POST_NOTIFICATIONS`، `RECEIVE_BOOT_COMPLETED` (إعادة جدولة التذكيرات)، `VIBRATE`. لا موقع ولا كاميرا ولا جهات اتصال ولا ملفات وسائط.

**الأسئلة العامة:**
- Does your app collect or share any of the required user data types? **Yes**
- Is all of the user data collected by your app encrypted in transit? **Yes** (HTTPS فقط في نسخة release)
- Do you provide a way for users to request that their data is deleted? **Yes** (داخل التطبيق + الرابط أعلاه)

**البيانات المجمّعة (Collected)** — لا شيء منها «Shared» (مزوّدو الخدمة: الاستضافة وMeta للتحقق وGoogle Drive باختيار المستخدم لا تُعد مشاركة). لا شيء منها يُعالَج «ephemerally» فقط.

| الفئة ← النوع | مطلوب/اختياري | الغرض | ملاحظة |
| --- | --- | --- | --- |
| Personal info ← **Name** | مطلوب | App functionality, Account management | اسم البقالة وصاحبها والموظفين، وأسماء الزبائن التي يدخلها المحل |
| Personal info ← **Phone number** | مطلوب | App functionality, Account management, Fraud prevention/security | رقم صاحب البقالة (الدخول والتحقق عبر واتساب)، وأرقام الزبائن اختيارية |
| Personal info ← **Address** | اختياري | App functionality | عنوان الزبون إن أُدخل |
| Personal info ← **Email address** | اختياري | App functionality | بريد Google لربط Drive، يُحفظ على الجوال ويدخل ضمن النسخة الاحتياطية المشفّرة |
| Financial info ← **Other financial info** | مطلوب | App functionality | مبالغ الديون والسداد والوعود |
| App activity ← **Other user-generated content** | اختياري | App functionality | ملاحظات الزبون ووصف الحركة |
| App activity ← **Other actions** | مطلوب (السحابية) | Fraud prevention/security | سجل نشاط أجهزة الموظفين وتنبيهات الأمان |
| Device or other IDs | مطلوب | App functionality, Fraud prevention/security | معرّف جهاز ومفتاح توقيع يُنشئهما التطبيق (لا IMEI ولا معرّف إعلاني) |

**غير مجمّعة:** الموقع، جهات الاتصال، الصور والفيديو، الصوت، الملفات والمستندات، التقويم، الصحة، سجل التصفح، معلومات الأداء والأعطال (لا Crashlytics ولا تحليلات)، المعرّف الإعلاني. البصمة تُفحص داخل الجوال عبر أندرويد ولا تصل لأحد.

## 6. الرفع خطوة بخطوة

1. سيرفر الإنتاج جاهز (`scripts/deploy-cloud.ps1`)، و`release.env` مملوء.
2. ارفع versionCode في `app/pubspec.yaml` (مثلاً `1.0.0+2`) إن كانت هناك نسخة سابقة خرجت بنفس الرقم.
3. `powershell -ExecutionPolicy Bypass -File scripts/build-release.ps1 -Only android` ← `release/ajil-<version>.aab` و`.apk`.
4. تحقّق من البصمة (القسم 0).
5. Play Console ← **Internal testing** ← ارفع الـ AAB ← أضف نفسك مختبِراً ← ثبّت من المتجر على جوال **حذفت منه نسخة debug** (توقيعها مختلف).
6. جرّب السيناريو: تحديث نسخة واتساب (APK من الخطوة 3 — الخيار أ) بنسخة المتجر — البيانات والدخول يجب أن يبقيا.
7. أكمل App content وData safety والبطاقة ← **Production** ← Send for review.
