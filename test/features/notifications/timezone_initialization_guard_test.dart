import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hafiz_al_ahd/features/notifications/data/repos/notification_repository_impl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

class _FakeFlutterLocalNotificationsPlugin
    implements FlutterLocalNotificationsPlugin {
  @override
  Future<bool?> initialize({
    required InitializationSettings settings,
    DidReceiveNotificationResponseCallback? onDidReceiveNotificationResponse,
    DidReceiveBackgroundNotificationResponseCallback?
        onDidReceiveBackgroundNotificationResponse,
  }) async {
    return true;
  }

  @override
  T? resolvePlatformSpecificImplementation<
      T extends FlutterLocalNotificationsPlatform>() {
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late NotificationRepositoryImpl repository;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final prefs = await SharedPreferences.getInstance();
    repository = NotificationRepositoryImpl(
      plugin: _FakeFlutterLocalNotificationsPlugin(),
      prefs: prefs,
    );
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('Timezone initialization guard (T1.3)', () {
    test('initializes timezone database when locations map is empty', () async {
      tz.timeZoneDatabase.clear();
      expect(tz.timeZoneDatabase.locations, isEmpty);

      await repository.initialize();

      expect(tz.timeZoneDatabase.locations, isNotEmpty);
      expect(tz.getLocation('Asia/Riyadh'), isNotNull);
    });

    test('preserves existing tz.local when database is already initialized',
        () async {
      if (tz.timeZoneDatabase.locations.isEmpty) {
        tz.initializeTimeZones();
      }
      final riyadh = tz.getLocation('Asia/Riyadh');
      tz.setLocalLocation(riyadh);
      expect(tz.local.name, equals('Asia/Riyadh'));

      await repository.initialize();

      expect(tz.local.name, equals('Asia/Riyadh'));
    });
  });
}
