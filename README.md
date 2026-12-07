# Restora

**منصة إدارة مطاعم من 6 تطبيقات Flutter على قاعدة بيانات واحدة.** كاشير POS يعمل محليًا أولًا (Drift/SQLite) ويتزامن مع السحابة، مع تطبيقات منفصلة للعميل والدليفري والكونترول والباك أوفيس ومركز الدعم.

> **بالعربي:** Restora منصة تشغيل مطاعم كاملة: ستة تطبيقات Flutter تشترك في نفس الباك إند على Supabase، وواجهة كاشير سطح مكتب سريعة تعمل بدون إنترنت ثم تتزامن.

## لقطات من التطبيقات

| كاشير POS · شبكة المنتجات | POS · الطلب الحالي | إغلاق الوردية |
|---|---|---|
| ![شبكة المنتجات](https://protoflio-khaki.vercel.app/uploads/images/1788300274553-9d20vy.webp) | ![الطلب الحالي](https://protoflio-khaki.vercel.app/uploads/images/1788300274833-j2mvcc.webp) | ![إغلاق الوردية](https://protoflio-khaki.vercel.app/uploads/images/1788300275012-34bgqs.webp) |

| الباك أوفيس · جدول المنتجات | تطبيق الدليفري · مستندات السائق |
|---|---|
| ![جدول المنتجات](https://protoflio-khaki.vercel.app/uploads/images/1788300276551-aihi4i.webp) | ![مستندات السائق](https://protoflio-khaki.vercel.app/uploads/images/1788300693034-cfsm2n.webp) |

## التطبيقات الستة

| التطبيق | الحزمة | الوظيفة |
|---|---|---|
| `Restaurant_System` | `isis_market` | كاشير POS لسطح المكتب: شبكة منتجات، طلب حالي، دفع، طباعة فواتير PDF، إغلاق وردية وتسوية نقدية. يعمل محليًا أولًا على Drift/SQLite ثم يتزامن مع السحابة. |
| `Back_Office` | `restora_boc` | كونسول إدارة: سجلات العملاء والطلبات والدليفري والتجار، وإدارة كتالوج المنتجات. |
| `Master_System_Dash` | `master_system_dash` | لوحة تحكم المنصة ككل (إدارة المستويات العليا). |
| `Customer_App` | `restora_customer` | تطبيق العميل: تصفح المطاعم والمنيو والطلب، إشعارات Firebase Cloud Messaging، حساب وعناوين. |
| `Rider_Application` | `restora_rider` | تطبيق الدليفري (Delivra): استلام الطلبات وتوصيلها، رفع مستندات السائق، إشعارات. |
| `Support_Center` | `support_center` | مركز دعم (CRM) لخدمة العملاء والدليفري والتجار مع محادثات مباشرة. |

## المعمارية

```
Restora/
├── Restaurant_System/    # POS (Windows/سطح مكتب) · Riverpod + Drift + Supabase
├── Back_Office/          # إدارة وتشغيل · Supabase
├── Master_System_Dash/   # لوحة تحكم المنصة · Supabase
├── Customer_App/         # تطبيق العميل · Provider + FCM + Supabase
├── Rider_Application/    # تطبيق الدليفري · FCM + Supabase
├── Support_Center/       # مركز الدعم · Supabase
└── supabase/             # بيانات ربط مشروع Supabase (Supabase CLI)
```

- **باك إند واحد:** كل التطبيقات تتصل بنفس مشروع Supabase (مصادقة + Postgres + Realtime)، وكل تطبيق يقرأ بيانات الاتصال من ملف `.env` الخاص به.
- **محلي أولًا في الكاشير:** بيانات المنتجات والطلبات تُكتب أولًا في قاعدة SQLite محلية عبر Drift، ثم تُزامن مع Supabase، مع الاستماع لحالة الاتصال (`connectivity_plus`) حتى لا يتوقف البيع لو انقطع الإنترنت.
- **الطبقات:** Riverpod لإدارة الحالة في POS، وProvider في تطبيق العميل، مع `go_router` للتنقل، و`freezed`/`json_annotation` للنماذج.
- **الطباعة:** توليد فواتير PDF وطباعتها من الكاشير (`pdf` + `printing`).
- **الأمان:** الجلسات ومفاتيح التشغيل في `flutter_secure_storage`، والإعدادات عبر `flutter_dotenv`.

## التشغيل

كل تطبيق مشروع Flutter مستقل:

```bash
cd Restaurant_System     # أو أي تطبيق آخر
flutter pub get
cp .env.example .env     # ثم ضع بيانات مشروع Supabase الخاص بك
flutter run
```

> ملاحظة: ملفات `.env` الموجودة في المستودع تخص بيئة التطوير. عند النشر، استخدم مشروع Supabase خاص بك ومفاتيحك، ولا تعتمد على القيم المرفوعة.

## حالة المشروع

- لا يوجد إصدار APK منشور بعد؛ التطبيقات تُبنى وتُشغّل من المصدر (الكاشير على Windows، والبقية على Android).
- قاعدة البيانات مشتركة بين التطبيقات الستة، لذلك تشغيل أي تطبيق يحتاج مشروع Supabase مهيأ بنفس المخطط.

## روابط

- الكود المصدري: https://github.com/seifjo/Restora
- صفحة المشروع: https://protoflio-khaki.vercel.app/projects/restaurant-management-system
