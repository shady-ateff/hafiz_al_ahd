import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_states.dart';

/// Shows the first-launch choice dialog offering automatic GPS detection vs manual city selection.
Future<void> showFirstLaunchLocationChoiceDialog(
  BuildContext context, {
  required VoidCallback onChooseGps,
  required VoidCallback onChooseManual,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      return Dialog(
        backgroundColor: AppColors.primaryBlack,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: AppColors.secondaryGold.withValues(alpha: 0.55),
            width: 1.2,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.secondaryGold.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.explore_rounded,
                  color: AppColors.lightGold,
                  size: 36,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'تحديد الموقع لمواقيت الصلاة',
                textAlign: TextAlign.center,
                style: GoogleFonts.cairo(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'اختر طريقة تحديد مدينتك لحساب أوقات الصلاة واتجاه القبلة بدقة في أي وقت حتى بدون إنترنت.',
                textAlign: TextAlign.center,
                style: GoogleFonts.cairo(
                  color: AppColors.silverMarble,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 22),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondaryGold,
                    foregroundColor: AppColors.primaryBlack,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.my_location_rounded),
                  label: Text(
                    'تحديد موقعي تلقائيًا (GPS)',
                    style: GoogleFonts.cairo(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    onChooseGps();
                  },
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.lightGold,
                    side: BorderSide(
                      color: AppColors.secondaryGold.withValues(alpha: 0.7),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.location_city_rounded),
                  label: Text(
                    'اختيار المدينة يدويًا',
                    style: GoogleFonts.cairo(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    onChooseManual();
                  },
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// Shows an actionable GPS status dialog when location services are disabled or permissions are denied.
Future<void> showGpsActionRequiredDialog(
  BuildContext context, {
  required GpsIssueReason reason,
  required bool hasCachedLocation,
  bool forceRescheduleAlarms = false,
  VoidCallback? onOpeningExternalSettings,
  required VoidCallback onChooseManual,
}) {
  final bool isServiceOff = reason == GpsIssueReason.serviceDisabled;
  final bool isDeniedForever =
      reason == GpsIssueReason.permissionDeniedForever;

  final String title = isServiceOff
      ? 'خدمة الموقع (GPS) مغلقة'
      : 'صلاحية الوصول للموقع غير مفعّلة';

  final String description = isServiceOff
      ? 'يرجى تفعيل خدمة الموقع (GPS) من إعدادات الجهاز لنتمكن من تحديد إحداثيات مدينتك بدقة.'
      : isDeniedForever
          ? 'تم رفض صلاحية الوصول للموقع بشكل دائم. يرجى تفعيل الصلاحية من إعدادات التطبيق.'
          : 'نحتاج إلى صلاحية الوصول للموقع لتحديد مدينتك تلقائيًا وحساب مواقيت الصلاة.';

  final String primaryLabel = isServiceOff ? 'تفعيل GPS' : 'منح الصلاحية';

  return showDialog<void>(
    context: context,
    barrierDismissible: hasCachedLocation,
    builder: (dialogContext) {
      return Dialog(
        backgroundColor: AppColors.primaryBlack,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: AppColors.secondaryGold.withValues(alpha: 0.55),
            width: 1.2,
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.warningColor.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isServiceOff
                      ? Icons.gps_off_rounded
                      : Icons.location_disabled_rounded,
                  color: AppColors.lightGold,
                  size: 36,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: GoogleFonts.cairo(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                description,
                textAlign: TextAlign.center,
                style: GoogleFonts.cairo(
                  color: AppColors.silverMarble,
                  fontSize: 13.5,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondaryGold,
                    foregroundColor: AppColors.primaryBlack,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: Icon(
                    isServiceOff
                        ? Icons.settings_rounded
                        : Icons.verified_user_rounded,
                  ),
                  label: Text(
                    primaryLabel,
                    style: GoogleFonts.cairo(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                  onPressed: () async {
                    final cubit = context.read<PrayerTimesCubit>();
                    Navigator.of(dialogContext).pop();
                    if (isServiceOff) {
                      onOpeningExternalSettings?.call();
                      await Geolocator.openLocationSettings();
                      return;
                    }
                    if (isDeniedForever) {
                      onOpeningExternalSettings?.call();
                      await Geolocator.openAppSettings();
                      return;
                    }
                    final result = await Geolocator.requestPermission();
                    if (result == LocationPermission.whileInUse ||
                        result == LocationPermission.always) {
                      await cubit.fetchPrayerTimesByLocation(
                        forceRefresh: true,
                        forceRescheduleAlarms: forceRescheduleAlarms,
                      );
                    } else {
                      await cubit.fetchPrayerTimesByLocation(
                        forceRefresh: true,
                        forceRescheduleAlarms: forceRescheduleAlarms,
                      );
                    }
                  },
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.lightGold,
                    side: BorderSide(
                      color: AppColors.secondaryGold.withValues(alpha: 0.7),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.location_city_rounded),
                  label: Text(
                    'اختيار المدينة يدويًا',
                    style: GoogleFonts.cairo(
                      fontWeight: FontWeight.w700,
                      fontSize: 15,
                    ),
                  ),
                  onPressed: () {
                    Navigator.of(dialogContext).pop();
                    onChooseManual();
                  },
                ),
              ),
              if (hasCachedLocation) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    'إلغاء',
                    style: GoogleFonts.cairo(
                      color: AppColors.darkSilverMarble,
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
