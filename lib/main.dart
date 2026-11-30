import 'dart:developer';
import 'dart:io';

import 'package:alarm/alarm.dart';
import 'package:alarm/utils/alarm_set.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:hafiz_al_ahd/app/app_navigator.dart';
import 'package:hafiz_al_ahd/app/bootstrap.dart';
import 'package:hafiz_al_ahd/app/view/app.dart';
import 'package:hafiz_al_ahd/app/play_adhan_screen.dart';

import 'package:hafiz_al_ahd/features/main/presentation/screens/main_screen.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/entities/calendar_alarm_id_contract.dart';



void main(List<String> args) async {

  await bootstrap(args);
  runApp(const App()); // خليها const لو الـ App ويدجت تدعم ده

  // ---------------------------------------------------------
  // 7. بعد ما الـ Navigator يبقى جاهز، نعمل كل حاجة تانية
  // ---------------------------------------------------------
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    // 7a. الاستماع لباكيدج المنبه (alarm) — لما الأذان يرن (فقط على أندرويد و iOS)
    if (Platform.isAndroid || Platform.isIOS) {
      Alarm.ringing.listen((AlarmSet alarmSet) async {
      // إذا كان هناك منبهات متعددة رنت في نفس اللحظة (مثلاً الجهاز كان مغلقاً)، نحتفظ بالأحدث فقط
      AlarmSettings? latestAlarm;
      for (final alarm in alarmSet.alarms) {
        if (latestAlarm != null) {
          // أوقف المنبه القديم بصمت
          await Alarm.stop(latestAlarm.id);
          log("[alarm ringing] Stopped older alarm: ${latestAlarm.id} due to stacking");
        }
        latestAlarm = alarm;
      }
      
      if (latestAlarm != null) {
        // إذا كان الأذان الأحدث قد مر على وقته أكثر من 5 دقائق (بسبب إغلاق الهاتف)، نتجاهله
        if (DateTime.now().difference(latestAlarm.dateTime).inMinutes > 5) {
           await Alarm.stop(latestAlarm.id);
           log("[alarm ringing] Stopped expired alarm: ${latestAlarm.id}");
           return;
        }

        // إشعارات الإقامة: يتم تشغيل الصوت والإشعار فقط دون فتح شاشة الأذان الكاملة
        if (CalendarAlarmIdContract.isIqamaId(latestAlarm.id) ||
            latestAlarm.notificationSettings.title.contains('إقامة')) {
          log("[alarm ringing] Iqama notification ringing: ${latestAlarm.id}. Preserving notification without opening AdhanScreen.");
          return;
        }

        log(
          "[alarm ringing] Alarm ringing: ${latestAlarm.id} - ${latestAlarm.notificationSettings.title}",
        );
        openAdhanScreen(
          payload: 'adhan_${latestAlarm.id}_${latestAlarm.notificationSettings.title}',
          notificationId: latestAlarm.id,
          prayerName: latestAlarm.notificationSettings.title,
        );
      }
    });
    }

    // 7b. التحقق من إشعارات flutter_local_notifications (عشان نعرف لو اليوزر داس على حاجة)
    final NotificationAppLaunchDetails? notificationAppLaunchDetails =
        await FlutterLocalNotificationsPlugin()
            .getNotificationAppLaunchDetails();

    bool launchedFromSticky = false;

    if (notificationAppLaunchDetails?.didNotificationLaunchApp ?? false) {
      final payload =
          notificationAppLaunchDetails?.notificationResponse?.payload;
          
      if (payload == 'sticky') {
        launchedFromSticky = true;
      }

      // نستخدم نفس اللوجيك اللي فوق لتوحيد التوجيه (الأذان أو الأذكار)
      if (payload != null) {
        if (payload.startsWith('adhan_')) {
          openAdhanScreen(payload: payload);
        } else if (payload.startsWith('azkar_')) {
          String? category;
          if (payload == 'azkar_morning') category = 'أذكار الصباح';
          else if (payload == 'azkar_evening') category = 'أذكار المساء';
          else if (payload == 'azkar_after_prayer') category = 'أذكار بعد الصلاة';

          navigatorKey.currentState?.pushAndRemoveUntil(
            MaterialPageRoute(
              builder: (context) => MainScreen(initialTab: 2, initialAzkarCategory: category),
            ),
            (route) => false,
          );
        }
      }
    }

    // 7c. لو التطبيق اتفتح وفيه منبه بيرن دلوقتي (app was terminated)
    final alarms = await Alarm.getAlarms();
    AlarmSettings? latestRingingAlarm;
    
    for (final alarm in alarms) {
      if (await Alarm.isRinging(alarm.id)) {
        if (latestRingingAlarm != null) {
           await Alarm.stop(latestRingingAlarm.id);
           log("[cold start] Stopped older ringing alarm: ${latestRingingAlarm.id}");
        }
        latestRingingAlarm = alarm;
      }
    }
    
    if (latestRingingAlarm != null) {
        if (launchedFromSticky) {
           // لو اليوزر داس على الـ sticky notification، نوقف المنبه بصمت ومبنفتحش شاشة الأذان
           await Alarm.stop(latestRingingAlarm.id);
           log("[cold start] Stopped ringing alarm silently because launched from sticky: ${latestRingingAlarm.id}");
        } else if (DateTime.now().difference(latestRingingAlarm.dateTime).inMinutes > 5) {
           await Alarm.stop(latestRingingAlarm.id);
           log("[cold start] Stopped expired ringing alarm: ${latestRingingAlarm.id}");
        } else if (CalendarAlarmIdContract.isIqamaId(latestRingingAlarm.id) ||
            latestRingingAlarm.notificationSettings.title.contains('إقامة')) {
          log("[cold start] Ringing alarm is Iqama: ${latestRingingAlarm.id}. Not opening AdhanScreen.");
        } else {
          openAdhanScreen(
            payload: 'adhan_${latestRingingAlarm.id}_${latestRingingAlarm.notificationSettings.title}',
            notificationId: latestRingingAlarm.id,
            prayerName: latestRingingAlarm.notificationSettings.title,
          );
        }
    }
  });
}
