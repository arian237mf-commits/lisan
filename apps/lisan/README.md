# لسان

نسخهٔ توسعه برای تمرین خط با دادهٔ پیش‌نویس است. فقط در حالت debug باز می‌شود. آزمون شنیداری معتبر، محتوای منتشرشده و پشتیبانی همهٔ هدف‌ها احراز نشده‌اند.

از ریشهٔ مخزن با Flutter 3.44.0 و Dart 3.12.0:

```sh
(cd packages/learning_core && dart pub get --enforce-lockfile && dart analyze && dart test)
(cd packages/local_store && dart pub get --enforce-lockfile && dart analyze && dart test && dart test -p chrome test/web_test.dart)
cd apps/lisan
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
../../tools/build_web.sh debug
python3 -m http.server --bind 127.0.0.1 --directory build/web 8172
```

برای آزمون خودکار وب از ریشه با Playwright پایتون و Chromium دستور `python3 tools/web_journey.py` را اجرا کن. سرور آزمایشی خودش را متوقف می‌کند و در بافت آفلاین زبانهٔ تازه باز می‌کند. برای نصب پوسته باید دست‌کم یک بار دریافت کامل روی مبدأ امن انجام شود. با عوض‌شدن پورت، مبدأ و فضای داده عوض می‌شود.

برای لینوکس پس از نصب ابزار GTK و موتور سازگار Flutter و SQLite سیستم از پوشهٔ برنامه `flutter run -d linux` را اجرا کن. آزمون flutter_tester جای آزمون نصب را نمی‌گیرد.
