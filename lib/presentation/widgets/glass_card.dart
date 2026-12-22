import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';

enum GlassSurfaceLevel {
  /// Level 1: Controlled dark-glass surface with specular refraction border.
  standard,

  /// Level 2: Heavy translucent Liquid Glass surface with 28px+ backdrop blur.
  glass,
}

/// Liquid Glass container with specular 1px light-refraction border,
/// heavy backdrop blur, subtle grain texture, and optional crimson danger glow.
class GlassCard extends StatefulWidget {
  const GlassCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
    this.borderRadius = VaultaRadii.summaryCard,
    this.elevated = false,
    this.level = GlassSurfaceLevel.glass,
    this.onTap,
    this.semanticLabel,
    this.blurSigma = 28.0,
    this.gradientColors,
    this.dangerGlow = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double borderRadius;
  final bool elevated;
  final GlassSurfaceLevel level;
  final VoidCallback? onTap;
  final String? semanticLabel;
  final double blurSigma;
  final List<Color>? gradientColors;
  final bool dangerGlow;

  @override
  State<GlassCard> createState() => _GlassCardState();
}

class _GlassCardState extends State<GlassCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final radius = BorderRadius.circular(widget.borderRadius);

    final useBlur = !isDark &&
        !disableAnimations &&
        widget.blurSigma > 0 &&
        widget.gradientColors == null &&
        widget.level == GlassSurfaceLevel.glass;

    final Color fillColor;
    if (widget.gradientColors != null) {
      fillColor = widget.gradientColors!.first;
    } else if (widget.dangerGlow) {
      fillColor = isDark
          ? const Color(0xFF2A121B)
          : colors.danger.withValues(alpha: 0.08);
    } else if (isDark) {
      fillColor = widget.elevated ? colors.surfaceElevated : colors.surface;
    } else {
      fillColor = widget.level == GlassSurfaceLevel.standard
          ? (widget.elevated ? colors.surfaceElevated : colors.surface)
          : (widget.elevated ? colors.glassSurfaceElevated : colors.glassSurface);
    }

    Widget content = Container(
      padding: widget.padding,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: radius,
        border: Border.all(
          color: widget.gradientColors != null
              ? Colors.white.withValues(alpha: 0.22)
              : (widget.dangerGlow
                  ? colors.danger.withValues(alpha: 0.45)
                  : (isDark ? colors.glassBorder : const Color(0xFFE2E8F0))),
          width: 1.0,
        ),
        boxShadow: [
          if (widget.dangerGlow)
            BoxShadow(
              color: const Color(0xFFF43F5E).withValues(alpha: isDark ? 0.12 : 0.18),
              blurRadius: 16,
              offset: const Offset(0, 4),
            )
          else
            BoxShadow(
              color: (widget.gradientColors != null
                      ? colors.primaryAccent
                      : Colors.black)
                  .withValues(
                alpha: widget.gradientColors != null
                    ? 0.22
                    : (isDark ? 0.16 : 0.05),
              ),
              blurRadius: widget.gradientColors != null ? 24 : 14,
              offset: const Offset(0, 4),
            ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: widget.child,
      ),
    );

    if (useBlur) {
      content = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(
            sigmaX: widget.blurSigma,
            sigmaY: widget.blurSigma,
          ),
          child: content,
        ),
      );
    }

    Widget card = AnimatedScale(
      scale: _pressed && !disableAnimations ? 0.98 : 1.0,
      duration:
          disableAnimations ? Duration.zero : const Duration(milliseconds: 120),
      curve: Curves.easeOutCubic,
      child: Container(margin: widget.margin, child: content),
    );

    if (widget.onTap != null) {
      card = GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: () {
          HapticFeedback.selectionClick();
          widget.onTap!();
        },
        child: Semantics(
          label: widget.semanticLabel,
          button: true,
          child: card,
        ),
      );
    }

    return card;
  }
}

/// Clean flat surface backdrop matching the active light or dark theme.
class VaultaBackdrop extends StatelessWidget {
  const VaultaBackdrop({
    super.key,
    required this.child,
    this.accentGlow,
  });

  final Widget child;
  final Color? accentGlow;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: ColoredBox(
        color: colors.backgroundStart,
        child: child,
      ),
    );
  }
}
