import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/core/services/location_service.dart';
import 'package:hafiz_al_ahd/features/home/data/datasources/arabic_cities_data_source.dart';
import 'package:hafiz_al_ahd/features/home/data/datasources/location_local_data_source.dart';
import 'package:hafiz_al_ahd/features/home/data/datasources/prayer_times_local_data_source.dart';
import 'package:hafiz_al_ahd/features/home/data/repositories/location_repository_impl.dart';
import 'package:hafiz_al_ahd/features/home/data/repositories/prayer_times_repo_impl.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/fetch_prayer_times_orchestrator_usecase.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/get_cached_location_usecase.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/get_prayer_times_use_case.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/save_location_usecase.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_states.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/repos/base_notification_repository.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/cancel_all_notfication_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/check_if_scheduling_needed_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/check_location_change_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/schedule_prayer_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/schedule_weekly_prayers_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/show_sticky_notification_usecase.dart';
import 'package:hafiz_al_ahd/features/settings/domain/usecases/get_iqama_delays_usecase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;

class _StubGeolocator extends GeolocatorPlatform {
  Position positionToReturn;
  Object? errorToThrow;
  Position? lastKnownToReturn;
  LocationSettings? capturedSettings;
  bool? capturedForceLocationManager;

  _StubGeolocator({required this.positionToReturn});

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    capturedSettings = locationSettings;
    if (errorToThrow != null) {
      throw errorToThrow!;
    }
    return positionToReturn;
  }

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    capturedForceLocationManager = forceLocationManager;
    return lastKnownToReturn;
  }
}

class _ControllableGeocoding extends GeocodingPlatform {
  Future<List<Placemark>> Function(double lat, double lng) onPlacemark;

  _ControllableGeocoding(this.onPlacemark);

  @override
  Future<void> setLocaleIdentifier(String localeIdentifier) async {}

  @override
  Future<List<Placemark>> placemarkFromCoordinates(
    double latitude,
    double longitude,
  ) =>
      onPlacemark(latitude, longitude);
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

Position _pos(double lat, double lng) => Position(
      longitude: lng,
      latitude: lat,
      timestamp: DateTime(2027, 1, 1, 12, 0),
      accuracy: 8,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );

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
  });

  setUp(() {
    originalGeolocator = GeolocatorPlatform.instance;
    originalGeocoding = GeocodingPlatform.instance;
    GetIqamaDelaysUseCase.invalidateSharedCache();
    ArabicCitiesDataSource.clearCacheForTesting();
  });

  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    GeolocatorPlatform.instance = originalGeolocator;
    if (originalGeocoding != null) {
      GeocodingPlatform.instance = originalGeocoding!;
    }
    GetIqamaDelaysUseCase.invalidateSharedCache();
    await sl.reset();
  });

  group('T3.2B — 2D KD-Tree Nearest-City & Decoupled Offline GPS Loading', () {
    test(
      'KD-Tree accuracy: matches brute-force Haversine nearest city across Cairo, Riyadh, Sanaa, London, and others while pruning nodes',
      () async {
        final ds = ArabicCitiesDataSource();
        final countries = await ds.loadCountries();
        final allCities = countries.expand((c) => c.cities).toList();
        expect(allCities.length, greaterThan(100));

        final probes = <({String label, double lat, double lng, String expectedCode})>[
          (label: 'Near Cairo', lat: 30.0626, lng: 31.2497, expectedCode: 'EG'),
          (label: 'Near Riyadh', lat: 24.7743, lng: 46.7386, expectedCode: 'SA'),
          (label: 'Near Sanaa', lat: 15.3547, lng: 44.2067, expectedCode: 'YE'),
          (label: 'Near London', lat: 51.5098, lng: -0.1180, expectedCode: 'GB'),
          (label: 'Near Casablanca', lat: 33.5899, lng: -7.6039, expectedCode: 'MA'),
          (label: 'Near Algiers', lat: 36.7372, lng: 3.0865, expectedCode: 'DZ'),
          (label: 'Near Khartoum', lat: 15.5120, lng: 32.5680, expectedCode: 'SD'),
          (label: 'Between Cairo & Zagazig', lat: 30.35, lng: 31.38, expectedCode: 'EG'),
          (label: 'Between Mecca & Jeddah', lat: 21.43, lng: 39.50, expectedCode: 'SA'),
          (label: 'Near Kuala Lumpur', lat: 3.15, lng: 101.70, expectedCode: 'MY'),
        ];

        for (final p in probes) {
          OfflineCity bruteForceCity = allCities.first;
          double bruteForceDist = double.infinity;
          for (final c in allCities) {
            final d = ArabicCitiesDataSource.haversineDistanceKm(
              p.lat,
              p.lng,
              c.lat,
              c.lng,
            );
            if (d < bruteForceDist) {
              bruteForceDist = d;
              bruteForceCity = c;
            }
          }

          final kdMatch = await ds.findNearestCity(p.lat, p.lng);
          expect(kdMatch, isNotNull, reason: 'Expected match for ${p.label}');
          expect(
            kdMatch!.city,
            bruteForceCity.name,
            reason: 'KD-Tree mismatch on ${p.label}',
          );
          expect(kdMatch.countryCode, p.expectedCode);
          expect(kdMatch.distanceKm, closeTo(bruteForceDist, 1e-6));
          expect(
            ds.lastSearchVisitedNodesForTesting,
            lessThan(allCities.length),
            reason: 'KD-Tree must prune search space on ${p.label}',
          );
        }
      },
    );

    test(
      '300 km threshold: ocean / remote coordinates return null and cubit falls back to موقعي الحالي offline',
      () async {
        final ds = ArabicCitiesDataSource();
        expect(await ds.findNearestCity(0.0, -30.0), isNull);
        expect(await ds.findNearestCity(-45.0, 90.0), isNull);

        final now = DateTime.now();
        SharedPreferences.setMockInitialValues({
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date':
              now.add(const Duration(days: 4)).toIso8601String(),
        });
        final prefs = await SharedPreferences.getInstance();

        GeolocatorPlatform.instance = _StubGeolocator(
          positionToReturn: _pos(0.0, -30.0),
        );
        GeocodingPlatform.instance = _ControllableGeocoding(
          (_, _) async => throw const SocketException('Offline ocean'),
        );

        final cubit = await _createCubit(prefs);
        await cubit.fetchPrayerTimesByLocation(forceRefresh: true);

        expect(cubit.state, isA<PrayerTimesLoaded>());
        final loaded = cubit.state as PrayerTimesLoaded;
        expect(loaded.city, 'موقعي الحالي');

        await cubit.close();
      },
    );

    test(
      'LocationService.getLocationDetails enforces 3s timeout on stalled reverse geocoding',
      () async {
        final stallCompleter = Completer<List<Placemark>>();
        GeocodingPlatform.instance = _ControllableGeocoding(
          (_, _) => stallCompleter.future,
        );

        final sw = Stopwatch()..start();
        final entity = await LocationService.getLocationDetails(
          _pos(30.0444, 31.2357),
        );
        sw.stop();

        expect(sw.elapsedMilliseconds, lessThan(4500));
        expect(entity.city, 'غير معروف');
        expect(entity.country, 'EG');
      },
    );

    test(
      'Decoupled offline GPS loading: cubit emits PrayerTimesLoaded immediately (<1s) with KD-Tree city even when geocoding stalls 5s+',
      () async {
        final now = DateTime.now();
        SharedPreferences.setMockInitialValues({
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date':
              now.add(const Duration(days: 4)).toIso8601String(),
        });
        final prefs = await SharedPreferences.getInstance();

        GeolocatorPlatform.instance = _StubGeolocator(
          positionToReturn: _pos(15.3694, 44.1910), // Sanaa, Yemen
        );
        // Stall reverse geocoding via an uncompleted Future (simulates >5s hang)
        final stalledGeocoding = Completer<List<Placemark>>();
        GeocodingPlatform.instance = _ControllableGeocoding(
          (_, _) => stalledGeocoding.future,
        );

        final cubit = await _createCubit(prefs);
        final sw = Stopwatch()..start();
        await cubit.fetchPrayerTimesByLocation(forceRefresh: true);
        sw.stop();

        expect(
          sw.elapsedMilliseconds,
          lessThan(1000),
          reason: 'GPS prayer loading must NOT wait for reverse geocoding.',
        );
        expect(cubit.state, isA<PrayerTimesLoaded>());
        final loaded = cubit.state as PrayerTimesLoaded;
        expect(loaded.city, 'صنعاء');

        final cached =
            jsonDecode(prefs.getString('CACHED_LOCATION')!)
                as Map<String, dynamic>;
        expect(cached['country'], 'YE');
        expect(cached['timezone'], 'Asia/Aden');
        expect(cached['isManual'], isFalse);
        expect(cached['lastSync'], isNotNull);

        await cubit.close();
      },
    );

    test(
      'Background enrichment updates cached city and UI state cleanly without wiping lastSync or timezone',
      () async {
        final now = DateTime.now();
        SharedPreferences.setMockInitialValues({
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date':
              now.add(const Duration(days: 4)).toIso8601String(),
        });
        final prefs = await SharedPreferences.getInstance();

        GeolocatorPlatform.instance = _StubGeolocator(
          positionToReturn: _pos(30.0626, 31.2497), // Near Cairo
        );
        final geocodingCompleter = Completer<List<Placemark>>();
        GeocodingPlatform.instance = _ControllableGeocoding(
          (_, _) => geocodingCompleter.future,
        );

        final cubit = await _createCubit(prefs);
        await cubit.fetchPrayerTimesByLocation(forceRefresh: true);

        expect(cubit.state, isA<PrayerTimesLoaded>());
        expect((cubit.state as PrayerTimesLoaded).city, 'القاهرة');

        final initialCached =
            jsonDecode(prefs.getString('CACHED_LOCATION')!)
                as Map<String, dynamic>;
        final String initialLastSync = initialCached['lastSync'] as String;
        final String initialTimezone = initialCached['timezone'] as String;
        expect(initialTimezone, 'Africa/Cairo');

        // Complete delayed online reverse geocoding
        geocodingCompleter.complete(const [
          Placemark(
            subAdministrativeArea: 'حي المعادي',
            administrativeArea: 'القاهرة',
            country: 'مصر',
            isoCountryCode: 'EG',
          ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect(cubit.state, isA<PrayerTimesLoaded>());
        expect(
          (cubit.state as PrayerTimesLoaded).city,
          'حي المعادي , مصر',
        );

        final enrichedCached =
            jsonDecode(prefs.getString('CACHED_LOCATION')!)
                as Map<String, dynamic>;
        expect(enrichedCached['city'], 'حي المعادي , مصر');
        expect(enrichedCached['lastSync'], initialLastSync);
        expect(enrichedCached['timezone'], 'Africa/Cairo');
        expect(enrichedCached['isManual'], isFalse);

        await cubit.close();
      },
    );

    test(
      'Background enrichment never overwrites a newer manual city selection',
      () async {
        final now = DateTime.now();
        SharedPreferences.setMockInitialValues({
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date':
              now.add(const Duration(days: 4)).toIso8601String(),
        });
        final prefs = await SharedPreferences.getInstance();

        GeolocatorPlatform.instance = _StubGeolocator(
          positionToReturn: _pos(30.0626, 31.2497),
        );
        final delayedGeocode = Completer<List<Placemark>>();
        GeocodingPlatform.instance = _ControllableGeocoding(
          (_, _) => delayedGeocode.future,
        );

        final cubit = await _createCubit(prefs);
        await cubit.fetchPrayerTimesByLocation(forceRefresh: true);
        expect((cubit.state as PrayerTimesLoaded).city, 'القاهرة');

        // User switches to Jeddah manually before background geocoding returns
        cubit.setManualTimezoneHint('Asia/Riyadh');
        await cubit.fetchPrayerTimesManually(21.4858, 39.1925, 'جدة', 'SA');
        expect((cubit.state as PrayerTimesLoaded).city, 'جدة');

        delayedGeocode.complete(const [
          Placemark(
            subAdministrativeArea: 'حي المعادي',
            country: 'مصر',
            isoCountryCode: 'EG',
          ),
        ]);
        await Future<void>.delayed(const Duration(milliseconds: 50));

        expect((cubit.state as PrayerTimesLoaded).city, 'جدة');
        final cached =
            jsonDecode(prefs.getString('CACHED_LOCATION')!)
                as Map<String, dynamic>;
        expect(cached['city'], 'جدة');
        expect(cached['isManual'], isTrue);

        await cubit.close();
      },
    );

    test(
      'LocationService uses Android high-accuracy LocationManager (0ms interval, 6s timeout) and rejects stale >2m lastKnown fallback',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        final spy = _StubGeolocator(positionToReturn: _pos(30.0444, 31.2357));
        GeolocatorPlatform.instance = spy;

        // 1. Success path inspects exact AndroidSettings
        final pos = await LocationService.getCurrentPositionOnly();
        expect(pos.latitude, 30.0444);
        final settings = spy.capturedSettings as AndroidSettings;
        expect(settings.accuracy, LocationAccuracy.high);
        expect(settings.forceLocationManager, isTrue);
        expect(settings.intervalDuration, Duration.zero);
        expect(settings.distanceFilter, 0);
        expect(settings.timeLimit, const Duration(seconds: 6));

        // 2. Timeout with stale >2m lastKnown -> rejects stale fix and throws
        spy.errorToThrow = TimeoutException('GPS timeout');
        spy.lastKnownToReturn = Position(
          longitude: 31.2357,
          latitude: 30.0444,
          timestamp: DateTime.now().subtract(const Duration(minutes: 5)),
          accuracy: 8,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );
        await expectLater(
          LocationService.getCurrentPositionOnly(),
          throwsA(isA<TimeoutException>()),
        );
        expect(spy.capturedForceLocationManager, isTrue);

        // 3. Timeout with fresh <=2m lastKnown -> accepts fresh fix
        spy.lastKnownToReturn = Position(
          longitude: 39.8262,
          latitude: 21.4225,
          timestamp: DateTime.now().subtract(const Duration(seconds: 30)),
          accuracy: 8,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );
        final freshFallback = await LocationService.getCurrentPositionOnly();
        expect(freshFallback.latitude, 21.4225);
        expect(freshFallback.longitude, 39.8262);
      },
    );

    test(
      'Non-destructive refresh updates consecutive fixes without Shimmer wipe and preserves cache on timeout',
      () async {
        final now = DateTime.now();
        final originalSyncIso =
            now.subtract(const Duration(hours: 2)).toIso8601String();
        SharedPreferences.setMockInitialValues({
          'CACHED_LOCATION': jsonEncode({
            'lat': 30.0444,
            'lng': 31.2357,
            'city': 'القاهرة',
            'country': 'EG',
            'timezone': 'Africa/Cairo',
            'lastSync': originalSyncIso,
            'isManual': false,
          }),
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date':
              now.add(const Duration(days: 4)).toIso8601String(),
        });
        final prefs = await SharedPreferences.getInstance();

        final spy = _StubGeolocator(positionToReturn: _pos(21.4225, 39.8262));
        GeolocatorPlatform.instance = spy;
        GeocodingPlatform.instance = _ControllableGeocoding(
          (_, _) async => throw const SocketException('Offline'),
        );

        final cubit = await _createCubit(prefs);
        await cubit.fetchPrayerTimesByLocation(); // load Cairo from cache
        expect(cubit.state, isA<PrayerTimesLoaded>());
        expect((cubit.state as PrayerTimesLoaded).city, 'القاهرة');

        // Sequential refresh to Mecca while already loaded -> zero PrayerTimesLoading!
        final emitted = <PrayerTimesStates>[];
        final sub = cubit.stream.listen(emitted.add);
        await cubit.fetchPrayerTimesByLocation(forceRefresh: true);
        await Future<void>.delayed(Duration.zero);

        expect(emitted.any((s) => s is PrayerTimesLoading), isFalse);
        expect(cubit.state, isA<PrayerTimesLoaded>());
        expect((cubit.state as PrayerTimesLoaded).city, 'مكة المكرمة');
        final meccaCached =
            jsonDecode(prefs.getString('CACHED_LOCATION')!)
                as Map<String, dynamic>;
        final meccaSync = meccaCached['lastSync'] as String;

        // Next explicit refresh times out -> emits PrayerTimesError then keeps Mecca loaded + sync untouched
        emitted.clear();
        spy.errorToThrow = TimeoutException('Offline indoor stall');
        spy.lastKnownToReturn = null;

        await cubit.fetchPrayerTimesByLocation(forceRefresh: true);
        await Future<void>.delayed(Duration.zero);
        await sub.cancel();

        expect(emitted.any((s) => s is PrayerTimesLoading), isFalse);
        expect(emitted.any((s) => s is PrayerTimesError), isTrue);
        expect(cubit.state, isA<PrayerTimesLoaded>());
        expect((cubit.state as PrayerTimesLoaded).city, 'مكة المكرمة');
        final preservedCached =
            jsonDecode(prefs.getString('CACHED_LOCATION')!)
                as Map<String, dynamic>;
        expect(preservedCached['lastSync'], meccaSync);

        await cubit.close();
      },
    );
  });
}
