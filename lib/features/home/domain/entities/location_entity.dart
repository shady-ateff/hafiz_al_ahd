class LocationEntity {
  final double latitude;
  final double longitude;
  final String city;
  final String? country;
  final DateTime? lastSync;
  final String? timezone;
  final bool isManual;

  LocationEntity({
    required this.latitude,
    required this.longitude,
    required this.city,
    this.country,
    this.lastSync,
    this.timezone,
    this.isManual = false,
  });
}