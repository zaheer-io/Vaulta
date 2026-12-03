import 'package:material_ui/material_ui.dart';

/// Semantic, surface, and brand design tokens for Vaulta
/// (Vaulta Premium UI/UX Design System).
@immutable
class VaultaColors extends ThemeExtension<VaultaColors> {
  const VaultaColors({
    required this.backgroundStart,
    required this.backgroundEnd,
    required this.surface,
    required this.surfaceElevated,
    required this.glassSurface,
    required this.glassSurfaceElevated,
    required this.glassBorder,
    required this.divider,
    required this.solidFallbackSurface,
    required this.primaryAccent,
    required this.brandCyan,
    required this.brandViolet,
    required this.income,
    required this.incomeSoft,
    required this.expense,
    required this.expenseSoft,
    required this.transfer,
    required this.transferSoft,
    required this.warning,
    required this.danger,
    required this.success,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.subtleGlow,
    required this.heroGradientStart,
    required this.heroGradientMid,
    required this.heroGradientEnd,
  });

  final Color backgroundStart;
  final Color backgroundEnd;
  final Color surface;
  final Color surfaceElevated;
  final Color glassSurface;
  final Color glassSurfaceElevated;
  final Color glassBorder;
  final Color divider;
  final Color solidFallbackSurface;
  final Color primaryAccent;
  final Color brandCyan;
  final Color brandViolet;
  final Color income;
  final Color incomeSoft;
  final Color expense;
  final Color expenseSoft;
  final Color transfer;
  final Color transferSoft;
  final Color warning;
  final Color danger;
  final Color success;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;
  final Color subtleGlow;
  final Color heroGradientStart;
  final Color heroGradientMid;
  final Color heroGradientEnd;

  static const dark = VaultaColors(
    backgroundStart: Color(0xFF05070E),
    backgroundEnd: Color(0xFF0B1126),
    surface: Color(0x14FFFFFF),
    surfaceElevated: Color(0x1FFFFFFF),
    glassSurface: Color(0x16FFFFFF),
    glassSurfaceElevated: Color(0x1FFFFFFF),
    glassBorder: Color(0x38FFFFFF),
    divider: Color(0x1EFFFFFF),
    solidFallbackSurface: Color(0xFF0E1528),
    primaryAccent: Color(0xFF5B6CFF),
    brandCyan: Color(0xFF38BDF8),
    brandViolet: Color(0xFF8B5CF6),
    income: Color(0xFF22D39A),
    incomeSoft: Color(0xFF10332C),
    expense: Color(0xFFF43F5E),
    expenseSoft: Color(0xFF3B1522),
    transfer: Color(0xFF9B87FF),
    transferSoft: Color(0xFF231D44),
    warning: Color(0xFFFBBF24),
    danger: Color(0xFFFB7185),
    success: Color(0xFF22D39A),
    textPrimary: Color(0xFFF8FAFC),
    textSecondary: Color(0xFFB4C0D4),
    textTertiary: Color(0xFF78869D),
    subtleGlow: Color(0x2E2878F0),
    heroGradientStart: Color(0xFF21D4FD),
    heroGradientMid: Color(0xFF2878F0),
    heroGradientEnd: Color(0xFF7957F5),
  );

  static const light = VaultaColors(
    backgroundStart: Color(0xFFF3F6FC),
    backgroundEnd: Color(0xFFEAF0F8),
    surface: Color(0xFFFFFFFF),
    surfaceElevated: Color(0xFFF7F9FD),
    glassSurface: Color(0xD9FFFFFF),
    glassSurfaceElevated: Color(0xF0FFFFFF),
    glassBorder: Color(0xFFE1E7F0),
    divider: Color(0xFFE1E7F0),
    solidFallbackSurface: Color(0xFFFFFFFF),
    primaryAccent: Color(0xFF2878F0),
    brandCyan: Color(0xFF0EA5E9),
    brandViolet: Color(0xFF7957F5),
    income: Color(0xFF059669),
    incomeSoft: Color(0xFFD1FAE5),
    expense: Color(0xFFE11D48),
    expenseSoft: Color(0xFFFFE4E6),
    transfer: Color(0xFF7C3AED),
    transferSoft: Color(0xFFEDE9FE),
    warning: Color(0xFFD97706),
    danger: Color(0xFFDC2626),
    success: Color(0xFF059669),
    textPrimary: Color(0xFF172238),
    textSecondary: Color(0xFF5F6C80),
    textTertiary: Color(0xFF68758A),
    subtleGlow: Color(0x1A2878F0),
    heroGradientStart: Color(0xFF21D4FD),
    heroGradientMid: Color(0xFF2878F0),
    heroGradientEnd: Color(0xFF7957F5),
  );

  @override
  VaultaColors copyWith({
    Color? backgroundStart,
    Color? backgroundEnd,
    Color? surface,
    Color? surfaceElevated,
    Color? glassSurface,
    Color? glassSurfaceElevated,
    Color? glassBorder,
    Color? divider,
    Color? solidFallbackSurface,
    Color? primaryAccent,
    Color? brandCyan,
    Color? brandViolet,
    Color? income,
    Color? incomeSoft,
    Color? expense,
    Color? expenseSoft,
    Color? transfer,
    Color? transferSoft,
    Color? warning,
    Color? danger,
    Color? success,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? subtleGlow,
    Color? heroGradientStart,
    Color? heroGradientMid,
    Color? heroGradientEnd,
  }) {
    return VaultaColors(
      backgroundStart: backgroundStart ?? this.backgroundStart,
      backgroundEnd: backgroundEnd ?? this.backgroundEnd,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      glassSurface: glassSurface ?? this.glassSurface,
      glassSurfaceElevated: glassSurfaceElevated ?? this.glassSurfaceElevated,
      glassBorder: glassBorder ?? this.glassBorder,
      divider: divider ?? this.divider,
      solidFallbackSurface: solidFallbackSurface ?? this.solidFallbackSurface,
      primaryAccent: primaryAccent ?? this.primaryAccent,
      brandCyan: brandCyan ?? this.brandCyan,
      brandViolet: brandViolet ?? this.brandViolet,
      income: income ?? this.income,
      incomeSoft: incomeSoft ?? this.incomeSoft,
      expense: expense ?? this.expense,
      expenseSoft: expenseSoft ?? this.expenseSoft,
      transfer: transfer ?? this.transfer,
      transferSoft: transferSoft ?? this.transferSoft,
      warning: warning ?? this.warning,
      danger: danger ?? this.danger,
      success: success ?? this.success,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      subtleGlow: subtleGlow ?? this.subtleGlow,
      heroGradientStart: heroGradientStart ?? this.heroGradientStart,
      heroGradientMid: heroGradientMid ?? this.heroGradientMid,
      heroGradientEnd: heroGradientEnd ?? this.heroGradientEnd,
    );
  }

  @override
  VaultaColors lerp(ThemeExtension<VaultaColors>? other, double t) {
    if (other is! VaultaColors) return this;
    return VaultaColors(
      backgroundStart: Color.lerp(backgroundStart, other.backgroundStart, t)!,
      backgroundEnd: Color.lerp(backgroundEnd, other.backgroundEnd, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      glassSurface: Color.lerp(glassSurface, other.glassSurface, t)!,
      glassSurfaceElevated:
          Color.lerp(glassSurfaceElevated, other.glassSurfaceElevated, t)!,
      glassBorder: Color.lerp(glassBorder, other.glassBorder, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      solidFallbackSurface:
          Color.lerp(solidFallbackSurface, other.solidFallbackSurface, t)!,
      primaryAccent: Color.lerp(primaryAccent, other.primaryAccent, t)!,
      brandCyan: Color.lerp(brandCyan, other.brandCyan, t)!,
      brandViolet: Color.lerp(brandViolet, other.brandViolet, t)!,
      income: Color.lerp(income, other.income, t)!,
      incomeSoft: Color.lerp(incomeSoft, other.incomeSoft, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      expenseSoft: Color.lerp(expenseSoft, other.expenseSoft, t)!,
      transfer: Color.lerp(transfer, other.transfer, t)!,
      transferSoft: Color.lerp(transferSoft, other.transferSoft, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      success: Color.lerp(success, other.success, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      textTertiary: Color.lerp(textTertiary, other.textTertiary, t)!,
      subtleGlow: Color.lerp(subtleGlow, other.subtleGlow, t)!,
      heroGradientStart:
          Color.lerp(heroGradientStart, other.heroGradientStart, t)!,
      heroGradientMid: Color.lerp(heroGradientMid, other.heroGradientMid, t)!,
      heroGradientEnd: Color.lerp(heroGradientEnd, other.heroGradientEnd, t)!,
    );
  }
}

class VaultaSpacing {
  const VaultaSpacing._();
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s20 = 20;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s40 = 40;
}

class VaultaRadii {
  const VaultaRadii._();
  static const double chip = 12.0;
  static const double input = 16.0;
  static const double button = 18.0;
  static const double summaryCard = 22.0;
  static const double card = 24.0;
  static const double featureCard = 26.0;
  static const double sheet = 28.0;
  static const double pill = 20.0;
  static const double floatingNav = 34.0;
}
