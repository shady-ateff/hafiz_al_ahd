import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hafiz_al_ahd/features/notifications/data/repos/notification_repository_impl.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/entities/calendar_alarm_id_contract.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeAndroidFlutterLocalNotificationsPlugin
    extends AndroidFlutterLocalNotificationsPlugin {
  final List<AndroidNotificationChannel> createdChannels = [];
  bool initializeCalled = false;

  @override
  Future<bool> initialize({
    required AndroidInitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
        onDidReceiveBackgroundNotificationResponse,
  }) async {
    initializeCalled = true;
    return true;
  }

  @override
  Future<void> createNotificationChannel(
    AndroidNotificationChannel notificationChannel,
  ) async {
    createdChannels.add(notificationChannel);
  }
}

class FakeFlutterLocalNotificationsPlugin
    implements FlutterLocalNotificationsPlugin {
  final List<Map<String, dynamic>> showCalls = [];
  final List<int> cancelCalls = [];
  bool throwOnCancel = false;
  final FakeAndroidFlutterLocalNotificationsPlugin androidImpl =
      FakeAndroidFlutterLocalNotificationsPlugin();

  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
        onDidReceiveBackgroundNotificationResponse,
  }) async {
    await androidImpl.initialize(
      settings: settings.android!,
      onDidReceiveNotificationResponse: onDidReceiveNotificationResponse,
      onDidReceiveBackgroundNotificationResponse:
          onDidReceiveBackgroundNotificationResponse,
    );
    return true;
  }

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
    if (throwOnCancel) {
      throw Exception('Simulated cancel failure');
    }
    cancelCalls.add(id);
  }

  @override
  T? resolvePlatformSpecificImplementation<
      T extends FlutterLocalNotificationsPlatform>() {
    if (T == AndroidFlutterLocalNotificationsPlugin) {
      return androidImpl as T;
    }
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeFlutterLocalNotificationsPlugin fakePlugin;
  late NotificationRepositoryImpl repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    fakePlugin = FakeFlutterLocalNotificationsPlugin();
    final prefs = await SharedPreferences.getInstance();
    repository = NotificationRepositoryImpl(
      plugin: fakePlugin,
      prefs: prefs,
    );
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('Sticky Countdown Notification (T1.1)', () {
    test('initialize creates silent sticky_countdown_channel_v1 channel on Android',
        () async {
      await repository.initialize();

      expect(fakePlugin.androidImpl.initializeCalled, isTrue);
      expect(fakePlugin.androidImpl.createdChannels.length, equals(1));

      final channel = fakePlugin.androidImpl.createdChannels.first;
      expect(channel.id, equals('sticky_countdown_channel_v1'));
      expect(channel.name, equals('العد التنازلي للصلاة'));
      expect(channel.description, equals('يعرض الوقت المتبقي للصلاة القادمة'));
      expect(channel.importance, equals(Importance.low));
      expect(channel.playSound, isFalse);
      expect(channel.enableVibration, isFalse);
      expect(channel.showBadge, isFalse);
    });

    test(
        'showStickyNotification uses ID 8888, chronometer countdown flags, payload sticky, and cancels legacy ID 999',
        () async {
      final targetTime = DateTime(2026, 12, 29, 15, 30);

      await repository.showStickyNotification(
        id: CalendarAlarmIdContract.reservedHomeWidgetId,
        title: 'الصلاة القادمة: العصر',
        body: 'متبقي على رفع الأذان',
        nextPrayerTime: targetTime,
      );

      expect(fakePlugin.cancelCalls, equals([999]));
      expect(fakePlugin.showCalls.length, equals(1));

      final call = fakePlugin.showCalls.first;
      expect(call['id'], equals(8888));
      expect(call['title'], equals('الصلاة القادمة: العصر'));
      expect(call['body'], equals('متبقي على رفع الأذان'));
      expect(call['payload'], equals('sticky'));

      final details = call['notificationDetails'] as NotificationDetails;
      final android = details.android;
      expect(android, isNotNull);
      expect(android!.channelId, equals('sticky_countdown_channel_v1'));
      expect(android.channelName, equals('العد التنازلي للصلاة'));
      expect(
        android.channelDescription,
        equals('يعرض الوقت المتبقي للصلاة القادمة'),
      );
      expect(android.importance, equals(Importance.low));
      expect(android.priority, equals(Priority.low));
      expect(android.ongoing, isTrue);
      expect(android.autoCancel, isFalse);
      expect(android.onlyAlertOnce, isTrue);
      expect(android.playSound, isFalse);
      expect(android.enableVibration, isFalse);
      expect(android.showWhen, isTrue);
      expect(android.when, equals(targetTime.millisecondsSinceEpoch));
      expect(android.usesChronometer, isTrue);
      expect(android.chronometerCountDown, isTrue);
      expect(android.visibility, equals(NotificationVisibility.public));
    });

    test(
        'showStickyNotification still posts ID 8888 if canceling legacy ID 999 throws',
        () async {
      fakePlugin.throwOnCancel = true;
      final targetTime = DateTime(2026, 12, 29, 18, 0);

      await repository.showStickyNotification(
        id: 8888,
        title: 'الإقامة القادمة: المغرب',
        body: 'متبقي على إقامة الصلاة',
        nextPrayerTime: targetTime,
      );

      expect(fakePlugin.showCalls.length, equals(1));
      expect(fakePlugin.showCalls.first['id'], equals(8888));
      expect(fakePlugin.showCalls.first['payload'], equals('sticky'));
    });
  });
}
