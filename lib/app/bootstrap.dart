import 'dart:developer';
import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:flutter/material.dart';
import 'package:hafiz_al_ahd/app/notification_router.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/repos/base_notification_repository.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/services/transition_coordinator.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:launch_at_startup/launch_at_startup.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:hafiz_al_ahd/core/services/background_service_manager.dart'; // 👈 استيراد خدمة الخلفية
import 'package:hafiz_al_ahd/core/services/desktop_window_service.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart' as di;
import 'package:android_alarm_manager_plus/android_alarm_manager_plus.dart';

Future<void> bootstrap(List<String> args) async {
  WidgetsFlutterBinding.ensureInitialized(); //ensure that is flutter engine loaded
  if (Platform.isAndroid) {
    await AndroidAlarmManager.initialize(); //start alarm manger connection with native
  }

  if (Platform.isAndroid || Platform.isIOS) {
    await Alarm.init(); //idk what differs this with AndroidAlarmManager
    await BackgroundServiceManager.initializeService(); // 👈 تهيئة خدمة الخلفية الحقيقية (للإشعار الثابت)
  }
  // ---------------------------------------------------------
  // 1. تهيئة المنطقة الزمنية (عشان نمنع ضرب الإشعارات كلها مع بعض)
  // ---------------------------------------------------------
  tz.initializeTimeZones();
  try {
    final TimezoneInfo timeZoneName = await FlutterTimezone.getLocalTimezone();
    tz.setLocalLocation(
      tz.getLocation(timeZoneName.localizedName?.name ?? 'UTC'),
    );
  } catch (e) {
    tz.setLocalLocation(tz.getLocation('UTC')); // احتياطي
  }

  // ---------------------------------------------------------
  // 2. تشغيل الـ Service Locator أول حاجة (تجهيز المخزن)
  // ---------------------------------------------------------
  await di.init();

  // ---------------------------------------------------------
  // 3. إعدادات الويندوز والديسكتوب
  // ---------------------------------------------------------
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    //Start windows app with app logo and add it to auto startuplist
    PackageInfo packageInfo = await PackageInfo.fromPlatform();
    launchAtStartup.setup(
      appName: packageInfo.appName,
      appPath: Platform.resolvedExecutable,
      args: ['--hidden'],
    );
    await launchAtStartup.enable();
    await DesktopWindowService.initialize(args);
  }

  // ---------------------------------------------------------
  // 4. تهيئة الإشعارات (بنطلبها من الـ DI مش بنعملها بإيدنا)
  // ---------------------------------------------------------
  final notificationRepository = di.sl<BaseNotificationRepository>();
  await notificationRepository.initialize();

  // 4.1 استرداد أي عمليات انتقال تنبيهات غير مكتملة (Process Death Recovery)
  //مش عارف ايه دي
  try {
    final transitionCoordinator = di.sl<TransitionCoordinator>();
    await transitionCoordinator.recoverIncompleteTransitions();
  } catch (e) {
    log("⚠️ Failed to recover incomplete transitions: $e");
  }
  // الصلاحيات الآن بتتطلب من شاشة الـ Onboarding خطوة بخطوة

  HijriCalendar.setLocal("ar"); // Set Hijri calendar locale to Arabic

  // ---------------------------------------------------------
  // 5. الاستماع لـ Stream الإشعارات العادية (flutter_local_notifications)
  //    بس بنفلتر: الـ sticky والـ iqama مبيفتحوش شاشة الأذان
  // ---------------------------------------------------------
  initNotificationRouter();
}
