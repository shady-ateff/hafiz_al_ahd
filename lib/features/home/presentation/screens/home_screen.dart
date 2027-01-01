import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/app/app_navigator.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_states.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/location_action_dialogs.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/manual_location_dialog.dart';
import 'package:shimmer/shimmer.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/prayer_times_grid.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/time_date_section.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/continue_reading_card.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';

class HomeScreen extends StatefulWidget {
  final bool isActive;
  const HomeScreen({super.key, this.isActive = true});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with AutomaticKeepAliveClientMixin, RouteAware, WidgetsBindingObserver {
  bool _isRouteCurrent = true;
  bool _isLocationDialogOpen = false;
  bool _isRefreshingLocation = false;
  bool _pendingRetryGpsOnResume = false;
  bool _pendingGpsForceReschedule = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _handleLocationState(context.read<PrayerTimesCubit>().state);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null) {
      routeObserver.subscribe(this, route);
      _isRouteCurrent = route.isCurrent;
    }
  }

  @override
  void didUpdateWidget(covariant HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isActive && widget.isActive) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _handleLocationState(context.read<PrayerTimesCubit>().state);
      });
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _pendingRetryGpsOnResume &&
        mounted) {
      _pendingRetryGpsOnResume = false;
      final bool forceReschedule = _pendingGpsForceReschedule;
      _pendingGpsForceReschedule = false;
      context.read<PrayerTimesCubit>().fetchPrayerTimesByLocation(
            forceRefresh: true,
            forceRescheduleAlarms: forceReschedule,
          );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    routeObserver.unsubscribe(this);
    super.dispose();
  }

  Future<void> _openManualDialog({bool isFromSettings = false}) async {
    if (_isLocationDialogOpen || !mounted) return;
    _isLocationDialogOpen = true;
    try {
      await showDialog<bool>(
        context: context,
        barrierDismissible: isFromSettings,
        builder: (_) => ManualLocationDialog(isFromSettings: isFromSettings),
      );
    } finally {
      _isLocationDialogOpen = false;
    }
  }

  Future<void> _handleLocationState(PrayerTimesStates state) async {
    if (!mounted ||
        _isLocationDialogOpen ||
        !isEffectivelyActive ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    if (state is PrayerTimesFirstLaunchChoiceRequired) {
      _isLocationDialogOpen = true;
      bool chooseManual = false;
      bool chooseGps = false;
      try {
        await showFirstLaunchLocationChoiceDialog(
          context,
          onChooseGps: () => chooseGps = true,
          onChooseManual: () => chooseManual = true,
        );
      } finally {
        _isLocationDialogOpen = false;
      }
      if (!mounted) return;
      if (chooseGps) {
        await context.read<PrayerTimesCubit>().fetchPrayerTimesByLocation(
              forceRefresh: true,
              forceRescheduleAlarms: true,
            );
      } else if (chooseManual) {
        await _openManualDialog(isFromSettings: false);
      }
      return;
    }

    if (state is PrayerTimesGpsActionRequired) {
      _isLocationDialogOpen = true;
      bool chooseManual = false;
      try {
        await showGpsActionRequiredDialog(
          context,
          reason: state.reason,
          hasCachedLocation: state.hasCachedLocation,
          forceRescheduleAlarms: true,
          onOpeningExternalSettings: () {
            _pendingRetryGpsOnResume = true;
            _pendingGpsForceReschedule = true;
          },
          onChooseManual: () => chooseManual = true,
        );
      } finally {
        _isLocationDialogOpen = false;
      }
      if (!mounted) return;
      if (chooseManual) {
        await _openManualDialog(isFromSettings: state.hasCachedLocation);
      }
      return;
    }

    if (state is PrayerTimesNeedsManualLocation) {
      await _openManualDialog(isFromSettings: false);
      return;
    }

    if (state is PrayerTimesError) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(state.message, style: GoogleFonts.cairo()),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
    }
  }

  @override
  void didPushNext() {
    if (mounted) {
      setState(() {
        _isRouteCurrent = false;
      });
    }
  }

  @override
  void didPopNext() {
    if (mounted) {
      setState(() {
        _isRouteCurrent = true;
      });
    }
  }

  @override
  bool get wantKeepAlive => true;

  bool get isEffectivelyActive => widget.isActive && _isRouteCurrent;

  @override
  Widget build(BuildContext context) {
    super.build(context); // 👈 لازم تنادي السوبر عشان يحافظ على الـ State

    return TickerMode(
      enabled: isEffectivelyActive,
      child: Scaffold(
      // الـ Scaffold بياخد الخلفية أوتوماتيك من الـ Theme
      appBar: AppBar(
        actions: [
          TextButton.icon(
            icon: _isRefreshingLocation
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.secondaryGold,
                    ),
                  )
                : const Icon(Icons.refresh, color: AppColors.secondaryGold),
            label: Text(
              'تحديث',
              style: GoogleFonts.cairo(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: AppColors.secondaryGold,
              ),
            ),
            onPressed: _isRefreshingLocation
                ? null
                : () async {
                    setState(() => _isRefreshingLocation = true);
                    try {
                      await context
                          .read<PrayerTimesCubit>()
                          .fetchPrayerTimesByLocation(
                            forceRefresh: true,
                            forceRescheduleAlarms: true,
                          );
                    } finally {
                      if (mounted) {
                        setState(() => _isRefreshingLocation = false);
                      }
                    }
                  },
          ),
        ],
        title: BlocConsumer<PrayerTimesCubit, PrayerTimesStates>(
          listener: (context, state) {
            _handleLocationState(state);
          },
          builder: (context, state) {
            return Row(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.start,
              spacing: 5,
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  color: AppColors.secondaryGold,
                  size: 20,
                ),
                Flexible(
                  child: state is PrayerTimesLoaded
                      ? Text(
                          state.city ?? "غير معروف",
                          style: GoogleFonts.cairo(
                            color: AppColors.secondaryGold,
                            fontWeight: FontWeight.bold,
                          ),
                          overflow: TextOverflow.ellipsis,
                        )
                      : Shimmer.fromColors(
                          baseColor: AppColors.secondaryGold.withValues(alpha: 0.5),
                          highlightColor: AppColors.secondaryGold,
                          child: Text(
                            "جار التحميل...",
                            style: GoogleFonts.cairo(
                              color: AppColors.secondaryGold,
                              fontWeight: FontWeight.bold,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                ),
              ],
            );
          },
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: RefreshIndicator(
          color: AppColors.secondaryGold,
          onRefresh: () async {
            await context.read<PrayerTimesCubit>().fetchPrayerTimesByLocation(
              forceRefresh: true,
              forceRescheduleAlarms: true,
            );
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              Widget content;
              // bool isLandscape = constraints.maxWidth > 600;

              if (constraints.maxWidth <= 300) {
                content = _buildWatchLayout();
              } else if (constraints.maxWidth >= 301 &&
                  constraints.maxWidth <= 800) {
                content = _buildMobileLayout();
              } else {
                content = _buildTabletDesktopLayout(
                  maxHeight: constraints.maxHeight,
                  maxWidth: constraints.maxWidth,
                );
              }

              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: SizedBox(
                  height: constraints.maxHeight,
                  child: content,
                ),
              );
            },
          ),
        ),
      ),
      floatingActionButton: kDebugMode
          ? BlocBuilder<PrayerTimesCubit, PrayerTimesStates>(
              builder: (context, state) {
                return FloatingActionButton(
                  heroTag: 'home_quran_fab',
                  onPressed: () {
                    context.read<PrayerTimesCubit>().testNotification(1);
                  },
                  child: const Icon(Icons.refresh),
                );
              },
            )
          : null,
      ),
    );
  }

  Widget _buildTabletDesktopLayout({
    required double maxHeight,
    required double maxWidth,
  }) {
    double aspectRatio = maxWidth / maxHeight;
    var calculatedCrossAxisCount = aspectRatio.floor() == 0
        ? 2
        : aspectRatio.floor();

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.max,
          children: [
            Expanded(
              flex: 4,
              child: Column(
                children: [
                  Expanded(
                    child: TimeDateSection(
                      isLandscape: false,
                      isTabletDesktop: true,
                      isActive: isEffectivelyActive,
                    ),
                  ),
                  const ContinueReadingCard(),
                ],
              ),
            ),
            const SizedBox(width: 40),
            Expanded(
              flex: 3,
              child: PrayerTimesGrid(
                crossAxisCount: calculatedCrossAxisCount,
                isActive: isEffectivelyActive,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobileLayout() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.max,
        children: [
          Expanded(
            flex: 2,
            child: TimeDateSection(
              isLandscape: false,
              isMobile: true,
              isActive: isEffectivelyActive,
            ),
          ),
          const ContinueReadingCard(), // 👈 البطاقة الجديدة
          Expanded(
            flex: 3,
            child: PrayerTimesGrid(
              crossAxisCount: 2,
              isActive: isEffectivelyActive,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWatchLayout() {
    return Center(
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24.0),
          child: Column(
            children: [
              SizedBox(height: MediaQuery.sizeOf(context).height * 0.1),
              SizedBox(
                height: 200,
                child: TimeDateSection(
                  isLandscape: false,
                  isWatch: true,
                  isActive: isEffectivelyActive,
                ),
              ),
              const SizedBox(height: 16),
              const ContinueReadingCard(),
              const SizedBox(height: 16),
              PrayerTimesGrid(
                crossAxisCount: 1,
                isScrollable: true,
                forceVerticalCardLayout: false,
                isActive: isEffectivelyActive,
              ),
              const SizedBox(height: 20),
            ],
          ),
        ),
      ),
    );
  }
}
