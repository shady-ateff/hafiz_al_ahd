import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class OfflineCity {
  final String name;
  final String countryCode;
  final String countryName;
  final double lat;
  final double lng;
  final String timezone;
  final String? adminArea;
  final bool isOnlineResult;

  const OfflineCity({
    required this.name,
    required this.countryCode,
    required this.countryName,
    required this.lat,
    required this.lng,
    required this.timezone,
    this.adminArea,
    this.isOnlineResult = false,
  });

  String get displayLabel => '$name , $countryName';
}

class OfflineCountry {
  final String code;
  final String name;
  final List<OfflineCity> cities;

  const OfflineCountry({
    required this.code,
    required this.name,
    required this.cities,
  });
}

/// Loads bundled offline Arab & major Islamic cities (`assets/data/arab_cities.json`)
/// with an optional online Open-Meteo geocoding fallback when search yields no local matches.
class ArabicCitiesDataSource {
  static const String assetPath = 'assets/data/arab_cities.json';
  static List<OfflineCountry>? _cachedCountries;

  /// Clears in-memory cached countries (useful for testing).
  static void clearCacheForTesting() {
    _cachedCountries = null;
  }

  /// Loads countries and cities from the bundled local JSON asset (`0ms` after first load).
  Future<List<OfflineCountry>> loadCountries({AssetBundle? bundle}) async {
    if (_cachedCountries != null) {
      return _cachedCountries!;
    }

    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawCountries = (decoded['countries'] as List<dynamic>? ?? const []);

    final countries = <OfflineCountry>[];
    for (final entry in rawCountries) {
      if (entry is! Map<String, dynamic>) continue;
      final code = (entry['code'] as String? ?? '').trim();
      final countryName = (entry['name'] as String? ?? '').trim();
      final rawCities = (entry['cities'] as List<dynamic>? ?? const []);

      final cities = <OfflineCity>[];
      for (final cityEntry in rawCities) {
        if (cityEntry is! Map<String, dynamic>) continue;
        final cityName = (cityEntry['name'] as String? ?? '').trim();
        final lat = (cityEntry['lat'] as num?)?.toDouble();
        final lng = (cityEntry['lng'] as num?)?.toDouble();
        final timezone = (cityEntry['timezone'] as String? ?? '').trim();
        if (cityName.isEmpty || lat == null || lng == null || timezone.isEmpty) {
          continue;
        }
        cities.add(
          OfflineCity(
            name: cityName,
            countryCode: code,
            countryName: countryName,
            lat: lat,
            lng: lng,
            timezone: timezone,
          ),
        );
      }

      if (code.isNotEmpty && countryName.isNotEmpty && cities.isNotEmpty) {
        countries.add(
          OfflineCountry(
            code: code,
            name: countryName,
            cities: cities,
          ),
        );
      }
    }

    _cachedCountries = countries;
    return countries;
  }

  /// Filters local countries & cities by Arabic/English city name, country name, or ISO code.
  List<OfflineCity> searchLocal(
    List<OfflineCountry> countries,
    String query,
  ) {
    final normalized = _normalizeArabic(query);
    if (normalized.isEmpty) return const [];

    final matches = <OfflineCity>[];
    for (final country in countries) {
      final countryMatches = _normalizeArabic(country.name).contains(normalized) ||
          country.code.toLowerCase().contains(normalized);
      for (final city in country.cities) {
        if (countryMatches || _normalizeArabic(city.name).contains(normalized)) {
          matches.add(city);
        }
      }
    }
    return matches;
  }

  /// Queries Open-Meteo Geocoding API silently as an online fallback for international cities.
  /// Returns an empty list on network errors, timeouts, or invalid responses.
  Future<List<OfflineCity>> searchOnlineOpenMeteo(
    String query, {
    http.Client? client,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 2) return const [];

    final uri = Uri.https('geocoding-api.open-meteo.com', '/v1/search', {
      'name': trimmed,
      'count': '10',
      'language': 'ar',
      'format': 'json',
    });

    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;
    try {
      final response =
          await httpClient.get(uri).timeout(const Duration(seconds: 6));
      if (response.statusCode != 200) return const [];

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) return const [];
      final results = decoded['results'];
      if (results is! List) return const [];

      final parsed = <OfflineCity>[];
      for (final item in results) {
        if (item is! Map<String, dynamic>) continue;
        final name = (item['name'] as String? ?? '').trim();
        final lat = (item['latitude'] as num?)?.toDouble();
        final lng = (item['longitude'] as num?)?.toDouble();
        final countryCode = (item['country_code'] as String? ?? '').trim();
        final countryName =
            (item['country'] as String? ?? countryCode).trim();
        final timezone = (item['timezone'] as String? ?? '').trim();
        final admin1 = (item['admin1'] as String?)?.trim();
        if (name.isEmpty || lat == null || lng == null) continue;

        parsed.add(
          OfflineCity(
            name: name,
            countryCode: countryCode,
            countryName: countryName,
            lat: lat,
            lng: lng,
            timezone: timezone,
            adminArea: admin1,
            isOnlineResult: true,
          ),
        );
      }
      return parsed;
    } catch (_) {
      return const [];
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  static String _normalizeArabic(String input) {
    return input
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670]'), '')
        .replaceAll('أ', 'ا')
        .replaceAll('إ', 'ا')
        .replaceAll('آ', 'ا')
        .replaceAll('ة', 'ه')
        .replaceAll('ى', 'ي');
  }
}
