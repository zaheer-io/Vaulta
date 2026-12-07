import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../data/services/app_version_service.dart';
import 'vaulta_markdown_text.dart';

/// Displays a modern, editorial update sheet with version comparison,
/// release notes, and direct APK download action.
Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdateInfo info,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isDismissible: !info.isForceUpdate,
    enableDrag: !info.isForceUpdate,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    useSafeArea: true,
    builder: (ctx) {
      final colors = ctx.vaultaColors;
      final isDark = Theme.of(ctx).brightness == Brightness.dark;
      final surfaceBg =
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF9F8F6);
      final cardBg =
          isDark ? Colors.white.withValues(alpha: 0.06) : Colors.white;
      final borderCol = isDark
          ? Colors.white.withValues(alpha: 0.12)
          : const Color(0xFFE5E7EB);
      final primaryBtn =
          isDark ? colors.primaryAccent : const Color(0xFF111827);
      final accent =
          info.isForceUpdate ? colors.warning : colors.primaryAccent;

      return PopScope(
        canPop: !info.isForceUpdate,
        child: Container(
          decoration: BoxDecoration(
            color: surfaceBg,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(top: BorderSide(color: borderCol)),
          ),
          padding: const EdgeInsets.fromLTRB(22, 10, 22, 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!info.isForceUpdate)
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: accent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      info.isForceUpdate
                          ? Icons.system_update_rounded
                          : Icons.rocket_launch_rounded,
                      color: accent,
                      size: 24,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          info.isForceUpdate
                              ? 'Update Required'
                              : 'New Update Available',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          info.isForceUpdate
                              ? 'Please install the latest release to continue'
                              : 'A newer version of Vaulta is ready',
                          style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                color: colors.textSecondary,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Version Comparison Pill
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: borderCol),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Build ${info.currentBuild}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: colors.textSecondary,
                      ),
                    ),
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 16,
                      color: colors.textSecondary,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                      child: Text(
                        'v${info.versionName} (Build ${info.latestBuild})',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: accent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (info.releaseNotes != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderCol),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        "What's New",
                        style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: colors.textSecondary,
                            ),
                      ),
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 170),
                        child: SingleChildScrollView(
                          child: VaultaMarkdownText(
                            text: info.releaseNotes!,
                            baseStyle:
                                Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                      height: 1.45,
                                    ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: primaryBtn,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  ),
                ),
                onPressed: () async {
                  final uri = Uri.tryParse(info.downloadUrl);
                  if (uri != null) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                  if (ctx.mounted && !info.isForceUpdate) {
                    Navigator.pop(ctx);
                  }
                },
                icon: const Icon(Icons.download_rounded, size: 19),
                label: const Text(
                  'Download & Install Update',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
              ),
              if (!info.isForceUpdate) ...[
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: TextButton.styleFrom(
                    foregroundColor: colors.textSecondary,
                  ),
                  child: const Text('Maybe Later'),
                ),
              ],
            ],
          ),
        ),
      );
    },
  );
}
