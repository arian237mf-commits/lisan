# ممیزی ۰۱ · ۲۰۲۶-۱۲-۲۰ (تاریخ میزبان)
Debian 13 x86_64، ۴ CPU سهمی، ۳۲ GiB، فضای آزاد آغاز ۵۹ GiB، بدون sudo.
git status -sb پیش از ورود بسته: No commits yet on work، بدون فایل. کیت ویرایش ۲ از ZIP، ریشه شامل AGENTS.md و START.md و docs و spec و tools و tests و work. هم‌پوشانی صفر. Python 3.12.14. کنترل اولیه ۳۹ کارت، ۸۱ الزام، صفر انجام، ۲۳ آزمون OK.

## ORG01
مقایسه با D01: در کیت هیچ برنامه، بستهٔ اجرایی، سرویس نصب، ورود یا اتصال خارجی به AXIOM وجود ندارد. ابزار کنترل با کتابخانهٔ استاندارد و فایل محلی کار می‌کند. جدول‌های spec/core.sql محلی‌اند. در طراحی، نصب مستقل، پروندهٔ محلی بدون حساب و انتقال اختیاری حفظ شوند. آزمون اجرای محصول مربوط به کارت‌های بعد است.

## ORG02
|هدف|نتیجهٔ ممیزی و شرط آزمون|
|---|---|
|Windows|میزبان Linux است. Windows و Visual Studio با C++ و Windows SDK و runner بومی لازم است.|
|macOS|Mac، Xcode و امضای توزیع در دسترس نیست.|
|iOS|بدون میزبان Mac، Xcode، simulator، دستگاه و provisioning.|
|Android|میزبان Java 21 دارد، adb و SDK روی PATH نیستند. دستگاه واقعی، امضا و تأیید مجوزها احراز نشده‌اند.|
|Linux|میزبان بومی، gcc و GTK runtime حاضر، clang و CMake و Ninja و gtk+-3.0.pc در PATH اولیه غایب. ساخت منوط به ابزار توسعه و engine بومی است.|
|Web|Chromium 156.0.8078.79 حاضر. SDK وب و پوستهٔ ذخیره‌شونده باید جدا آزموده شوند.|

هیچ دستگاه، نصب یا عملکرد برنامه با این ممیزی تأیید نشده. دریافت مستقیم شاخص SDK از storage.googleapis.com خطای 403 داشت. دسترسی خواندن Flutter در GitHub و رجیستری کانتینر بررسی شد.
- مجوزها: مدرک بازتوزیع محتوا، رسانه، صوت و فونت در کیت نیست. بررسی جداگانه پیش از انتشار، هیچ هزینه یا ارسال مجاز فرض نشده.
- صوت بغدادی: فایل دارای منشأ، گوینده و رضایت معلوم تحویل نشده. هزینهٔ تولید و حق استفاده نامعلوم.
- قرآن: نسخهٔ تأییدشده، مجوز، هش مرجع و صوتِ منطبق تحویل نشده. ورود واقعی متوقف تا تهیه و تطبیق مستقل.
- بازبین: تأیید مستقل زبانی، متن و قرائت در دسترس نیست. نمونهٔ تمرین draft است. زمان و هزینهٔ بازبینی، سخت‌افزار و امضا نامعلوم.

بازآزمایی ابزار بومی: بسته‌های امضاشدهٔ Debian trixie در مسیر کاربر با apt-get --download-only و dpkg-deb -x. clang 19.1.7، cmake 3.31.6، ninja 1.12.1 و pkg-config --modversion gtk+-3.0 برابر 3.24.49. بررسی ساخت واقعی در ۰۲.

Flutter 3.44.0 (Dart 3.12.0) از ghcr.io/cirruslabs/flutter@sha256:46691e311715845de03a3ba4753a475476936805b29431b1f00f1816981033f8. تطبیق git rev-parse HEAD با git ls-remote --tags https://github.com/flutter/flutter.git refs/tags/3.44.0 برابر 559ffa3f75e7402d65a8def9c28389a9b2e6fe42. نام کانال تصویر user-branch و remote نامعلوم. پین .flutter-version. ابزار آزمون flutter_tester موجود. Android SDK در تصویر جداگانه است و doctor میزبان آن را نمی‌یابد. flutter precache --linux و --web برای linux-x64-flutter-gtk.zip و flutter-web-sdk.zip با 403 متوقف شدند.

~~~text
Flutter 3.44.0 • channel [user-branch] • unknown source
Framework • revision 559ffa3f75 (7 months ago) • 2026-05-15 14:13:13 -0700
Engine • hash fcf463a2242790d1fdcd9d044f533080f5022e18 (revision 4c525dac5e) (7 months ago) • 2026-05-15 19:00:04.000Z
Tools • Dart 3.12.0 • DevTools 2.57.0
[!] Flutter (Channel [user-branch], 3.44.0, on Debian GNU/Linux 13 (trixie) 6.18.64, locale C.UTF-8) [27ms]
    ! Flutter version 3.44.0 on channel [user-branch] at /workspace/flutter
      Currently on an unknown channel. Run `flutter channel` to switch to an official channel.
      If that doesn't fix the issue, reinstall Flutter by following instructions at https://flutter.dev/setup.
    ! Upstream repository unknown source is not a standard remote.
      Set environment variable "FLUTTER_GIT_URL" to unknown source to dismiss this error.
    • Framework revision 559ffa3f75 (7 months ago), 2026-05-15 14:13:13 -0700
    • Engine revision 4c525dac5e
    • Dart version 3.12.0
    • DevTools version 2.57.0
    • Feature flags: enable-web, enable-linux-desktop, enable-macos-desktop, enable-windows-desktop, enable-android, enable-ios, cli-animations, enable-native-assets, enable-swift-package-manager, omit-legacy-version-file, enable-lldb-debugging, enable-uiscene-migration, enable-riscv64
    • If those were intentional, you can disregard the above warnings; however it is recommended to use "git" directly to perform update checks and upgrades.

[✗] Android toolchain - develop for Android devices [14ms]
    ✗ Unable to locate Android SDK.
      Install Android Studio from: https://developer.android.com/studio/index.html
      On first launch it will assist you in installing the Android SDK components.
      (or visit https://flutter.dev/to/linux-android-setup for detailed instructions).
      If the Android SDK has been installed to a custom location, please use
      `flutter config --android-sdk` to update to that location.


[✓] Chrome - develop for the web [7ms]
    • CHROME_EXECUTABLE = /usr/bin/chromium

[✓] Linux toolchain - develop for Linux desktop [102ms]
    • Debian clang version 19.1.7 (3+b1)
    • cmake version 3.31.6
    • ninja version 1.12.1
    • pkg-config version 1.8.1
    ! Unable to access driver information using 'eglinfo'.
      It is likely available from your distribution (e.g.: apt install mesa-utils)

[✓] Proxy Configuration [18ms]
    • HTTP_PROXY is set
    • NO_PROXY is localhost,127.0.0.1,::1
    • NO_PROXY contains localhost
    • NO_PROXY contains 127.0.0.1
    • NO_PROXY contains ::1

[✓] Connected device (2 available) [105ms]
    • Linux (desktop) • linux  • linux-x64      • Debian GNU/Linux 13 (trixie) 6.18.64
    • Chrome (web)    • chrome • web-javascript • Chromium 156.0.8078.79 built on Debian GNU/Linux 13 (trixie)

[!] Network resources [140ms]
    ✗ An HTTP error occurred while checking "https://storage.googleapis.com/": Proxy failed to establish tunnel (403 Forbidden)
    ✗ An HTTP error occurred while checking "https://maven.google.com/": Proxy failed to establish tunnel (403 Forbidden)
    ✗ An HTTP error occurred while checking "https://cocoapods.org/": Proxy failed to establish tunnel (403 Forbidden)

! Doctor found issues in 3 categories.
~~~
