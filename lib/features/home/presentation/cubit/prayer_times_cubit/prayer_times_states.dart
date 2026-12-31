import 'package:hafiz_al_ahd/features/home/domain/entities/gps_issue_reason.dart';
import 'package:hafiz_al_ahd/features/home/domain/entities/prayer_times_entity.dart';

export 'package:hafiz_al_ahd/features/home/domain/entities/gps_issue_reason.dart';

sealed class PrayerTimesStates {}

class PrayerTimesInitial extends PrayerTimesStates {}

class PrayerTimesLoading extends PrayerTimesStates {}

class PrayerTimesLoaded extends PrayerTimesStates {
  final PrayerTimesEntity prayerTimes;
  final String? city;
  PrayerTimesLoaded(this.prayerTimes, {this.city});
}

class PrayerTimesError extends PrayerTimesStates {
  final String message;
  PrayerTimesError(this.message);
}

class PrayerTimesNeedsManualLocation extends PrayerTimesStates {
  PrayerTimesNeedsManualLocation();
}

class PrayerTimesFirstLaunchChoiceRequired extends PrayerTimesStates {
  PrayerTimesFirstLaunchChoiceRequired();
}

class PrayerTimesGpsActionRequired extends PrayerTimesStates {
  final GpsIssueReason reason;
  final bool hasCachedLocation;

  PrayerTimesGpsActionRequired({
    required this.reason,
    required this.hasCachedLocation,
  });
}

class PrayerTimesLocationChanged extends PrayerTimesStates {
  PrayerTimesLocationChanged();
}
