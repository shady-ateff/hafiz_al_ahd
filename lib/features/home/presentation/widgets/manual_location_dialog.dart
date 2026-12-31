import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';
import 'package:hafiz_al_ahd/core/utils/calculation_method_helper.dart';
import 'package:hafiz_al_ahd/core/widgets/app_loader.dart';
import 'package:hafiz_al_ahd/features/home/data/datasources/arabic_cities_data_source.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_cubit.dart';

class ManualLocationDialog extends StatefulWidget {
  final bool isFromSettings;
  final ArabicCitiesDataSource? citiesDataSource;

  const ManualLocationDialog({
    super.key,
    this.isFromSettings = false,
    this.citiesDataSource,
  });

  @override
  State<ManualLocationDialog> createState() => _ManualLocationDialogState();
}

class _ManualLocationDialogState extends State<ManualLocationDialog> {
  late final ArabicCitiesDataSource _dataSource;

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _latController = TextEditingController();
  final TextEditingController _lngController = TextEditingController();
  final TextEditingController _customCityController = TextEditingController();

  Timer? _searchDebounce;

  List<OfflineCountry> _countries = const [];
  OfflineCountry? _selectedCountry;
  OfflineCity? _selectedCity;
  List<OfflineCity> _searchResults = const [];

  bool _isLoadingLocal = true;
  bool _isSearchingOnline = false;
  bool _showManualCoords = false;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _dataSource = widget.citiesDataSource ?? ArabicCitiesDataSource();
    _loadOfflineCities();
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _latController.dispose();
    _lngController.dispose();
    _customCityController.dispose();
    super.dispose();
  }

  Future<void> _loadOfflineCities() async {
    try {
      final loaded = await _dataSource.loadCountries();
      if (!mounted) return;
      OfflineCountry? defaultCountry;
      if (loaded.isNotEmpty) {
        defaultCountry = loaded.firstWhere(
          (c) => c.code == 'EG',
          orElse: () => loaded.first,
        );
      }
      setState(() {
        _countries = loaded;
        _selectedCountry = defaultCountry;
        _isLoadingLocal = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoadingLocal = false;
      });
    }
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _searchResults = const [];
        _isSearchingOnline = false;
      });
      return;
    }

    final localMatches = _dataSource.searchLocal(_countries, trimmed);
    setState(() {
      _searchResults = localMatches;
      _isSearchingOnline = localMatches.isEmpty && trimmed.length >= 2;
    });

    if (localMatches.isEmpty && trimmed.length >= 2) {
      _searchDebounce = Timer(const Duration(milliseconds: 400), () async {
        final onlineResults = await _dataSource.searchOnlineOpenMeteo(trimmed);
        if (!mounted || _searchController.text.trim() != trimmed) return;
        setState(() {
          _searchResults = onlineResults;
          _isSearchingOnline = false;
        });
      });
    }
  }

  Future<void> _confirmSelection() async {
    double lat;
    double lng;
    String cityName;
    String countryCode;
    String? timezone;

    if (_showManualCoords) {
      final parsedLat = double.tryParse(_latController.text.trim());
      final parsedLng = double.tryParse(_lngController.text.trim());
      if (parsedLat == null ||
          parsedLng == null ||
          parsedLat < -90 ||
          parsedLat > 90 ||
          parsedLng < -180 ||
          parsedLng > 180) {
        _showErrorSnackBar(
          'يرجى إدخال إحداثيات صحيحة (خط العرض -90..90، خط الطول -180..180).',
        );
        return;
      }
      lat = parsedLat;
      lng = parsedLng;
      final customLabel = _customCityController.text.trim();
      cityName = customLabel.isNotEmpty
          ? customLabel
          : '(${lat.toStringAsFixed(2)}, ${lng.toStringAsFixed(2)})';
      countryCode =
          CalculationMethodHelper.resolveCountryCode(null, lat, lng) ?? '';
      timezone = CalculationMethodHelper.getTimezoneForCountry(countryCode);
    } else {
      final city = _selectedCity;
      if (city == null) {
        _showErrorSnackBar('يرجى اختيار المدينة أولاً.');
        return;
      }
      lat = city.lat;
      lng = city.lng;
      cityName = city.name;
      countryCode =
          CalculationMethodHelper.normalizeToIsoCountryCode(city.countryCode) ??
              city.countryCode;
      timezone = city.timezone.isNotEmpty
          ? city.timezone
          : CalculationMethodHelper.getTimezoneForCountry(countryCode);
    }

    setState(() => _isSubmitting = true);

    try {
      final cubit = context.read<PrayerTimesCubit>();
      cubit.setManualTimezoneHint(timezone);

      if (mounted && Navigator.of(context).canPop()) {
        Navigator.of(context).pop(true);
      }

      await cubit.fetchPrayerTimesManually(lat, lng, cityName, countryCode);
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: GoogleFonts.cairo()),
        backgroundColor: AppColors.errorColor,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool isSearching = _searchController.text.trim().isNotEmpty;
    final List<OfflineCity> displayedCities =
        isSearching ? _searchResults : (_selectedCountry?.cities ?? const []);

    return Dialog(
      backgroundColor: AppColors.primaryBlack,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: AppColors.secondaryGold.withValues(alpha: 0.5),
          width: 1,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                widget.isFromSettings
                    ? Icons.location_on_rounded
                    : Icons.location_city_rounded,
                color: AppColors.secondaryGold,
                size: 32,
              ),
              const SizedBox(height: 6),
              Text(
                widget.isFromSettings
                    ? 'تحديد الموقع يدويًا'
                    : 'اختر مدينتك يدويًا',
                textAlign: TextAlign.center,
                style: GoogleFonts.cairo(
                  color: Colors.white,
                  fontSize: 19,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'يعمل بدون إنترنت للمدن العربية مع بحث عالمي فوري عند توفر الشبكة.',
                textAlign: TextAlign.center,
                style: GoogleFonts.cairo(
                  color: AppColors.silverMarble,
                  fontSize: 12.5,
                ),
              ),
              const SizedBox(height: 12),

              // Search Bar
              TextField(
                controller: _searchController,
                onChanged: _onSearchChanged,
                style: GoogleFonts.cairo(color: Colors.white, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'ابحث عن مدينة أو دولة...',
                  hintStyle: GoogleFonts.cairo(
                    color: AppColors.darkSilverMarble,
                    fontSize: 13,
                  ),
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    color: AppColors.secondaryGold,
                  ),
                  suffixIcon: isSearching
                      ? IconButton(
                          icon: const Icon(
                            Icons.clear_rounded,
                            color: AppColors.darkSilverMarble,
                            size: 18,
                          ),
                          onPressed: () {
                            _searchController.clear();
                            _onSearchChanged('');
                          },
                        )
                      : null,
                  filled: true,
                  fillColor: AppColors.deepBackground,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: AppColors.secondaryGold.withValues(alpha: 0.35),
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(
                      color: AppColors.secondaryGold.withValues(alpha: 0.35),
                    ),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: AppColors.lightGold),
                  ),
                ),
              ),
              const SizedBox(height: 10),

              if (_isLoadingLocal)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 28),
                  child: Center(child: AppLoader()),
                )
              else if (!_showManualCoords) ...[
                // Country Chips Row (visible when not typing a search query)
                if (!isSearching && _countries.isNotEmpty) ...[
                  SizedBox(
                    height: 38,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: _countries.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 6),
                      itemBuilder: (context, index) {
                        final country = _countries[index];
                        final bool isSelected =
                            _selectedCountry?.code == country.code;
                        return ChoiceChip(
                          label: Text(
                            country.name,
                            style: GoogleFonts.cairo(
                              fontSize: 12.5,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                              color: isSelected
                                  ? AppColors.primaryBlack
                                  : Colors.white,
                            ),
                          ),
                          selected: isSelected,
                          selectedColor: AppColors.secondaryGold,
                          backgroundColor: AppColors.deepBackground,
                          side: BorderSide(
                            color: isSelected
                                ? AppColors.lightGold
                                : AppColors.secondaryGold.withValues(alpha: 0.28),
                          ),
                          showCheckmark: false,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          onSelected: (_) {
                            setState(() {
                              _selectedCountry = country;
                              _selectedCity = null;
                            });
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                // Cities List / Search Results / Zero Dead-End Empty State
                Material(
                  color: AppColors.deepBackground,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: AppColors.secondaryGold.withValues(alpha: 0.25),
                    ),
                  ),
                  child: SizedBox(
                    height: 148,
                    child: _isSearchingOnline
                        ? const Center(child: AppLoader())
                        : displayedCities.isEmpty
                            ? _buildEmptyState()
                            : ListView.separated(
                                padding: const EdgeInsets.symmetric(vertical: 4),
                                itemCount: displayedCities.length,
                                separatorBuilder: (_, _) => Divider(
                                  height: 1,
                                  color: Colors.white.withValues(alpha: 0.06),
                                ),
                                itemBuilder: (context, index) {
                                  final city = displayedCities[index];
                                  final bool isSelected =
                                      _selectedCity?.name == city.name &&
                                      _selectedCity?.countryCode ==
                                          city.countryCode;
                                  return ListTile(
                                    dense: true,
                                    visualDensity: VisualDensity.compact,
                                    selected: isSelected,
                                    selectedTileColor: AppColors.secondaryGold
                                        .withValues(alpha: 0.18),
                                    leading: Icon(
                                      isSelected
                                          ? Icons.check_circle_rounded
                                          : Icons.location_on_outlined,
                                      color: isSelected
                                          ? AppColors.lightGold
                                          : AppColors.secondaryGold,
                                      size: 19,
                                    ),
                                    title: Text(
                                      city.name,
                                      style: GoogleFonts.cairo(
                                        color: Colors.white,
                                        fontSize: 14,
                                        fontWeight: isSelected
                                            ? FontWeight.bold
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    subtitle: (isSearching || city.isOnlineResult)
                                        ? Text(
                                            [
                                              city.countryName,
                                              if (city.adminArea != null &&
                                                  city.adminArea!.isNotEmpty)
                                                city.adminArea!,
                                            ].join(' - '),
                                            style: GoogleFonts.cairo(
                                              color: AppColors.darkSilverMarble,
                                              fontSize: 11.5,
                                            ),
                                          )
                                        : null,
                                    onTap: () {
                                      setState(() {
                                        _selectedCity = city;
                                      });
                                    },
                                  );
                                },
                              ),
                  ),
                ),
              ],

              // Expandable Manual Lat/Lng Coordinates Entry
              const SizedBox(height: 6),
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () {
                  setState(() {
                    _showManualCoords = !_showManualCoords;
                  });
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _showManualCoords
                            ? Icons.expand_less_rounded
                            : Icons.pin_drop_outlined,
                        size: 18,
                        color: AppColors.lightGold,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        _showManualCoords
                            ? 'العودة لقائمة المدن'
                            : 'إدخال الإحداثيات يدويًا (Lat / Lng)',
                        style: GoogleFonts.cairo(
                          color: AppColors.lightGold,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              if (_showManualCoords) _buildManualCoordinatesForm(),

              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondaryGold,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: _isSubmitting ? null : _confirmSelection,
                  child: _isSubmitting
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: AppLoader(),
                        )
                      : Text(
                          'تأكيد وحساب المواقيت',
                          style: GoogleFonts.cairo(
                            color: AppColors.primaryBlack,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            'جرّب البحث بالإنجليزية أو باسم أقرب مدينة رئيسية',
            textAlign: TextAlign.center,
            style: GoogleFonts.cairo(
              color: AppColors.silverMarble,
              fontSize: 12.5,
            ),
          ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () {
              final cubit = context.read<PrayerTimesCubit>();
              if (Navigator.of(context).canPop()) {
                Navigator.of(context).pop(false);
              }
              cubit.fetchPrayerTimesByLocation(
                forceRefresh: true,
                forceRescheduleAlarms: true,
              );
            },
            icon: const Icon(
              Icons.my_location_rounded,
              color: AppColors.lightGold,
              size: 18,
            ),
            label: Text(
              'تحديد بالـ GPS',
              style: GoogleFonts.cairo(
                color: AppColors.lightGold,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildManualCoordinatesForm() {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _latController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  style: GoogleFonts.cairo(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'خط العرض (Lat)',
                    labelStyle: GoogleFonts.cairo(
                      color: AppColors.silverMarble,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.deepBackground,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _lngController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  style: GoogleFonts.cairo(color: Colors.white, fontSize: 13),
                  decoration: InputDecoration(
                    labelText: 'خط الطول (Lng)',
                    labelStyle: GoogleFonts.cairo(
                      color: AppColors.silverMarble,
                      fontSize: 12,
                    ),
                    filled: true,
                    fillColor: AppColors.deepBackground,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _customCityController,
            style: GoogleFonts.cairo(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              labelText: 'اسم المدينة (اختياري)',
              labelStyle: GoogleFonts.cairo(
                color: AppColors.silverMarble,
                fontSize: 12,
              ),
              filled: true,
              fillColor: AppColors.deepBackground,
              isDense: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
