import 'dart:math' as math;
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

    final useBlur = !disableAnimations &&
        widget.blurSigma > 0 &&
        widget.gradientColors == null &&
        (isDark || widget.level == GlassSurfaceLevel.glass);

    final Color fillColor;
    if (widget.gradientColors != null) {
      fillColor = widget.gradientColors!.first;
    } else if (widget.dangerGlow) {
      fillColor = isDark
          ? const Color(0x24F43F5E)
          : colors.danger.withValues(alpha: 0.08);
    } else if (isDark) {
      fillColor = Colors.white.withValues(alpha: widget.elevated ? 0.11 : 0.085);
    } else {
      fillColor = widget.level == GlassSurfaceLevel.standard
          ? (widget.elevated ? colors.surfaceElevated : colors.surface)
          : (widget.elevated ? colors.glassSurfaceElevated : colors.glassSurface);
    }

    Widget content = CustomPaint(
      foregroundPainter: (isDark && widget.gradientColors == null)
          ? _SpecularRefractionBorderPainter(
              radius: widget.borderRadius,
              dangerGlow: widget.dangerGlow,
            )
          : null,
      child: Container(
        padding: widget.padding,
        decoration: BoxDecoration(
          color: fillColor,
          borderRadius: radius,
          border: (isDark && widget.gradientColors == null)
              ? null
              : Border.all(
                  color: widget.gradientColors != null
                      ? Colors.white.withValues(alpha: 0.22)
                      : const Color(0xFFE2E8F0),
                  width: 1.0,
                ),
          boxShadow: [
            if (widget.dangerGlow)
              BoxShadow(
                color: const Color(0xFFF43F5E).withValues(alpha: 0.18),
                blurRadius: 24,
                spreadRadius: 1,
                offset: const Offset(0, 6),
              )
            else
              BoxShadow(
                color: (widget.gradientColors != null
                        ? colors.primaryAccent
                        : Colors.black)
                    .withValues(
                  alpha: widget.gradientColors != null
                      ? 0.22
                      : (isDark ? 0.34 : 0.05),
                ),
                blurRadius: widget.gradientColors != null ? 24 : 22,
                offset: Offset(0, widget.gradientColors != null ? 6 : 6),
              ),
          ],
        ),
        child: Material(
          type: MaterialType.transparency,
          child: widget.child,
        ),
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

/// Draws a 1px light-refractive border: top/left edges catch soft specular
/// white highlights while bottom/right edges fade into dark shadow.
class _SpecularRefractionBorderPainter extends CustomPainter {
  const _SpecularRefractionBorderPainter({
    required this.radius,
    required this.dangerGlow,
  });

  final double radius;
  final bool dangerGlow;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(radius),
    );
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: dangerGlow
            ? [
                const Color(0xFFFDA4AF).withValues(alpha: 0.45),
                const Color(0xFFF43F5E).withValues(alpha: 0.22),
                const Color(0xFF4C0519).withValues(alpha: 0.40),
              ]
            : [
                Colors.white.withValues(alpha: 0.30),
                Colors.white.withValues(alpha: 0.10),
                Colors.black.withValues(alpha: 0.35),
              ],
        stops: const [0.0, 0.45, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, paint);
  }

  @override
  bool shouldRepaint(_SpecularRefractionBorderPainter oldDelegate) =>
      oldDelegate.radius != radius || oldDelegate.dangerGlow != dangerGlow;
}

/// Immersive Liquid Glass backdrop: shifting obsidian, deep indigo, and faint
/// violet mesh canvas with a subtle ~1.5% procedural grain texture in dark mode,
/// and a clean flat surface in light mode.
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

    if (!isDark) {
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: SystemUiOverlayStyle.dark,
        child: ColoredBox(
          color: colors.backgroundStart,
          child: child,
        ),
      );
    }

    final glow = accentGlow ?? colors.primaryAccent;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: ColoredBox(
        color: colors.backgroundStart,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Top-left deep indigo mesh bloom
            Positioned(
              top: -120,
              left: -90,
              child: IgnorePointer(
                child: Container(
                  width: 340,
                  height: 340,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        glow.withValues(alpha: 0.24),
                        const Color(0xFF1E1B4B).withValues(alpha: 0.16),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Center-right faint violet mesh bloom
            Positioned(
              top: 180,
              right: -110,
              child: IgnorePointer(
                child: Container(
                  width: 320,
                  height: 320,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        colors.brandViolet.withValues(alpha: 0.18),
                        const Color(0xFF0F172A).withValues(alpha: 0.12),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Bottom-left deep obsidian-indigo anchor
            Positioned(
              bottom: -140,
              left: -60,
              child: IgnorePointer(
                child: Container(
                  width: 300,
                  height: 300,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [
                        const Color(0xFF1D4ED8).withValues(alpha: 0.14),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),
              ),
            ),
            // Subtle 1.5% procedural grain texture
            const IgnorePointer(
              child: CustomPaint(painter: _GrainOverlayPainter()),
            ),
            child,
          ],
        ),
      ),
    );
  }
}

class _GrainOverlayPainter extends CustomPainter {
  const _GrainOverlayPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(42);
    final lightPaint = Paint()..color = Colors.white.withValues(alpha: 0.018);
    const step = 14.0;
    for (double y = 0; y < size.height; y += step) {
      for (double x = 0; x < size.width; x += step) {
        if (rng.nextDouble() > 0.55) {
          canvas.drawRect(
            Rect.fromLTWH(
              x + rng.nextDouble() * 8,
              y + rng.nextDouble() * 8,
              1.1,
              1.1,
            ),
            lightPaint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_GrainOverlayPainter oldDelegate) => false;
}
