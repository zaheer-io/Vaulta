import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/entities/user_profile.dart';

/// Persists the user's local on-device profile as JSON in app documents.
class UserProfileService {
  static const _fileName = 'vaulta_user_profile.json';

  Future<File?> _profileFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File(p.join(dir.path, _fileName));
    } catch (_) {
      // Fallback for unit/widget test environments without path_provider.
      return null;
    }
  }

  Future<UserProfile> load() async {
    try {
      final file = await _profileFile();
      if (file == null || !await file.exists()) {
        return const UserProfile();
      }
      final raw = await file.readAsString();
      if (raw.trim().isEmpty) return const UserProfile();
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return UserProfile.fromJson(decoded);
      }
    } catch (_) {
      // Return default profile if file is unreadable or corrupt.
    }
    return const UserProfile();
  }

  Future<void> save(UserProfile profile) async {
    try {
      final file = await _profileFile();
      if (file == null) return;
      await file.writeAsString(jsonEncode(profile.toJson()));
    } catch (_) {
      // Ignore in test environments without filesystem plugin support.
    }
  }
}

