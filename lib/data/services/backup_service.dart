import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show ValueSerializer;
import 'package:path/path.dart' as p;

import '../database/app_database.dart' as db;

class BackupManifest {
  const BackupManifest({
    required this.appVersion,
    required this.schemaVersion,
    required this.createdAt,
    required this.fullBackup,
    required this.checksums,
  });

  final String appVersion;
  final int schemaVersion;
  final DateTime createdAt;
  final bool fullBackup;
  final Map<String, String> checksums;

  Map<String, dynamic> toJson() => {
        'appVersion': appVersion,
        'schemaVersion': schemaVersion,
        'createdAt': createdAt.toIso8601String(),
        'fullBackup': fullBackup,
        'checksums': checksums,
      };

  factory BackupManifest.fromJson(Map<String, dynamic> json) {
    final rawChecksums = (json['checksums'] as Map<String, dynamic>?) ?? {};
    return BackupManifest(
      appVersion: json['appVersion'] as String? ?? '1.0.0',
      schemaVersion: json['schemaVersion'] as int? ?? 1,
      createdAt: DateTime.parse(json['createdAt'] as String),
      fullBackup: json['fullBackup'] as bool? ?? false,
      checksums: rawChecksums.map((k, v) => MapEntry(k, v.toString())),
    );
  }
}

class BackupVerificationResult {
  const BackupVerificationResult({
    required this.isValid,
    required this.manifest,
    this.error,
  });

  final bool isValid;
  final BackupManifest? manifest;
  final String? error;
}

class JsonBackupPreview {
  const JsonBackupPreview({
    required this.isValid,
    this.schemaVersion = 1,
    this.exportedAt,
    this.accountsCount = 0,
    this.categoriesCount = 0,
    this.tagsCount = 0,
    this.transactionsCount = 0,
    this.budgetsCount = 0,
    this.recurringRulesCount = 0,
    this.recurringOccurrencesCount = 0,
    this.salarySchedulesCount = 0,
    this.appSettingsCount = 0,
    this.error,
  });

  final bool isValid;
  final int schemaVersion;
  final DateTime? exportedAt;
  final int accountsCount;
  final int categoriesCount;
  final int tagsCount;
  final int transactionsCount;
  final int budgetsCount;
  final int recurringRulesCount;
  final int recurringOccurrencesCount;
  final int salarySchedulesCount;
  final int appSettingsCount;
  final String? error;

  int get totalRecords =>
      accountsCount +
      categoriesCount +
      tagsCount +
      transactionsCount +
      budgetsCount +
      recurringRulesCount +
      recurringOccurrencesCount +
      salarySchedulesCount +
      appSettingsCount;
}

class JsonImportResult {
  const JsonImportResult({
    required this.accountsImported,
    required this.categoriesImported,
    required this.tagsImported,
    required this.transactionsImported,
    required this.budgetsImported,
    required this.recurringRulesImported,
    required this.recurringOccurrencesImported,
    required this.salarySchedulesImported,
    required this.appSettingsImported,
  });

  final int accountsImported;
  final int categoriesImported;
  final int tagsImported;
  final int transactionsImported;
  final int budgetsImported;
  final int recurringRulesImported;
  final int recurringOccurrencesImported;
  final int salarySchedulesImported;
  final int appSettingsImported;

  int get totalImported =>
      accountsImported +
      categoriesImported +
      tagsImported +
      transactionsImported +
      budgetsImported +
      recurringRulesImported +
      recurringOccurrencesImported +
      salarySchedulesImported +
      appSettingsImported;
}

/// Verifiable ZIP + Full JSON backup & restore with SHA-256 manifest checksums.
class BackupService {
  const BackupService._();

  static const dbEntryName = 'vaulta_wallet.sqlite';
  static const jsonEntryName = 'vaulta_backup.json';
  static const manifestEntryName = 'manifest.json';
  static const jsonFormatId = 'vaulta_full_backup';

  static const _jsonSerializer =
      ValueSerializer.defaults(serializeDateTimeValuesAsString: true);

  static String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

  /// Builds a verifiable ZIP backup file at [destinationZip].
  static Future<BackupManifest> createBackup({
    required File databaseFile,
    Directory? receiptsDir,
    required File destinationZip,
    required int schemaVersion,
    db.AppDatabase? database,
    String appVersion = '1.0.0',
    bool includeReceipts = true,
  }) async {
    if (!await databaseFile.exists()) {
      throw StateError('Database file not found.');
    }

    final archive = Archive();
    final checksums = <String, String>{};

    final dbBytes = await databaseFile.readAsBytes();
    checksums[dbEntryName] = sha256Hex(dbBytes);
    archive.addFile(ArchiveFile(dbEntryName, dbBytes.length, dbBytes));

    if (database != null) {
      final jsonStr = await exportFullJsonBackup(
        database,
        appVersion: appVersion,
      );
      final jsonBytes = utf8.encode(jsonStr);
      checksums[jsonEntryName] = sha256Hex(jsonBytes);
      archive.addFile(ArchiveFile(jsonEntryName, jsonBytes.length, jsonBytes));
    }

    if (includeReceipts && receiptsDir != null && await receiptsDir.exists()) {
      await for (final entity in receiptsDir.list()) {
        if (entity is File) {
          final bytes = await entity.readAsBytes();
          final entryName = 'receipts/${p.basename(entity.path)}';
          checksums[entryName] = sha256Hex(bytes);
          archive.addFile(ArchiveFile(entryName, bytes.length, bytes));
        }
      }
    }

    final manifest = BackupManifest(
      appVersion: appVersion,
      schemaVersion: schemaVersion,
      createdAt: DateTime.now(),
      fullBackup: includeReceipts,
      checksums: checksums,
    );
    final manifestBytes = utf8.encode(jsonEncode(manifest.toJson()));
    archive.addFile(
      ArchiveFile(manifestEntryName, manifestBytes.length, manifestBytes),
    );

    final encoded = ZipEncoder().encode(archive);
    await destinationZip.writeAsBytes(encoded, flush: true);
    return manifest;
  }

  /// Validates archive structure, manifest, schema compatibility, and every
  /// SHA-256 checksum before any restore touches local data.
  static Future<BackupVerificationResult> verifyBackup(
    File zipFile, {
    required int maxSupportedSchemaVersion,
  }) async {
    try {
      if (!await zipFile.exists()) {
        return const BackupVerificationResult(
          isValid: false,
          manifest: null,
          error: 'Backup file does not exist.',
        );
      }
      final bytes = await zipFile.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      final manifestFile = archive.findFile(manifestEntryName);
      if (manifestFile == null) {
        return const BackupVerificationResult(
          isValid: false,
          manifest: null,
          error: 'Missing manifest.json in backup archive.',
        );
      }

      final manifestJson = jsonDecode(
        utf8.decode(manifestFile.content as List<int>),
      ) as Map<String, dynamic>;
      final manifest = BackupManifest.fromJson(manifestJson);

      if (manifest.schemaVersion > maxSupportedSchemaVersion) {
        return BackupVerificationResult(
          isValid: false,
          manifest: manifest,
          error:
              'Backup schema v${manifest.schemaVersion} is newer than supported v$maxSupportedSchemaVersion.',
        );
      }

      if (!manifest.checksums.containsKey(dbEntryName)) {
        return BackupVerificationResult(
          isValid: false,
          manifest: manifest,
          error: 'Backup manifest is missing database entry.',
        );
      }

      for (final entry in manifest.checksums.entries) {
        final archived = archive.findFile(entry.key);
        if (archived == null) {
          return BackupVerificationResult(
            isValid: false,
            manifest: manifest,
            error: 'Missing file in archive: ${entry.key}',
          );
        }
        final actualHash = sha256Hex(archived.content as List<int>);
        if (actualHash != entry.value) {
          return BackupVerificationResult(
            isValid: false,
            manifest: manifest,
            error: 'Checksum mismatch for ${entry.key}. Backup may be corrupted.',
          );
        }
      }

      return BackupVerificationResult(isValid: true, manifest: manifest);
    } catch (e) {
      return BackupVerificationResult(
        isValid: false,
        manifest: null,
        error: 'Invalid backup archive: $e',
      );
    }
  }

  /// Restores database and receipts after verification.
  static Future<void> restoreBackup({
    required File zipFile,
    required File destinationDbFile,
    required Directory destinationReceiptsDir,
    required int maxSupportedSchemaVersion,
  }) async {
    final check = await verifyBackup(
      zipFile,
      maxSupportedSchemaVersion: maxSupportedSchemaVersion,
    );
    if (!check.isValid) {
      throw StateError(check.error ?? 'Backup verification failed.');
    }

    final archive = ZipDecoder().decodeBytes(await zipFile.readAsBytes());
    final dbEntry = archive.findFile(dbEntryName)!;
    await destinationDbFile.parent.create(recursive: true);
    await destinationDbFile.writeAsBytes(
      dbEntry.content as List<int>,
      flush: true,
    );

    if (!await destinationReceiptsDir.exists()) {
      await destinationReceiptsDir.create(recursive: true);
    }
      for (final file in archive.files) {
      if (file.isFile && file.name.startsWith('receipts/')) {
        final outFile = File(
          p.join(destinationReceiptsDir.path, p.basename(file.name)),
        );
        await outFile.writeAsBytes(file.content as List<int>, flush: true);
      }
    }
  }

  /// Exports every table in [database] into a structured, human-readable JSON
  /// backup covering wallets, categories, tags, transactions, budgets,
  /// recurring rules/occurrences, salary schedules, and app settings.
  static Future<String> exportFullJsonBackup(
    db.AppDatabase database, {
    String appVersion = '1.0.0',
  }) async {
    final accounts = await database.select(database.accounts).get();
    final categories = await database.select(database.categories).get();
    final tags = await database.select(database.tags).get();
    final transactions = await database.select(database.transactions).get();
    final txTags = await database.select(database.transactionTags).get();
    final budgets = await database.select(database.budgets).get();
    final rules = await database.select(database.recurringRules).get();
    final occurrences =
        await database.select(database.recurringOccurrences).get();
    final salaries = await database.select(database.salarySchedules).get();
    final settings = await database.select(database.appSettings).get();

    final payload = <String, dynamic>{
      'format': jsonFormatId,
      'schemaVersion': database.schemaVersion,
      'appVersion': appVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'counts': {
        'accounts': accounts.length,
        'categories': categories.length,
        'tags': tags.length,
        'transactions': transactions.length,
        'transactionTags': txTags.length,
        'budgets': budgets.length,
        'recurringRules': rules.length,
        'recurringOccurrences': occurrences.length,
        'salarySchedules': salaries.length,
        'appSettings': settings.length,
      },
      'data': {
        'accounts': [
          for (final row in accounts)
            row.toJson(serializer: _jsonSerializer),
        ],
        'categories': [
          for (final row in categories)
            row.toJson(serializer: _jsonSerializer),
        ],
        'tags': [
          for (final row in tags) row.toJson(serializer: _jsonSerializer),
        ],
        'transactions': [
          for (final row in transactions)
            row.toJson(serializer: _jsonSerializer),
        ],
        'transactionTags': [
          for (final row in txTags) row.toJson(serializer: _jsonSerializer),
        ],
        'budgets': [
          for (final row in budgets) row.toJson(serializer: _jsonSerializer),
        ],
        'recurringRules': [
          for (final row in rules) row.toJson(serializer: _jsonSerializer),
        ],
        'recurringOccurrences': [
          for (final row in occurrences)
            row.toJson(serializer: _jsonSerializer),
        ],
        'salarySchedules': [
          for (final row in salaries) row.toJson(serializer: _jsonSerializer),
        ],
        'appSettings': [
          for (final row in settings) row.toJson(serializer: _jsonSerializer),
        ],
      },
    };

    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Validates a JSON backup string and summarizes all record counts without
  /// touching the database.
  static JsonBackupPreview previewFullJsonBackup(
    String jsonContent, {
    required int maxSupportedSchemaVersion,
  }) {
    try {
      final decoded = jsonDecode(jsonContent);
      if (decoded is! Map<String, dynamic>) {
        return const JsonBackupPreview(
          isValid: false,
          error: 'JSON root must be an object.',
        );
      }

      final format = decoded['format'] as String?;
      if (format != null && format != jsonFormatId) {
        return JsonBackupPreview(
          isValid: false,
          error: 'Unsupported backup format: $format',
        );
      }

      final schemaVersion = (decoded['schemaVersion'] as num?)?.toInt() ?? 1;
      if (schemaVersion > maxSupportedSchemaVersion) {
        return JsonBackupPreview(
          isValid: false,
          schemaVersion: schemaVersion,
          error:
              'Backup schema v$schemaVersion is newer than supported v$maxSupportedSchemaVersion.',
        );
      }

      final data = _extractDataSection(decoded);
      if (data == null) {
        return const JsonBackupPreview(
          isValid: false,
          error: 'Missing "data" section in JSON backup.',
        );
      }

      final exportedAtRaw = decoded['exportedAt'] as String?;
      final exportedAt =
          exportedAtRaw != null ? DateTime.tryParse(exportedAtRaw) : null;

      return JsonBackupPreview(
        isValid: true,
        schemaVersion: schemaVersion,
        exportedAt: exportedAt,
        accountsCount: _listOfMaps(data['accounts']).length,
        categoriesCount: _listOfMaps(data['categories']).length,
        tagsCount: _listOfMaps(data['tags']).length,
        transactionsCount: _listOfMaps(data['transactions']).length,
        budgetsCount: _listOfMaps(data['budgets']).length,
        recurringRulesCount: _listOfMaps(data['recurringRules']).length,
        recurringOccurrencesCount:
            _listOfMaps(data['recurringOccurrences']).length,
        salarySchedulesCount: _listOfMaps(data['salarySchedules']).length,
        appSettingsCount: _listOfMaps(data['appSettings']).length,
      );
    } catch (e) {
      return JsonBackupPreview(
        isValid: false,
        error: 'Invalid JSON backup: $e',
      );
    }
  }

  /// Imports all entities from a JSON backup into [database] atomically.
  /// When [replaceExisting] is true, existing local rows are cleared first;
  /// otherwise rows are merged via upsert.
  static Future<JsonImportResult> importFullJsonBackup(
    db.AppDatabase database,
    String jsonContent, {
    required int maxSupportedSchemaVersion,
    bool replaceExisting = false,
  }) async {
    final preview = previewFullJsonBackup(
      jsonContent,
      maxSupportedSchemaVersion: maxSupportedSchemaVersion,
    );
    if (!preview.isValid) {
      throw StateError(preview.error ?? 'Invalid JSON backup.');
    }

    final decoded = jsonDecode(jsonContent) as Map<String, dynamic>;
    final data = _extractDataSection(decoded)!;

    final accounts = _listOfMaps(data['accounts'])
        .map((m) => db.Account.fromJson(m, serializer: _jsonSerializer))
        .toList();
    final categories = _listOfMaps(data['categories'])
        .map((m) => db.Category.fromJson(m, serializer: _jsonSerializer))
        .toList();
    final tags = _listOfMaps(data['tags'])
        .map((m) => db.Tag.fromJson(m, serializer: _jsonSerializer))
        .toList();
    final transactions = _listOfMaps(data['transactions'])
        .map((m) => db.Transaction.fromJson(m, serializer: _jsonSerializer))
        .toList();
    final txTags = _listOfMaps(data['transactionTags'])
        .map((m) => db.TransactionTag.fromJson(m, serializer: _jsonSerializer))
        .toList();
    final budgets = _listOfMaps(data['budgets'])
        .map((m) => db.Budget.fromJson(m, serializer: _jsonSerializer))
        .toList();
    final rules = _listOfMaps(data['recurringRules'])
        .map((m) => db.RecurringRule.fromJson(m, serializer: _jsonSerializer))
        .toList();
    final occurrences = _listOfMaps(data['recurringOccurrences'])
        .map(
          (m) => db.RecurringOccurrence.fromJson(m, serializer: _jsonSerializer),
        )
        .toList();
    final salaries = _listOfMaps(data['salarySchedules'])
        .map((m) => db.SalarySchedule.fromJson(m, serializer: _jsonSerializer))
        .toList();
    final settings = _listOfMaps(data['appSettings'])
        .map((m) => db.AppSetting.fromJson(m, serializer: _jsonSerializer))
        .toList();

    await database.transaction(() async {
      if (replaceExisting) {
        await database.delete(database.transactionTags).go();
        await database.delete(database.attachments).go();
        await database.delete(database.recurringOccurrences).go();
        await database.delete(database.recurringRules).go();
        await database.delete(database.salarySchedules).go();
        await database.delete(database.budgets).go();
        await database.delete(database.transactions).go();
        await database.delete(database.tags).go();
        await database.delete(database.accounts).go();
        await database.delete(database.categories).go();
        await database.delete(database.appSettings).go();
      }

      for (final row in accounts) {
        await database.into(database.accounts).insertOnConflictUpdate(row);
      }
      for (final row in categories) {
        await database.into(database.categories).insertOnConflictUpdate(row);
      }
      for (final row in tags) {
        await database.into(database.tags).insertOnConflictUpdate(row);
      }
      for (final row in transactions) {
        await database.into(database.transactions).insertOnConflictUpdate(row);
      }
      for (final row in txTags) {
        await database
            .into(database.transactionTags)
            .insertOnConflictUpdate(row);
      }
      for (final row in budgets) {
        await database.into(database.budgets).insertOnConflictUpdate(row);
      }
      for (final row in rules) {
        await database
            .into(database.recurringRules)
            .insertOnConflictUpdate(row);
      }
      for (final row in occurrences) {
        await database
            .into(database.recurringOccurrences)
            .insertOnConflictUpdate(row);
      }
      for (final row in salaries) {
        await database
            .into(database.salarySchedules)
            .insertOnConflictUpdate(row);
      }
      for (final row in settings) {
        await database.into(database.appSettings).insertOnConflictUpdate(row);
      }
    });

    return JsonImportResult(
      accountsImported: accounts.length,
      categoriesImported: categories.length,
      tagsImported: tags.length,
      transactionsImported: transactions.length,
      budgetsImported: budgets.length,
      recurringRulesImported: rules.length,
      recurringOccurrencesImported: occurrences.length,
      salarySchedulesImported: salaries.length,
      appSettingsImported: settings.length,
    );
  }

  static Map<String, dynamic>? _extractDataSection(
    Map<String, dynamic> decoded,
  ) {
    final nested = decoded['data'];
    if (nested is Map<String, dynamic>) return nested;
    if (decoded.containsKey('accounts') ||
        decoded.containsKey('transactions') ||
        decoded.containsKey('budgets')) {
      return decoded;
    }
    return null;
  }

  static List<Map<String, dynamic>> _listOfMaps(dynamic raw) {
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
  }
}

