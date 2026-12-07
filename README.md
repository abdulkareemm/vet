# مستودع البيطرية - Flutter

## الطريقة 1: بناء APK بدون تثبيت أي شيء (GitHub Actions)
1. أنشئ مستودعاً جديداً على github.com وارفع كل محتويات هذا المجلد (بما فيها مجلد `.github`).
2. افتح تبويب **Actions** ← **Build APK** ← **Run workflow** (يعمل تلقائياً أيضاً عند الرفع).
3. بعد 5-8 دقائق افتح التشغيل المكتمل ← **Artifacts** ← حمّل `vet-warehouse-apk` ← فك الضغط ← انقل `app-release.apk` للهاتف وثبّته (فعّل "التثبيت من مصادر غير معروفة").

## الطريقة 2: محلياً
```bash
flutter create --platforms=android,ios --project-name vet_warehouse .
rm -rf test
# حمّل الخطوط إلى assets/fonts/ (Amiri-Regular.ttf و Amiri-Bold.ttf من fonts.google.com/specimen/Amiri)
flutter pub get
flutter run                      # تجربة على جهاز/محاكي
flutter build apk --release      # build/app/outputs/flutter-apk/app-release.apk
```

## ملاحظات
- الخط العربي للـ PDF: إن لم تضع الخطوط في `assets/fonts/` يحمّلها التطبيق من الإنترنت في أول مرة فقط.
- الآيفون يحتاج جهاز Mac و Xcode للبناء.
- المخزون يُخزَّن بالقطع دائماً ويُعرض بصيغة "كراتين + قطع".
