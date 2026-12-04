# Les Petits Détails — نشر مرسل التنبيه (Web Push)

الحالة: الكود كامل ومختبَر محلياً. بقى النشر في Supabase (خطوتين في الداشبورد).
الموقع الحي فيه ديجا الـ fallback (يستدعي الـ Function بعد الطلبية) — بلا Function
منشورة الاستدعاء يفشل بصمت والطلبية تتحفظ عادي.

## الملفات (في الريبو — روابط خام جاهزة للنسخ)

- Function: https://raw.githubusercontent.com/che7anli-Dz/les-petits-details-art/main/supabase/functions/send-order-push/index.ts
- SQL: https://raw.githubusercontent.com/che7anli-Dz/les-petits-details-art/main/schema-push.sql

## الخطوة 1 — تطبيق schema-push.sql (مهمة متصفح، نفس تدفق schema.sql)

Supabase dashboard → مشروع chosrqzpuczmirrxmnkf → SQL Editor → New query →
الصق محتوى schema-push.sql كاملاً → Run مرة وحدة.
النتيجة المتوقعة: «Success. No rows returned».
يضيف: جدول `lpd_push_log` + RPC `lpd_claim_push` + trigger
`lpd_orders_push_trigger` (pg_net POST للـ Function عند كل طلبية جديدة).

## الخطوة 2 — إنشاء الـ Edge Function + الأسرار

داشبورد Supabase → Edge Functions → Create function باسم `send-order-push` →
الصق كود index.ts من الرابط الخام (أو بالـ CLI:
`supabase link --project-ref chosrqzpuczmirrxmnkf` ثم
`supabase functions deploy send-order-push` — يحتاج Supabase access token).

الأسرار (Project Settings → Edge Functions → secrets، أو `supabase secrets set`):

| Secret | القيمة — منين تجيبها |
|---|---|
| `SUPABASE_URL` | `https://chosrqzpuczmirrxmnkf.supabase.co` |
| `SUPABASE_SERVICE_ROLE_KEY` | Dashboard → Settings → API → service_role key (انسخها من الداشبورد نفسه — **ما تتحطش في الشات ولا في الريبو**) |
| `VAPID_PUBLIC_KEY` | `~/workspace/les-petits-details/vapid-public.txt` |
| `VAPID_PRIVATE_KEY` | `~/workspace/les-petits-details/vapid-private.txt` (**برك هنا — ما يدخلش لا للصفحة لا للريبو لا للشات**) |
| `VAPID_SUBJECT` | `mailto:blhdydasmayl@gmail.com` |

## الخطوة 3 — التحقق الحي

1. `GET https://chosrqzpuczmirrxmnkf.supabase.co/functions/v1/send-order-push`
   → `{"ok":true,"function":"send-order-push"}`.
2. خلق طلبية وهمية من فورم الموقع (ولا عبر `lpd_create_order`) → تظهر في صندوق
   الطلبات. الـ Function تنفذ مرتين (trigger + fallback) — الثانية ترجع
   `{"status":"already_sent"}` (الـ dedupe). شوف Function logs للتأكيد.
3. امسح الطلبية الوهمية من اللوحة (ولا `lpd_delete_order`).
4. ملاحظة: بلا أي اشتراك push مسجّل، الـ Function ترجع `subs:0, sent:0` — عادي.

## الخطوة 4 — التحقق الحقيقي (يحتاج تيليفون المالكة)

المالكة تثبّت التطبيق من Safari (مشاركة → إضافة إلى الشاشة الرئيسية)، تفتح
لوحة المالكة وتضغط «فعّلي التنبيهات» وتسمح. من بعد طلبية حقيقية من تيليفون
آخر → لازم يوصلها تنبيه بصوت حتى والتطبيق مسكّر (iOS 16.4+).
إلا ما وصلش: تحقق من Function logs + أن الاشتراك تحفظ في `lpd_push_subs`.

## إلا تعطل شيء

- الـ trigger يرجّع 401: الـ gateway ما قبلش المفتاح العام — الحل: زيد ملف
  `supabase/config.toml` فيه `[functions.send-order-push] verify_jwt = false`
  وأعد النشر (الخطر محدود: الـ Function تبعث غير على طلبيات جديدة حقيقية،
  والـ dedupe يمنع التكرار).
- الـ Function ترجع 500 «missing env»: سر ناقص — راجع قائمة الأسرار لفوق.
- الطلبية تتحفظ بصح ما كاش تنبيه والـ logs فارغة: الـ trigger ما تنفذش —
  تحقق أن schema-push.sql تطبق (جدول `lpd_push_log` موجود) وأن pg_net مفعّل.

## واش تم اختباره محلياً (2026-12-04)

- الـ Function شغّلت تحت Deno الحقيقي ضد Supabase وهمي + endpoint push وهمي:
  أول POST → `{"status":"sent","subs":1,"sent":1,"expired":0,"failed":0}`،
  ثاني POST لنفس الطلبية → `{"status":"already_sent"}`.
- الـ push المشفّر تفك بـ http_ece بالمفتاح التجريبي: العنوان والنص مطابقين
  للي يقراهم `sw.js` (title/body/tag/url).
- الموقع الحي مطابق للملف المحلي بالبايت بعد النشر، والـ JS الثلاثة سليمة
  (`node --check`)، وملاحظة iOS 16.4+ مكتوبة ديجا داخل لوحة المالكة برك.
