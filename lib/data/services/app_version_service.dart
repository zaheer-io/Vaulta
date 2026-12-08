import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

class AppUpdateInfo {
  const AppUpdateInfo({
    required this.currentBuild,
    required this.latestBuild,
    required this.minRequiredBuild,
    required this.versionName,
    required this.downloadUrl,
    this.releaseNotes,
  });

  final int currentBuild;
  final int latestBuild;
  final int minRequiredBuild;
  final String versionName;
  final String downloadUrl;
  final String? releaseNotes;

  bool get hasUpdate => latestBuild > currentBuild && downloadUrl.isNotEmpty;

  bool get isForceUpdate =>
      minRequiredBuild > currentBuild && downloadUrl.isNotEmpty;
}

/// Lightweight, offline-safe update checker supporting both custom `version.json`
/// manifests and GitHub Releases `/releases/latest` (e.g. tag `v1.0.1+2`).
class AppVersionService {
  AppVersionService({
    int? currentBuildNumber,
    String? currentVersionName,
    String? manifestUrl,
    HttpClient Function()? httpClientFactory,
  })  : _resolvedBuildNumber = currentBuildNumber ??
            const int.fromEnvironment('APP_BUILD_NUMBER', defaultValue: 4),
        _resolvedVersionName = currentVersionName ??
            const String.fromEnvironment(
              'APP_VERSION_NAME',
              defaultValue: '1.0.3',
            ),
        _manifestUrl = manifestUrl ??
            const String.fromEnvironment(
              'UPDATE_MANIFEST_URL',
              defaultValue:
                  'https://api.github.com/repos/zaheer-io/Vaulta/releases/latest',
            ),
        _httpClientFactory = httpClientFactory ?? HttpClient.new;

  static const MethodChannel _appInfoChannel = MethodChannel('vaulta/app_info');

  int _resolvedBuildNumber;
  String _resolvedVersionName;
  bool _versionResolved = false;

  int get currentBuildNumber => _resolvedBuildNumber;
  String get currentVersionName => _resolvedVersionName;
  final String _manifestUrl;
  final HttpClient Function() _httpClientFactory;

  String get currentVersionLabel => '$_resolvedVersionName+$_resolvedBuildNumber';

  Future<void> _ensureVersionResolved() async {
    if (_versionResolved) return;
    _versionResolved = true;
    try {
      final map = await _appInfoChannel
          .invokeMapMethod<String, dynamic>('getVersionInfo');
      if (map != null) {
        final name = map['versionName']?.toString().trim();
        final build = (map['buildNumber'] as num?)?.toInt();
        if (name != null && name.isNotEmpty) _resolvedVersionName = name;
        if (build != null && build > 0) _resolvedBuildNumber = build;
      }
    } catch (_) {
      // Fallback to compile-time defaults on non-Android or test bindings.
    }
  }

  /// Fetches the latest release metadata. Returns `null` when offline,
  /// unconfigured, or no newer version is found.
  Future<AppUpdateInfo?> checkForUpdate() async {
    await _ensureVersionResolved();
    if (_manifestUrl.trim().isEmpty) return null;
    final client = _httpClientFactory();
    try {
      client.connectionTimeout = const Duration(seconds: 6);
      final req = await client.getUrl(Uri.parse(_manifestUrl));
      req.headers.set(HttpHeaders.acceptHeader, 'application/json');
      req.headers.set(HttpHeaders.userAgentHeader, 'Vaulta-App');
      final res = await req.close().timeout(const Duration(seconds: 8));
      if (res.statusCode < 200 || res.statusCode >= 300) {
        await res.drain<void>();
        return null;
      }
      final body = await utf8.decoder.bind(res).join();
      final info = parseUpdatePayload(
        body,
        currentBuild: _resolvedBuildNumber,
      );
      if (info == null || !info.hasUpdate) return null;
      return info;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Parses either a custom `version.json` payload or a GitHub Release JSON.
  static AppUpdateInfo? parseUpdatePayload(
    String rawJson, {
    required int currentBuild,
  }) {
    try {
      final decoded = jsonDecode(rawJson);
      if (decoded is! Map<String, dynamic>) return null;

      // 1. Custom version.json format
      if (decoded.containsKey('latestBuild') ||
          decoded.containsKey('apkUrl')) {
        final latestBuild = (decoded['latestBuild'] as num?)?.toInt() ?? 0;
        final minRequired =
            (decoded['minRequiredBuild'] as num?)?.toInt() ?? 0;
        final versionName =
            decoded['versionName']?.toString().trim() ?? '1.0.0';
        final apkUrl = decoded['apkUrl']?.toString().trim() ?? '';
        final notes = decoded['notes']?.toString().trim();
        if (latestBuild <= 0 || apkUrl.isEmpty) return null;
        return AppUpdateInfo(
          currentBuild: currentBuild,
          latestBuild: latestBuild,
          minRequiredBuild: minRequired,
          versionName: versionName,
          downloadUrl: apkUrl,
          releaseNotes: (notes == null || notes.isEmpty) ? null : notes,
        );
      }

      // 2. GitHub Releases API format (`tag_name: "v1.0.1+2"`, `assets: [...]`)
      final tagName = decoded['tag_name']?.toString().trim() ?? '';
      if (tagName.isEmpty) return null;
      final cleanTag =
          tagName.startsWith('v') || tagName.startsWith('V')
              ? tagName.substring(1)
              : tagName;
      final plusIdx = cleanTag.indexOf('+');
      final versionName =
          plusIdx > 0 ? cleanTag.substring(0, plusIdx) : cleanTag;
      final latestBuild = plusIdx > 0
          ? (int.tryParse(cleanTag.substring(plusIdx + 1)) ?? 0)
          : 0;

      String apkUrl = '';
      final assets = decoded['assets'];
      if (assets is List) {
        for (final asset in assets) {
          if (asset is Map &&
              (asset['name']?.toString().toLowerCase().endsWith('.apk') ??
                  false)) {
            apkUrl = asset['browser_download_url']?.toString() ?? '';
            break;
          }
        }
      }
      if (apkUrl.isEmpty) {
        apkUrl = decoded['html_url']?.toString() ?? '';
      }
      if (latestBuild <= 0 || apkUrl.isEmpty) return null;

      final bodyText = decoded['body']?.toString().trim() ?? '';
      final force = bodyText.toUpperCase().contains('[FORCE_UPDATE]');
      return AppUpdateInfo(
        currentBuild: currentBuild,
        latestBuild: latestBuild,
        minRequiredBuild: force ? latestBuild : 0,
        versionName: versionName,
        downloadUrl: apkUrl,
        releaseNotes: bodyText.isEmpty ? null : bodyText,
      );
    } catch (_) {
      return null;
    }
  }
}
