import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

class ArabicCityMatch {
  final String city;
  final String countryName;
  final String countryCode;
  final String timezone;
  final double distanceKm;
  final double lat;
  final double lng;

  const ArabicCityMatch({
    required this.city,
    required this.countryName,
    required this.countryCode,
    required this.timezone,
    required this.distanceKm,
    required this.lat,
    required this.lng,
  });

  String get displayLabel => '$city , $countryName';
}

class _CityKdNode {
  final OfflineCity city;
  final int axis;
  final double minLat;
  final double maxLat;
  final double minLng;
  final double maxLng;
  final _CityKdNode? left;
  final _CityKdNode? right;

  const _CityKdNode({
    required this.city,
    required this.axis,
    required this.minLat,
    required this.maxLat,
    required this.minLng,
    required this.maxLng,
    required this.left,
    required this.right,
  });
}

class _KdSearchBest {
  OfflineCity? city;
  double distanceKm = double.infinity;
}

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
  static const double _earthRadiusKm = 6371.0;

  static List<OfflineCountry>? _cachedCountries;
  static _CityKdNode? _cachedKdRoot;

  int _lastSearchVisitedNodes = 0;

  /// Number of KD-Tree nodes visited during the most recent [findNearestCity] call.
  @visibleForTesting
  int get lastSearchVisitedNodesForTesting => _lastSearchVisitedNodes;

  /// Clears in-memory cached countries and KD-Tree index (useful for testing).
  static void clearCacheForTesting() {
    _cachedCountries = null;
    _cachedKdRoot = null;
  }

  /// Computes great-circle distance between two coordinates in kilometers (Haversine).
  static double haversineDistanceKm(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    final double dLat = _degToRad(lat2 - lat1);
    final double dLng = _degToRad(lng2 - lng1);
    final double lat1Rad = _degToRad(lat1);
    final double lat2Rad = _degToRad(lat2);

    final double sinHalfDLat = math.sin(dLat / 2.0);
    final double sinHalfDLng = math.sin(dLng / 2.0);
    final double a =
        (sinHalfDLat * sinHalfDLat) +
        math.cos(lat1Rad) * math.cos(lat2Rad) * (sinHalfDLng * sinHalfDLng);
    final double c =
        2.0 * math.atan2(math.sqrt(a), math.sqrt((1.0 - a).clamp(0.0, 1.0)));
    return _earthRadiusKm * c;
  }

  /// Loads countries and cities from the bundled local JSON asset (`0ms` after first load)
  /// and builds the cached 2D KD-Tree spatial index once.
  Future<List<OfflineCountry>> loadCountries({AssetBundle? bundle}) async {
    if (_cachedCountries != null && _cachedKdRoot != null) {
      return _cachedCountries!;
    }

    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    final rawCountries = (decoded['countries'] as List<dynamic>? ?? const []);

    final countries = <OfflineCountry>[];
    final allCities = <OfflineCity>[];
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
        final offlineCity = OfflineCity(
          name: cityName,
          countryCode: code,
          countryName: countryName,
          lat: lat,
          lng: lng,
          timezone: timezone,
        );
        cities.add(offlineCity);
        allCities.add(offlineCity);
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
    _cachedKdRoot = _buildKdTree(allCities, depth: 0);
    return countries;
  }

  /// Finds the nearest offline city using the cached O(log N) 2D KD-Tree with
  /// exact Haversine lower-bound pruning. Returns `null` if no city lies within
  /// [maxDistanceKm].
  Future<ArabicCityMatch?> findNearestCity(
    double lat,
    double lng, {
    double maxDistanceKm = 300.0,
    AssetBundle? bundle,
  }) async {
    if (!lat.isFinite || !lng.isFinite || maxDistanceKm < 0) {
      return null;
    }

    if (_cachedCountries == null || _cachedKdRoot == null) {
      await loadCountries(bundle: bundle);
    }

    final _CityKdNode? root = _cachedKdRoot;
    if (root == null) return null;

    final double normalizedLat = lat.clamp(-90.0, 90.0).toDouble();
    final double normalizedLng = _normalizeLongitude(lng);

    _lastSearchVisitedNodes = 0;
    final best = _KdSearchBest();
    _searchKdTree(root, normalizedLat, normalizedLng, maxDistanceKm, best);

    final OfflineCity? match = best.city;
    if (match == null || best.distanceKm > maxDistanceKm) {
      return null;
    }

    return ArabicCityMatch(
      city: match.name,
      countryName: match.countryName,
      countryCode: match.countryCode,
      timezone: match.timezone,
      distanceKm: best.distanceKm,
      lat: match.lat,
      lng: match.lng,
    );
  }

  _CityKdNode? _buildKdTree(List<OfflineCity> points, {required int depth}) {
    if (points.isEmpty) return null;

    final int axis = depth % 2;
    points.sort(
      (a, b) => axis == 0 ? a.lat.compareTo(b.lat) : a.lng.compareTo(b.lng),
    );

    final int mid = points.length ~/ 2;
    final OfflineCity median = points[mid];
    final _CityKdNode? left = _buildKdTree(
      points.sublist(0, mid),
      depth: depth + 1,
    );
    final _CityKdNode? right = _buildKdTree(
      points.sublist(mid + 1),
      depth: depth + 1,
    );

    double minLat = median.lat;
    double maxLat = median.lat;
    double minLng = median.lng;
    double maxLng = median.lng;

    if (left != null) {
      minLat = math.min(minLat, left.minLat);
      maxLat = math.max(maxLat, left.maxLat);
      minLng = math.min(minLng, left.minLng);
      maxLng = math.max(maxLng, left.maxLng);
    }
    if (right != null) {
      minLat = math.min(minLat, right.minLat);
      maxLat = math.max(maxLat, right.maxLat);
      minLng = math.min(minLng, right.minLng);
      maxLng = math.max(maxLng, right.maxLng);
    }

    return _CityKdNode(
      city: median,
      axis: axis,
      minLat: minLat,
      maxLat: maxLat,
      minLng: minLng,
      maxLng: maxLng,
      left: left,
      right: right,
    );
  }

  void _searchKdTree(
    _CityKdNode? node,
    double lat,
    double lng,
    double maxDistanceKm,
    _KdSearchBest best,
  ) {
    if (node == null) return;

    final double budgetKm = math.min(best.distanceKm, maxDistanceKm);
    if (_minDistanceToBoxKm(lat, lng, node) > budgetKm + 1e-9) {
      return;
    }

    _lastSearchVisitedNodes++;
    final double distKm = haversineDistanceKm(
      lat,
      lng,
      node.city.lat,
      node.city.lng,
    );
    if (distKm < best.distanceKm) {
      best.distanceKm = distKm;
      best.city = node.city;
    }

    final double queryCoord = node.axis == 0 ? lat : lng;
    final double splitCoord = node.axis == 0 ? node.city.lat : node.city.lng;
    final _CityKdNode? nearChild =
        queryCoord <= splitCoord ? node.left : node.right;
    final _CityKdNode? farChild =
        queryCoord <= splitCoord ? node.right : node.left;

    _searchKdTree(nearChild, lat, lng, maxDistanceKm, best);

    if (farChild != null) {
      final double updatedBudgetKm = math.min(best.distanceKm, maxDistanceKm);
      if (_minDistanceToBoxKm(lat, lng, farChild) <= updatedBudgetKm + 1e-9) {
        _searchKdTree(farChild, lat, lng, maxDistanceKm, best);
      }
    }
  }

  static double _minDistanceToBoxKm(
    double latQ,
    double lngQ,
    _CityKdNode node,
  ) {
    final double clampedLat = latQ.clamp(node.minLat, node.maxLat).toDouble();
    final double latQRad = _degToRad(latQ);
    final double clampedLatRad = _degToRad(clampedLat);
    final double minLatRad = _degToRad(node.minLat);
    final double maxLatRad = _degToRad(node.maxLat);

    final double sinHalfDLat = math.sin((clampedLatRad - latQRad) / 2.0);
    final double latTerm = sinHalfDLat * sinHalfDLat;

    // cos(lat) is concave on [-pi/2, pi/2], so its minimum on a closed
    // interval occurs at one of the interval endpoints.
    final double minCosLat =
        math.min(math.cos(minLatRad), math.cos(maxLatRad)).clamp(0.0, 1.0).toDouble();

    final bool insideLngInterval =
        (lngQ >= node.minLng && lngQ <= node.maxLng) ||
        ((lngQ + 360.0) >= node.minLng && (lngQ + 360.0) <= node.maxLng) ||
        ((lngQ - 360.0) >= node.minLng && (lngQ - 360.0) <= node.maxLng);

    final double minSinSqHalfDLng;
    if (insideLngInterval) {
      minSinSqHalfDLng = 0.0;
    } else {
      final double sinA = math.sin(_degToRad(node.minLng - lngQ) / 2.0);
      final double sinB = math.sin(_degToRad(node.maxLng - lngQ) / 2.0);
      minSinSqHalfDLng = math.min(sinA * sinA, sinB * sinB);
    }

    final double hav =
        (latTerm + math.cos(latQRad).clamp(0.0, 1.0) * minCosLat * minSinSqHalfDLng)
            .clamp(0.0, 1.0)
            .toDouble();
    final double c = 2.0 * math.asin(math.sqrt(hav));
    return _earthRadiusKm * c;
  }

  static double _degToRad(double degrees) => degrees * (math.pi / 180.0);

  static double _normalizeLongitude(double lng) {
    if (lng >= -180.0 && lng <= 180.0) return lng;
    final double wrapped = ((lng + 180.0) % 360.0 + 360.0) % 360.0 - 180.0;
    return wrapped == -180.0 && lng > 0 ? 180.0 : wrapped;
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
