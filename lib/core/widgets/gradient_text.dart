import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';

class GradientText extends StatelessWidget {
  final String text;
  final TextStyle? style;
  final Gradient? gradient;

  const GradientText(this.text, {super.key, this.style, this.gradient});

  @override
  Widget build(BuildContext context) {
    final Gradient effectiveGradient = gradient ?? AppColors.goldenGradient;
    final TextStyle styleWithoutColor = _stripColor(style);

    return LayoutBuilder(
      builder: (context, constraints) {
        final DefaultTextStyle defaultTextStyle = DefaultTextStyle.of(context);
        final TextDirection textDirection =
            Directionality.maybeOf(context) ?? TextDirection.ltr;
        final TextScaler textScaler =
            MediaQuery.maybeTextScalerOf(context) ?? TextScaler.noScaling;
        final TextStyle resolvedStyle =
            defaultTextStyle.style.merge(styleWithoutColor);

        final TextPainter textPainter = TextPainter(
          text: TextSpan(text: text, style: resolvedStyle),
          textAlign: defaultTextStyle.textAlign ?? TextAlign.start,
          textDirection: textDirection,
          textScaler: textScaler,
          maxLines: defaultTextStyle.maxLines,
          textWidthBasis: defaultTextStyle.textWidthBasis,
          textHeightBehavior: defaultTextStyle.textHeightBehavior,
        )..layout(
            minWidth: constraints.minWidth,
            maxWidth: constraints.maxWidth,
          );

        final double width = math.max(1.0, textPainter.width);
        final double height = math.max(1.0, textPainter.height);
        final Rect bounds = Rect.fromLTWH(0, 0, width, height);

        final Paint foregroundPaint = Paint()
          ..shader = effectiveGradient.createShader(bounds);

        return Text(
          text,
          style: styleWithoutColor.copyWith(foreground: foregroundPaint),
        );
      },
    );
  }

  /// Strips [TextStyle.color] and [TextStyle.foreground] so applying a shader
  /// `Paint` to [TextStyle.foreground] never violates Flutter's mutually
  /// exclusive `color` / `foreground` invariant.
  static TextStyle _stripColor(TextStyle? base) {
    if (base == null) {
      return const TextStyle();
    }
    return TextStyle(
      inherit: base.inherit,
      backgroundColor: base.background == null ? base.backgroundColor : null,
      fontSize: base.fontSize,
      fontWeight: base.fontWeight,
      fontStyle: base.fontStyle,
      letterSpacing: base.letterSpacing,
      wordSpacing: base.wordSpacing,
      textBaseline: base.textBaseline,
      height: base.height,
      leadingDistribution: base.leadingDistribution,
      locale: base.locale,
      background: base.background,
      shadows: base.shadows,
      fontFeatures: base.fontFeatures,
      fontVariations: base.fontVariations,
      decoration: base.decoration,
      decorationColor: base.decorationColor,
      decorationStyle: base.decorationStyle,
      decorationThickness: base.decorationThickness,
      debugLabel: base.debugLabel,
      fontFamily: base.fontFamily,
      fontFamilyFallback: base.fontFamilyFallback,
      overflow: base.overflow,
    );
  }
}
