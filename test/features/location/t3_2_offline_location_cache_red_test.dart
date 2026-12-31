import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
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
import 'package:hafiz_al_ahd/features/home/presentation/widgets/manual_location_dialog.dart';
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
import 'package:timezone/timezone.dart' as tz;

class _SpyGeolocatorPlatform extends GeolocatorPlatform {
  bool serviceEnabled;
  LocationPermission permission;
  Position positionToReturn;

  int isLocationServiceEnabledCalls = 0;
  int checkPermissionCalls = 0;
  int requestPermissionCalls = 0;
  int openAppSettingsCalls = 0;
  int getCurrentPositionCalls = 0;

  _SpyGeolocatorPlatform({
    required this.serviceEnabled,
    required this.permission,
    required this.positionToReturn,
  });

  int get totalGpsCalls =>
      isLocationServiceEnabledCalls +
      checkPermissionCalls +
      requestPermissionCalls +
      openAppSettingsCalls +
      getCurrentPositionCalls;

  int get permissionPromptCalls => requestPermissionCalls + openAppSettingsCalls;

  @override
  Future<bool> isLocationServiceEnabled() async {
    isLocationServiceEnabledCalls++;
    return serviceEnabled;
  }

  @override
  Future<LocationPermission> checkPermission() async {
    checkPermissionCalls++;
    return permission;
  }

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
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    getCurrentPositionCalls++;
    if (!serviceEnabled) {
      throw const LocationServiceDisabledException();
    }
    return positionToReturn;
  }
}

class _SpyGeocodingPlatform extends GeocodingPlatform {
  bool failOffline;
  List<Placemark> placemarksToReturn;
  int locationFromAddressCalls = 0;
  int placemarkFromCoordinatesCalls = 0;
  int setLocaleIdentifierCalls = 0;

  _SpyGeocodingPlatform({
    this.failOffline = true,
    this.placemarksToReturn = const [],
  });

  int get totalCalls =>
      locationFromAddressCalls + placemarkFromCoordinatesCalls;

  @override
  Future<void> setLocaleIdentifier(String localeIdentifier) async {
    setLocaleIdentifierCalls++;
  }

  @override
  Future<List<Location>> locationFromAddress(String address) async {
    locationFromAddressCalls++;
    if (failOffline) {
      throw const SocketException('Offline: no network for geocoding');
    }
    return const [];
  }

  @override
  Future<List<Placemark>> placemarkFromCoordinates(
    double latitude,
    double longitude,
  ) async {
    placemarkFromCoordinatesCalls++;
    if (failOffline) {
      throw const SocketException('Offline: no network for reverse geocoding');
    }
    return placemarksToReturn;
  }
}

class _FakeNotificationRepository implements BaseNotificationRepository {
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

class _StubScheduleWeeklyPrayersUseCase
    implements ScheduleWeeklyPrayersUseCase {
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

class _RecordingManualPrayerTimesCubit extends Cubit<PrayerTimesStates>
    implements PrayerTimesCubit {
  _RecordingManualPrayerTimesCubit() : super(PrayerTimesInitial());

  final List<Map<String, dynamic>> manualCalls = [];

  @override
  Future<void> fetchPrayerTimesManually(
    double lat,
    double lng,
    String city, [
    String? country,
  ]) async {
    manualCalls.add({
      'lat': lat,
      'lng': lng,
      'city': city,
      'country': country,
    });
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

Position _position(double lat, double lng) {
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

Future<PrayerTimesCubit> _buildRealPrayerTimesCubit(
  SharedPreferences prefs,
) async {
  await sl.reset();
  sl.registerSingleton<SharedPreferences>(prefs);
  sl.registerLazySingleton<GetIqamaDelaysUseCase>(() => GetIqamaDelaysUseCase());

  final locationDs = LocationLocalDataSourceImpl(sharedPreferences: prefs);
  final locationRepo = LocationRepositoryImpl(localDataSource: locationDs);
  final saveLocationUseCase = SaveLocationUseCase(locationRepo);
  final getCachedLocationUseCase = GetCachedLocationUseCase(locationRepo);

  final prayerDs = PrayerTimesLocalDataSource();
  final prayerRepo = PrayerTimesRepoImpl(prayerDs);
  final getPrayerTimesUseCase = GetPrayerTimesUseCase(prayerRepo, pref: prefs);

  final fakeNotifRepo = _FakeNotificationRepository();
  final orchestrator = FetchPrayerTimesOrchestrator(
    getPrayerTimesUseCase: getPrayerTimesUseCase,
    saveLocationUseCase: saveLocationUseCase,
  );

  return PrayerTimesCubit(
    getPrayerTimesUseCase: getPrayerTimesUseCase,
    saveLocationUseCase: saveLocationUseCase,
    getCachedLocationUseCase: getCachedLocationUseCase,
    showStickyNotificationUseCase: ShowStickyNotificationUseCase(fakeNotifRepo),
    checkLocationChangeUseCase: CheckLocationChangeUseCase(
      getCachedLocationUseCase: getCachedLocationUseCase,
    ),
    checkIfSchedulingNeededUseCase: CheckIfSchedulingNeededUseCase(pref: prefs),
    scheduleWeeklyPrayersUseCase: _StubScheduleWeeklyPrayersUseCase(),
    schedulePrayerUseCase: SchedulePrayerUseCase(fakeNotifRepo),
    cancelAllNotificationsUseCase: CancelAllNotificationsUseCase(fakeNotifRepo),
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
  });

  tearDown(() async {
    GeolocatorPlatform.instance = originalGeolocator;
    if (originalGeocoding != null) {
      GeocodingPlatform.instance = originalGeocoding!;
    }
    GetIqamaDelaysUseCase.invalidateSharedCache();
    await sl.reset();
  });

  group('T3.2 RED — Cache-First Location & 100% Offline Arabic Cities Picker', () {
    test(
      '1. Cache-First with GPS OFF: fresh cached location (< 24h) loads prayer times with 0 GPS calls and 0 permission prompts',
      () async {
        final now = DateTime.now();
        SharedPreferences.setMockInitialValues({
          'CACHED_LOCATION': jsonEncode({
            'lat': 30.0444,
            'lng': 31.2357,
            'city': 'القاهرة , مصر',
            'country': 'EG',
            'lastSync': now.subtract(const Duration(hours: 2)).toIso8601String(),
          }),
          'last_location_sync_ms':
              now.subtract(const Duration(hours: 2)).millisecondsSinceEpoch,
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date':
              now.add(const Duration(days: 4)).toIso8601String(),
        });
        final prefs = await SharedPreferences.getInstance();

        final geolocatorSpy = _SpyGeolocatorPlatform(
          serviceEnabled: false,
          permission: LocationPermission.denied,
          positionToReturn: _position(30.0444, 31.2357),
        );
        final geocodingSpy = _SpyGeocodingPlatform(failOffline: true);
        GeolocatorPlatform.instance = geolocatorSpy;
        GeocodingPlatform.instance = geocodingSpy;

        final cubit = await _buildRealPrayerTimesCubit(prefs);
        await cubit.fetchPrayerTimesByLocation();
        await Future<void>.delayed(Duration.zero);

        expect(cubit.state, isA<PrayerTimesLoaded>());
        expect(
          geolocatorSpy.totalGpsCalls,
          0,
          reason:
              'Startup with fresh cached location (< 24h) must NOT invoke Geolocator or CheckLocationChangeUseCase.',
        );
        expect(
          geolocatorSpy.permissionPromptCalls,
          0,
          reason: 'Must never prompt or open app settings when fresh cache exists.',
        );
        expect(geocodingSpy.totalCalls, 0);

        await cubit.close();
      },
    );

    test(
      '2. Manual Refresh Override: explicit forceRefresh=true bypasses fresh cache and queries GPS',
      () async {
        final now = DateTime.now();
        SharedPreferences.setMockInitialValues({
          'CACHED_LOCATION': jsonEncode({
            'lat': 30.0444,
            'lng': 31.2357,
            'city': 'القاهرة , مصر',
            'country': 'EG',
            'lastSync': now.subtract(const Duration(hours: 1)).toIso8601String(),
          }),
          'last_location_sync_ms':
              now.subtract(const Duration(hours: 1)).millisecondsSinceEpoch,
          'last_known_timezone_offset_minutes': now.timeZoneOffset.inMinutes,
          'scheduled_until_date':
              now.add(const Duration(days: 4)).toIso8601String(),
        });
        final prefs = await SharedPreferences.getInstance();

        final geolocatorSpy = _SpyGeolocatorPlatform(
          serviceEnabled: true,
          permission: LocationPermission.whileInUse,
          positionToReturn: _position(21.4225, 39.8262),
        );
        final geocodingSpy = _SpyGeocodingPlatform(
          failOffline: false,
          placemarksToReturn: const [
            Placemark(
              locality: 'مكة',
              administrativeArea: 'منطقة مكة المكرمة',
              country: 'السعودية',
              isoCountryCode: 'SA',
            ),
          ],
        );
        GeolocatorPlatform.instance = geolocatorSpy;
        GeocodingPlatform.instance = geocodingSpy;

        final cubit = await _buildRealPrayerTimesCubit(prefs);
        await (cubit as dynamic).fetchPrayerTimesByLocation(forceRefresh: true);
        await Future<void>.delayed(Duration.zero);

        expect(
          geolocatorSpy.getCurrentPositionCalls,
          greaterThanOrEqualTo(1),
          reason:
              'Explicit manual refresh (forceRefresh: true) must bypass cache and query GPS.',
        );
        expect(cubit.state, isA<PrayerTimesLoaded>());
        final loaded = cubit.state as PrayerTimesLoaded;
        expect(loaded.city, contains('مكة'));

        final updatedCacheRaw = prefs.getString('CACHED_LOCATION');
        expect(updatedCacheRaw, isNotNull);
        final updatedCache =
            jsonDecode(updatedCacheRaw!) as Map<String, dynamic>;
        expect((updatedCache['lat'] as num).toDouble(), closeTo(21.4225, 0.01));

        await cubit.close();
      },
    );

    test(
      '3a. Offline Arabic Cities Asset & Footprint: removes country_state_city_picker and bundles offline (lat, lng, timezone) JSON covering EG, SA, YE, SD, DZ, MA',
      () async {
        final pubspecContent = await File('pubspec.yaml').readAsString();
        expect(
          pubspecContent.contains('country_state_city_picker'),
          isFalse,
          reason:
              'Heavy 8.46MB country_state_city_picker dependency must be removed from pubspec.yaml.',
        );

        final rawJson = await rootBundle.loadString('assets/arabic_cities.json');
        expect(utf8.encode(rawJson).length, lessThan(200 * 1024));

        final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
        final countries = (decoded['countries'] as List).cast<Map<String, dynamic>>();

        const requiredCountries = ['EG', 'SA', 'YE', 'SD', 'DZ', 'MA'];
        for (final code in requiredCountries) {
          final country = countries.firstWhere(
            (c) => c['code'] == code,
            orElse: () => throw StateError('Missing required country $code'),
          );
          expect((country['nameAr'] as String).trim(), isNotEmpty);
          final cities = (country['cities'] as List).cast<Map<String, dynamic>>();
          expect(cities, isNotEmpty, reason: 'Country $code must list cities.');
          for (final city in cities) {
            expect((city['nameAr'] as String).trim(), isNotEmpty);
            expect(city['lat'], isA<num>());
            expect(city['lng'], isA<num>());
            final timezoneId = city['timezone'] as String;
            expect(
              () => tz.getLocation(timezoneId),
              returnsNormally,
              reason:
                  'City ${city['nameAr']} ($code) must carry a valid IANA timezone: $timezoneId',
            );
          }
        }
      },
    );

    testWidgets(
      '3b. 100% Offline ManualLocationDialog: selects an Arabic city without SelectState or network/geocoding calls',
      (tester) async {
        final geocodingSpy = _SpyGeocodingPlatform(failOffline: true);
        GeocodingPlatform.instance = geocodingSpy;
        final stubCubit = _RecordingManualPrayerTimesCubit();

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ar'),
            home: BlocProvider<PrayerTimesCubit>.value(
              value: stubCubit,
              child: const Scaffold(body: ManualLocationDialog()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byWidgetPredicate(
            (widget) => widget.runtimeType.toString() == 'SelectState',
          ),
          findsNothing,
          reason:
              'ManualLocationDialog must no longer render heavy English country_state_city_picker SelectState.',
        );

        await tester.tap(find.text('مصر').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('القاهرة').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('تأكيد وحساب المواقيت'));
        await tester.pumpAndSettle();

        expect(
          geocodingSpy.totalCalls,
          0,
          reason:
              'Offline Arabic city selection must NEVER call locationFromAddress or any geocoding API.',
        );
        expect(stubCubit.manualCalls, hasLength(1));
        final call = stubCubit.manualCalls.single;
        expect((call['lat'] as num).toDouble(), closeTo(30.0444, 0.2));
        expect((call['lng'] as num).toDouble(), closeTo(31.2357, 0.2));
        expect(call['country'], 'EG');

        await stubCubit.close();
      },
    );
  });
}
