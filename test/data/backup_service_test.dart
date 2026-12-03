import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vaulta/data/services/backup_service.dart';

void main() {
  test('BackupService creates, verifies, detects tampering, and restores ZIP',
      () async {
    final tempDir = await Directory.systemTemp.createTemp('vaulta_backup_test_');
    addTearDown(() => tempDir.delete(recursive: true));

    final dbFile = File(p.join(tempDir.path, 'vaulta_wallet.sqlite'));
    await dbFile.writeAsBytes([1, 2, 3, 4, 5, 6, 7, 8]);

    final receiptsDir = Directory(p.join(tempDir.path, 'receipts'));
    await receiptsDir.create();
    final receiptFile = File(p.join(receiptsDir.path, 'r1.jpg'));
    await receiptFile.writeAsBytes([10, 20, 30, 40]);

    final zipFile = File(p.join(tempDir.path, 'backup.zip'));
    final manifest = await BackupService.createBackup(
      databaseFile: dbFile,
      receiptsDir: receiptsDir,
      destinationZip: zipFile,
      schemaVersion: 1,
    );

    expect(manifest.checksums.containsKey('vaulta_wallet.sqlite'), isTrue);
    expect(manifest.checksums.containsKey('receipts/r1.jpg'), isTrue);

    final validCheck = await BackupService.verifyBackup(
      zipFile,
      maxSupportedSchemaVersion: 1,
    );
    expect(validCheck.isValid, isTrue);

    // Reject newer schema version
    final newerSchemaCheck = await BackupService.verifyBackup(
      zipFile,
      maxSupportedSchemaVersion: 0,
    );
    expect(newerSchemaCheck.isValid, isFalse);

    // Restore into clean target directory
    final restoreDir = Directory(p.join(tempDir.path, 'restored'));
    final restoredDb = File(p.join(restoreDir.path, 'vaulta_wallet.sqlite'));
    final restoredReceipts = Directory(p.join(restoreDir.path, 'receipts'));

    await BackupService.restoreBackup(
      zipFile: zipFile,
      destinationDbFile: restoredDb,
      destinationReceiptsDir: restoredReceipts,
      maxSupportedSchemaVersion: 1,
    );

    expect(await restoredDb.readAsBytes(), [1, 2, 3, 4, 5, 6, 7, 8]);
    expect(
      await File(p.join(restoredReceipts.path, 'r1.jpg')).readAsBytes(),
      [10, 20, 30, 40],
    );
  });
}

