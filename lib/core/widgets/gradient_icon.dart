import 'package:flutter/material.dart';
import 'package:hafiz_al_ahd/core/utils/app_colors.dart';

class GradientIcon extends StatelessWidget {
  final IconData icon;
  final double size;
  final Gradient? gradient;

  const GradientIcon({
    super.key,
    required this.icon,
    this.size = 23.0,
    this.gradient,
  });

  @override
  Widget build(BuildContext context) {
    final Gradient effectiveGradient = gradient ?? AppColors.goldenGradient;
    final TextDirection textDirection =
        Directionality.maybeOf(context) ?? TextDirection.ltr;
    final double shaderSize = size > 0 ? size : 1.0;
    final Paint foregroundPaint = Paint()
      ..shader = effectiveGradient.createShader(
        Rect.fromLTWH(0, 0, shaderSize, shaderSize),
      );

    Widget glyph = Text(
      String.fromCharCode(icon.codePoint),
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
      overflow: TextOverflow.visible,
      style: TextStyle(
        inherit: false,
        fontSize: size,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        fontFamilyFallback: icon.fontFamilyFallback,
        height: 1.0,
        leadingDistribution: TextLeadingDistribution.even,
        foreground: foregroundPaint,
      ),
    );

    if (icon.matchTextDirection && textDirection == TextDirection.rtl) {
      glyph = Transform.flip(
        flipX: true,
        transformHitTests: false,
        child: glyph,
      );
    }

    return Semantics(
      child: ExcludeSemantics(
        child: SizedBox(
          width: size,
          height: size,
          child: Center(child: glyph),
        ),
      ),
    );
  }
}
