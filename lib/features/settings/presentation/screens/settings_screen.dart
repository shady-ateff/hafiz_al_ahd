import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hafiz_al_ahd/core/theme/cubit/theme_cubit.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';
import 'package:hafiz_al_ahd/core/widgets/app_loader.dart';
import 'package:hafiz_al_ahd/core/DI/service_locator.dart';
import 'package:hafiz_al_ahd/features/home/domain/usecases/get_cached_location_usecase.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_states.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/location_action_dialogs.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/manual_location_dialog.dart';
import 'package:hafiz_al_ahd/features/settings/domain/usecases/get_iqama_delays_usecase.dart';
import 'package:hafiz_al_ahd/features/settings/domain/usecases/save_iqama_delays_usecase.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hafiz_al_ahd/features/settings/presentation/screens/about_app_screen.dart';
import 'package:hafiz_al_ahd/features/settings/presentation/screens/app_permissions_screen.dart';
import 'package:hafiz_al_ahd/features/settings/presentation/screens/prayer_alarm_settings_screen.dart';
import 'package:hafiz_al_ahd/features/focus_mode/presentation/screens/focus_mode_settings_screen.dart';
import 'package:hafiz_al_ahd/core/services/rating_reminder_service.dart';
import 'package:hafiz_al_ahd/features/quran/presentation/widgets/quran_theme_bottom_sheet.dart'
    as hafiz_quran_theme;
import 'package:hafiz_al_ahd/core/utils/calculation_method_helper.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({Key? key}) : super(key: key);

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final Map<String, int> _delays = {
    'fajr': 25,
    'dhuhr': 15,
    'asr': 15,
    'maghrib': 10,
    'isha': 15,
  };

  final Map<String, String> _prayerNames = {
    'fajr': 'الفجر',
    'dhuhr': 'الظهر',
    'asr': 'العصر',
    'maghrib': 'المغرب',
    'isha': 'العشاء',
  };

  final Map<String, int> _offsets = {
    'fajr': 0,
    'sunrise': 0,
    'dhuhr': 0,
    'asr': 0,
    'maghrib': 0,
    'isha': 0,
  };

  final Map<String, String> _allPrayerNames = {
    'fajr': 'الفجر',
    'sunrise': 'الشروق',
    'dhuhr': 'الظهر',
    'asr': 'العصر',
    'maghrib': 'المغرب',
    'isha': 'العشاء',
  };

  bool _isLoading = true;
  bool _isIqamaEnabled = true;
  bool _isDstEnabled = false;
  bool _isAzkarReminderEnabled = true;
  String _calculationMethod = 'auto';
  String _madhab = 'shafi';
  String _adhanStyle = 'alarm';

  // زوايا الحساب المخصصة
  double _customFajrAngle = 18.0;
  double _customIshaAngle = 17.0;

  // الموقع الجغرافي المخزن
  String? _cachedCity;
  String? _cachedCountry;
  double? _cachedLat;
  double? _cachedLng;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final getUseCase = sl<GetIqamaDelaysUseCase>();
    final prefs = sl<SharedPreferences>();
    final savedDelays = await getUseCase.execute();

    String? city;
    String? country;
    double? lat;
    double? lng;
    try {
      final getCachedLocationUseCase = sl<GetCachedLocationUseCase>();
      final locResult = await getCachedLocationUseCase();
      locResult.fold((_) => null, (loc) {
        city = loc.city;
        country = loc.country;
        lat = loc.latitude;
        lng = loc.longitude;
      });
    } catch (_) {}

    if (mounted) {
      setState(() {
        _delays.addAll(savedDelays);
        _isIqamaEnabled = prefs.getBool('isIqamaEnabled') ?? true;
        _isDstEnabled = (prefs.getInt('dst_offset_minutes') ?? 0) > 0;
        _isAzkarReminderEnabled =
            prefs.getBool('isAzkarReminderEnabled') ?? true;
        _calculationMethod = prefs.getString('calculation_method') ?? 'auto';
        _madhab = prefs.getString('madhab') ?? 'shafi';
        _adhanStyle = prefs.getString('adhanStyle') ?? 'alarm';

        _customFajrAngle = prefs.getDouble('custom_fajr_angle') ?? 18.0;
        _customIshaAngle = prefs.getDouble('custom_isha_angle') ?? 17.0;

        _offsets['fajr'] = prefs.getInt('prayer_offset_fajr') ?? 0;
        _offsets['sunrise'] = prefs.getInt('prayer_offset_sunrise') ?? 0;
        _offsets['dhuhr'] = prefs.getInt('prayer_offset_dhuhr') ?? 0;
        _offsets['asr'] = prefs.getInt('prayer_offset_asr') ?? 0;
        _offsets['maghrib'] = prefs.getInt('prayer_offset_maghrib') ?? 0;
        _offsets['isha'] = prefs.getInt('prayer_offset_isha') ?? 0;

        _cachedCity = city;
        _cachedCountry = country;
        _cachedLat = lat;
        _cachedLng = lng;
        _isLoading = false;
      });
    }
  }

  Future<void> _saveSettings() async {
    final saveUseCase = sl<SaveIqamaDelaysUseCase>();
    final prefs = sl<SharedPreferences>();

    await saveUseCase.execute(_delays);
    await prefs.setBool('isIqamaEnabled', _isIqamaEnabled);
    await prefs.setBool('isAzkarReminderEnabled', _isAzkarReminderEnabled);
    await prefs.setString('calculation_method', _calculationMethod);
    await prefs.setString('madhab', _madhab);
    await prefs.setString('adhanStyle', _adhanStyle);

    // حفظ زوايا الحساب المخصصة
    await prefs.setDouble('custom_fajr_angle', _customFajrAngle);
    await prefs.setDouble('custom_isha_angle', _customIshaAngle);

    // حفظ إزاحات دقائق الصلوات
    await prefs.setInt('prayer_offset_fajr', _offsets['fajr'] ?? 0);
    await prefs.setInt('prayer_offset_sunrise', _offsets['sunrise'] ?? 0);
    await prefs.setInt('prayer_offset_dhuhr', _offsets['dhuhr'] ?? 0);
    await prefs.setInt('prayer_offset_asr', _offsets['asr'] ?? 0);
    await prefs.setInt('prayer_offset_maghrib', _offsets['maghrib'] ?? 0);
    await prefs.setInt('prayer_offset_isha', _offsets['isha'] ?? 0);

    // مسح الكاش ده هيخلي الـ Cubit يعتبر إنه مفيش إشعارات متجدولة، فيمسح القديم ويـ schedule من الأول
    await prefs.remove('scheduled_until_date');

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم حفظ الإعدادات وتحديث مواقيت الصلاة فوراً!',
            style: GoogleFonts.cairo(),
          ),
          backgroundColor: AppColors.secondaryGold,
        ),
      );
      // نستدعي الدالة الصريحة اللي بتمسح وتجدول من الكاش فوراً بذكاء
      context.read<PrayerTimesCubit>().forceReschedule();
    }
  }

  String _getOffsetsSummary() {
    final nonZero = _offsets.values.where((v) => v != 0).length;
    if (nonZero == 0) return 'الافتراضي (0 دقيقة)';
    return 'تم تعديل $nonZero أوقات';
  }

  /// إرجاع اسم طريقة الحساب المعروضة في الشاشة مع كشف الطريقة التلقائية بين قوسين
  String _getCalculationMethodDisplay() {
    final baseName =
        CalculationMethodHelper.methodsMap[_calculationMethod] ??
        _calculationMethod;
    if (_calculationMethod == 'auto') {
      final detected = _getAutoDetectedMethodName();
      if (detected != null && detected.isNotEmpty) {
        return '$baseName ($detected)';
      }
    }
    return baseName;
  }

  /// معرفة الطريقة التي يختارها التطبيق تلقائياً بناءً على الدولة أو الإحداثيات الحالية
  String? _getAutoDetectedMethodName() {
    final String? effectiveCountry = CalculationMethodHelper.resolveCountryCode(
      _cachedCountry,
      _cachedLat,
      _cachedLng,
    );
    if (effectiveCountry != null && effectiveCountry.isNotEmpty) {
      final methodId = CalculationMethodHelper.getMethodForCountry(
        effectiveCountry,
      );
      return CalculationMethodHelper.methodsMap[methodId];
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.watch<ThemeCubit>().state.isDark;
    final textColor = isDark ? AppColors.silverMarble : const Color(0xFF1A1208);
    final cardColor = isDark
        ? AppColors.deepBackground
        : const Color(0xFFFFF8EC);
    final dividerColor = isDark ? Colors.white12 : const Color(0xFFE8D9B5);

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'الإعدادات',
          style: GoogleFonts.cairo(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: AppColors.secondaryGold),
      ),
      body: _isLoading
          ? const Center(
              child:  AppLoader(),
            )
          : RefreshIndicator(
              color: AppColors.secondaryGold,
              onRefresh: () async {
                await _loadSettings();
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // ── Theme Settings ──────────────────────────────────────────
                    _buildSectionTitle('المظهر والتخصيص', textColor),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.secondaryGold.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          // App Theme
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.dark_mode_rounded,
                                  color: AppColors.secondaryGold,
                                  size: 22,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    isDark ? 'الوضع الليلي' : 'الوضع النهاري',
                                    style: GoogleFonts.cairo(
                                      color: textColor,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Transform.scale(
                                  scale: 0.85,
                                  child: Switch(
                                    value: isDark,
                                    activeColor: AppColors.secondaryGold,
                                    activeTrackColor: AppColors.secondaryGold
                                        .withOpacity(0.3),
                                    inactiveThumbColor: const Color(0xFF7A6840),
                                    inactiveTrackColor: const Color(0xFFE8D9B5),
                                    onChanged: (_) => context
                                        .read<ThemeCubit>()
                                        .toggleTheme(),
                                  ),
                                ),
                                Icon(
                                  isDark
                                      ? Icons.nights_stay_rounded
                                      : Icons.wb_sunny_rounded,
                                  color: isDark
                                      ? AppColors.silverMarble.withOpacity(0.4)
                                      : AppColors.secondaryGold,
                                  size: 22,
                                ),
                              ],
                            ),
                          ),
                          Divider(color: dividerColor, height: 1),
                          // Quran Theme
                          InkWell(
                            onTap: () {
                              showModalBottomSheet(
                                context: context,
                                isScrollControlled: true,
                                backgroundColor: Colors.transparent,
                                builder: (context) =>
                                    const hafiz_quran_theme.QuranThemeBottomSheet(),
                              );
                            },
                            borderRadius: const BorderRadius.vertical(
                              bottom: Radius.circular(16),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.menu_book_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'تغيير مظهر خلفية المصحف',
                                      style: GoogleFonts.cairo(
                                        color: textColor,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),

                    // ── Focus Mode Settings ──────────────────────────────────────────
                    _buildSectionTitle('وضع التركيز وحماية الأوراد', textColor),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.secondaryGold.withValues(alpha: 0.3),
                          width: 1,
                        ),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const FocusModeSettingsScreen(),
                              ),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppColors.secondaryGold.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.shield_outlined,
                                    color: AppColors.secondaryGold,
                                    size: 26,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'وضع التركيز (حماية الأوراد)',
                                        style: GoogleFonts.cairo(
                                          color: textColor,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'حماية أوقات الأذكار والقرآن بحجب المشتتات',
                                        style: GoogleFonts.cairo(
                                          color: textColor.withValues(alpha: 0.6),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  color: AppColors.secondaryGold,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),

                    // ── Notifications Settings ──────────────────────────────────────────
                    _buildSectionTitle('إعدادات الإشعارات', textColor),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.secondaryGold.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // -- Subcategory: Adhan --
                          _buildSubcategoryHeader(
                            'إعدادات الأذان والتنبيهات',
                            textColor,
                            dividerColor,
                          ),
                          InkWell(
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => const PrayerAlarmSettingsScreen(),
                                ),
                              );
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.notifications_active_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 24,
                                  ),
                                  const SizedBox(width: 14),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'تنبيهات الصلوات الخمس والأذان',
                                          style: GoogleFonts.cairo(
                                            color: textColor,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          'التحكم المستقل بكل صلاة، مستوى الصوت، والاهتزاز',
                                          style: GoogleFonts.cairo(
                                            color: textColor.withOpacity(0.6),
                                            fontSize: 13,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // -- Subcategory: Iqama --
                          _buildSubcategoryHeader(
                            'تنبيهات الإقامة',
                            textColor,
                            dividerColor,
                          ),
                          // Iqama Toggle
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.notifications_active_rounded,
                                  color: AppColors.secondaryGold,
                                  size: 22,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'تفعيل تنبيهات الإقامة',
                                    style: GoogleFonts.cairo(
                                      color: textColor,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                Transform.scale(
                                  scale: 0.85,
                                  child: Switch(
                                    value: _isIqamaEnabled,
                                    activeColor: AppColors.secondaryGold,
                                    activeTrackColor: AppColors.secondaryGold
                                        .withOpacity(0.3),
                                    inactiveThumbColor: const Color(0xFF7A6840),
                                    inactiveTrackColor: const Color(0xFFE8D9B5),
                                    onChanged: (val) {
                                      setState(() => _isIqamaEnabled = val);
                                      _saveSettings();
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(
                            color: dividerColor,
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                          ),
                          // Iqama Delays
                          InkWell(
                            onTap: _showIqamaDelaysDialog,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.edit_calendar_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'تعديل أوقات تأخير الإقامة',
                                      style: GoogleFonts.cairo(
                                        color: textColor,
                                        fontSize: 16,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // -- Subcategory: Azkar --
                          _buildSubcategoryHeader(
                            'إشعارات الأذكار',
                            textColor,
                            dividerColor,
                          ),
                          // Azkar Reminder
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.notifications_active_rounded,
                                  color: AppColors.secondaryGold,
                                  size: 22,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'تفعيل إشعارات الأذكار',
                                        style: GoogleFonts.cairo(
                                          color: textColor,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        'أذكار الصباح والمساء وبعد الصلاة',
                                        style: GoogleFonts.cairo(
                                          color: textColor.withOpacity(0.6),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Transform.scale(
                                  scale: 0.85,
                                  child: Switch(
                                    value: _isAzkarReminderEnabled,
                                    activeColor: AppColors.secondaryGold,
                                    activeTrackColor: AppColors.secondaryGold
                                        .withOpacity(0.3),
                                    inactiveThumbColor: const Color(0xFF7A6840),
                                    inactiveTrackColor: const Color(0xFFE8D9B5),
                                    onChanged: (val) {
                                      setState(
                                        () => _isAzkarReminderEnabled = val,
                                      );
                                      _saveSettings();
                                    },
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),

                    // ── Geographic Location Settings ──────────────────────────────
                    _buildSectionTitle('الموقع الجغرافي', textColor),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.secondaryGold.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            child: Row(
                              children: [
                                const Icon(
                                  Icons.place_rounded,
                                  color: AppColors.secondaryGold,
                                  size: 24,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'الموقع الحالي لحساب المواقيت',
                                        style: GoogleFonts.cairo(
                                          color: textColor,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      Text(
                                        (_cachedCity != null &&
                                                _cachedCity!.isNotEmpty)
                                            ? '$_cachedCity${_cachedCountry != null && _cachedCountry!.isNotEmpty ? "، $_cachedCountry" : ""}'
                                            : 'جاري تحديد الموقع...',
                                        style: GoogleFonts.cairo(
                                          color: AppColors.secondaryGold,
                                          fontSize: 13,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Divider(
                            color: dividerColor,
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                          ),
                          // Manual Pick Tile
                          // GPS Auto Detect Tile
                          InkWell(
                            onTap: () async {
                              final cubit = context.read<PrayerTimesCubit>();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'جاري جلب الموقع تلقائيًا عبر GPS...',
                                    style: GoogleFonts.cairo(),
                                  ),
                                  backgroundColor: AppColors.secondaryGold,
                                  duration: const Duration(seconds: 2),
                                ),
                              );
                              PrayerTimesGpsActionRequired? gpsIssue;
                              final sub = cubit.stream.listen((s) {
                                if (s is PrayerTimesGpsActionRequired) {
                                  gpsIssue = s;
                                }
                              });
                              try {
                                await cubit.fetchPrayerTimesByLocation(
                                  forceRefresh: true,
                                  forceRescheduleAlarms: true,
                                );
                              } finally {
                                await sub.cancel();
                              }
                              if (!context.mounted) return;
                              if (gpsIssue != null) {
                                bool openManual = false;
                                await showGpsActionRequiredDialog(
                                  context,
                                  reason: gpsIssue!.reason,
                                  hasCachedLocation:
                                      gpsIssue!.hasCachedLocation,
                                  forceRescheduleAlarms: true,
                                  onChooseManual: () => openManual = true,
                                );
                                if (openManual && context.mounted) {
                                  await showDialog<bool>(
                                    context: context,
                                    builder: (_) => const ManualLocationDialog(
                                      isFromSettings: true,
                                    ),
                                  );
                                }
                              }
                              if (mounted) _loadSettings();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.my_location_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'استخدام التحديد التلقائي (GPS)',
                                      style: GoogleFonts.cairo(
                                        color: textColor,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Divider(
                            color: dividerColor,
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                          ),

                          // Warning Note inside Location Card
                          InkWell(
                            onTap: () async {
                              final changed = await showDialog<bool>(
                                context: context,
                                builder: (context) =>
                                    const ManualLocationDialog(
                                      isFromSettings: true,
                                    ),
                              );
                              if (changed == true || mounted) {
                                _loadSettings();
                              }
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.edit_location_alt_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'اختيار بلد الإقامة والمدينة يدويًا',
                                      style: GoogleFonts.cairo(
                                        color: textColor,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),

                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.amber.withOpacity(0.08),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: Colors.amber.withOpacity(0.3),
                                ),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(
                                    Icons.warning_amber_rounded,
                                    color: Colors.amber,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'تنبيه: عند تحديد الموقع يدويًا، يتم تثبيت حساب المواقيت على هذه المدينة. في حال السفر أو الانتقال لبلد آخر، يجب تحديث الموقع يدويًا أو تفعيل التحديد التلقائي (GPS).',
                                      style: GoogleFonts.cairo(
                                        color: textColor.withOpacity(0.75),
                                        fontSize: 12,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),

                    // ── Prayer Calculation Settings ──────────────────────────────────────────
                    _buildSectionTitle('إعدادات حساب أوقات الصلاة', textColor),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.secondaryGold.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap: _showCalculationMethodDialog,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.calculate_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'طريقة الحساب',
                                          style: GoogleFonts.cairo(
                                            color: textColor,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          _getCalculationMethodDisplay(),
                                          style: GoogleFonts.cairo(
                                            color: textColor.withOpacity(0.6),
                                            fontSize: 13,
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // خيار تعديل الزوايا المخصصة (يظهر إذا كانت الطريقة 'custom')
                          if (_calculationMethod == 'custom') ...[
                            Divider(
                              color: dividerColor,
                              height: 1,
                              indent: 16,
                              endIndent: 16,
                            ),
                            InkWell(
                              onTap: _showCustomAnglesDialog,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 16,
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.straighten_rounded,
                                      color: AppColors.secondaryGold,
                                      size: 22,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'زوايا الفجر والعشاء المخصصة',
                                            style: GoogleFonts.cairo(
                                              color: textColor,
                                              fontSize: 15,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                          Text(
                                            'الفجر: ${_customFajrAngle.toStringAsFixed(1)}° | العشاء: ${_customIshaAngle.toStringAsFixed(1)}°',
                                            style: GoogleFonts.cairo(
                                              color: AppColors.secondaryGold,
                                              fontSize: 13,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const Icon(
                                      Icons.arrow_forward_ios_rounded,
                                      color: AppColors.secondaryGold,
                                      size: 16,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                          Divider(
                            color: dividerColor,
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                          ),
                          InkWell(
                            onTap: _showMadhabDialog,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.account_balance_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'المذهب الفقهي (لصلاة العصر)',
                                          style: GoogleFonts.cairo(
                                            color: textColor,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          CalculationMethodHelper
                                                  .madhabsMap[_madhab] ??
                                              '',
                                          style: GoogleFonts.cairo(
                                            color: textColor.withOpacity(0.6),
                                            fontSize: 13,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          Divider(
                            color: dividerColor,
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                          ),
                          // خيار تعديل دقائق الصلوات (الإزاحة)
                          InkWell(
                            onTap: _showPrayerOffsetsDialog,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.tune_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 22,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          'تعديل دقائق الصلوات (الإزاحة)',
                                          style: GoogleFonts.cairo(
                                            color: textColor,
                                            fontSize: 15,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          _getOffsetsSummary(),
                                          style: GoogleFonts.cairo(
                                            color: textColor.withOpacity(0.6),
                                            fontSize: 13,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    color: AppColors.secondaryGold,
                                    size: 16,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 28),

                    // ── Time Settings ──────────────────────────────────────────
                    _buildSectionTitle('إعدادات الوقت', textColor),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.secondaryGold.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.access_time_rounded,
                              color: AppColors.secondaryGold,
                              size: 22,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'تقديم ساعة (التوقيت الصيفي)',
                                    style: GoogleFonts.cairo(
                                      color: textColor,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  Text(
                                    'فعّله إذا كانت المواقيت متأخرة ساعة',
                                    style: GoogleFonts.cairo(
                                      color: textColor.withOpacity(0.6),
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Transform.scale(
                              scale: 0.85,
                              child: Switch(
                                value: _isDstEnabled,
                                activeColor: AppColors.secondaryGold,
                                activeTrackColor: AppColors.secondaryGold
                                    .withOpacity(0.3),
                                inactiveThumbColor: const Color(0xFF7A6840),
                                inactiveTrackColor: const Color(0xFFE8D9B5),
                                onChanged: (val) => _handleDstToggle(val),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),

                    // ── App Permissions Diagnostic ───────────────────────────────────
                    _buildSectionTitle('صلاحيات وتشغيل التطبيق', textColor),
                    const SizedBox(height: 12),
                    Container(
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppColors.secondaryGold.withOpacity(0.3),
                          width: 1,
                        ),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const AppPermissionsScreen(),
                              ),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 16,
                            ),
                            child: Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: AppColors.secondaryGold.withOpacity(0.15),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: const Icon(
                                    Icons.verified_user_outlined,
                                    color: AppColors.secondaryGold,
                                    size: 26,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'فحص صلاحيات التطبيق',
                                        style: GoogleFonts.cairo(
                                          color: textColor,
                                          fontSize: 15,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'التأكد من أذونات الأذان، المنبهات، الخلفية، ووضع التركيز',
                                        style: GoogleFonts.cairo(
                                          color: textColor.withOpacity(0.6),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const Icon(
                                  Icons.arrow_forward_ios_rounded,
                                  color: AppColors.secondaryGold,
                                  size: 16,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 28),

                    // ── About App & Developer ──────────────────────────────────────────
                    _buildSectionTitle('عن التطبيق', textColor),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const AboutAppScreen(),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.secondaryGold.withOpacity(0.3),
                            width: 1,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 16,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                color: AppColors.secondaryGold,
                                size: 22,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'معلومات عن التطبيق والمطور',
                                  style: GoogleFonts.cairo(
                                    color: textColor,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.arrow_forward_ios_rounded,
                                color: AppColors.secondaryGold,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    InkWell(
                      onTap: () {
                        RatingReminderService.showRatingDialog(context);
                      },
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppColors.secondaryGold.withOpacity(0.3),
                            width: 1,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 16,
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.star_rounded,
                                color: AppColors.secondaryGold,
                                size: 24,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'تقييم التطبيق على متجر Google Play',
                                  style: GoogleFonts.cairo(
                                    color: textColor,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              const Icon(
                                Icons.arrow_forward_ios_rounded,
                                color: AppColors.secondaryGold,
                                size: 16,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
          ),
    );
  }

  /// عرض ديالوج تعديل أوقات الإقامة
  void _showIqamaDelaysDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDark = context.watch<ThemeCubit>().state.isDark;
            final textColor = isDark
                ? AppColors.silverMarble
                : const Color(0xFF1A1208);
            final cardColor = isDark
                ? AppColors.deepBackground
                : const Color(0xFFFFF8EC);
            final dividerColor = isDark
                ? Colors.white12
                : const Color(0xFFE8D9B5);

            return AlertDialog(
              backgroundColor: cardColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: Center(
                child: Text(
                  'تأخير الإقامة (بالدقائق)',
                  style: GoogleFonts.cairo(
                    fontWeight: FontWeight.bold,
                    color: AppColors.secondaryGold,
                    fontSize: 20,
                  ),
                ),
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: _prayerNames.entries.map((entry) {
                    final key = entry.key;
                    final name = entry.value;
                    return Column(
                      children: [
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.access_time_filled_rounded,
                            color: AppColors.secondaryGold,
                            size: 22,
                          ),
                          title: Text(
                            name,
                            style: GoogleFonts.cairo(
                              fontSize: 16,
                              color: textColor,
                            ),
                          ),
                          trailing: DropdownButton<int>(
                            value: _delays[key],
                            dropdownColor: isDark
                                ? AppColors.deepBackground
                                : const Color(0xFFFFF8EC),
                            underline: const SizedBox.shrink(),
                            style: GoogleFonts.cairo(
                              color: AppColors.secondaryGold,
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                            items: [5, 10, 15, 20, 25, 30]
                                .map(
                                  (v) => DropdownMenuItem<int>(
                                    value: v,
                                    child: Text('$v دقيقة'),
                                  ),
                                )
                                .toList(),
                            onChanged: (v) {
                              if (v != null) {
                                setDialogState(() => _delays[key] = v);
                                setState(() => _delays[key] = v);
                              }
                            },
                          ),
                        ),
                        if (key != 'isha') Divider(color: dividerColor),
                      ],
                    );
                  }).toList(),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(
                    'إلغاء',
                    style: GoogleFonts.cairo(color: Colors.grey),
                  ),
                ),
                ElevatedButton(
                  onPressed: () {
                    _saveSettings();
                    Navigator.pop(context);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondaryGold,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    'حفظ',
                    style: GoogleFonts.cairo(
                      color: AppColors.primaryBlack,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// معالجة تبديل التوقيت الصيفي مع AlertDialog تحذيري عند التفعيل
  void _handleDstToggle(bool newValue) {
    if (newValue) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: AppColors.secondaryGold,
                size: 28,
              ),
              const SizedBox(width: 8),
              Text(
                'تنبيه',
                style: GoogleFonts.cairo(
                  fontWeight: FontWeight.bold,
                  color: AppColors.secondaryGold,
                ),
              ),
            ],
          ),
          content: Text(
            'لا تقم بتفعيل هذا الخيار إلا إذا كانت مواقيت الصلاة متأخرة بساعة كاملة عن توقيتك المحلي.\n\nتفعيله مع التحديث التلقائي لهاتفك قد يؤدي لزيادة الوقت بساعتين.',
            style: GoogleFonts.cairo(height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(
                'إلغاء',
                style: GoogleFonts.cairo(
                  color: Colors.grey,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.secondaryGold,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () {
                Navigator.of(ctx).pop();
                _applyDstChange(true);
              },
              child: Text(
                'تأكيد',
                style: GoogleFonts.cairo(
                  color: AppColors.primaryBlack,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      _applyDstChange(false);
    }
  }

  /// تطبيق تغيير التوقيت الصيفي وحفظه وإعادة جدولة الإشعارات
  Future<void> _applyDstChange(bool enabled) async {
    final prefs = sl<SharedPreferences>();
    setState(() => _isDstEnabled = enabled);
    await prefs.setInt('dst_offset_minutes', enabled ? 60 : 0);
    await prefs.remove('scheduled_until_date');

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            enabled
                ? 'تم تفعيل التوقيت الصيفي (+60 دقيقة)'
                : 'تم إيقاف التوقيت الصيفي',
            style: GoogleFonts.cairo(),
          ),
          backgroundColor: AppColors.secondaryGold,
        ),
      );
      context.read<PrayerTimesCubit>().forceReschedule();
    }
  }

  Widget _buildSectionTitle(String title, Color color) {
    return Text(
      title,
      style: GoogleFonts.cairo(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: AppColors.secondaryGold,
      ),
    );
  }

  Widget _buildSubcategoryHeader(
    String title,
    Color textColor,
    Color dividerColor,
  ) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.secondaryGold.withOpacity(0.05),
        border: Border(bottom: BorderSide(color: dividerColor, width: 0.5)),
      ),
      child: Text(
        title,
        style: GoogleFonts.cairo(
          fontSize: 14,
          fontWeight: FontWeight.bold,
          color: AppColors.secondaryGold,
        ),
      ),
    );
  }

  /// حوار اختيار طريقة حساب مواقيت الصلاة
  void _showCalculationMethodDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDark = context.watch<ThemeCubit>().state.isDark;
            final textColor = isDark
                ? AppColors.silverMarble
                : const Color(0xFF1A1208);
            final cardColor = isDark
                ? AppColors.deepBackground
                : const Color(0xFFFFF8EC);

            return AlertDialog(
              backgroundColor: cardColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: Center(
                child: Text(
                  'طريقة حساب مواقيت الصلاة',
                  style: GoogleFonts.cairo(
                    fontWeight: FontWeight.bold,
                    color: AppColors.secondaryGold,
                    fontSize: 18,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: ListView(
                  shrinkWrap: true,
                  children: CalculationMethodHelper.methodsMap.entries.map((
                    entry,
                  ) {
                    String title = entry.value;
                    if (entry.key == 'auto') {
                      final autoDetected = _getAutoDetectedMethodName();
                      if (autoDetected != null && autoDetected.isNotEmpty) {
                        title = '${entry.value} ($autoDetected)';
                      }
                    }
                    return RadioListTile<String>(
                      activeColor: AppColors.secondaryGold,
                      title: Text(
                        title,
                        style: GoogleFonts.cairo(
                          fontSize: 14,
                          color: textColor,
                        ),
                      ),
                      value: entry.key,
                      groupValue: _calculationMethod,
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => _calculationMethod = val);
                          setState(() => _calculationMethod = val);
                          _saveSettings();
                          Navigator.pop(context);
                          if (val == 'custom') {
                            _showCustomAnglesDialog();
                          }
                        }
                      },
                    );
                  }).toList(),
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// حوار إدخال زوايا الفجر والعشاء المخصصة
  void _showCustomAnglesDialog() {
    showDialog(
      context: context,
      builder: (context) => _CustomAnglesDialog(
        initialFajrAngle: _customFajrAngle,
        initialIshaAngle: _customIshaAngle,
        onSave: (fajr, isha) {
          setState(() {
            _customFajrAngle = fajr;
            _customIshaAngle = isha;
          });
          _saveSettings();
        },
      ),
    );
  }

  /// حوار تعديل دقائق الصلوات (الإزاحة)
  void _showPrayerOffsetsDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDark = context.watch<ThemeCubit>().state.isDark;
            final textColor = isDark
                ? AppColors.silverMarble
                : const Color(0xFF1A1208);
            final cardColor = isDark
                ? AppColors.deepBackground
                : const Color(0xFFFFF8EC);

            return AlertDialog(
              backgroundColor: cardColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: Center(
                child: Text(
                  'تعديل دقائق الصلوات (الإزاحة)',
                  style: GoogleFonts.cairo(
                    fontWeight: FontWeight.bold,
                    color: AppColors.secondaryGold,
                    fontSize: 18,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: Colors.amber.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.amber.withOpacity(0.3),
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.warning_amber_rounded,
                              color: Colors.amber,
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'تنبيه: يتم حساب هذه الدقائق كإزاحة إضافية عن وقت الصلاة الفلكي المحسوب. إذا انتقلت لمدينة أو دولة أخرى، قد تحتاج لتحديث هذه القيم أو إرجاعها إلى الصفر.',
                                style: GoogleFonts.cairo(
                                  color: textColor.withOpacity(0.75),
                                  fontSize: 11,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      ..._allPrayerNames.entries.map((entry) {
                        final key = entry.key;
                        final name = entry.value;
                        final val = _offsets[key] ?? 0;
                        final displayVal = val > 0
                            ? '+$val د'
                            : val < 0
                            ? '$val د'
                            : '0 د';

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  name,
                                  style: GoogleFonts.cairo(
                                    color: textColor,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.remove_circle_outline,
                                  color: AppColors.secondaryGold,
                                ),
                                onPressed: () {
                                  if (val > -30) {
                                    setDialogState(
                                      () => _offsets[key] = val - 1,
                                    );
                                    setState(() => _offsets[key] = val - 1);
                                  }
                                },
                              ),
                              SizedBox(
                                width: 50,
                                child: Text(
                                  displayVal,
                                  textAlign: TextAlign.center,
                                  style: GoogleFonts.cairo(
                                    color: val != 0
                                        ? AppColors.secondaryGold
                                        : textColor.withOpacity(0.6),
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.add_circle_outline,
                                  color: AppColors.secondaryGold,
                                ),
                                onPressed: () {
                                  if (val < 30) {
                                    setDialogState(
                                      () => _offsets[key] = val + 1,
                                    );
                                    setState(() => _offsets[key] = val + 1);
                                  }
                                },
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    setDialogState(() {
                      for (final k in _offsets.keys) {
                        _offsets[k] = 0;
                      }
                    });
                    setState(() {
                      for (final k in _offsets.keys) {
                        _offsets[k] = 0;
                      }
                    });
                    _saveSettings();
                    Navigator.pop(context);
                  },
                  child: Text(
                    'تصفير الكل',
                    style: GoogleFonts.cairo(color: Colors.redAccent),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondaryGold,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () {
                    _saveSettings();
                    Navigator.pop(context);
                  },
                  child: Text(
                    'حفظ',
                    style: GoogleFonts.cairo(
                      color: AppColors.primaryBlack,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showMadhabDialog() {
    showDialog(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final isDark = context.watch<ThemeCubit>().state.isDark;
            final textColor = isDark
                ? AppColors.silverMarble
                : const Color(0xFF1A1208);
            final cardColor = isDark
                ? AppColors.deepBackground
                : const Color(0xFFFFF8EC);

            return AlertDialog(
              backgroundColor: cardColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
              ),
              title: Center(
                child: Text(
                  'المذهب الفقهي (لصلاة العصر)',
                  style: GoogleFonts.cairo(
                    fontWeight: FontWeight.bold,
                    color: AppColors.secondaryGold,
                    fontSize: 18,
                  ),
                  textAlign: TextAlign.center,
                ),
              ),
              content: SizedBox(
                width: double.maxFinite,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: CalculationMethodHelper.madhabsMap.entries.map((
                    entry,
                  ) {
                    return RadioListTile<String>(
                      activeColor: AppColors.secondaryGold,
                      title: Text(
                        entry.value,
                        style: GoogleFonts.cairo(
                          fontSize: 15,
                          color: textColor,
                        ),
                      ),
                      value: entry.key,
                      groupValue: _madhab,
                      onChanged: (val) {
                        if (val != null) {
                          setDialogState(() => _madhab = val);
                          setState(() => _madhab = val);
                          _saveSettings();
                          Navigator.pop(context);
                        }
                      },
                    );
                  }).toList(),
                ),
              ),
            );
          },
        );
      },
    );
  }


}

class _CustomAnglesDialog extends StatefulWidget {
  final double initialFajrAngle;
  final double initialIshaAngle;
  final void Function(double fajr, double isha) onSave;

  const _CustomAnglesDialog({
    required this.initialFajrAngle,
    required this.initialIshaAngle,
    required this.onSave,
  });

  @override
  State<_CustomAnglesDialog> createState() => _CustomAnglesDialogState();
}

class _CustomAnglesDialogState extends State<_CustomAnglesDialog> {
  late final TextEditingController _fajrController;
  late final TextEditingController _ishaController;

  @override
  void initState() {
    super.initState();
    _fajrController = TextEditingController(
      text: widget.initialFajrAngle.toString(),
    );
    _ishaController = TextEditingController(
      text: widget.initialIshaAngle.toString(),
    );
  }

  @override
  void dispose() {
    _fajrController.dispose();
    _ishaController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = context.watch<ThemeCubit>().state.isDark;
    final textColor = isDark
        ? AppColors.silverMarble
        : const Color(0xFF1A1208);
    final cardColor = isDark
        ? AppColors.deepBackground
        : const Color(0xFFFFF8EC);

    return AlertDialog(
      backgroundColor: cardColor,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
      ),
      title: Center(
        child: Text(
          'زوايا الفجر والعشاء المخصصة',
          style: GoogleFonts.cairo(
            fontWeight: FontWeight.bold,
            color: AppColors.secondaryGold,
            fontSize: 18,
          ),
          textAlign: TextAlign.center,
        ),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'زاوية الفجر (بالدرجات - الافتراضي 18.0°):',
              style: GoogleFonts.cairo(
                color: textColor,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _fajrController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: GoogleFonts.cairo(color: textColor),
              decoration: InputDecoration(
                suffixText: '°',
                suffixStyle: GoogleFonts.cairo(
                  color: AppColors.secondaryGold,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: AppColors.secondaryGold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'زاوية العشاء (بالدرجات - الافتراضي 17.0°):',
              style: GoogleFonts.cairo(
                color: textColor,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _ishaController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: GoogleFonts.cairo(color: textColor),
              decoration: InputDecoration(
                suffixText: '°',
                suffixStyle: GoogleFonts.cairo(
                  color: AppColors.secondaryGold,
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(
                    color: AppColors.secondaryGold,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.amber.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: Colors.amber.withValues(alpha: 0.3),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: Colors.amber,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'تنبيه: زوايا الفجر والعشاء تحدد لحظة دخول الوقت شرعاً وفلكياً بناءً على انخفاض الشمس. هذه الزوايا محددة بدقة من قِبل الهيئات الرسمية لكل دولة. إذا انتقلت لدولة أخرى، يُنصح باختيار الطريقة التلقائية أو المعيار الرسمي لتلك الدولة.',
                      style: GoogleFonts.cairo(
                        color: textColor.withValues(alpha: 0.75),
                        fontSize: 11,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(
            'إلغاء',
            style: GoogleFonts.cairo(
              color: textColor.withValues(alpha: 0.6),
            ),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.secondaryGold,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: () {
            final fajr = double.tryParse(_fajrController.text.trim());
            final isha = double.tryParse(_ishaController.text.trim());
            if (fajr != null && isha != null && fajr > 0 && isha > 0) {
              widget.onSave(fajr, isha);
              Navigator.pop(context);
            }
          },
          child: Text(
            'حفظ وتطبيق',
            style: GoogleFonts.cairo(
              color: AppColors.primaryBlack,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }
}
