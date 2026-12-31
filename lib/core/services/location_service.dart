import 'dart:developer';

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

  /// يجلب الإحداثيات الحالية مباشرة عندما تكون الخدمة والصلاحيات جاهزة بالفعل.
  static Future<Position> getCurrentPositionOnly() async {
    return await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 10),
      ),
    );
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
    return await Geolocator.getCurrentPosition(
      timeLimit: const Duration(seconds: 10),
    );
  }

  static Future<LocationEntity> getLocationDetails(Position position) async {
    try {
      setLocaleIdentifier("ar");
      List<Placemark> placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );

      if (placemarks.isNotEmpty) {
        Placemark placemark = placemarks.first;
        log(placemark.toString());
        log(placemark.administrativeArea ?? "غير معروف");
        log(placemark.locality ?? "غير معروف");

        String cityName =
            '${placemark.subAdministrativeArea ?? placemark.administrativeArea ?? placemark.locality ?? "غير معروف"} , ${placemark.country ?? ""}';
        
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
      // لو مفيش نت أو Geocoding في الإيميوليتور فشل: نستنتج الدولة من الإحداثيات مباشرة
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
}
