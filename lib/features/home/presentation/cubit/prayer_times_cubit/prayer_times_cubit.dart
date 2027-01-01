import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/core/utils/calculation_method_helper.dart';
import 'package:hafiz_al_ahd/features/home/data/datasources/arabic_cities_data_source.dart';
import 'package:hafiz_al_ahd/features/home/domain/entities/location_entity.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/repos/base_notification_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hafiz_al_ahd/core/services/location_service.dart';
import 'package:hafiz_al_ahd/core/utils/home_widget_helper.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/fetch_prayer_times_orchestrator_usecase.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/get_cached_location_usecase.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/get_prayer_times_use_case.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/save_location_usecase.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_states.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/entities/audio_source_config.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/entities/calendar_alarm_id_contract.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/entities/prayer_alarm_config.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/services/playable_audio_resolver.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/cancel_all_notfication_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/check_if_scheduling_needed_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/check_location_change_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/get_prayer_alarm_configs_use_case.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/schedule_prayer_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/schedule_weekly_prayers_usecase.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/usecases/show_sticky_notification_usecase.dart';
import 'package:hafiz_al_ahd/features/settings/domain/usecases/get_iqama_delays_usecase.dart';
import 'package:hijri/hijri_calendar.dart';

class PrayerTimesCubit extends Cubit<PrayerTimesStates> {
  // 1. الـ UseCases الخاصة بالـ UI والمواقيت
  final GetPrayerTimesUseCase getPrayerTimesUseCase;
  final FetchPrayerTimesOrchestrator
  fetchOrchestrator; // 👈 الـ UseCase العملاق
  final SaveLocationUseCase saveLocationUseCase;
  final GetCachedLocationUseCase getCachedLocationUseCase;
  final SchedulePrayerUseCase schedulePrayerUseCase;
  final CancelAllNotificationsUseCase cancelAllNotificationsUseCase;
  final ShowStickyNotificationUseCase showStickyNotificationUseCase;
  final CheckLocationChangeUseCase checkLocationChangeUseCase;
  final CheckIfSchedulingNeededUseCase checkIfSchedulingNeededUseCase;
  final ScheduleWeeklyPrayersUseCase scheduleWeeklyPrayersUseCase;
  final ArabicCitiesDataSource arabicCitiesDataSource;

  PrayerTimesCubit({
    required this.getPrayerTimesUseCase,
    required this.saveLocationUseCase,
    required this.getCachedLocationUseCase,
    required this.showStickyNotificationUseCase,
    required this.checkLocationChangeUseCase,
    required this.checkIfSchedulingNeededUseCase,
    required this.scheduleWeeklyPrayersUseCase,
    required this.schedulePrayerUseCase,
    required this.cancelAllNotificationsUseCase,
    required this.fetchOrchestrator,
    ArabicCitiesDataSource? arabicCitiesDataSource,
  }) : arabicCitiesDataSource =
           arabicCitiesDataSource ?? ArabicCitiesDataSource(),
       super(
         PrayerTimesInitial(),
       ); // شيلنا الـ initialState من الـ constructor عشان ملهاش لازمة تتبعت من الـ locator

  bool _silentRefreshInFlight = false;
  int _locationRevision = 0;
  String? _pendingManualTimezone;

  /// يمرر المنطقة الزمنية للمدينة المختارة يدوياً قبل استدعاء [fetchPrayerTimesManually].
  void setManualTimezoneHint(String? timezone) {
    _pendingManualTimezone = (timezone != null && timezone.trim().isNotEmpty)
        ? timezone.trim()
        : null;
  }

  void _checkBackgroundScheduling(
    double lat,
    double lng,
    String city, [
    String? country,
  ]) async {
    log(
      "[prayer_cubit]Checking if we need to schedule background notifications...",
    );
    if (checkIfSchedulingNeededUseCase.execute()) {
      scheduleWeeklyPrayersUseCase.execute(lat, lng, city, country);
    }
  }

  Future<void> _handleFetchResult(
    double lat,
    double lng,
    String city,
    String? country, {
    DateTime? lastSync,
    String? timezone,
    bool isManual = false,
    bool skipBackgroundScheduling = false,
  }) async {
    log("[prayer_cubit - _handleFetchResult] Fetching prayer times...");
    final result = await fetchOrchestrator.execute(
      lat: lat,
      lng: lng,
      city: city,
      country: country,
      lastSync: lastSync,
      timezone: timezone,
      isManual: isManual,
    );

    log("Fetch orchestrator completed. Processing result...");
    result.fold((failure) => emit(PrayerTimesError(failure.message)), (
      prayerTimes,
    ) {
      log("Prayer times fetched successfully.");
      emit(PrayerTimesLoaded(prayerTimes, city: city));
      _updateStickyCountdown(
        prayerTimes,
        skipBackgroundScheduling: skipBackgroundScheduling,
      );
    });
  }

  /// فحص تغير التوقيت الصيفي/الشتوي (Timezone Offset) للجهاز وإعادة الجدولة وتحديث الواجهة فوراً
  Future<bool> checkTimezoneOffsetChange() async {
    final prefs = sl<SharedPreferences>();
    final currentOffsetMinutes = DateTime.now().timeZoneOffset.inMinutes;
    final lastKnownOffset = prefs.getInt('last_known_timezone_offset_minutes');

    if (lastKnownOffset != null && lastKnownOffset != currentOffsetMinutes) {
      log(
        "🕒 [DST Guard] تغير فرق التوقيت للجهاز من $lastKnownOffset إلى $currentOffsetMinutes دقيقة! إعادة الجدولة وتحديث الواجهة...",
      );
      await prefs.setInt(
        'last_known_timezone_offset_minutes',
        currentOffsetMinutes,
      );
      await prefs.remove('scheduled_until_date');
      await forceReschedule();
      return true;
    } else if (lastKnownOffset == null) {
      await prefs.setInt(
        'last_known_timezone_offset_minutes',
        currentOffsetMinutes,
      );
    }
    return false;
  }

  Future<void> fetchPrayerTimesByLocation({
    bool forceRescheduleAlarms = false,
    bool forceRefresh = false,
  }) async {
    LocationEntity? cachedLoc;
    final PrayerTimesLoaded? previousLoadedState =
        state is PrayerTimesLoaded ? state as PrayerTimesLoaded : null;
    final bool keepExistingUi = forceRefresh && previousLoadedState != null;
    try {
      if (!keepExistingUi) {
        emit(PrayerTimesLoading());
      }

      // 1. قراءة الموقع المحفوظ أولاً (Cache-First, Zero-Nag)
      final cachedResult = await getCachedLocationUseCase();
      cachedLoc = cachedResult.fold((_) => null, (loc) => loc);

      // 2. التحقق من أي تغير في التوقيت الصيفي/الشتوي للجهاز
      final tzChanged = await checkTimezoneOffsetChange();

      // 3. مسار التشغيل العادي بدون إجبار GPS:
      if (!forceRefresh) {
        if (cachedLoc != null) {
          final String effectiveTz =
              cachedLoc.timezone ??
              CalculationMethodHelper.getTimezoneForCountry(
                cachedLoc.country,
              ) ??
              '';
          await _handleFetchResult(
            cachedLoc.latitude,
            cachedLoc.longitude,
            cachedLoc.city,
            cachedLoc.country,
            lastSync: cachedLoc.lastSync,
            timezone: effectiveTz.isEmpty ? null : effectiveTz,
            isManual: cachedLoc.isManual,
          );

          final bool isFresh =
              cachedLoc.lastSync != null &&
              DateTime.now().difference(cachedLoc.lastSync!) <
                  const Duration(hours: 24);

          if (!isFresh && !cachedLoc.isManual) {
            unawaited(_trySilentBackgroundGpsRefresh(cachedLoc));
          }
          return;
        }

        // أول تشغيل للتطبيق (لا يوجد موقع محفوظ): نعطي المستخدم خياراً واضحاً بدون نوافذ نظام قسرية
        emit(PrayerTimesFirstLaunchChoiceRequired());
        return;
      }

      // 4. مسار التحديث الصريح من المستخدم (forceRefresh == true):
      final GpsIssueReason? gpsIssue =
          await LocationService.checkGpsAvailability();
      if (gpsIssue != null) {
        emit(
          PrayerTimesGpsActionRequired(
            reason: gpsIssue,
            hasCachedLocation: cachedLoc != null,
          ),
        );
        if (keepExistingUi && !isClosed) {
          emit(previousLoadedState);
        } else if (cachedLoc != null) {
          await Future<void>.delayed(Duration.zero);
          await _handleFetchResult(
            cachedLoc.latitude,
            cachedLoc.longitude,
            cachedLoc.city,
            cachedLoc.country,
            lastSync: cachedLoc.lastSync,
            timezone: cachedLoc.timezone,
            isManual: cachedLoc.isManual,
          );
        }
        return;
      }

      final position = await LocationService.getCurrentPositionOnly();
      final DateTime now = DateTime.now();

      final fallbackLocation = await _resolveGpsPositionAndEmit(
        position,
        now,
        skipBackgroundScheduling: forceRescheduleAlarms && !tzChanged,
      );

      unawaited(
        _enrichLocationNameInBackground(
          position,
          now,
          fallbackLocation,
          revision: _locationRevision,
        ),
      );

      if (forceRescheduleAlarms && !tzChanged && !isClosed) {
        final prefs = sl<SharedPreferences>();
        await prefs.remove('scheduled_until_date');
        await cancelAllNotificationsUseCase.execute();
        await scheduleWeeklyPrayersUseCase.execute(
          position.latitude,
          position.longitude,
          fallbackLocation.city,
          fallbackLocation.country,
        );
      }
    } catch (e) {
      if (keepExistingUi) {
        emit(PrayerTimesError('تعذر الحصول على إشارة GPS جديدة الآن'));
        if (!isClosed) {
          emit(previousLoadedState);
        }
      } else if (cachedLoc != null) {
        if (forceRefresh) {
          emit(PrayerTimesError('تعذر الحصول على إشارة GPS جديدة الآن'));
        }
        await loadPrayerTimesFromCache();
      } else {
        emit(PrayerTimesNeedsManualLocation());
      }
    }
  }

  /// يحل إحداثيات GPS محلياً بأقل من 5 مللي ثانية عبر 2D KD-Tree ويعرض المواقيت فوراً
  /// بدون أي انتظار للشبكة أو reverse geocoding.
  Future<LocationEntity> _resolveGpsPositionAndEmit(
    Position position,
    DateTime now, {
    bool skipBackgroundScheduling = false,
  }) async {
    _locationRevision++;

    ArabicCityMatch? match;
    try {
      match = await arabicCitiesDataSource.findNearestCity(
        position.latitude,
        position.longitude,
      );
    } catch (e) {
      log("Offline KD-Tree nearest-city lookup failed: $e");
    }

    final String offlineCity = match?.city ?? 'موقعي الحالي';
    final String? offlineCountry =
        match?.countryCode ??
        CalculationMethodHelper.resolveCountryCode(
          null,
          position.latitude,
          position.longitude,
        );
    final String? offlineTimezone =
        match?.timezone ??
        CalculationMethodHelper.getTimezoneForCountry(offlineCountry);

    final fallbackLocation = LocationEntity(
      latitude: position.latitude,
      longitude: position.longitude,
      city: offlineCity,
      country: offlineCountry,
      lastSync: now,
      timezone: offlineTimezone,
      isManual: false,
    );

    log(
      "Offline GPS resolved: $offlineCity, $offlineCountry (tz=$offlineTimezone, dist=${match?.distanceKm.toStringAsFixed(1)}km)",
    );

    await _handleFetchResult(
      position.latitude,
      position.longitude,
      offlineCity,
      offlineCountry,
      lastSync: now,
      timezone: offlineTimezone,
      isManual: false,
      skipBackgroundScheduling: skipBackgroundScheduling,
    );

    return fallbackLocation;
  }

  /// يحسّن اسم المدينة في الخلفية عبر Reverse Geocoding بدون تعطيل عرض المواقيت
  /// مع الحفاظ على `lastSync` و `timezone` و `isManual = false`.
  Future<void> _enrichLocationNameInBackground(
    Position position,
    DateTime now,
    LocationEntity fallbackLocation, {
    required int revision,
  }) async {
    try {
      final details = await LocationService.getLocationDetails(position);
      if (isClosed || _locationRevision != revision) return;
      if (!_isValidEnrichedCityName(details.city)) return;

      final String enrichedCity = details.city.trim();
      final String? enrichedCountry =
          (details.country != null && details.country!.trim().isNotEmpty)
          ? details.country!.trim()
          : fallbackLocation.country;
      final String? enrichedTimezone =
          fallbackLocation.timezone ?? details.timezone;

      if (enrichedCity == fallbackLocation.city &&
          enrichedCountry == fallbackLocation.country) {
        return;
      }

      final updatedLocation = LocationEntity(
        latitude: position.latitude,
        longitude: position.longitude,
        city: enrichedCity,
        country: enrichedCountry,
        lastSync: now,
        timezone: enrichedTimezone,
        isManual: false,
      );

      if (isClosed || _locationRevision != revision) return;
      await saveLocationUseCase(updatedLocation);

      if (isClosed || _locationRevision != revision) return;
      final currentState = state;
      if (currentState is PrayerTimesLoaded) {
        emit(PrayerTimesLoaded(currentState.prayerTimes, city: enrichedCity));
      }
    } catch (e) {
      log("Background location enrichment skipped: $e");
    }
  }

  static bool _isValidEnrichedCityName(String? rawCity) {
    if (rawCity == null) return false;
    final trimmed = rawCity.trim();
    if (trimmed.isEmpty) return false;
    final lower = trimmed.toLowerCase();
    if (trimmed == 'غير معروف' ||
        lower == 'unknown' ||
        lower.contains('غير معروف') ||
        lower == 'null') {
      return false;
    }
    final firstSegment = trimmed.split(',').first.trim();
    if (firstSegment.isEmpty || firstSegment.toLowerCase() == 'unknown') {
      return false;
    }
    return true;
  }

  /// تحديث صامت في الخلفية عند انتهاء صلاحية الكاش (>= 24 ساعة) بشرط جاهزية الـ GPS والصلاحية بالفعل.
  Future<void> _trySilentBackgroundGpsRefresh(LocationEntity cachedLoc) async {
    if (_silentRefreshInFlight) return;
    _silentRefreshInFlight = true;
    try {
      final issue = await LocationService.checkGpsAvailability();
      if (issue != null || isClosed) return;

      final position = await LocationService.getCurrentPositionOnly();
      if (isClosed) return;

      final distanceMeters = Geolocator.distanceBetween(
        cachedLoc.latitude,
        cachedLoc.longitude,
        position.latitude,
        position.longitude,
      );
      final now = DateTime.now();

      if (distanceMeters > 2000) {
        final fallbackLocation = await _resolveGpsPositionAndEmit(
          position,
          now,
        );
        unawaited(
          _enrichLocationNameInBackground(
            position,
            now,
            fallbackLocation,
            revision: _locationRevision,
          ),
        );
      } else {
        await saveLocationUseCase(
          LocationEntity(
            latitude: cachedLoc.latitude,
            longitude: cachedLoc.longitude,
            city: cachedLoc.city,
            country: cachedLoc.country,
            lastSync: now,
            timezone: cachedLoc.timezone,
            isManual: false,
          ),
        );
      }
    } catch (e) {
      log("Silent background GPS refresh skipped: $e");
    } finally {
      _silentRefreshInFlight = false;
    }
  }

  Future<void> fetchPrayerTimesManually(
    double lat,
    double lng,
    String city, [
    String? country,
  ]) async {
    _locationRevision++;
    final String? manualTimezone = _pendingManualTimezone;
    _pendingManualTimezone = null;
    emit(PrayerTimesLoading());
    await checkTimezoneOffsetChange();
    final String? effectiveTimezone =
        manualTimezone ??
        CalculationMethodHelper.getTimezoneForCountry(country);
    log(
      "Fetching prayer times for manually entered location: $city, $country (lat: $lat, lng: $lng, tz: $effectiveTimezone)",
    );
    await _handleFetchResult(
      lat,
      lng,
      city,
      country,
      lastSync: DateTime.now(),
      timezone: effectiveTimezone,
      isManual: true,
    );
  }

  Future<void> loadPrayerTimesFromCache() async {
    _locationRevision++;
    emit(PrayerTimesLoading());
    await checkTimezoneOffsetChange();
    final result = await getCachedLocationUseCase();

    result.fold((failure) => emit(PrayerTimesNeedsManualLocation()), (loc) {
      log(
        "Loading prayer times from cached location: ${loc.city}, ${loc.country}.",
      );
      return _handleFetchResult(
        loc.latitude,
        loc.longitude,
        loc.city,
        loc.country,
        lastSync: loc.lastSync,
        timezone: loc.timezone,
        isManual: loc.isManual,
      );
    });
  }

  // -------------------------------------------------------------------
  // دالة العداد الثابت (Sticky Notification)
  // -------------------------------------------------------------------
  Future<void> _updateStickyCountdown(
    var prayerTimes, {
    bool skipBackgroundScheduling = false,
  }) async {
    // 1. نجلب إعدادات تأخير الإقامة من الكاش بسرعة
    final iqamaDelaysUseCase =
        sl<GetIqamaDelaysUseCase>(); // تأكد من استدعاء sl
    final iqamaDelays = await iqamaDelaysUseCase.execute();

    // 2. نحسب الصلاة القادمة (مدمج معها حالة الإقامة)
    final nextPrayer = prayerTimes.getNextPrayer(
      DateTime.now(),
      iqamaDelays: iqamaDelays,
    );

    // 3. تحديث الإشعار الثابت (Sticky Notification)
    if (nextPrayer.time != null) {
      await showStickyNotificationUseCase.execute(
        id: CalendarAlarmIdContract.reservedForegroundServiceId,
        title: nextPrayer.isIqama
            ? 'الإقامة القادمة: ${nextPrayer.name}'
            : 'الصلاة القادمة: ${nextPrayer.name}',
        body: nextPrayer.isIqama
            ? 'متبقي على إقامة الصلاة'
            : 'متبقي على رفع الأذان',
        nextPrayerTime: nextPrayer.time!,
      );
    }

    // 4. 👈 السطر السحري: تحديث الويدجت الخارجية (App Widget)
    String locationName = "غير محدد";
    final locResult = await getCachedLocationUseCase();
    locResult.fold((l) => null, (loc) {
      locationName = '${loc.city}، ${loc.country}';
      if (!skipBackgroundScheduling) {
        _checkBackgroundScheduling(
          loc.latitude,
          loc.longitude,
          loc.city,
          loc.country,
        );
      }
    });
    final hijriDate = HijriCalendar.now().toFormat("dd MMMM yyyy");

    await updateNativeWidgets(nextPrayer, prayerTimes, locationName, hijriDate);

    if (nextPrayer.time != null) {
      await scheduleNextAlarm(nextPrayer.time!, prayerTimes, iqamaDelays);
    }
  }

  // -------------------------------------------------------------------
  // عملية الجدولة الفورية (تستخدم عند تغيير إعدادات الإقامة أو الإشعارات أو المواقيت)
  // -------------------------------------------------------------------
  Future<void> forceReschedule() async {
    final locationResult = await getCachedLocationUseCase();

    locationResult.fold(
      (failure) => log("No cached location found to reschedule!"),
      (location) async {
        log("🔄 إجبار مسح وإعادة الجدولة لجميع الإشعارات...");
        await cancelAllNotificationsUseCase.execute();
        await scheduleWeeklyPrayersUseCase.execute(
          location.latitude,
          location.longitude,
          location.city,
          location.country,
        );

        // تحديث المواقيت الحالية والـ UI فوراً من الكاش
        await _handleFetchResult(
          location.latitude,
          location.longitude,
          location.city,
          location.country,
          lastSync: location.lastSync,
          timezone: location.timezone,
          isManual: location.isManual,
        );
      },
    );
  }

  // داخل PrayerTimesCubit
  Future<void> restoreStickyNotificationIfNeeded() async {
    // 0. التحقق من تغير التوقيت الصيفي/الشتوي للجهاز عند استئناف التطبيق
    final tzChanged = await checkTimezoneOffsetChange();
    if (tzChanged) return;

    // 1. هل المواقيت موجودة أصلاً في الشاشة؟ (التطبيق كان في الخلفية ورجع)
    if (state is PrayerTimesLoaded) {
      final currentPrayerTimes = (state as PrayerTimesLoaded).prayerTimes;
      await _updateStickyCountdown(currentPrayerTimes);
      return; // 👈 اخرج فوراً، مفيش داعي نكلم الداتا بيز تاني!
    }

    // 2. لو المواقيت مش موجودة (التطبيق كان مقتول من الميموري ولسة بيقوم)
    final locationResult = await getCachedLocationUseCase();

    locationResult.fold(
      (failure) => null, // مفيش لوكيشن؟ خلاص متعملش حاجة
      (location) async {
        // نستخدم الـ Orchestrator اللي عملناه عشان نجيب المواقيت "في صمت"
        log(
          '[Restoring sticky notification] Fetching prayer times in the background for ${location.city}, ${location.country}...',
        );
        final result = await fetchOrchestrator.execute(
          lat: location.latitude,
          lng: location.longitude,
          city: location.city,
          country: location.country,
          lastSync: location.lastSync,
          timezone: location.timezone,
          isManual: location.isManual,
        );

        result.fold(
          (failure) => null, // لو حصل خطأ في جلب المواقيت نسكت ومفيش كراش
          (prayerTimes) async {
            // لو المواقيت جت سليمة، نحدث الإشعار
            await _updateStickyCountdown(prayerTimes);
          },
        );
      },
    );
  }

  /// 👈 اختبار الأذان: بيستخدم نفس الصوت المختار للأذان من الإعدادات
  Future<void> testNotification(int sound) async {
    print("⏳ جاري جدولة إشعار تجريبي بعد 5 ثواني...");

    final notificationRepository = sl<BaseNotificationRepository>();
    final pref = sl<SharedPreferences>();
    final double adhanVolume = pref.getDouble('adhan_volume') ?? 1.0;

    AudioSourceConfig globalAudioSource = AudioSourceConfig.defaultMishary;
    final audioJson = pref.getString('global_adhan_audio_source');
    if (audioJson != null) {
      try {
        final decoded = jsonDecode(audioJson) as Map<String, dynamic>;
        globalAudioSource = AudioSourceConfig.fromJson(decoded);
      } catch (_) {}
    }

    if (sound == 1 || sound == 2) {
      final isFajr = sound == 2;
      String audioPath = isFajr
          ? 'assets/sounds/fajr_azan.mp3'
          : 'assets/sounds/adhan.mp3';
      double volume = adhanVolume;
      bool enableVibration = pref.getBool('isAdhanVibrationEnabled') ?? true;

      try {
        if (sl.isRegistered<GetPrayerAlarmConfigsUseCase>()) {
          final configs = await sl<GetPrayerAlarmConfigsUseCase>().execute();
          final targetPrayer = isFajr ? PrayerId.fajr : PrayerId.dhuhr;
          final config = configs[targetPrayer];

          final effectiveSource = (config != null && config.hasAudioOverride)
              ? config.audioSource
              : (isFajr &&
                        globalAudioSource.id ==
                            AudioSourceConfig.defaultMishary.id
                    ? AudioSourceConfig.defaultBuiltInFallback(isFajr: true)
                    : globalAudioSource);

          volume = config?.volume ?? adhanVolume;
          enableVibration = config?.isVibrationEnabled ?? enableVibration;
          if (sl.isRegistered<BasePlayableAudioResolver>()) {
            final resolved = await sl<BasePlayableAudioResolver>().resolveAudio(
              effectiveSource,
              isFajr: isFajr,
            );
            audioPath = resolved.path;
          }
        }
      } catch (e) {
        log(
          '⚠️ [testNotification] Could not resolve configured adhan audio: $e',
        );
      }

      // 👈 أذان أو أذان الفجر — بنستخدم باكيدج alarm مع الصوت المختار
      await notificationRepository.scheduleAdhanAlarm(
        id: 888,
        title: 'إشعار تجريبي 🚀',
        body: 'عاش يا هندسة! الأذان شغال بالصوت المختار بباكيدج alarm المحمي.',
        scheduledTime: DateTime.now().add(const Duration(seconds: 8)),
        assetAudioPath: audioPath,
        volume: volume,
        enableVibration: enableVibration,
      );
    } else {
      // 👈 إقامة — بتستخدم صوت الإقامة المخصص إذا كان متوفراً
      String? customIqamaPath;
      try {
        if (sl.isRegistered<GetPrayerAlarmConfigsUseCase>() &&
            sl.isRegistered<BasePlayableAudioResolver>()) {
          final configs = await sl<GetPrayerAlarmConfigsUseCase>().execute();
          final config = configs[PrayerId.dhuhr];
          final effectiveSource = (config != null && config.hasAudioOverride)
              ? config.audioSource
              : globalAudioSource;

          final resolved = await sl<BasePlayableAudioResolver>()
              .resolveIqamaAudio(effectiveSource);
          if (!resolved.isAsset) {
            customIqamaPath = resolved.path;
          }
        }
      } catch (e) {
        log(
          '⚠️ [testNotification] Could not resolve configured iqama audio: $e',
        );
      }

      if (customIqamaPath != null) {
        await notificationRepository.scheduleAdhanAlarm(
          id: 888,
          title: 'إشعار تجريبي 🚀',
          body: 'عاش يا هندسة! الإقامة شغالة بالصوت المخصص.',
          scheduledTime: DateTime.now().add(const Duration(seconds: 8)),
          assetAudioPath: customIqamaPath,
          androidFullScreenIntent: false,
        );
      } else {
        await schedulePrayerUseCase.execute(
          id: 888,
          title: 'إشعار تجريبي 🚀',
          body: 'عاش يا هندسة! الإشعارات شغالة في الخلفية زي الفل.',
          scheduledTime: DateTime.now().add(const Duration(seconds: 8)),
          soundName: 'iqama_sound',
        );
      }
    }
  }
}
