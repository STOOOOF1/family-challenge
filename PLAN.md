# خطة تنفيذ «تحدي العائلة»

## الجداول
- `members`, `sessions`: الدخول، الرقم السري المشفّر bcrypt، الجلسات 90 يومًا، منع التخمين.
- `categories`, `tasks`, `challenges`, `challenge_days`, `sleep_levels`, `food_levels`: محتوى الإدارة.
- `requests`: طلبات الإنجاز بحالة (معلّق/معتمد/مرفوض) ونقاط محفوظة لحظة الإرسال.
- `point_log`: سجل دائم لكل إضافة وخصم ورفض، مع التاريخ والسبب.
- `settings`, `card_rewards`, `badges`, `member_badges`, `seasons`, `card_progress`.

## دوال RPC (كلها SECURITY DEFINER مع search_path مضبوط وRLS يمنع الوصول المباشر)
- `setup_admin`, `login`, `logout`, `get_dashboard`, `get_admin_data`, `sync_state`.
- `submit_request`, `review_request`, `approve_all`, `manual_points`.
- `admin_save_*`, `admin_delete_*`, `admin_toggle_member`, `admin_reset_pin`.

## الصفحات
- `Login`, `Setup`, `Home` (منصة التتويج، البطاقة الشخصية، البطاقات، الأوسمة، تسجيل الإنجاز، السجل)، `Admin` (الطلبات، النقاط اليدوية، المحتوى، البطاقات/الأوسمة، الأعضاء، الأرشيف).

## حكم الموسم
دالة واحدة `resolveSeasonBoundaries` في `src/lib/season.ts` تطبّق قاعدة «4 أيام أو أكثر»، مع اختبارات Vitest للحالات المطلوبة.
