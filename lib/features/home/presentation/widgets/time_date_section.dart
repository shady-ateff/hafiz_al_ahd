import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/core/theme/theme_helper.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';
import 'package:hafiz_al_ahd/core/widgets/gradient_text.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/time_cubit.dart';
import 'package:hijri/hijri_calendar.dart';
import 'package:intl/intl.dart' hide TextDirection;
import 'package:hafiz_al_ahd/core/theme/cubit/theme_cubit.dart'; // 👈 استدعاء حالة الثيم

class TimeDateSection extends StatelessWidget {
  const TimeDateSection({
    super.key,
    required this.isLandscape,
    this.isTabletDesktop = false,
    this.isMobile = false,
    this.isWatch = false,
    this.isActive = true,
  });

  final bool isLandscape;
  final bool isTabletDesktop;
  final bool isMobile;
  final bool isWatch;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    double scale = (isMobile && !isLandscape) ? 0.4 : 1.0;
    // 👈 قراءة حالة الثيم
    final isDark = context.watch<ThemeCubit>().state.isDark;

    return RepaintBoundary(
      child: Padding(
        padding: isMobile
            ? const EdgeInsets.only(left: 20, right: 20, bottom: 20)
            : isTabletDesktop
                ? const EdgeInsets.symmetric(horizontal: 40, vertical: 10)
                : const EdgeInsets.all(1),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisSize: MainAxisSize.max,
            children: [
              // === 1. قسم الساعة ===
              RepaintBoundary(
                child: BlocBuilder<TimeCubit, DateTime>(
                  key: ValueKey('clock_$isActive'),
                  buildWhen: (previous, current) =>
                      isActive &&
                      (previous.second != current.second ||
                          previous.minute != current.minute ||
                          previous.hour != current.hour),
                  builder: (context, currentTime) {
                    final String time = DateFormat('hh:mm', 'ar').format(currentTime);
                    final String seconds = DateFormat('ss', 'ar').format(currentTime);
                    final String amPm = DateFormat('a', 'ar').format(currentTime);
                    return ClockSectionBuilder(
                      scale: scale,
                      seconds: seconds,
                      time: time,
                      amPm: amPm,
                    );
                  },
                ),
              ),
              SizedBox(
                height: 25 * MediaQuery.sizeOf(context).height * 0.001,
              ),

              // === 3. قسم التاريخ (يعيد البناء فقط عند تغير اليوم) ===
              BlocBuilder<TimeCubit, DateTime>(
                key: ValueKey('date_$isActive'),
                buildWhen: (previous, current) =>
                    isActive &&
                    (previous.day != current.day ||
                        previous.month != current.month ||
                        previous.year != current.year),
                builder: (context, currentTime) {
                  final String dayName = DateFormat('EEEE', 'ar').format(currentTime);
                  final String date = DateFormat('d MMMM y', 'ar').format(currentTime);
                  final String hijriDate =
                      HijriCalendar.fromDate(currentTime).toFormat("dd MMMM yyyy هـ ");

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    spacing: 10,
                    children: [
                      // 👈 التعديل هنا: استخدام لون صريح أو جريديانت حسب الثيم عشان التباين
                      isDark
                          ? GradientText(
                              dayName,
                              gradient: AppColors.silverGradient,
                              style: Theme.of(context).textTheme.displayLarge?.copyWith(
                                    fontSize: isLandscape ? 60 : 35,
                                    fontFamily: 'Thuluth',
                                  ),
                            )
                          : Text(
                              dayName,
                              style: Theme.of(context).textTheme.displayLarge?.copyWith(
                                    fontSize: isLandscape ? 60 : 35,
                                    color: AppColors.secondaryGold, // 👈 لون من الثيم
                                    fontFamily: 'Thuluth',
                                  ),
                            ),

                      Flex(
                        direction: isWatch ? Axis.vertical : Axis.horizontal,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        spacing: isLandscape ? 30.0 : 15.0,
                        mainAxisSize: MainAxisSize.max,
                        children: [
                          Text(
                            "$date م",
                            style: GoogleFonts.cairo(
                              fontSize: isLandscape ? 30 : 16,
                              color: context.secondaryText,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          if (isLandscape) ...[
                            Container(
                              height: 30,
                              width: 2,
                              decoration: BoxDecoration(
                                color: AppColors.secondaryGold.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ] else
                            isWatch
                                ? const SizedBox.shrink()
                                : Container(
                                    height: 2,
                                    width: 15,
                                    decoration: BoxDecoration(
                                      color: AppColors.secondaryGold.withValues(alpha: 0.5),
                                      borderRadius: BorderRadius.circular(2),
                                    ),
                                  ),
                          Text(
                            hijriDate,
                            style: GoogleFonts.cairo(
                              fontSize: isLandscape ? 30 : 16,
                              color: context.secondaryText,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class ClockSectionBuilder extends StatelessWidget {
  const ClockSectionBuilder({
    super.key,
    required this.scale,
    required this.seconds,
    required this.time,
    required this.amPm,
  });

  final double scale;
  final String seconds;
  final String time;
  final String amPm;

  @override
  Widget build(BuildContext context) {
    final TextDirection textDirection =
        Directionality.maybeOf(context) ?? TextDirection.rtl;
    final TextScaler textScaler =
        MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
    final TextStyle inheritedStyle = DefaultTextStyle.of(context).style;

    final TextStyle secondsBaseStyle = TextStyle(
      fontSize: 50 * scale,
      fontWeight: FontWeight.w900,
    );
    final TextStyle timeBaseStyle = GoogleFonts.tajawal().copyWith(
      fontSize: 200 * scale,
      fontWeight: FontWeight.bold,
    );
    final TextStyle amPmBaseStyle = TextStyle(
      fontSize: 50 * scale,
      fontWeight: FontWeight.bold,
    );

    final double secondsBoxWidth = 80 * scale;
    const double spacing = 8.0;

    return LayoutBuilder(
      builder: (context, constraints) {
        final TextPainter secondsPainter = TextPainter(
          text: TextSpan(
            text: seconds,
            style: inheritedStyle.merge(secondsBaseStyle),
          ),
          textDirection: textDirection,
          textScaler: textScaler,
        )..layout(minWidth: secondsBoxWidth, maxWidth: secondsBoxWidth);

        final TextPainter timePainter = TextPainter(
          text: TextSpan(
            text: time,
            style: inheritedStyle.merge(timeBaseStyle),
          ),
          textDirection: textDirection,
          textScaler: textScaler,
        )..layout();

        final TextPainter amPmPainter = TextPainter(
          text: TextSpan(
            text: amPm,
            style: inheritedStyle.merge(amPmBaseStyle),
          ),
          textDirection: textDirection,
          textScaler: textScaler,
        )..layout();

        final double secondsBaseline =
            secondsPainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
        final double timeBaseline =
            timePainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
        final double amPmBaseline =
            amPmPainter.computeDistanceToActualBaseline(TextBaseline.alphabetic);

        final double maxAscent = math.max(
          secondsBaseline,
          math.max(timeBaseline, amPmBaseline),
        );
        final double maxDescent = math.max(
          secondsPainter.height - secondsBaseline,
          math.max(
            timePainter.height - timeBaseline,
            amPmPainter.height - amPmBaseline,
          ),
        );

        final double childrenWidth =
            secondsBoxWidth + spacing + timePainter.width + spacing + amPmPainter.width;
        final double rowWidth = math.max(
          1.0,
          constraints.hasBoundedWidth ? constraints.maxWidth : childrenWidth,
        );
        final double intrinsicHeight = maxAscent + maxDescent;
        final double rowHeight = math.max(
          1.0,
          constraints.hasBoundedHeight
              ? constraints.constrainHeight(intrinsicHeight)
              : intrinsicHeight,
        );
        final double startX = constraints.hasBoundedWidth
            ? math.max(0.0, (constraints.maxWidth - childrenWidth) / 2.0)
            : 0.0;

        final bool isRtl = textDirection == TextDirection.rtl;
        final double secondsX = isRtl
            ? startX + amPmPainter.width + spacing + timePainter.width + spacing
            : startX;
        final double timeX = isRtl
            ? startX + amPmPainter.width + spacing
            : startX + secondsBoxWidth + spacing;
        final double amPmX = isRtl
            ? startX
            : startX + secondsBoxWidth + spacing + timePainter.width + spacing;

        final double secondsY = maxAscent - secondsBaseline;
        final double timeY = maxAscent - timeBaseline;
        final double amPmY = maxAscent - amPmBaseline;

        Paint shaderPaintForOffset(double dx, double dy) {
          return Paint()
            ..shader = AppColors.goldenGradient.createShader(
              Rect.fromLTWH(-dx, -dy, rowWidth, rowHeight),
            );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              clipBehavior: Clip.antiAlias,
              child: SizedBox(
                width: secondsBoxWidth,
                child: Text(
                  seconds,
                  style: secondsBaseStyle.copyWith(
                    foreground: shaderPaintForOffset(secondsX, secondsY),
                  ),
                ),
              ),
            ),
            const SizedBox(width: spacing),
            Text(
              time,
              style: timeBaseStyle.copyWith(
                foreground: shaderPaintForOffset(timeX, timeY),
              ),
            ),
            const SizedBox(width: spacing),
            Text(
              amPm,
              style: amPmBaseStyle.copyWith(
                foreground: shaderPaintForOffset(amPmX, amPmY),
              ),
            ),
          ],
        );
      },
    );
  }
}