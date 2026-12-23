# تقرير تدقيق قاعدة بيانات WashGo

**تاريخ الفحص:** 2026-12-23  
**النطاق:** ملفات Dart تحت `washgo-inspect/lib/`، ملفات Supabase Edge Functions تحت `washgo-inspect/supabase/functions/`، وملفات SQL الموجودة تحت `washgo-inspect/supabase/drafts/`.  
**القيود:** هذا جرد ساكن للكود المرفق فقط. لم يُنفذ SQL، ولم يتم الاتصال بأي مشروع Supabase أو قاعدة إنتاج. لا توجد في المستودع migrations معتمدة أو تعريف كامل للمخطط أو سياسات RLS/Storage. لذلك لا يثبت هذا التقرير وجود أي جدول أو عمود في قاعدة فعلية.

## 1. خلاصة موثوقية المعلومات

- **مؤكد من الكود:** اسم العلاقة/الجدول أو العمود يظهر في استدعاء Supabase أو في قراءة/كتابة حقل من نتيجة Supabase.
- **متوقع/مستنتج:** العلاقة أو المفتاح الخارجي مطلوب على الأرجح لكي تعمل عمليات الربط الظاهرة، لكن لا يوجد DDL معتمد يثبته.
- **مسودة غير معتمدة:** الاسم أو التعريف موجود في SQL تحت `drafts/` أو `drafts/unverified/` فقط. لا يُعامل على أنه موجود في قاعدة البيانات.
- استخدام `select('*')` أو `.select()` بلا قائمة أعمدة يعني أن التطبيق يطلب صفوفاً كاملة؛ لا يمكن استنتاج بقية أعمدتها من الكود.
- يطلب التطبيق الأعمدة المذكورة أدناه، لكن أنواعها، nullability، القيم الافتراضية، القيود الفريدة، والفهارس غير موثقة إلا إذا ذُكر خلاف ذلك.

## 2. الجداول والعلاقات التي يستدعيها التطبيق

| الجدول/العلاقة | حالة الاسم | ما يستخدمه الكود |
|---|---|---|
| `users` | مؤكد الاستدعاء | ملف العميل، الهاتف، نقاط الولاء، وربط بيانات العميل بالسيارة والطلب. |
| `car_washes` | مؤكد الاستدعاء | عرض المغاسل، بيانات المغسلة وإعداداتها، المصادقة برمز PIN، إدارة الاشتراك، وإنشاء/تحديث/حذف مغسلة. |
| `vehicles` | مؤكد الاستدعاء | إنشاء/تحديث السيارة، البحث باللوحة أو هاتف المستخدم، وربط السيارة بالطلب. |
| `orders` | مؤكد الاستدعاء | الحجز، عرض الطلبات والتتبع والتقارير، تحديث الحالات والتقييم والدفع والصور، وحذف الطلب. |
| `services` | مؤكد الاستدعاء | حذف خدمات المغسلة ثم إدراج القائمة الحالية؛ لا يظهر استعلام قراءة مباشر لهذا الجدول. |
| `wash_offers` | مؤكد الاستدعاء | إدراج عرض ترويجي؛ لا يظهر استعلام قراءة مباشر. |
| `complaints` | مؤكد الاستدعاء | إدراج شكوى العميل وقراءة الشكاوى من واجهة المالك. |
| `shop_expenses` | مؤكد الاستدعاء | إدراج المصروفات وقراءتها للتقارير. |
| `washgo_admins` | الاسم مستدعى فعلياً في `admin-console`، لكن تعريفه مسودة فقط | فحص صلاحية الإدارة باستخدام `user_id`. لا يوجد تعريف معتمد للجدول في المستودع. |
| `auth.users` | جدول نظام Supabase Auth | يُتحقق من مستخدم Auth عبر API؛ كما يذكره مفتاح خارجي في مسودة جدول الإدارة فقط. ليس جدولاً عاماً يستدعيه التطبيق بـ `.from()`. |

### علاقات مسودة PIN غير المعتمدة

الملف `supabase/drafts/unverified/20261223000000_washgo_pin_reset_storage.sql` يقترح الجدولين `washgo_pin_resets` و`washgo_pin_login_attempts` ودوال RPC لإدارتهما. لا يستدعي Dart أو Edge Functions هذين الجدولين مباشرة؛ بل تستدعي الوظائف أسماء RPC المقترحة. لذلك فهما **ليسَا جدولين مثبتين في المخطط الحالي**، ولا يمكن اعتبارهما متاحين فعلياً قبل التحقق من المسودة وتطبيقها على بيئة مناسبة.

## 3. الأعمدة المقروءة والمكتوبة

### `users`

- **قراءة/استجابة:** `id`, `phone`, `full_name`, `loyalty_points`, `preferred_language`, `has_app`.
- **قراءة في `authenticate-pin`:** `password_pin`, `password_pin_hash`.
- **كتابة/Upsert:** `full_name`, `phone`, `preferred_language`, `has_app`.
- **تحديث:** `loyalty_points`.
- **تحديث من Edge Functions:** `password_pin_hash`, `password_pin` (تُصفّر قيمة PIN القديمة عند ترقية التخزين أو تحديثه).
- تظهر استعلامات الربط `users(*)`، وقراءة أعمدة الاسم والهاتف/اللغة/حالة التطبيق من سجلات مرتبطة. لا يحصر هذا التقرير أي أعمدة أخرى قد تكون موجودة.

### `car_washes`

- **قراءة/استجابة مستخدمة في واجهات التطبيق:** `id`, `name`, `address`, `rating`, `rating_count`, `lat`, `lng`, `is_open`, `working_hours`, `logo_url`, `loyalty_offer`, `services_json`, `auto_accept_orders`, `is_busy`, `staff_perms`.
- **قراءة مستخدمة في الإدارة/الوظائف الخلفية:** `owner_phone`, `owner_pin`, `staff_pin`, `owner_pin_hash`, `staff_pin_hash`, `is_approved`, `subscription_status`, `subscription_end_date`, `created_at`.
- **إدراج طلب تسجيل مغسلة من Edge Function:** `name`, `address`, `owner_phone`, `owner_pin_hash`, `owner_pin`, `lat`, `lng`, `is_approved`, `subscription_status`.
- **تحديث إعدادات المغسلة:** `logo_url`, `is_open`, `working_hours`, `staff_perms`, `services_json`, `loyalty_offer`, `auto_accept_orders`, `is_busy`.
- **تحديث الاشتراك/الحالة من الإدارة:** `is_approved`, `subscription_status`, `subscription_end_date`.
- **تحديث PIN من الوظائف:** `owner_pin_hash`, `owner_pin`, `staff_pin_hash`, `staff_pin`.
- التحقق من PIN يقرأ `id`, `owner_phone`, `owner_pin`, `staff_pin`, `owner_pin_hash`, `staff_pin_hash`, `is_approved`, `subscription_status`.
- `services_json` و`staff_perms` حقول تُقرأ/تكتب كبيانات JSON في التطبيق؛ أشكالها المرصودة مذكورة في قسم الأسماء غير المؤكدة أدناه. أنواع أعمدة Postgres الفعلية غير مثبتة.

### `vehicles`

- **قراءة/تصفية/عرض:** `id`, `owner_id`, `plate_number`, `car_model`, `permanent_notes`; توجد أيضاً طلبات `select('*')` و`users(*)`.
- **Upsert:** `plate_number`, `owner_id`, `car_model`, وأحياناً `permanent_notes`.
- مفتاح تعارض الـ Upsert المحدد في الكود هو `plate_number`؛ هذا يثبت توقع وجود قيد فريد/قابل للاستخدام بهذا الاسم، ولا يثبت تعريفه في المخطط.

### `orders`

- **قراءة أو تصفية أو ترتيب أو عرض:** `id`, `car_wash_id`, `customer_id`, `vehicle_id`, `status`, `created_at`, `selected_service`, `car_type`, `total_price`, `total_cash_amount`, `order_type`, `scheduled_time`, `pickup_address`, `pickup_lat`, `pickup_lng`, `car_notes`, `payment_method`, `completed_at`, `reject_reason`, `photo_before_url`, `photo_after_url`, `is_rated`.
- توجد استعلامات `select('*')`، لذلك قد يقرأ التطبيق أعمدة أخرى لا يسميها صراحةً.
- **إدراج طلب:** `car_wash_id`, `customer_id`, `vehicle_id`, `car_type`, `order_type`, `selected_service`, `scheduled_time`, `pickup_address`, `pickup_lat`, `pickup_lng`, `car_notes`, `status`, `total_price`, `total_cash_amount` (بحسب مسار الحجز/التسجيل).
- **تحديث:** `status`, `payment_method`, `completed_at`, `reject_reason`, `photo_before_url`, `photo_after_url`, `is_rated`.
- تُستخدم علاقات مضمّنة مع `vehicles` ومع `users` (بما فيها اسم قيد الربط `orders_customer_id_fkey`) ومع `car_washes(name)`.

### `services`

- **إدراج:** `car_wash_id`, `name`, `price_sedan`, `price_suv`.
- **حذف:** جميع سجلات `services` التي يطابق فيها `car_wash_id` معرّف المغسلة قبل إعادة إدراج العناصر الحالية.
- لا يوجد `SELECT` مباشر لهذا الجدول في Dart؛ بيانات واجهة الأسعار تُقرأ من `car_washes.services_json`.

### `wash_offers`

- **إدراج:** `car_wash_id`, `title`, `body`.
- لا يظهر SELECT/UPDATE/DELETE لهذا الجدول.

### `complaints`

- **قراءة/عرض:** `*`، وتُستخدم `car_wash_id`, `created_at`, `complaint_type`, `description`; كما تتعامل الواجهة مع `message` كبديل احتياطي للوصف.
- **إدراج:** `car_wash_id`, `customer_id`, `order_id`, `complaint_type`, `description`.
- علاقة مضمّنة مع `users(full_name, phone)`.

### `shop_expenses`

- **قراءة/عرض:** `*`، وترتيب حسب `created_at`؛ وتقرأ الواجهة `title`, `amount`.
- **إدراج:** `car_wash_id`, `title`, `amount`.

### `washgo_admins`

- يقرأ Edge Function العمود `user_id` ويطابقه مع `auth.users.id`.
- مسودة DDL فقط تقترح `user_id uuid primary key references auth.users(id) on delete cascade` و`created_at timestamptz not null default now()`. لا يوجد في المستودع تعريف معتمد يثبت الجدول أو قيده.

### جداول/أعمدة مسودة PIN فقط

هذه أسماء واردة في ملف SQL غير المعتمد، وليست استعمالات مباشرة من Dart:

- `washgo_pin_resets`: المسودة تقترح `id`, `phone`, `role`, `otp_hash`, `expires_at`, `attempts`, `request_count`, `created_at`.
- `washgo_pin_login_attempts`: المسودة تقترح `phone`, `role`, `attempts`, `window_started_at`, `locked_until`.
- المسودة تقترح أعمدة PIN hash على الجداول الحالية: `users.password_pin_hash`، و`car_washes.owner_pin_hash`, `car_washes.staff_pin_hash`. الوظائف الخلفية تستخدم هذه الأسماء فعلياً، لكنها ليست مثبتة في مخطط معتمد داخل المستودع.

## 4. العلاقات والمفاتيح الخارجية

لا يوجد DDL معتمد يثبت مفاتيح جداول التطبيق. العلاقات التالية هي **المتوقعة من أسماء الأعمدة واستعلامات الربط/الإدراج**:

| علاقة متوقعة | دليل الاستعمال | درجة اليقين |
|---|---|---|
| `vehicles.owner_id` → `users.id` | ربط السيارة بالمستخدم في Upsert، واستعلامات `vehicles` المضمّنة مع `users`. | توقع قوي؛ لا يوجد DDL يثبت FK أو سلوكه. وقد تكون قيمة `owner_id` فارغة في تسجيل سيارة دون هاتف. |
| `orders.customer_id` → `users.id` | إدراج الطلبات وقراءة `users` عبر الاسم الصريح `orders_customer_id_fkey`. | الكود يتوقع علاقة PostgREST بهذا الاسم؛ تعريف FK الفعلي يحتاج تحققاً. وقد يكون `customer_id` فارغاً لمسار تسجيل سيارة بلا هاتف. |
| `orders.vehicle_id` → `vehicles.id` | إدراج معرف السيارة وربط `vehicles(...)` في استعلامات الطلبات. | متوقع؛ لا يوجد DDL يثبت FK. |
| `orders.car_wash_id` → `car_washes.id` | إدراج الطلبات وتقييدها بمعرف المغسلة. | متوقع؛ لا يوجد DDL يثبت FK. |
| `services.car_wash_id` → `car_washes.id` | حذف/إدراج الخدمات لكل مغسلة. | متوقع؛ لا يوجد DDL يثبت FK. |
| `wash_offers.car_wash_id` → `car_washes.id` | إدراج العرض مع معرف المغسلة. | متوقع؛ لا يوجد DDL يثبت FK. |
| `complaints.car_wash_id` → `car_washes.id` | إدراج/عرض الشكوى للمغسلة. | متوقع؛ لا يوجد DDL يثبت FK. |
| `complaints.customer_id` → `users.id` | إدراج الشكوى بمعرف العميل، وربط بيانات المستخدم عند العرض. | متوقع؛ لا يوجد DDL يثبت FK. |
| `complaints.order_id` → `orders.id` | إدراج الشكوى بمعرف الطلب. | متوقع؛ لا يوجد DDL يثبت FK. |
| `shop_expenses.car_wash_id` → `car_washes.id` | إدراج/قراءة مصروفات مغسلة بعينها. | متوقع؛ لا يوجد DDL يثبت FK. |
| `washgo_admins.user_id` → `auth.users.id` | DDL مقترح في `20261223000001_washgo_admin_roles.sql`. | موجود في **مسودة غير معتمدة فقط**؛ لا يثبت وجود الجدول أو FK في المشروع الفعلي. |

تعبير الربط `users!orders_customer_id_fkey` ظاهر في استعلامات التطبيق، وبالتالي اسم قيد العلاقة متوقع حرفياً من منظور التطبيق. يلزم فحص مخطط Supabase الحقيقي للتأكد من وجود القيد بهذا الاسم، وعدم وجود أكثر من علاقة تجعل الربط ملتبساً.

## 5. أنواع المستخدمين وهوية Supabase Auth

| الدور | آلية الدخول الظاهرة | الربط بالبيانات |
|---|---|---|
| العميل | تسجيل جديد عبر Supabase Phone Auth (`signInWithOtp` ثم `verifyOTP`) ثم استدعاء `register-customer`. الدخول المعتاد ورمز PIN عبر `authenticate-pin` مع `role: customer`. | التسجيل يتحقق من رقم Auth المؤكد ثم يعمل Upsert إلى `users` بمفتاح التعارض `phone`. لا يكتب الكود `auth.uid()` أو Auth UUID في صف `users`؛ لذلك لا يمكن إثبات أن `users.id = auth.users.id` أو وجود FK بينهما. تسجيل الدخول بـ PIN لا ينشئ جلسة Supabase Auth في كود العميل. |
| المالك | `authenticate-pin` مع `role: owner` ورقم هاتف؛ إنشاء المغسلة عبر `register-wash` يرسل بيانات الهاتف وPIN. | يبحث الخادم عن `car_washes.owner_phone` ويقارن PIN المالك. نتيجة الدخول تحمل `washId` إلى واجهة المالك. لا يظهر ربط المالك بحساب `auth.users` ولا جدول مالكين مستقل. |
| الموظف | يدخل من مسار واجهة المالك باستخدام PIN؛ وظيفة المصادقة تقارن PIN الموظف المخزن على سجل المغسلة، وتعيد `isStaff`. | لا يوجد جدول موظفين أو معرف Auth للموظف في الكود الظاهر. الهوية هي عملياً PIN موظف على `car_washes` مع `washId`، والصلاحيات التي يقرأها العميل من `staff_perms`. |
| الإدارة | تسجيل دخول بريد/كلمة مرور عبر `auth.signInWithPassword`، ثم `admin-console` يتحقق من JWT عبر `auth.getUser`. | الوظيفة تبحث في `washgo_admins.user_id` المطابق لـ `auth.users.id`. مسودة SQL تقترح هذا الربط، لكنها غير معتمدة. |

**ملاحظة جلسات وصلاحيات:** الوظائف الخاصة بـ PIN تستخدم `service_role` من جهة الخادم. هذا لا يعني أن عمليات REST المباشرة من تطبيق Flutter تتصرف بهوية المالك/الموظف أو العميل؛ الكود لا يرسل معرف عضوية Auth لهذه الأدوار في طلبات قاعدة البيانات. لا توجد سياسات RLS حالية بالمستودع يمكن منها إثبات أو استنتاج ما تسمح به الجلسات فعلياً.

## 6. عمليات قاعدة البيانات

### SELECT

- `users`: العميل يُقرأ عبر `phone` أو `id`، وتُقرأ `loyalty_points`؛ علاقات المستخدم تظهر ضمن استعلامات `vehicles`, `orders`, و`complaints`. `admin-console` يعدّ المستخدمين بقراءة `id`.
- `car_washes`: قائمة المغاسل النشطة والمعتمدة، إعدادات المغسلة، بيانات المصادقة، وإدارة الإدارة. وظيفة `admin-console` تقرأ مجموعة حقول للمغاسل وترتب حسب `created_at`.
- `vehicles`: بحث باللوحة أو هاتف المستخدم، قراءة السيارة المرتبطة بالعميل، والبحث بـ `owner_id`.
- `orders`: أحدث حجز للعميل؛ حجوزات المغسلة والتتبع والمواعيد والطلبات النشطة والتقارير؛ علاقات `users`, `vehicles`, `car_washes`. وظيفة الإدارة تقرأ `car_wash_id`, `status`, `total_price`.
- `complaints`: قراءة الشكاوى حسب المغسلة وترتيب `created_at`.
- `shop_expenses`: قراءة المصروفات حسب المغسلة وترتيب `created_at`.
- `washgo_admins`: قراءة `user_id` للتحقق من دور الإدارة داخل Edge Function.
- توجد عمليات تحقق Auth عبر `auth.getUser`; هذه ليست SELECT مباشرة على جدول عام.

### INSERT وUPSERT

- `users`: Upsert من العميل/الحجز/تسجيل السيارة (تعارض على `phone`)؛ وUpsert من `register-customer` يتضمن تخزين PIN hash.
- `vehicles`: Upsert (تعارض على `plate_number`) من العميل أو المالك.
- `orders`: إدراج حجز عميل أو إدخال سيارة حاضرة من المالك/الموظف.
- `car_washes`: إدراج طلب تسجيل مغسلة عبر `register-wash`.
- `services`: إدراج كل خدمة بعد حذف قائمة الخدمات السابقة للمغسلة.
- `wash_offers`: إدراج عرض.
- `complaints`: إدراج شكوى.
- `shop_expenses`: إدراج مصروف.
- جداول PIN المقترحة: مسودة SQL تستخدم INSERT/UPSERT داخلياً عبر RPC، لكنها ليست عمليات Dart مباشرة ولا مخططاً مؤكداً.

### UPDATE

- `users`: تحديث `loyalty_points` عند تسجيل/بدء طلب أو إلغاء طلب؛ وظائف PIN تحدث `password_pin_hash` وتصفّر `password_pin`.
- `car_washes`: تحديث الإعدادات والصورة والتقييم؛ الإدارة تحدث الموافقة وحالة الاشتراك وتاريخ انتهائه، ويمكنها حذف/تغيير PIN المالك؛ وظائف PIN تحدّث hash المالك/الموظف وتصفّر قيم PIN القديمة.
- `orders`: انتقالات الحالة (`confirmed`, `washing`, `ready`, `completed`, `rejected`)، بيانات الدفع والإكمال، سبب الرفض، روابط صور قبل/بعد، وعلامة `is_rated`.
- جداول PIN المقترحة: وظائف SQL في المسودة تحدث عدادات المحاولات/طلبات reset وسجلّاتها وحقول hash PIN. جميعها تبقى غير مؤكدة حتى اعتماد المخطط والمسودة.

### DELETE

- `orders`: حذف الطلب من واجهة المالك/الموظف عند الإلغاء.
- `services`: حذف سجلات المغسلة كلها قبل إدراج مجموعة الخدمات التي أدخلها المالك.
- `car_washes`: حذف مغسلة عبر إجراء الإدارة `delete`.
- `washgo_pin_resets` و`washgo_pin_login_attempts`: حذف داخلي مقترح في دوال المسودة فقط (حذف سجل reset المكتمل أو مسح محاولات PIN).
- لا يظهر حذف مباشر لصفوف `users`, `vehicles`, `wash_offers`, `complaints`, أو `shop_expenses` في الكود المفحوص.

## 7. Storage وBuckets

- **Bucket المستخدم:** `car_images`.
- **رفع شعار المغسلة:** ملف باسم تقريبي `logo_<washId>_<timestamp>.<extension>`؛ الامتدادات التي يقبلها العميل: JPEG/JPG وPNG وWebP. يرفع الملف ثم يطلب `getPublicUrl` ويحفظ الرابط في `car_washes.logo_url`.
- **رفع صور الطلب:** اسم الملف `<orderId>_photo_before_url.jpg` أو `<orderId>_photo_after_url.jpg`؛ JPEG فقط، والرفع مع `upsert: true`. يحفظ الرابط في `orders.photo_before_url` أو `orders.photo_after_url`.
- **عمليات أخرى:** لا يظهر في الكود استدعاء تنزيل أو سرد ملفات أو حذفها أو إنشاء Signed URL.
- استدعاء `getPublicUrl` لا يثبت أن الـ bucket مضبوط كـ Public، ولا يثبت سياسات قراءة/كتابة Storage. حالة الـ bucket وسياساته غير معروفة من الملفات الموجودة.

## 8. الصلاحيات المطلوبة وظيفياً (ليست سياسات RLS مثبتة)

هذا القسم يصف ما تحتاجه مسارات الواجهة كي تعمل، وليس وصفاً للصلاحيات الممنوحة حالياً أو توصية بفتحها على `anon`. يجب تحديد RLS آمن بعد معرفة مخطط الهوية الحقيقي. وظائف Edge Functions تستخدم `service_role` من الخادم، ويجب ألا يُمنح هذا الدور للعميل.

| الدور | عمليات البيانات التي يعتمد عليها المسار | ملاحظات تحقق مهمة |
|---|---|---|
| العميل | قراءة المغاسل النشطة/المعتمدة وإعدادات المغسلة؛ قراءة بيانات المستخدم/السيارة/الطلب ونقاط الولاء؛ Upsert ملف `users` وسيارة `vehicles` وإنشاء `orders`؛ تحديث تقييم المغسلة وعلامة تقييم الطلب؛ إدراج `complaints`. | يجب أن تكون القراءة والكتابة مقيدة بملكية العميل/رقم هاتف موثوق، لا بمجرد قيمة `customer_id` يرسلها التطبيق. توجد استعلامات مباشرة تعتمد على رقم الهاتف/اللوحة. بعض الدخول بـ PIN لا ينشئ جلسة Auth، بينما التسجيل يمر عبر Phone Auth. |
| المالك | قراءة إعداد المغسلة والطلبات والسيارات والمستخدمين والشكاوى والمصروفات؛ إدراج العملاء/السيارات/الطلبات والمصروفات والعروض؛ تحديث إعداد المغسلة/الخدمات والطلبات ونقاط الولاء؛ رفع الشعار وصور الطلبات؛ حذف الطلبات/الخدمات. | المطلوب أن يكون الوصول محصوراً بـ `car_wash_id` للمغسلة المرتبطة بهوية موثقة، لا بمعرف `washId` المرسل من العميل. الكود يمرر `washId` ولا يُظهر ربطه بـ Auth. |
| الموظف | بحسب الواجهة: قراءة بيانات المغسلة والطلبات والسيارات والعملاء، تسجيل سيارة/طلب، تحديث حالة الطلب والنقاط والصور، وحذف الطلب. تظهر قوائم `reg`, `ord`, `prices`, `rep`, `offers`, `complaints` في `staff_perms`. | `staff_perms` تتحكم بعرض عناصر الواجهة فقط ولا تثبت تفويضاً خادمياً. لا يوجد سجل عضوية موظف/Auth موثق في الكود؛ يجب عدم اعتبار إخفاء التبويب حاجز صلاحية. |
| الإدارة | تحقق هوية Auth، قراءة `washgo_admins` ومعلومات المغاسل والطلبات والمستخدمين؛ تحديث اشتراك/اعتماد وPIN المالك؛ حذف مغسلة. | يجب أن يكون تعيين دور الإدارة من مصدر خادمي موثوق. جدول الربط نفسه مسودة غير معتمدة؛ يلزم تأكيد طريقة provisioning وسياسات الجدول. |
| زائر/`anon` أو جلسة Auth | الكود يعرض قائمة المغاسل ويُنفذ بعض عمليات الحجز والبحث مباشرة من Flutter، كما أن دخول العميل/المالك بـ PIN لا ينشئ Auth session في هذا المسار. | لا يمكن تحديد الدور الفعلي الذي يصل به كل طلب أو صلاحياته من ملفات التطبيق وحدها. يجب اختبار إعداد المشروع وسياسات RLS الفعلية؛ لا تمنح وصولاً عاماً اعتماداً على هذا الجرد. |

### صلاحيات Storage المطلوبة حسب الاستعمال

- رفع شعار مغسلة من واجهة المالك إلى `car_images`، وتحديث `car_washes.logo_url`.
- رفع/استبدال صور قبل وبعد الطلب إلى `car_images`، وتحديث أعمدة رابط الصورة في `orders`.
- عرض الشعار والصور عبر روابط عامة في الواجهات؛ لا يثبت الكود أن الـ bucket عام، لذا يجب حسم ما إذا كانت القراءة عامة أو عبر روابط موقعة، وتقييد الرفع/الاستبدال بمغسلة وطلب مصرح بهما.

## 9. أسماء وحقائق غير مؤكدة يلزم مطابقتها مع Supabase

1. **المخطط الأساسي كله غير متاح:** لا توجد migrations معتمدة أو تعريفات CREATE TABLE للجداول الثمانية الأساسية، ولا ملفات حالية لسياسات RLS أو سياسات Storage. README نفسه يصف مخطط PIN والإدارة بأنه مقترح وغير معتمد.
2. **الجداول المسماة في Dart/Edge:** استخدام الاسم في الكود مؤكد، لكن وجود الجدول فعلياً وأعمدته وقيوده غير قابل للتحقق من المستودع وحده.
3. **الحقول ذات `*` أو `.select()` بلا تحديد:** قد يقرأ التطبيق حقولاً إضافية، ولذلك قوائم الأعمدة أعلاه هي فقط الحقول المسماة/المستهلكة التي أمكن إثباتها، لا تعريفاً كاملاً للجدول.
4. **العلاقات:** لا توجد تعريفات FK معتمدة. خصوصاً `vehicles.owner_id`, وحقول ربط `orders`, وحقول `car_wash_id` في الجداول التابعة. اسم `orders_customer_id_fkey` متوقع صراحة في الاستعلام لكنه لا يغني عن فحص القيود الفعلية.
5. **هوية العميل:** `register-customer` يطابق Auth phone ويتحقق منه، لكنه يكتب صف `users` بمفتاح `phone` ولا يكتب Auth UUID. تطابق `users.id` مع `auth.users.id` غير مؤكد.
6. **هوية المالك/الموظف:** `owner_phone`, `owner_pin`, `staff_pin` وحقول hash مستخدمة في الوظائف، لكن لم يُثبت وجودها في مخطط فعلي أو آلية ربط Auth. `staff_perms` موجودة في تعامل العميل كـ Map/JSON فقط، وبنية التفويض الخادمية غير معروفة.
7. **الحقول المقترحة في SQL غير المعتمد:** `users.password_pin_hash`, و`car_washes.owner_pin_hash` و`staff_pin_hash`، وأعمدة `owner_pin`/`staff_pin` و`password_pin` هي حقول تستخدمها وظائف Edge أو تفترضها المسودة؛ وجودها ونوعها وقابلية NULL غير مثبتة. حقول `washgo_pin_resets` و`washgo_pin_login_attempts` كلها مسودة.
8. **الإدارة:** `admin-console` يستعلم فعلياً من `washgo_admins`, بينما ملف SQL الوحيد الذي يعرف الجدول هو اقتراح غير معتمد. عمود `user_id` وربطه بـ `auth.users.id` متوقع من المسودة، وليس مخططاً مؤكداً.
9. **JSON والخدمات:** `services_json` يتعامل معه التطبيق كقائمة عناصر تحوي `name`, `price_sedan`, `price_suv`؛ و`staff_perms` كخريطة مفاتيحها المرصودة `reg`, `ord`, `prices`, `rep`, `offers`, `complaints`. هذه مفاتيح JSON مرصودة وليست أعمدة SQL منفصلة. يوجد أيضاً جدول `services` يُكتب إليه دون قراءته مباشرة في التطبيق.
10. **الشكوى:** الإدراج يستخدم `description`، بينما العرض يقبل `description` أو `message`; لا يثبت ذلك أن العمودين موجودان.
11. **أنواع/قيم:** قيم حالة الطلب ونوع السيارة/الطلب وطريقة الدفع والاشتراك ظاهرة في المنطق، لكن نوع العمود (enum أو نص)، القيود، ودلالات الحالة على مستوى قاعدة البيانات غير معروفة.
12. **التواريخ والحقول المحسوبة:** بعض الاستعلامات ترتب بـ `created_at`، والتقارير تقرأ `completed_at`; وجود هذه الأعمدة متوقع من الكود لكن لا توجد تعريفات معتمدة لقيمها أو defaults.
13. **Storage:** اسم bucket `car_images` مؤكد في الاستدعاءات فقط؛ وجوده، مستوى إتاحته، حد الحجم/أنواع MIME المفروضة خادمياً، وسياسات القراءة والكتابة غير معروفة.
14. **RPCs:** وظائف Edge تستدعي `is_washgo_pin_login_allowed`, `record_washgo_pin_login_failure`, `clear_washgo_pin_login_failures`, `reserve_washgo_pin_reset`, و`complete_washgo_pin_reset`. تنفيذ وتعريف هذه الدوال موجودان في SQL غير معتمد جزئياً؛ تحقق من وجودها وتوقيعاتها وصلاحيات تنفيذها قبل اعتبار تدفقات PIN/reset مكتملة.

## 10. ملفات الأدلة التي تمت مراجعتها

- تطبيق Flutter: `washgo-inspect/lib/*.dart`.
- Edge Functions: `washgo-inspect/supabase/functions/`.
- مسودة ملاحظات سياسات RLS: `washgo-inspect/supabase/drafts/rls_pending_schema.sql` (تعليقات فقط، وليست migration).
- مسودات غير معتمدة: `washgo-inspect/supabase/drafts/unverified/20261223000000_washgo_pin_reset_storage.sql` و`20261223000001_washgo_admin_roles.sql`.
- إعداد المشروع وشرح حالة المخطط: `washgo-inspect/README.md`.

**الخطوة التالية للمقارنة فقط:** مطابقة أسماء الجداول والأعمدة والعلاقات المذكورة مع تصدير schema وسياسات RLS/Storage من بيئة Supabase غير إنتاجية، ثم تحديث التصنيفات إلى مؤكد/غير موجود/مختلف. هذا التقرير لا يطبق أي تغييرات على قاعدة البيانات.
