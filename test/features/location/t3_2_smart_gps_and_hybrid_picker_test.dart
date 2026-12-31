import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/features/home/data/datasources/arabic_cities_data_source.dart';
import 'package:hafiz_al_ahd/features/home/data/datasources/location_local_data_source.dart';
import 'package:hafiz_al_ahd/features/home/data/datasources/prayer_times_local_data_source.dart';
import 'package:hafiz_al_ahd/features/home/data/models/location_model.dart';
import 'package:hafiz_al_ahd/features/home/data/repositories/location_repository_impl.dart';
import 'package:hafiz_al_ahd/features/home/data/repositories/prayer_times_repo_impl.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/fetch_prayer_times_orchestrator_usecase.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/get_cached_location_usecase.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/get_prayer_times_use_case.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/save_location_usecase.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_states.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/location_action_dialogs.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/repos/base_notification_repository.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/cancel_all_notfication_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/check_if_scheduling_needed_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/check_location_change_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/schedule_prayer_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/schedule_weekly_prayers_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/show_sticky_notification_usecase.dart';
import 'package:hafiz_al_ahd/features/settings/domain/usecases/get_iqama_delays_usecase.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

class _TestGeolocator extends GeolocatorPlatform {
  bool serviceEnabled;
  LocationPermission permission;
  Position positionToReturn;

  int requestPermissionCalls = 0;
  int openAppSettingsCalls = 0;
  int openLocationSettingsCalls = 0;
  int getCurrentPositionCalls = 0;

  _TestGeolocator({
    required this.serviceEnabled,
    required this.permission,
    required this.positionToReturn,
  });

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requestPermissionCalls++;
    return permission;
  }

  @override
  Future<bool> openAppSettings() async {
    openAppSettingsCalls++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    openLocationSettingsCalls++;
    return true;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    getCurrentPositionCalls++;
    return positionToReturn;
  }
}

class _TestGeocoding extends GeocodingPlatform {
  @override
  Future<void> setLocaleIdentifier(String localeIdentifier) async {}

  @override
  Future<List<Placemark>> placemarkFromCoordinates(
    double latitude,
    double longitude,
  ) async {
    return const [
      Placemark(
        locality: 'الرياض',
        administrativeArea: 'منطقة الرياض',
        country: 'السعودية',
        isoCountryCode: 'SA',
      ),
    ];
  }
}

class _FakeNotificationRepo implements BaseNotificationRepository {
  @override
  Future<void> showStickyNotification({
    required int id,
    required String title,
    required String body,
    required DateTime nextPrayerTime,
  }) async {}

  @override
  Future<void> cancelAllNotifications() async {}

  @override
  Future<void> cancelAllAlarms() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeWeeklyScheduler implements ScheduleWeeklyPrayersUseCase {
  @override
  Future<void> execute(
    double lat,
    double lng,
    String city, [
    String? country,
  ]) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Position _pos(double lat, double lng) {
  return Position(
    longitude: lng,
    latitude: lat,
    timestamp: DateTime(2026, 12, 31, 12, 0),
    accuracy: 10,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

Future<PrayerTimesCubit> _createCubit(SharedPreferences prefs) async {
  await sl.reset();
  sl.registerSingleton<SharedPreferences>(prefs);
  sl.registerLazySingleton<GetIqamaDelaysUseCase>(
    () => GetIqamaDelaysUseCase(),
  );

  final locationDs = LocationLocalDataSourceImpl(sharedPreferences: prefs);
  final locationRepo = LocationRepositoryImpl(localDataSource: locationDs);
  final saveLocation = SaveLocationUseCase(locationRepo);
  final getCachedLocation = GetCachedLocationUseCase(locationRepo);

  final prayerRepo = PrayerTimesRepoImpl(PrayerTimesLocalDataSource());
  final getPrayerTimes = GetPrayerTimesUseCase(prayerRepo, pref: prefs);

  final fakeNotif = _FakeNotificationRepo();
  final orchestrator = FetchPrayerTimesOrchestrator(
    getPrayerTimesUseCase: getPrayerTimes,
    saveLocationUseCase: saveLocation,
  );

  return PrayerTimesCubit(
    getPrayerTimesUseCase: getPrayerTimes,
    saveLocationUseCase: saveLocation,
    getCachedLocationUseCase: getCachedLocation,
    showStickyNotificationUseCase: ShowStickyNotificationUseCase(fakeNotif),
    checkLocationChangeUseCase: CheckLocationChangeUseCase(
      getCachedLocationUseCase: getCachedLocation,
    ),
    checkIfSchedulingNeededUseCase: CheckIfSchedulingNeededUseCase(pref: prefs),
    scheduleWeeklyPrayersUseCase: _FakeWeeklyScheduler(),
    schedulePrayerUseCase: SchedulePrayerUseCase(fakeNotif),
    cancelAllNotificationsUseCase: CancelAllNotificationsUseCase(fakeNotif),
    fetchOrchestrator: orchestrator,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GeolocatorPlatform originalGeolocator;
  late GeocodingPlatform? originalGeocoding;

  setUpAll(() {
    tz_data.initializeTimeZones();
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    originalGeolocator = GeolocatorPlatform.instance;
    originalGeocoding = GeocodingPlatform.instance;
    GetIqamaDelaysUseCase.invalidateSharedCache();
    ArabicCitiesDataSource.clearCacheForTesting();
  });

  tearDown(() async {
    GeolocatorPlatform.instance = originalGeolocator;
    if (originalGeocoding != null) {
      GeocodingPlatform.instance = originalGeocoding!;
    }
    GetIqamaDelaysUseCase.invalidateSharedCache();
    await sl.reset();
  });

  group('T3.2 GREEN — Smart GPS Flow, Legacy Cache & Open-Meteo Hybrid Search', () {
    test('Legacy CACHED_LOCATION JSON deserializes safely without lastSync/timezone/isManual', () {
      final model = LocationModel.fromJson({
        'lat': 30.0444,
        'lng': 31.2357,
        'city': 'القاهرة',
        'country': 'EG',
      });
      expect(model.latitude, 30.0444);
      expect(model.longitude, 31.2357);
      expect(model.city, 'القاهرة');
      expect(model.country, 'EG');
      expect(model.lastSync, isNull);
      expect(model.timezone, isNull);
      expect(model.isManual, isFalse);
    });

    test('First launch with empty cache emits PrayerTimesFirstLaunchChoiceRequired with 0 GPS calls', () async {
      final now = DateTime.now();
      SharedPreferences.setMockInitialValues({
        'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
      });
      final prefs = await SharedPreferences.getInstance();
      final spy = _TestGeolocator(
        serviceEnabled: false,
        permission: LocationPermission.denied,
        positionToReturn: _pos(30.0444, 31.2357),
      );
      GeolocatorPlatform.instance = spy;

      final cubit = await _createCubit(prefs);
      await cubit.fetchPrayerTimesByLocation();

      expect(cubit.state, isA<PrayerTimesFirstLaunchChoiceRequired>());
      expect(spy.requestPermissionCalls, 0);
      expect(spy.openAppSettingsCalls, 0);
      expect(spy.getCurrentPositionCalls, 0);

      await cubit.close();
    });

    test('Manual cache (isManual=true) never runs background GPS even when lastSync >= 24h', () async {
      final now = DateTime.now();
      SharedPreferences.setMockInitialValues({
        'CACHED_LOCATION': jsonEncode({
          'lat': 21.4225,
          'lng': 39.8262,
          'city': 'مكة المكرمة',
          'country': 'SA',
          'lastSync': now.subtract(const Duration(days: 5)).toIso8601String(),
          'timezone': 'Asia/Riyadh',
          'isManual': true,
        }),
        'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
        'scheduled_until_date': now.add(const Duration(days: 4)).toIso8601String(),
      });
      final prefs = await SharedPreferences.getInstance();
      final spy = _TestGeolocator(
        serviceEnabled: true,
        permission: LocationPermission.whileInUse,
        positionToReturn: _pos(30.0444, 31.2357),
      );
      GeolocatorPlatform.instance = spy;

      final cubit = await _createCubit(prefs);
      await cubit.fetchPrayerTimesByLocation();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(cubit.state, isA<PrayerTimesLoaded>());
      expect(spy.getCurrentPositionCalls, 0);
      expect(spy.requestPermissionCalls, 0);

      await cubit.close();
    });

    test('Stale non-manual cache refreshes silently when GPS+permission are ready, without prompting', () async {
      final now = DateTime.now();
      SharedPreferences.setMockInitialValues({
        'CACHED_LOCATION': jsonEncode({
          'lat': 30.0444,
          'lng': 31.2357,
          'city': 'القاهرة , مصر',
          'country': 'EG',
          'lastSync': now.subtract(const Duration(hours: 30)).toIso8601String(),
          'isManual': false,
        }),
        'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
        'scheduled_until_date': now.add(const Duration(days: 4)).toIso8601String(),
      });
      final prefs = await SharedPreferences.getInstance();
      final spy = _TestGeolocator(
        serviceEnabled: true,
        permission: LocationPermission.whileInUse,
        positionToReturn: _pos(24.7136, 46.6753),
      );
      GeolocatorPlatform.instance = spy;
      GeocodingPlatform.instance = _TestGeocoding();

      final cubit = await _createCubit(prefs);
      await cubit.fetchPrayerTimesByLocation();
      await Future<void>.delayed(const Duration(milliseconds: 50));

      expect(spy.requestPermissionCalls, 0);
      expect(spy.openAppSettingsCalls, 0);
      expect(spy.getCurrentPositionCalls, 1);
      expect(cubit.state, isA<PrayerTimesLoaded>());
      expect((cubit.state as PrayerTimesLoaded).city, contains('الرياض'));

      await cubit.close();
    });

    test('Explicit forceRefresh with GPS OFF emits PrayerTimesGpsActionRequired(serviceDisabled) then restores cached Prayers', () async {
      final now = DateTime.now();
      SharedPreferences.setMockInitialValues({
        'CACHED_LOCATION': jsonEncode({
          'lat': 30.0444,
          'lng': 31.2357,
          'city': 'القاهرة',
          'country': 'EG',
          'lastSync': now.toIso8601String(),
        }),
        'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
        'scheduled_until_date': now.add(const Duration(days: 4)).toIso8601String(),
      });
      final prefs = await SharedPreferences.getInstance();
      final spy = _TestGeolocator(
        serviceEnabled: false,
        permission: LocationPermission.whileInUse,
        positionToReturn: _pos(30.0444, 31.2357),
      );
      GeolocatorPlatform.instance = spy;

      final cubit = await _createCubit(prefs);
      final emitted = <PrayerTimesStates>[];
      final sub = cubit.stream.listen(emitted.add);

      await cubit.fetchPrayerTimesByLocation(forceRefresh: true);
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(
        emitted.any(
          (s) =>
              s is PrayerTimesGpsActionRequired &&
              s.reason == GpsIssueReason.serviceDisabled &&
              s.hasCachedLocation,
        ),
        isTrue,
      );
      expect(spy.requestPermissionCalls, 0);
      expect(cubit.state, isA<PrayerTimesLoaded>());

      await cubit.close();
    });

    test('ArabicCitiesDataSource parses Open-Meteo response and fails silently offline', () async {
      final ds = ArabicCitiesDataSource();

      final mockOnline = MockClient((request) async {
        expect(request.url.host, 'geocoding-api.open-meteo.com');
        expect(request.url.queryParameters['name'], 'Tokyo');
        return http.Response(
          jsonEncode({
            'results': [
              {
                'name': 'طوكيو',
                'country_code': 'JP',
                'country': 'اليابان',
                'admin1': 'طوكيو',
                'latitude': 35.6895,
                'longitude': 139.6917,
                'timezone': 'Asia/Tokyo',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final results = await ds.searchOnlineOpenMeteo('Tokyo', client: mockOnline);
      expect(results, hasLength(1));
      expect(results.single.name, 'طوكيو');
      expect(results.single.timezone, 'Asia/Tokyo');
      expect(results.single.isOnlineResult, isTrue);

      final mockOffline = MockClient((_) async {
        throw const SocketException('No Internet');
      });
      final offlineResults =
          await ds.searchOnlineOpenMeteo('Tokyo', client: mockOffline);
      expect(offlineResults, isEmpty);
    });

    testWidgets('showGpsActionRequiredDialog shows clear Arabic copy and cancel button only when cached', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showGpsActionRequiredDialog(
                  context,
                  reason: GpsIssueReason.serviceDisabled,
                  hasCachedLocation: true,
                  onChooseManual: () {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('خدمة الموقع (GPS) مغلقة'), findsOneWidget);
      expect(find.text('تفعيل GPS'), findsOneWidget);
      expect(find.text('اختيار المدينة يدويًا'), findsOneWidget);
      expect(find.text('إلغاء'), findsOneWidget);
    });
  });
}
