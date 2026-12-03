import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// Stores receipt images in app-private local storage and handles missing
/// attachment files gracefully.
class ReceiptStorageService {
  ReceiptStorageService({Future<Directory> Function()? baseDirProvider})
      : _baseDirProvider =
            baseDirProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _baseDirProvider;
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

  Future<void> deleteReceiptFile(String relativeName) async {
    final file = await resolveReceiptFile(relativeName);
    if (file != null && await file.exists()) {
      await file.delete();
    }
  }
}

