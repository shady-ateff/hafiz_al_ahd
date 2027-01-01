import 'dart:developer';

import 'package:flutter/foundation.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hafiz_al_ahd/core/utils/calculation_method_helper.dart';
import 'package:hafiz_al_ahd/features/home/domain/entities/gps_issue_reason.dart';
import 'package:hafiz_al_ahd/features/home/domain/entities/location_entity.dart';

class LocationService {
  /// يفحص حالة خدمة الموقع والصلاحيات بصمت ودون إظهار أي نوافذ نظام أو إزعاج للمستخدم.
  static Future<GpsIssueReason?> checkGpsAvailability() async {
    final bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return GpsIssueReason.serviceDisabled;
    }

    final LocationPermission permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.deniedForever) {
      return GpsIssueReason.permissionDeniedForever;
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.unableToDetermine) {
      return GpsIssueReason.permissionDenied;
    }

    return null;
  }

  static const Duration _maxLastKnownAge = Duration(minutes: 2);

  static LocationSettings _buildLocationSettings() {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return AndroidSettings(
        accuracy: LocationAccuracy.high,
        forceLocationManager: true,
        intervalDuration: Duration.zero,
        distanceFilter: 0,
        timeLimit: const Duration(seconds: 6),
      );
    }
    return const LocationSettings(
      accuracy: LocationAccuracy.medium,
      timeLimit: Duration(seconds: 8),
    );
  }

  static Future<Position> _fetchPositionWithFallback() async {
    final LocationSettings settings = _buildLocationSettings();
    try {
      return await Geolocator.getCurrentPosition(locationSettings: settings);
    } catch (error, stackTrace) {
      log(
        '⚠️ [LocationService] getCurrentPosition failed ($error); checking fresh getLastKnownPosition...',
      );
      try {
        final Position? lastKnown = await Geolocator.getLastKnownPosition(
          forceAndroidLocationManager: true,
        );
        if (lastKnown != null) {
          final Duration age =
              DateTime.now().difference(lastKnown.timestamp).abs();
          if (age <= _maxLastKnownAge) {
            return lastKnown;
          }
          log(
            '⚠️ [LocationService] Ignoring stale getLastKnownPosition (age=${age.inSeconds}s > ${_maxLastKnownAge.inSeconds}s).',
          );
        }
      } catch (fallbackError) {
        log(
          '⚠️ [LocationService] getLastKnownPosition fallback failed: $fallbackError',
        );
      }
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// يجلب الإحداثيات الحالية مباشرة عندما تكون الخدمة والصلاحيات جاهزة بالفعل.
  static Future<Position> getCurrentPositionOnly() async {
    return _fetchPositionWithFallback();
  }

  static Future<Position> determinePosition() async {
    bool serviceEnabled;
    LocationPermission permission;

    // Test if location services are enabled.
    serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      // Location services are not enabled don't continue
      // accessing the position and request users of the
      // App to enable the location services.
      return Future.error('Location services are disabled.');
    }

    permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
      if (permission == LocationPermission.denied) {
        // Permissions are denied, next time you could try
        // requesting permissions again (this is also where
        // Android's shouldShowRequestPermissionRationale
        // returned true. According to Android guidelines
        // your App should show an explanatory UI now.
        return Future.error('Location permissions are denied');
      }
    }

    if (permission == LocationPermission.deniedForever) {
      // الزن الأعظم: اليوزر عمل Deny Forever!
      // هنا هنرميه على إعدادات الأبلكيشن جوه الموبايل عشان يدينا الصلاحية غصب عنه
      await Geolocator.openAppSettings();
      return Future.error('Location permissions are permanently denied.');
    }

    // When we reach here, permissions are granted and we can
    // continue accessing the position of the device.
    return _fetchPositionWithFallback();
  }

  static Future<LocationEntity> getLocationDetails(Position position) async {
    try {
      await setLocaleIdentifier("ar").timeout(const Duration(seconds: 2));
      List<Placemark> placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      ).timeout(const Duration(seconds: 3));

      if (placemarks.isNotEmpty) {
        Placemark placemark = placemarks.first;
        log(placemark.toString());
        log(placemark.administrativeArea ?? "غير معروف");
        log(placemark.locality ?? "غير معروف");

        final String? areaName = _firstNonEmpty([
          placemark.subAdministrativeArea,
          placemark.administrativeArea,
          placemark.locality,
        ]);
        final String? countryName = _firstNonEmpty([placemark.country]);

        final String cityName = areaName == null
            ? "غير معروف"
            : (countryName != null ? '$areaName , $countryName' : areaName);

        final resolvedCountry = CalculationMethodHelper.resolveCountryCode(
          placemark.isoCountryCode,
          position.latitude,
          position.longitude,
        );

        final String? resolvedTimezone =
            CalculationMethodHelper.getTimezoneForCountry(resolvedCountry);

        return LocationEntity(
          latitude: position.latitude,
          longitude: position.longitude,
          city: cityName,
          country: resolvedCountry,
          lastSync: DateTime.now(),
          timezone: resolvedTimezone,
          isManual: false,
        );
      }

      final resolvedCountry = CalculationMethodHelper.resolveCountryCode(
        null,
        position.latitude,
        position.longitude,
      );
      return LocationEntity(
        latitude: position.latitude,
        longitude: position.longitude,
        city: "غير معروف",
        country: resolvedCountry,
        lastSync: DateTime.now(),
        timezone: CalculationMethodHelper.getTimezoneForCountry(resolvedCountry),
        isManual: false,
      );
    } catch (e) {
      // لو مفيش نت أو Geocoding في الإيميوليتور فشل أو انتهت المهلة: نستنتج الدولة من الإحداثيات مباشرة
      final resolvedCountry = CalculationMethodHelper.resolveCountryCode(
        null,
        position.latitude,
        position.longitude,
      );
      return LocationEntity(
        latitude: position.latitude,
        longitude: position.longitude,
        city: "غير معروف",
        country: resolvedCountry,
        lastSync: DateTime.now(),
        timezone: CalculationMethodHelper.getTimezoneForCountry(resolvedCountry),
        isManual: false,
      );
    }
  }

  static String? _firstNonEmpty(List<String?> candidates) {
    for (final candidate in candidates) {
      final trimmed = candidate?.trim();
      if (trimmed == null || trimmed.isEmpty) continue;
      final lower = trimmed.toLowerCase();
      if (trimmed == 'غير معروف' || lower == 'unknown' || lower == 'null') {
        continue;
      }
      return trimmed;
    }
    return null;
  }
}
