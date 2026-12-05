import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/services/app_version_service.dart';

void main() {
  group('AppVersionService.parseUpdatePayload', () {
    test('parses custom version.json with optional and force update flags', () {
      const json = '''
      {
        "latestBuild": 5,
        "minRequiredBuild": 4,
        "versionName": "1.2.0",
        "apkUrl": "https://example.com/vaulta.apk",
        "notes": "Receipt OCR & Goals"
      }
      ''';

      final forceInfo = AppVersionService.parseUpdatePayload(
        json,
        currentBuild: 3,
      );
      expect(forceInfo, isNotNull);
      expect(forceInfo!.hasUpdate, isTrue);
      expect(forceInfo.isForceUpdate, isTrue);
      expect(forceInfo.versionName, '1.2.0');
      expect(forceInfo.releaseNotes, 'Receipt OCR & Goals');

      final optionalInfo = AppVersionService.parseUpdatePayload(
        json,
        currentBuild: 4,
      );
      expect(optionalInfo!.hasUpdate, isTrue);
      expect(optionalInfo.isForceUpdate, isFalse);

      final upToDate = AppVersionService.parseUpdatePayload(
        json,
        currentBuild: 5,
      );
      expect(upToDate!.hasUpdate, isFalse);
    });

    test('parses GitHub Releases API response with APK asset and force tag', () {
      const ghJson = '''
      {
        "tag_name": "v1.0.2+3",
        "html_url": "https://github.com/zaheer-io/Vaulta/releases/tag/v1.0.2+3",
        "body": "[FORCE_UPDATE] Security & sync fixes",
        "assets": [
          {
            "name": "vaulta-release.apk",
            "browser_download_url": "https://github.com/zaheer-io/Vaulta/releases/download/v1.0.2+3/vaulta-release.apk"
          }
        ]
      }
      ''';

      final info = AppVersionService.parseUpdatePayload(
        ghJson,
        currentBuild: 1,
      );
      expect(info, isNotNull);
      expect(info!.versionName, '1.0.2');
      expect(info.latestBuild, 3);
      expect(info.isForceUpdate, isTrue);
      expect(info.downloadUrl, endsWith('vaulta-release.apk'));
    });
  });
}
