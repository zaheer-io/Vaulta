import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'tigris_storage_service.dart';

/// Stores receipt images in app-private local storage, with optional Tigris S3
/// cloud fallback for multi-device sync, and handles missing files gracefully.
class ReceiptStorageService {
  ReceiptStorageService({
    Future<Directory> Function()? baseDirProvider,
    this.tigrisStorage,
  }) : _baseDirProvider =
            baseDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _baseDirProvider;
  final TigrisStorageService? tigrisStorage;
  final Map<String, Future<File?>> _inFlightDownloads = {};
  static const _uuid = Uuid();
  static const receiptsFolderName = 'vaulta_receipts';

  Future<Directory> getReceiptsDirectory() async {
    final base = await _baseDirProvider();
    final dir = Directory(p.join(base.path, receiptsFolderName));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Copies [sourceFile] into app-private receipt storage and returns the
  /// stored relative file name and byte size.
  Future<({String relativeName, int fileSize})> saveReceiptFile(
    File sourceFile,
  ) async {
    final dir = await getReceiptsDirectory();
    final ext = p.extension(sourceFile.path).isEmpty
        ? '.jpg'
        : p.extension(sourceFile.path);
    final fileName = '${_uuid.v4()}$ext';
    final dest = File(p.join(dir.path, fileName));
    await sourceFile.copy(dest.path);
    final size = await dest.length();
    return (relativeName: fileName, fileSize: size);
  }

  /// Resolves [relativeName] to an existing [File], or null if missing.
  Future<File?> resolveReceiptFile(String relativeName) async {
    final dir = await getReceiptsDirectory();
    final file = File(p.join(dir.path, p.basename(relativeName)));
    if (await file.exists()) return file;
    return null;
  }

  /// Resolves [relativeName] locally, or downloads it from Tigris S3 if
  /// [uid] is provided and a remote copy exists. Deduplicates concurrent calls.
  Future<File?> resolveOrDownloadReceiptFile(
    String relativeName, {
    String? uid,
  }) async {
    final local = await resolveReceiptFile(relativeName);
    if (local != null && await local.length() > 0) return local;
    final tigris = tigrisStorage;
    if (tigris == null || !tigris.isConfigured || uid == null || uid.isEmpty) {
      return null;
    }
    final baseName = p.basename(relativeName);
    final cacheKey = '$uid/$baseName';
    final existing = _inFlightDownloads[cacheKey];
    if (existing != null) return existing;

    final future = () async {
      try {
        final dir = await getReceiptsDirectory();
        final dest = File(p.join(dir.path, baseName));
        final key = TigrisStorageService.buildReceiptKey(uid, relativeName);
        final ok =
            await tigris.downloadFile(objectKey: key, destinationFile: dest);
        if (ok && await dest.exists() && await dest.length() > 0) {
          return dest;
        }
      } catch (_) {
        // Offline or transient error; return null gracefully.
      } finally {
        _inFlightDownloads.remove(cacheKey);
      }
      return null;
    }();
    _inFlightDownloads[cacheKey] = future;
    return future;
  }

  Future<void> deleteReceiptFile(String relativeName, {String? uid}) async {
    final file = await resolveReceiptFile(relativeName);
    if (file != null && await file.exists()) {
      await file.delete();
    }
    final tigris = tigrisStorage;
    if (tigris != null && tigris.isConfigured && uid != null && uid.isEmpty == false) {
      try {
        final key = TigrisStorageService.buildReceiptKey(uid, relativeName);
        await tigris.deleteFile(objectKey: key);
      } catch (_) {
        // Best-effort remote cleanup.
      }
    }
  }
}

