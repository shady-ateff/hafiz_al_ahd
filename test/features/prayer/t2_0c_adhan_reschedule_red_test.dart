import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hafiz_al_ahd/features/notifications/data/repos/notification_repository_impl.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/entities/calendar_alarm_id_contract.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/check_if_scheduling_needed_usecase.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeFlutterLocalNotificationsPlugin
    implements FlutterLocalNotificationsPlugin {
  final List<Map<String, dynamic>> showCalls = [];
  final List<int> cancelCalls = [];

  @override
  Future<void> show({
    required int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails,
    String? payload,
  }) async {
    showCalls.add({
      'id': id,
      'title': title,
      'body': body,
      'notificationDetails': notificationDetails,
      'payload': payload,
    });
  }

  @override
  Future<void> cancel({required int id, String? tag}) async {
    cancelCalls.add(id);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('T2.0C RED — Time-Change Invalidation & Persistent Notification Toggle', () {
    test(
      'checkIfSchedulingNeeded returns true when scheduled_until_date exceeds max 5-day horizon after +48h jump & rollback',
      () async {
        // Device clock jumped +48h -> scheduler wrote +7d horizon -> clock returned to real time
        // (same UTC offset, so offset check does not trigger; days 0..1 alarms were consumed).
        final now = DateTime.now();
        SharedPreferences.setMockInitialValues({
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date': now.add(const Duration(days: 7)).toIso8601String(),
        });
        final prefs = await SharedPreferences.getInstance();
        final useCase = CheckIfSchedulingNeededUseCase(pref: prefs);

        expect(
          useCase.execute(),
          isTrue,
          reason:
              'A horizon > 5 days beyond current wall-clock indicates a prior forward clock jump; must force reschedule.',
        );
      },
    );

    test(
      'checkIfSchedulingNeeded returns true when adhan_needs_reschedule flag is set by time-change receiver',
      () async {
        final now = DateTime.now();
        SharedPreferences.setMockInitialValues({
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date': now.add(const Duration(days: 4)).toIso8601String(),
          'adhan_needs_reschedule': true,
        });
        final prefs = await SharedPreferences.getInstance();
        final useCase = CheckIfSchedulingNeededUseCase(pref: prefs);

        expect(
          useCase.execute(),
          isTrue,
          reason:
              'When native TIME_SET / TIMEZONE_CHANGED marks adhan_needs_reschedule=true, scheduling must run immediately.',
        );
      },
    );

    test(
      'showStickyNotification skips posting 8888 and cancels it when sticky_notification_enabled is false',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        SharedPreferences.setMockInitialValues({
          'sticky_notification_enabled': false,
        });
        final prefs = await SharedPreferences.getInstance();
        final fakePlugin = _FakeFlutterLocalNotificationsPlugin();
        final repo = NotificationRepositoryImpl(
          plugin: fakePlugin,
          prefs: prefs,
        );

        await repo.showStickyNotification(
          id: CalendarAlarmIdContract.reservedForegroundServiceId,
          title: 'الصلاة القادمة: العصر',
          body: 'متبقي على رفع الأذان',
          nextPrayerTime: DateTime.now().add(const Duration(hours: 2)),
        );

        expect(
          fakePlugin.showCalls,
          isEmpty,
          reason:
              'Ongoing notification 8888 must not be posted when sticky_notification_enabled is false.',
        );
        expect(fakePlugin.cancelCalls, contains(8888));
      },
    );
  });
}
