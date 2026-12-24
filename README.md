# Hafiz Al-Ahd (حافظ العهد)

A comprehensive Islamic companion app built with Flutter — featuring a smart Mushaf
(Quran reader), prayer times, Quran audio, Azkar, Qibla compass, and a Focus Mode
that protects your daily wird from distractions.

**Version:** 4.0.0+14 · **Platforms:** Android, iOS, Windows, Linux, macOS, Web

## Features

- **Smart Mushaf** — Pixel-perfect 15-line Madinah Mushaf rendering using QCF V2
  fonts, SVG ornaments, dynamic font downloading (keeps app size small), glyph
  atlas prewarming for smooth 60fps page turns, bookmarks, and ayah sharing.
- **Quran Audio & Memorization** — Recitations by renowned reciters with
  millisecond-accurate ayah highlighting, auto page-turning, full background
  playback, repeat/range tools for memorization, and offline downloads
  (single surah or full 114-surah queue) with SHA-256 verification and
  resumable downloads.
- **Prayer Times** — Astronomical calculation via `adhan_dart`, GPS or manual
  location, automatic calculation-method detection per country (including a
  custom method for Morocco's Ministry of Awqaf), per-prayer minute offsets,
  custom Fajr/Isha angles, and DST guard.
- **Adhan & Notifications** — Weekly alarm scheduling with main-isolate
  throttling, per-prayer iqama delay, Fajr-specific adhan sounds, and a cloud
  adhan catalog with smart caching.
- **Focus Mode (Wird Guardian)** — Blocks distracting apps with an Islamic
  shield screen during Quran/Azkar sessions, daily scheduling, dwell-time
  tracking, and app whitelisting.
- **Azkar & Misbaha** — Morning/evening azkar with daily progress tracking and
  auto-reset at midnight, scheduled reminders after Fajr/Asr, and a digital
  rosary with haptic feedback and celebration dialog.
- **Qibla Compass** — Live compass with calibration dialog.
- **Gamification** — XP and streak tracking for daily worship habits.
- **Desktop support** — System tray icon, launch at startup, hide-on-close,
  and window management.

## Tech Stack

| Area | Choice |
|---|---|
| Framework | Flutter (Dart SDK `^3.10.4`) |
| State management | `flutter_bloc` (Cubit pattern) |
| Architecture | Feature-based Clean Architecture (data → domain → presentation) |
| Dependency injection | `get_it` service locator |
| Local storage | `sqflite`, `hive`, `shared_preferences` |
| Prayer calculation | `adhan_dart`, `timezone`, `flutter_timezone` |
| Audio | `just_audio`, `audio_service`, `audio_session`, `audioplayers` |
| Notifications/alarms | `flutter_local_notifications`, `alarm`, `android_alarm_manager_plus` |
| Desktop | `window_manager`, `tray_manager`, `launch_at_startup` |

## Project Structure

```
lib/
├── main.dart                    # Entry point, platform setup, routing
├── app/view/app.dart            # MultiBlocProvider (global cubits)
├── core/
│   ├── DI/                      # get_it service locator
│   ├── theme/                   # ThemeCubit, light/dark/Quran themes
│   ├── utils/                   # AppColors, AppTheme, AppPermissions
│   ├── widgets/                 # Shared widgets (SnackBar, gradients)
│   ├── services/                # LocationService, DesktopWindowService
│   └── helpers/                 # Arabic text normalizer
└── features/
    ├── quran/                   # Smart Mushaf + audio player
    ├── home/                    # Prayer times dashboard
    ├── azkar/                   # Azkar + Misbaha
    ├── qibla/                   # Compass
    ├── focus_mode/              # App-blocking shield
    ├── notifications/           # Scheduling & throttling
    ├── settings/                # Settings + About
    └── main/                    # Bottom nav + overlays
```

Each feature follows Clean Architecture: `data/` (datasources, repositories,
models), `domain/` (entities, use cases, repository contracts), and
`presentation/` (screens, widgets, cubits).

## Getting Started

### Prerequisites

- Flutter SDK with Dart `^3.10.4`
- Platform toolchains for your target (Android Studio/Xcode/etc.)

### Run

```bash
flutter pub get
flutter run
```

### Build

```bash
flutter build apk        # Android
flutter build ios        # iOS
flutter build windows    # Windows
flutter build linux      # Linux
flutter build macos      # macOS
flutter build web        # Web
```

### Code generation (Hive adapters)

```bash
dart run build_runner build --delete-conflicting-outputs
```

### Tests

```bash
flutter test                 # Unit & widget tests
flutter test integration_test # Integration tests
```

## Permissions

The app requests (with a built-in permission checker under Settings):

- **Location** — prayer time calculation and Qibla direction
- **Notifications & exact alarms** — adhan and azkar reminders
- **Display over other apps** — Focus Mode shield
- **Battery optimization exemption** — reliable background alarms

## Documentation

- `project_documentation.md` — full feature/architecture docs (Arabic)
- `COMPREHENSIVE_DOCUMENTATION.md` — detailed system documentation
- `CLEAN_ARCHITECTURE.md` — architecture conventions
- `TODO.md` — roadmap and pending tasks

Notes:

- The current `README.md` is the stock Flutter template and describes none of the actual functionality [1](#0-0) .
- Feature list is drawn from `project_documentation.md` [2](#0-1)  and the dependency list from `pubspec.yaml` [3](#0-2) .
- I can't write files in this mode — paste the content into `README.md`, or start a Devin session to have it applied.

### Citations

**File:** README.md (L1-16)
**File:** project_documentation.md (L15-33)
```markdown
### المميزات المنجزة

| الميزة | التفاصيل |
|---|---|
| **وضع التركيز ودرع حماية الأوراد (Focus Mode)** | حماية وقت الورد القرآني والأذكار من مشتتات الهاتف بحجب التطبيقات المشتتة بشاشة درع حماية إسلامية فاخرة، مع جدولة المواعيد اليومية، وتتبع إتمام الورد بالقراءة الفعلية (Dwell Tracker)، وإدارة استثناء التطبيقات الضرورية، ودليل التوافق لأجهزة OEM. |
| **تشخيص وفاحص صلاحيات التطبيق (App Permissions)** | مركز ذكي للتحقق من أذونات النظام الحيوية (Exact Alarms، الإشعارات، الظهور فوق التطبيقات، تحسين البطارية) مع إيضاح أثر كل صلاحية واختصارات فورية لفتح الإعدادات. |
| **القرآن الكريم (Smart Mushaf)** | مصحف مطابق لمصحف المدينة (15 سطر)، يعتمد على خطوط QCFv2 بدقة عالية (بدون بكسلة)، ترويسات وزخارف SVG، ثيم ليلي مخصص، وتحميل خطوط ديناميكي (Dynamic Font Loading) لتقليل حجم التطبيق الأولي، مع تقنية تسريع أطلس الخطوط (Glyph Atlas Prewarmer) لتقليب سلس 60 إطار/ثانية، وحماية جميع عناصر التحكم والقوائم بمنطقة الأمان (SafeArea) ودعم السحب للإغلاق لقائمة القراء. |
| **مشغل التلاوة الصوتي الذكي (Quran Audio)** | استماع لتلاوات كبار القراء، تظليل الآية المقروءة لحظياً بدقة المللي ثانية، تقليب الصفحات التلقائي، شريط الجزيرة التفاعلية (Dynamic Island)، دعم تشغيل الخلفية التام، وأدوات الحفظ (تكرار الآية، تكرار السورة، وتحديد نطاق حفظ مخصص). |
| **تحميل التلاوات دون إنترنت (Offline Library)** | تنزيل سور مفردة أو طابور المصحف كاملاً (114 سورة) في الخلفية، مسار تحميل ذري مع تحقق SHA-256 مشفر، استئناف التحميل RFC 9110، فحص استباقي لمساحة التخزين، وإشعارات تقدم التحميل المقننة بالنظام. |
| **مكتبة الأذان السحابية (Cloud Adhan Catalog)** | مكتبة متجددة لأصوات الأذان والإقامة لكبار المؤذنين، تحميل آمن مع كوتة كاش ذكية (150 ميجابايت)، وإعادة جدولة فورية للمنبهات دون الحاجة لإعادة التشغيل. |
| **مواقيت الصلاة** | عرض الصلوات الخمس + الشروق بناءً على GPS أو موقع يدوي، تحديد طريقة الحساب والمذهب تلقائياً حسب الدولة أو يدوياً من الإعدادات، تخزين محلي (cache)، 3 مراحل بصرية للكارت (عادي → قبل نص ساعة → إقامة) |
| **الإشعارات والأذان** | جدولة آمنة لـ 6 أيام قادمة عبر `Throttling` في الـ Main Isolate لتجنب تجميد الواجهة. حماية من تراكم الأذانات (Stacked Adhans). أصوات مخصصة (أذان عادي، أذان فجر، صوت إقامة). |
| **تأخير الإقامة** | إعداد مستقل لكل صلاة (5-30 دقيقة) محفوظ في SharedPreferences |
| **الأذكار والتتبع الذكي** | أذكار الصباح/المساء وغيرها. نظام تتبع متقدم يحفظ التقدم اليومي، ويعيد تصفير الأذكار بعد منتصف الليل. جدولة أوتوماتيكية لإشعارات أذكار الصباح (بعد الفجر) والمساء (بعد العصر). |
| **المسبحة والاحتفال** | عداد تفاعلي مع Haptic feedback ونبض ذهبي. نافذة احتفالية (Celebration Dialog) عند إتمام الورد تتيح إعادة الضبط أو العودة. |
| **القبلة** | بوصلة حية (Live Compass) مع أيقونة الكعبة + dialog معايرة |
| **التصميم** | Responsive (Mobile, Tablet, Desktop, Watch)، تدرجات ذهبية/فضية، ثيم فاتح وداكن، إشعارات داخلية فخمة (Luxurious Snackbars). |
| **الواجهة والإعدادات** | صفحة إعدادات مقسمة، وصفحة "عن التطبيق" مع روابط مباشرة (url_launcher). |
| **Desktop** | Window manager, system tray icon, launch at startup, hide-on-close |
```

**File:** pubspec.yaml (L30-83)
```yaml
dependencies:
  cupertino_icons: ^1.0.8
  flutter:
    sdk: flutter
  bloc: ^9.1.3
  flutter_bloc: ^9.1.1
  flutter_localizations:
    sdk: flutter
  intl: ^0.20.2
  wakelock_plus: ^1.4.0
  google_fonts: any
  hijri: ^3.0.0
  dartz: ^0.10.1
  adhan_dart: ^2.0.1
  alarm: ^5.3.0
  geolocator: ^14.0.2
  geocoding: ^4.0.0
  shared_preferences: ^2.5.4
  flutter_local_notifications: ^21.0.0
  timezone: ^0.11.0
  http: ^1.2.2
  launch_at_startup: ^0.5.1 # عشان التطبيق يفتح مع الويندوز
  package_info_plus: ^9.0.0 # عشان نجيب اسم التطبيق ونسجله في الويندوز
  window_manager: ^0.4.3 # عشان نتحكم في مقاس الشاشة ونخفيها
  tray_manager: ^0.2.2 # عشان نحط الأيقونة جنب الساعة تحت
  country_state_city_picker: ^1.2.8
  permission_handler: ^12.0.1
  auto_start_flutter: ^1.0.0
  google_nav_bar: ^5.0.7
  flutter_qiblah: ^3.2.0
  lottie: ^2.2.0
  flutter_svg: ^2.2.4
  slider_button: ^3.0.0
  get_it: ^9.2.1
  flutter_timezone: ^5.0.2
  home_widget: ^0.9.0
  android_alarm_manager_plus: ^5.0.0
  audioplayers: ^6.6.0
  just_audio: ^0.9.40
  audio_service: ^0.18.15
  audio_session: ^0.1.25
  device_info_plus: ^12.4.0
  android_intent_plus: ^6.0.0
  flutter_background_service: ^5.1.0
  hive: ^2.2.3
  hive_flutter: ^1.1.0
  sqflite: ^2.4.3
  path_provider: ^2.1.6
  path: ^1.9.1
  equatable: ^2.1.0
  url_launcher: ^6.3.2
  archive: ^3.6.1
  share_plus: ^10.1.4
  crypto: ^3.0.7
```
