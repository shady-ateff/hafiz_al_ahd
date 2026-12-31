import 'package:flutter/material.dart';
import 'package:hafiz_al_ahd/app/app_navigator.dart';
import 'package:hafiz_al_ahd/features/main/presentation/screens/main_screen.dart';
import 'package:hafiz_al_ahd/features/notifications/data/repos/notification_repository_impl.dart';
import 'package:hafiz_al_ahd/features/notifications/presentation/screens/adhan_screen.dart';


bool _isAdhanScreenActive = false; // 👈 علم لمنع فتح الشاشة مرتين

void openAdhanScreen({required String payload, int? notificationId, String? prayerName}) {
  if (_isAdhanScreenActive) return;
  _isAdhanScreenActive = true;
  
  navigatorKey.currentState?.push(
    MaterialPageRoute(
      builder: (_) => AdhanScreen(
        payload: payload,
        notificationId: notificationId,
        prayerName: prayerName,
      ),
    ),
  ).then((_) {
    // لما الشاشة تقفل، نرجع العلم لـ false
    _isAdhanScreenActive = false;
  });
}
bool _isNotificationRouterInitialized = false;

void initNotificationRouter() {
  if (_isNotificationRouterInitialized) return;
  _isNotificationRouterInitialized = true;
  selectNotificationStream.stream.listen(handleNotificationPayload);
}

void handleNotificationPayload(String? payload) {
  if (payload == null || payload == 'sticky') {
    return;
  }

  if (payload.startsWith('adhan_')) {
    openAdhanScreen(payload: payload);
  } else if (payload.startsWith('azkar_')) {
    String? category;
    if (payload == 'azkar_morning') {
      category = 'أذكار الصباح';
    } else if (payload == 'azkar_evening') {
      category = 'أذكار المساء';
    } else if (payload == 'azkar_after_prayer') {
      category = 'أذكار بعد الصلاة';
    }

    navigatorKey.currentState?.pushAndRemoveUntil(
      MaterialPageRoute(
        builder: (context) =>
            MainScreen(initialTab: 2, initialAzkarCategory: category),
      ),
      (route) => false,
    );
  }
}