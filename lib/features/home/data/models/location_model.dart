import '../../domain/entities/location_entity.dart';

class LocationModel extends LocationEntity {
  LocationModel({
    required super.latitude,
    required super.longitude,
    required super.city,
    super.country,
    super.lastSync,
    super.timezone,
    super.isManual = false,
  });

  // تحويل من JSON (جاي من الكاش) لـ Object مع دعم الكاش القديم
  factory LocationModel.fromJson(Map<String, dynamic> json) {
    final dynamic rawLastSync = json['lastSync'];
    return LocationModel(
      latitude: (json['lat'] as num).toDouble(),
      longitude: (json['lng'] as num).toDouble(),
      city: (json['city'] as String?) ?? 'غير معروف',
      country: json['country'] as String?,
      lastSync: rawLastSync is String ? DateTime.tryParse(rawLastSync) : null,
      timezone: json['timezone'] as String?,
      isManual: json['isManual'] == true,
    );
  }

  // تحويل من Object لـ JSON (عشان نحفظه في الكاش)
  Map<String, dynamic> toJson() {
    return {
      'lat': latitude,
      'lng': longitude,
      'city': city,
      'country': country,
      'isManual': isManual,
      if (lastSync != null) 'lastSync': lastSync!.toIso8601String(),
      if (timezone != null) 'timezone': timezone,
    };
  }
}