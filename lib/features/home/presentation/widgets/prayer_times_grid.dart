import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';
import 'package:hafiz_al_ahd/features/home/domain/entities/next_pray_time.dart'; // تأكد من المسار
import 'package:hafiz_al_ahd/features/home/domain/entities/prayer_times_entity.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/prayer_times_cubit/prayer_times_states.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/time_cubit.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/prayer_card_widget.dart';
import 'package:hafiz_al_ahd/core/theme/theme_helper.dart';

import 'package:hafiz_al_ahd/features/settings/domain/usecases/get_iqama_delays_usecase.dart';
import 'package:shimmer/shimmer.dart';

class PrayerTimesGrid extends StatefulWidget {
  final int crossAxisCount;
  final bool isScrollable;
  final bool forceVerticalCardLayout;
  final bool isActive;

  const PrayerTimesGrid({
    super.key,
    this.crossAxisCount = 2,
    this.isScrollable = false,
    this.forceVerticalCardLayout = false,
    this.isActive = true,
  });

  @override
  State<PrayerTimesGrid> createState() => _PrayerTimesGridState();
}

class _PrayerTimesGridState extends State<PrayerTimesGrid> {
  late Future<Map<String, int>> _iqamaDelaysFuture;

  @override
  void initState() {
    super.initState();
    _iqamaDelaysFuture = GetIqamaDelaysUseCase.getSharedFuture();
  }

  @override
  void didUpdateWidget(covariant PrayerTimesGrid oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isActive && !oldWidget.isActive) {
      GetIqamaDelaysUseCase.invalidateSharedCache();
      _iqamaDelaysFuture = GetIqamaDelaysUseCase.getSharedFuture();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PrayerTimesCubit, PrayerTimesStates>(
      builder: (context, state) {
        if (state is! PrayerTimesLoaded) {
          return _buildShimmerGrid(context);
        }

        final prayers = _getPrayersList(state.prayerTimes);
        int rowCount = (prayers.length / widget.crossAxisCount).ceil();

        // نحتاج لجلب الإعدادات المحفوظة من الـ SharedPreferences لعرض أوقات الإقامة الدقيقة
        // الـ Future مُخزن في initState لمنع إعادة استدعاء build() للـ SharedPreferences
        return FutureBuilder<Map<String, int>>(
          future: _iqamaDelaysFuture,
          builder: (context, snapshot) {
            // أثناء تحميل الإعدادات، نستخدم الـ defaults مؤقتاً
            final iqamaDelays =
                snapshot.data ??
                {
                  'fajr': 25,
                  'shurooq': 0,
                  'dhuhr': 15,
                  'asr': 15,
                  'maghrib': 10,
                  'isha': 15,
                };

            // 👈 المحرك السحري: ده اللي هيخلي الشبكة تعمل Switch وقت الأذان والإقامة
            return BlocSelector<TimeCubit, DateTime, String>(
              selector: (currentTime) {
                final next = state.prayerTimes.getNextPrayer(
                  currentTime,
                  iqamaDelays: iqamaDelays,
                );
                // لو اسم الصلاة أو حالة الإقامة اتغيرت، اعمل Rebuild للشبكة فوراً
                return "${next.name}_${next.isIqama}";
              },
              builder: (context, triggerValue) {
                // بنجيب الصلاة (الجديدة) بعد ما الـ Trigger اشتغل
                final nextPrayer = state.prayerTimes.getNextPrayer(
                  DateTime.now(),
                  iqamaDelays: iqamaDelays,
                );

                if (widget.isScrollable) {
                  return Column(
                    children: List.generate(rowCount, (rowIndex) {
                      return Row(
                        children: List.generate(widget.crossAxisCount, (colIndex) {
                          int itemIndex =
                              (rowIndex * widget.crossAxisCount) + colIndex;
                          if (itemIndex < prayers.length) {
                            return Expanded(
                              child: _buildFlexCard(
                                data: prayers[itemIndex],
                                isWideLayout: widget.crossAxisCount == 1,
                                nextPrayer: nextPrayer, // 👈 بنبعت الأوبجكت كله
                              ),
                            );
                          } else {
                            return const Spacer();
                          }
                        }),
                      );
                    }),
                  );
                }

                return Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(rowCount, (rowIndex) {
                    return Expanded(
                      child: Row(
                        children: List.generate(widget.crossAxisCount, (colIndex) {
                          int itemIndex =
                              (rowIndex * widget.crossAxisCount) + colIndex;

                          if (itemIndex < prayers.length) {
                            return Expanded(
                              child: _buildFlexCard(
                                data: prayers[itemIndex],
                                isWideLayout: widget.forceVerticalCardLayout
                                    ? !widget.forceVerticalCardLayout
                                    : widget.crossAxisCount == 1,
                                nextPrayer: nextPrayer, // 👈 بنبعت الأوبجكت كله
                              ),
                            );
                          } else {
                            return const Spacer();
                          }
                        }),
                      ),
                    );
                  }),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildFlexCard({
    required Map<String, dynamic> data,
    required bool isWideLayout,
    required NextPrayerTime nextPrayer, // 👈 استقبلنا الأوبجكت
  }) {
    // هل الكارت اللي بيتبني دلوقتي هو كارت الصلاة القادمة؟
    bool isThisCardNext = nextPrayer.name == data['name'];

    return PrayerCard(
      name: data['name'],
      displayTime: data['time'], // وقت العرض الثابت
      // 👈 لو ده كارت الصلاة الجاية، ابعتله وقت الهدف (ممكن يبقى الإقامة)، غير كده ابعتله الوقت العادي
      time: isThisCardNext ? nextPrayer.time : data['time'],
      icon: data['icon'],
      isWideLayout: isWideLayout,
      isNextPrayer: isThisCardNext,
      isIqama: isThisCardNext
          ? nextPrayer.isIqama
          : false, // 👈 جبناها من المصدر الصح
      remaining: null,
      isActive: widget.isActive,
    );
  }

  List<Map<String, dynamic>> _getPrayersList(PrayerTimesEntity times) {
    return [
      {'name': 'الفجر', 'time': times.fajr, 'icon': Icons.nightlight_round},
      {
        'name': 'الشروق',
        'time': times.sunrise,
        'icon': Icons.wb_sunny_outlined,
      },
      {'name': 'الظهر', 'time': times.dhuhr, 'icon': Icons.wb_sunny},
      {'name': 'العصر', 'time': times.asr, 'icon': Icons.wb_cloudy_outlined},
      {'name': 'المغرب', 'time': times.maghrib, 'icon': Icons.wb_twilight},
      {'name': 'العشاء', 'time': times.isha, 'icon': Icons.nights_stay},
    ];
  }

  Widget _buildShimmerGrid(BuildContext context) {
    int rowCount = (6 / widget.crossAxisCount).ceil();

    Widget shimmerCard(bool isWide) {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      return Container(
        margin: const EdgeInsets.all(6),
        constraints: const BoxConstraints(minHeight: 70, minWidth: 100),
        decoration: BoxDecoration(
          color: context.cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: context.borderSubtle, width: 1.0),
        ),
        child: Shimmer.fromColors(
          baseColor: AppColors.secondaryGold.withValues(alpha: isDark ? 0.15 : 0.05),
          highlightColor: AppColors.secondaryGold.withValues(alpha: isDark ? 0.35 : 0.2),
          child: Center(
            child: Flex(
              direction: isWide ? Axis.horizontal : Axis.vertical,
              mainAxisAlignment: isWide ? MainAxisAlignment.spaceBetween : MainAxisAlignment.center,
              children: [
                Expanded(
                  flex: 2,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Flex(
                      direction: isWide ? Axis.horizontal : Axis.vertical,
                      spacing: isWide ? 12.0 : 6.0,
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: const BoxDecoration(
                            color: Colors.white,
                            shape: BoxShape.circle,
                          ),
                        ),
                        Container(
                          width: 50,
                          height: 20,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Flexible(
                  fit: FlexFit.loose,
                  flex: isWide ? 3 : 1,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Flex(
                      direction: isWide ? Axis.horizontal : Axis.vertical,
                      spacing: isWide ? 12.0 : 6.0,
                      children: [
                        Container(
                          width: 60,
                          height: 20,
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (widget.isScrollable) {
      return Column(
        children: List.generate(rowCount, (rowIndex) {
          return SizedBox(
            height: 110, // Approximate height of the prayer card
            child: Row(
              children: List.generate(widget.crossAxisCount, (colIndex) {
                int itemIndex = (rowIndex * widget.crossAxisCount) + colIndex;
                if (itemIndex < 6) {
                  return Expanded(child: shimmerCard(widget.crossAxisCount == 1));
                } else {
                  return const Spacer();
                }
              }),
            ),
          );
        }),
      );
    }

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(rowCount, (rowIndex) {
        return Expanded(
          child: Row(
            children: List.generate(widget.crossAxisCount, (colIndex) {
              int itemIndex = (rowIndex * widget.crossAxisCount) + colIndex;
              if (itemIndex < 6) {
                return Expanded(
                  child: shimmerCard(
                    widget.forceVerticalCardLayout
                        ? !widget.forceVerticalCardLayout
                        : widget.crossAxisCount == 1,
                  ),
                );
              } else {
                return const Spacer();
              }
            }),
          ),
        );
      }),
    );
  }
}
