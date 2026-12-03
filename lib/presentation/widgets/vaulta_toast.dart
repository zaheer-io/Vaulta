import 'package:material_ui/material_ui.dart';

import '../../core/theme/vaulta_theme.dart';

enum VaultaToastTone { info, success, warning, error }

/// Displays a clean, floating, themed SnackBar message across Vaulta screens.
class VaultaToast {
  const VaultaToast._();

  static void show(
    BuildContext context,
    String message, {
    VaultaToastTone tone = VaultaToastTone.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration duration = const Duration(seconds: 3),
  }) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final (IconData icon, Color accent) = switch (tone) {
      VaultaToastTone.success => (Icons.check_circle_rounded, colors.income),
      VaultaToastTone.warning => (
          Icons.warning_amber_rounded,
          colors.warning,
        ),
      VaultaToastTone.error => (Icons.error_outline_rounded, colors.danger),
      VaultaToastTone.info => (
          Icons.info_outline_rounded,
          colors.primaryAccent,
        ),
    };

    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          elevation: isDark ? 4 : 6,
          duration: duration,
          backgroundColor:
              isDark ? const Color(0xFF151F36) : colors.surfaceElevated,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: BorderSide(
              color: accent.withValues(alpha: 0.35),
              width: 1.1,
            ),
          ),
          content: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, color: accent, size: 18),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
          action: (actionLabel != null && onAction != null)
              ? SnackBarAction(
                  label: actionLabel,
                  textColor: accent,
                  onPressed: onAction,
                )
              : null,
        ),
      );
  }

  static void success(BuildContext context, String message) =>
      show(context, message, tone: VaultaToastTone.success);

  static void warning(BuildContext context, String message) =>
      show(context, message, tone: VaultaToastTone.warning);

  static void error(BuildContext context, String message) =>
      show(context, message, tone: VaultaToastTone.error);

  static void info(BuildContext context, String message) =>
      show(context, message, tone: VaultaToastTone.info);
}

