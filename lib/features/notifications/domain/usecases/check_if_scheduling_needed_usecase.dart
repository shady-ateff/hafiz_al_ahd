import 'dart:developer';
import 'package:shared_preferences/shared_preferences.dart';

class CheckIfSchedulingNeededUseCase {
  final SharedPreferences pref;

  CheckIfSchedulingNeededUseCase({required this.pref});

  bool execute() {
    // 0. فحص إشارة إعادة الجدولة الإجبارية من مستقبلات النظام (TIME_SET / TIMEZONE_CHANGED)
    if (pref.getBool('adhan_needs_reschedule') == true) {
      log(
        "⚠️ [CheckIfSchedulingNeeded] تم رصد flag إعادة الجدولة (adhan_needs_reschedule=true). يجب إعادة الجدولة فوراً!",
      );
      return true;
    }

    // 1. فحص تغير التوقيت الصيفي/الشتوي للجهاز فوراً
    final currentOffset = DateTime.now().timeZoneOffset.inMinutes;
    final lastKnownOffset = pref.getInt('last_known_timezone_offset_minutes');
    if (lastKnownOffset != null && lastKnownOffset != currentOffset) {
      log(
        "⚠️ [CheckIfSchedulingNeeded] تغير فرق التوقيت للجهاز من $lastKnownOffset دقيقة إلى $currentOffset دقيقة (DST Change). يجب إعادة الجدولة فوراً!",
      );
      return true;
    }

    // 2. فحص كاش الجدولة للأيام القادمة
    final String? scheduledUntilStr = pref.getString('scheduled_until_date');

    if (scheduledUntilStr != null) {
      final DateTime? scheduledUntil = DateTime.tryParse(scheduledUntilStr);
      if (scheduledUntil != null) {
        final int daysRemaining = scheduledUntil.difference(DateTime.now()).inDays;

        // إذا كان الأفق المحفوظ يتجاوز 5 أيام (أثر قفزة زمنية للأمام ثم عودة للوقت الحقيقي)، نعيد الجدولة فوراً
        if (daysRemaining > 5) {
          log(
            "⚠️ [CheckIfSchedulingNeeded] أفق الجدولة ($scheduledUntil) يتجاوز الحد الأقصى 5 أيام ($daysRemaining يوم). يجب إعادة الجدولة فوراً!",
          );
          return true;
        }

        // لو لسة فاضل أكتر من يومين على آخر إشعار مجدول، نوقف ومحسبش حاجة!
        if (daysRemaining > 2) {
          log(
            "✅ الإشعارات مجدولة مسبقاً حتى يوم $scheduledUntil. تخطي عملية الجدولة لتوفير المعالج.",
          );
          return false; // يعني مش محتاجين نجدول
        }
      }
    }
    log(
      "⚠️ الإشعارات غير مجدولة أو قربت تنتهي. نحتاج نجدد الجدولة! (Last scheduled until: ${scheduledUntilStr ?? "None"})",
    );
    return true; // يعني محتاجين نجدول
  }
}
