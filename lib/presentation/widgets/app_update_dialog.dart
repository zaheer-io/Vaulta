import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../data/services/app_version_service.dart';

/// Displays an optional or forced update dialog with a direct APK download link.
Future<void> showAppUpdateDialog(
  BuildContext context,
  AppUpdateInfo info,
) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: !info.isForceUpdate,
    builder: (ctx) => PopScope(
      canPop: !info.isForceUpdate,
      child: AlertDialog(
        title: Text(
          info.isForceUpdate ? 'Update Required' : 'Update Available',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Vaulta ${info.versionName} (build ${info.latestBuild}) is available. '
              'You are on build ${info.currentBuild}.',
            ),
            if (info.releaseNotes != null) ...[
              const SizedBox(height: 10),
              Text(
                info.releaseNotes!,
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
            ],
          ],
        ),
        actions: [
          if (!info.isForceUpdate)
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Later'),
            ),
          FilledButton.icon(
            onPressed: () async {
              final uri = Uri.tryParse(info.downloadUrl);
              if (uri != null) {
                await launchUrl(uri, mode: LaunchMode.externalApplication);
              }
              if (ctx.mounted && !info.isForceUpdate) {
                Navigator.pop(ctx);
              }
            },
            icon: const Icon(Icons.download_rounded, size: 18),
            label: const Text('Download Update'),
          ),
        ],
      ),
    ),
  );
}
