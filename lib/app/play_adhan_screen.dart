import 'package:flutter/material.dart';
import 'package:hafiz_al_ahd/app/app_navigator.dart';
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
