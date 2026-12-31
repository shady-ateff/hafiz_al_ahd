import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hafiz_al_ahd/core/theme/theme_helper.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';
import 'package:hafiz_al_ahd/core/widgets/gradient_icon.dart';
import 'package:hafiz_al_ahd/core/widgets/gradient_text.dart';
import 'package:hafiz_al_ahd/features/home/presentation/cubit/time_cubit.dart';
import 'package:intl/intl.dart';
import 'package:hafiz_al_ahd/features/home/presentation/widgets/prayer_alert_quick_toggle.dart';
import 'package:hafiz_al_ahd/features/notifications/domain/entities/prayer_alarm_config.dart';

class PrayerCard extends StatefulWidget {
  final String name;
  final DateTime? displayTime;
  final DateTime? time;
  final Duration? remaining;
  final IconData icon;
  final bool isWideLayout;
  final bool? isNextPrayer;
  final bool isIqama;
  final Color? activeTextColor;
  final bool isActive;

  const PrayerCard({
    super.key,
    required this.name,
    required this.displayTime,
    required this.remaining,
    required this.icon,
    required this.isWideLayout,
    required this.isNextPrayer,
    required this.time,
    this.isIqama = false,
    this.activeTextColor,
    this.isActive = true,
  });

  @override
  State<PrayerCard> createState() => _PrayerCardState();
}

class _PrayerCardState extends State<PrayerCard>
    with SingleTickerProviderStateMixin {
  AnimationController? _animationController;
  CurvedAnimation? _curvedAnimation;
  Animation<double>? _glowOpacityAnimation;
  Animation<double>? _glowScaleAnimation;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    );
    _curvedAnimation = CurvedAnimation(
      parent: _animationController!,
      curve: Curves.easeInOut,
    );
    _glowOpacityAnimation =
        Tween<double>(begin: 0.25, end: 1.0).animate(_curvedAnimation!);
    _glowScaleAnimation =
        Tween<double>(begin: 0.985, end: 1.015).animate(_curvedAnimation!);

    if (widget.isNextPrayer == true) {
      _animationController!.repeat(reverse: true);
    }
  }

  @override
  void didUpdateWidget(covariant PrayerCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isNextPrayer == true && oldWidget.isNextPrayer != true) {
      _animationController!.repeat(reverse: true);
    } else if (widget.isNextPrayer != true && oldWidget.isNextPrayer == true) {
      _animationController!.stop();
      _animationController!.reset();
    }
    if (widget.isActive != oldWidget.isActive && widget.isActive) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    _curvedAnimation?.dispose();
    _animationController?.dispose();
    super.dispose();
  }

  bool _isWithinHalfHour(DateTime currentTime) {
    if (widget.isNextPrayer != true || widget.isIqama || widget.time == null) {
      return false;
    }
    final Duration remaining = widget.time!.difference(currentTime);
    return remaining.inMinutes <= 30 && !remaining.isNegative;
  }

  @override
  Widget build(BuildContext context) {
    // 👈 1. قراءة حالة الثيم
    final bool isDark = Theme.of(context).brightness == Brightness.dark;

    if (widget.isNextPrayer != true) {
      return RepaintBoundary(
        child: _buildCardBody(
          context,
          isDark: isDark,
          isWithinHalfHour: false,
        ),
      );
    }

    return RepaintBoundary(
      child: BlocBuilder<TimeCubit, DateTime>(
        key: ValueKey(widget.isActive),
        buildWhen: (previous, current) =>
            widget.isActive &&
            _isWithinHalfHour(previous) != _isWithinHalfHour(current),
        builder: (context, currentTime) {
          return _buildCardBody(
            context,
            isDark: isDark,
            isWithinHalfHour: _isWithinHalfHour(currentTime),
          );
        },
      ),
    );
  }

  Widget _buildCardBody(
    BuildContext context, {
    required bool isDark,
    required bool isWithinHalfHour,
  }) {
    // --- تحديد المراحل الثلاثة ---
    final bool isIqama = widget.isIqama;
    final bool isNextPrayer = widget.isNextPrayer == true;
    final bool showBreathingGlow = isNextPrayer && !isWithinHalfHour && !isIqama;

    // --- توزيع الألوان بناءً على المرحلة ---
    final Color cardColor;
    final Color borderColor;
    final Color textColor;
    final Color badgeColor;

    if (isIqama) {
      // 🔴 Phase 3: Iqama
      cardColor =
          AppColors.iqamaWarning; // لون برتقالي محروق (بيليق في الوضعين)
      borderColor = Colors.deepOrange.shade400;
      textColor = Colors.white;
      badgeColor = Colors.white24;
    } else if (isWithinHalfHour) {
      // 🟡 Phase 2: Within 30 min
      cardColor = AppColors.lightGold; // لون ذهبي (بيليق في الوضعين)
      borderColor = Colors.amber.shade200;
      textColor = AppColors.primaryBlack;
      badgeColor = Colors.black12;
    } else if (isNextPrayer) {
      // ⚫ Phase 1: Next prayer normal
      cardColor = context.cardBg;
      borderColor = Colors.amber;
      textColor = context.primaryText; // 👈 بيقلب أسود أو أبيض أوتوماتيك
      badgeColor = Colors.amber.withValues(alpha: 0.15);
    } else {
      // ⚪ Normal inactive card
      cardColor = context.cardBg; // 👈 بيقلب كريمي أو أسود أوتوماتيك
      borderColor = context.borderSubtle;
      textColor = context.secondaryText;
      badgeColor = Colors.transparent;
    }

    return Padding(
      padding: const EdgeInsets.all(6),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (showBreathingGlow)
            Positioned.fill(
              child: IgnorePointer(
                child: FadeTransition(
                  opacity: _glowOpacityAnimation!,
                  child: ScaleTransition(
                    scale: _glowScaleAnimation!,
                    child: RepaintBoundary(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: cardColor,
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.amber.withValues(
                                alpha: isDark ? 0.35 : 0.18,
                              ),
                              blurRadius: 14.0,
                              spreadRadius: 2.0,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 800),
            constraints: const BoxConstraints(minHeight: 70, minWidth: 100),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [cardColor, cardColor.withValues(alpha: 0.9)],
              ),
              borderRadius: BorderRadius.circular(12),
              border: isNextPrayer
                  ? null
                  : Border.all(
                      color: borderColor,
                      width: 1.5,
                    ),
            ),
            child: Stack(
              alignment: Alignment.topLeft,
              children: [
                  Center(
                    child: Flex(
                      direction: widget.isWideLayout
                          ? Axis.horizontal
                          : Axis.vertical,
                      mainAxisAlignment: widget.isWideLayout
                          ? MainAxisAlignment.spaceBetween
                          : MainAxisAlignment.center,
                      children: [
                        Expanded(
                          flex: 2,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            clipBehavior: Clip.antiAlias,
                            child: Flex(
                              direction: widget.isWideLayout
                                  ? Axis.horizontal
                                  : Axis.vertical,
                              spacing: widget.isWideLayout ? 12.0 : 6.0,
                              mainAxisAlignment: MainAxisAlignment.start,
                              children: [
                                isNextPrayer
                                    ? Icon(
                                        widget.icon,
                                        color: textColor,
                                        size: 28,
                                      )
                                    // 👈 أيقونة الكارت غير النشط
                                    : isDark
                                    ? GradientIcon(icon: widget.icon, size: 28)
                                    : Icon(
                                        widget.icon,
                                        color: AppColors.secondaryGold,
                                        size: 28,
                                      ),

                                // 👈 2. التعديل الجوهري للتباين
                                isNextPrayer
                                    ? Row(
                                        mainAxisSize: MainAxisSize.max,
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            widget.name,
                                            style: GoogleFonts.cairo(
                                              color: textColor,
                                              fontSize: 21,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          // PrayerAlertQuickToggle(
                                          //   prayerId: _resolvePrayerId(
                                          //     widget.name,
                                          //   ),
                                          //   prayerName: widget.name,
                                          //   scheduledEpoch: widget.time,
                                          // ),
                                        ],
                                      )
                                    : isDark
                                    ? Row(
                                        mainAxisSize: MainAxisSize.max,
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          GradientText(
                                            widget.name,
                                            gradient: AppColors.silverGradient,
                                            style: GoogleFonts.cairo(
                                              fontSize: 21,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          // PrayerAlertQuickToggle(
                                          //   prayerId: _resolvePrayerId(
                                          //     widget.name,
                                          //   ),
                                          //   prayerName: widget.name,
                                          //   scheduledEpoch: widget.time,
                                          // ),
                                        ],
                                      )
                                    : Row(
                                        mainAxisSize: MainAxisSize.max,
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            widget.name,
                                            style: GoogleFonts.cairo(
                                              color: context.secondaryText,
                                              fontSize: 21,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          // PrayerAlertQuickToggle(
                                          //   prayerId: _resolvePrayerId(
                                          //     widget.name,
                                          //   ),
                                          //   prayerName: widget.name,
                                          //   scheduledEpoch: widget.time,
                                          // ),
                                        ],
                                      ),
                              ],
                            ),
                          ),
                        ),
                        Flexible(
                          fit: FlexFit.loose,
                          flex: widget.isWideLayout ? 3 : 1,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                PrayerAlertQuickToggle(
                                  prayerId: _resolvePrayerId(widget.name),
                                  prayerName: widget.name,
                                  scheduledEpoch: widget.time,
                                ),
                                Flex(
                                  direction: widget.isWideLayout
                                      ? Axis.horizontal
                                      : Axis.vertical,
                                  spacing: widget.isWideLayout ? 12.0 : 6.0,
                                  children: [
                                    isNextPrayer
                                        ? Text(
                                            widget.displayTime != null
                                                ? DateFormat(
                                                    'hh:mm a',
                                                    'ar',
                                                  ).format(widget.displayTime!)
                                                : '--:--',
                                            style: GoogleFonts.cairo(
                                              color: textColor,
                                              fontSize: 21,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          )
                                        : isDark
                                        ? GradientText(
                                            widget.displayTime != null
                                                ? DateFormat(
                                                    'hh:mm a',
                                                    'ar',
                                                  ).format(widget.displayTime!)
                                                : '--:--',
                                            gradient: AppColors.silverGradient,
                                            style: GoogleFonts.cairo(
                                              fontSize: 21,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          )
                                        : Text(
                                            widget.displayTime != null
                                                ? DateFormat(
                                                    'hh:mm a',
                                                    'ar',
                                                  ).format(widget.displayTime!)
                                                : '--:--',
                                            style: GoogleFonts.cairo(
                                              color: context.secondaryText,
                                              fontSize: 21,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // كبسولة الوقت الطايرة
                  if (isNextPrayer)
                    Positioned(
                      top: 6,
                      left: 8,
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 800),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor,
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: NextPrayerTimer(
                          targetTime: widget.time,
                          isIqama: isIqama,
                          textColor: textColor,
                          isActive: widget.isActive,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            if (isNextPrayer)
              Positioned.fill(
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _BreathingFramePainter(
                        animation: _curvedAnimation!,
                        color: borderColor,
                        borderRadius: 12.0,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
  }

  PrayerId? _resolvePrayerId(String name) {
    switch (name.trim()) {
      case 'الفجر':
        return PrayerId.fajr;
      case 'الظهر':
        return PrayerId.dhuhr;
      case 'العصر':
        return PrayerId.asr;
      case 'المغرب':
        return PrayerId.maghrib;
      case 'العشاء':
        return PrayerId.isha;
      default:
        return null;
    }
  }
}

class NextPrayerTimer extends StatelessWidget {
  const NextPrayerTimer({
    super.key,
    this.targetTime,
    this.isIqama = false,
    required this.textColor,
    this.isActive = true,
  });

  final DateTime? targetTime;
  final bool isIqama;
  final Color textColor;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: BlocBuilder<TimeCubit, DateTime>(
        key: ValueKey(isActive),
        buildWhen: (previous, current) => isActive,
        builder: (context, currentTime) {
        Duration remaining =
            targetTime?.difference(currentTime) ?? Duration.zero;
        if (remaining.isNegative) remaining = Duration.zero;
        String prefix = isIqama ? 'إقامة' : '-';

        return Text(
          isIqama
              ? '$prefix ${(remaining.inMinutes % 60).toString().padLeft(2, '0')}:${(remaining.inSeconds % 60).toString().padLeft(2, '0')}'
              : '$prefix ${remaining.inHours.toString().padLeft(2, '0')}:${(remaining.inMinutes % 60).toString().padLeft(2, '0')}:${(remaining.inSeconds % 60).toString().padLeft(2, '0')}',
          style: GoogleFonts.cairo(
            color: textColor,
            fontWeight: FontWeight.bold,
          ),
        );
      },
    ),
    );
  }
}

class _BreathingFramePainter extends CustomPainter {
  final Animation<double> animation;
  final Color color;
  final double borderRadius;

  _BreathingFramePainter({
    required this.animation,
    required this.color,
    required this.borderRadius,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final double strokeWidth = 1.5 + (3.5 * animation.value);
    final Rect insetRect = Offset.zero & size;
    final Rect strokeRect = insetRect.deflate(strokeWidth / 2);
    if (strokeRect.width <= 0 || strokeRect.height <= 0) return;

    final double adjustedRadius =
        (borderRadius - strokeWidth / 2).clamp(0.0, borderRadius);
    final RRect rrect = RRect.fromRectAndRadius(
      strokeRect,
      Radius.circular(adjustedRadius),
    );

    final Paint paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(covariant _BreathingFramePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.animation != animation;
  }
}
