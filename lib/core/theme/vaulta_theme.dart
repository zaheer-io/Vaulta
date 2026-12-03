import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'vaulta_tokens.dart';

class VaultaTheme {
  const VaultaTheme._();

  static ThemeData dark() => _build(Brightness.dark, VaultaColors.dark);
  static ThemeData light() => _build(Brightness.light, VaultaColors.light);

  static ThemeData _build(Brightness brightness, VaultaColors tokens) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: tokens.primaryAccent,
      onPrimary: Colors.white,
      secondary: tokens.brandViolet,
      onSecondary: Colors.white,
      error: tokens.danger,
      onError: Colors.white,
      surface: tokens.surface,
      onSurface: tokens.textPrimary,
    );

    const tabular = [FontFeature.tabularFigures()];
    final isDark = brightness == Brightness.dark;
    final textShadow = isDark
        ? [
            Shadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 6,
              offset: const Offset(0, 1),
            ),
          ]
        : null;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: tokens.backgroundStart,
      extensions: [tokens],
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          fontSize: 34,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
          fontFeatures: tabular,
          color: tokens.textPrimary,
          shadows: textShadow,
        ),
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
          fontFeatures: tabular,
          color: tokens.textPrimary,
          shadows: textShadow,
        ),
        titleLarge: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          fontFeatures: tabular,
          color: tokens.textPrimary,
          shadows: textShadow,
        ),
        titleMedium: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          fontFeatures: tabular,
          color: tokens.textPrimary,
          shadows: textShadow,
        ),
        bodyLarge: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w400,
          color: tokens.textPrimary,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w400,
          color: tokens.textSecondary,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: tokens.textTertiary,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return Colors.white;
          return isDark ? const Color(0xFFE2E8F0) : Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return tokens.primaryAccent;
          }
          return isDark
              ? Colors.white.withValues(alpha: 0.16)
              : Colors.black.withValues(alpha: 0.14);
        }),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
        trackOutlineWidth: const WidgetStatePropertyAll(0),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        foregroundColor: tokens.textPrimary,
        centerTitle: false,
        systemOverlayStyle: brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      dividerTheme: DividerThemeData(
        color: tokens.divider,
        thickness: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark
            ? Colors.white.withValues(alpha: 0.06)
            : Colors.black.withValues(alpha: 0.045),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VaultaRadii.input),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VaultaRadii.input),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VaultaRadii.input),
          borderSide: BorderSide(color: tokens.primaryAccent, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VaultaRadii.input),
          borderSide: BorderSide(color: tokens.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(VaultaRadii.input),
          borderSide: BorderSide(color: tokens.danger, width: 1.5),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: tokens.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(VaultaRadii.pill),
          side: BorderSide(color: tokens.glassBorder, width: 1.1),
        ),
      ),
    );
  }
}

extension VaultaThemeContext on BuildContext {
  VaultaColors get vaultaColors =>
      Theme.of(this).extension<VaultaColors>() ?? VaultaColors.dark;
}
