import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/entities/account.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/saved_location.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/balance_calculator.dart';
import '../database/app_database.dart' as db;

class AccountWithBalance {
  const AccountWithBalance({
    required this.account,
    required this.summary,
  });

  final Account account;
  final BalanceSummary summary;
}

class WalletRepository {
  WalletRepository(this._db);

  final db.AppDatabase _db;
  static const _uuid = Uuid();

  // ---------------------------------------------------------------------------
  // Accounts
  // ---------------------------------------------------------------------------

  Stream<List<Account>> watchAccounts({bool includeArchived = false}) {
    final query = _db.select(_db.accounts);
    if (!includeArchived) {
      query.where((a) => a.isArchived.equals(false));
    }
    query.orderBy([(a) => OrderingTerm.asc(a.createdAt)]);
    return query.watch().map((rows) => rows.map(_mapAccount).toList());
  }

  Future<List<Account>> getAccounts({bool includeArchived = false}) async {
    final query = _db.select(_db.accounts);
    if (!includeArchived) {
      query.where((a) => a.isArchived.equals(false));
    }
    query.orderBy([(a) => OrderingTerm.asc(a.createdAt)]);
    final rows = await query.get();
    return rows.map(_mapAccount).toList();
  }

  Future<Account> createAccount({
    required String name,
    required AccountType type,
    required int openingBalanceMinor,
    String currencyCode = 'INR',
    String? institutionName,
    String? cardSuffix,
    int? creditLimitMinor,
    int? billingDay,
    int? dueDay,
    int colorValue = 0xFF3B82F6,
    String iconName = 'account_balance_wallet',
    bool includeInTotal = true,
  }) async {
    final now = DateTime.now();
    final id = _uuid.v4();
    await _db.into(_db.accounts).insert(
          db.AccountsCompanion.insert(
            id: id,
            name: name.trim(),
            type: type.name,
            openingBalanceMinor: openingBalanceMinor,
            currencyCode: Value(currencyCode),
            institutionName: Value(institutionName?.trim()),
            cardSuffix: Value(cardSuffix?.trim()),
            creditLimitMinor: Value(creditLimitMinor),
            billingDay: Value(billingDay),
            dueDay: Value(dueDay),
            color: Value(colorValue),
            icon: Value(iconName),
            includeInTotal: Value(includeInTotal),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await (_db.select(_db.accounts)
          ..where((a) => a.id.equals(id)))
        .getSingle();
    return _mapAccount(row);
  }

  Future<void> updateAccount(Account account) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(account.id)))
        .write(
      db.AccountsCompanion(
        name: Value(account.name.trim()),
        type: Value(account.type.name),
        openingBalanceMinor: Value(account.openingBalanceMinor),
        currencyCode: Value(account.currencyCode),
        institutionName: Value(account.institutionName?.trim()),
        cardSuffix: Value(account.cardSuffix?.trim()),
        creditLimitMinor: Value(account.creditLimitMinor),
        billingDay: Value(account.billingDay),
        dueDay: Value(account.dueDay),
        color: Value(account.colorValue),
        icon: Value(account.iconName),
        includeInTotal: Value(account.includeInTotal),
        isArchived: Value(account.isArchived),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> setAccountArchived(String accountId, bool archived) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId)))
        .write(
      db.AccountsCompanion(
        isArchived: Value(archived),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Prevents deleting an account that has dependent transactions.
  Future<bool> canDeleteAccount(String accountId) async {
    final count = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.accountId.equals(accountId) |
                t.destinationAccountId.equals(accountId),
          ))
        .get();
    return count.isEmpty;
  }

  Future<void> _recordDeletedId(String settingsKey, String id) async {
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(settingsKey)))
        .getSingleOrNull();
    final ids = <String>{};
    if (row != null && row.value.isNotEmpty) {
      try {
        final decoded = jsonDecode(row.value);
        if (decoded is List) {
          ids.addAll(decoded.whereType<String>());
        }
      } catch (_) {}
    }
    ids.add(id);
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          db.AppSettingsCompanion.insert(
            key: settingsKey,
            value: jsonEncode(ids.toList()),
            updatedAt: DateTime.now(),
          ),
        );
  }

  Future<void> deleteAccountIfEmpty(String accountId) async {
    final allowed = await canDeleteAccount(accountId);
    if (!allowed) {
      throw StateError(
        'Cannot delete account with existing transactions. Archive it instead.',
      );
    }
    await (_db.delete(_db.accounts)..where((a) => a.id.equals(accountId))).go();
    await _recordDeletedId('deleted_account_ids', accountId);
  }

  Future<void> deleteAccountCascade(String accountId) async {
    await _db.transaction(() async {
      final affectedTxs = await (_db.select(_db.transactions)
            ..where(
              (t) =>
                  t.accountId.equals(accountId) |
                  t.destinationAccountId.equals(accountId),
            ))
          .get();
      final txIds = affectedTxs.map((t) => t.id).toList();
      if (txIds.isNotEmpty) {
        await (_db.delete(_db.transactionTags)
              ..where((tt) => tt.transactionId.isIn(txIds)))
            .go();
        await (_db.delete(_db.transactions)..where((t) => t.id.isIn(txIds)))
            .go();
      }
      await (_db.delete(_db.recurringRules)
            ..where((r) => r.accountId.equals(accountId)))
          .go();
      await (_db.delete(_db.salarySchedules)
            ..where((s) => s.accountId.equals(accountId)))
          .go();
      await (_db.delete(_db.accounts)..where((a) => a.id.equals(accountId)))
          .go();
    });
    await _recordDeletedId('deleted_account_ids', accountId);
  }

  // ---------------------------------------------------------------------------
  // Categories & Tags
  // ---------------------------------------------------------------------------

  Stream<List<CategoryEntity>> watchCategories({
    String? type,
    bool includeArchived = false,
  }) {
    final query = _db.select(_db.categories);
    if (type != null) {
      query.where((c) => c.type.equals(type));
    }
    if (!includeArchived) {
      query.where((c) => c.isArchived.equals(false));
    }
    query.orderBy([(c) => OrderingTerm.asc(c.sortOrder)]);
    return query.watch().map((rows) => rows.map(_mapCategory).toList());
  }

  Future<CategoryEntity> createCategory({
    required String name,
    required String type,
    String? parentId,
    String icon = 'label',
    int color = 0xFF3B82F6,
  }) async {
    final id = _uuid.v4();
    await _db.into(_db.categories).insert(
          db.CategoriesCompanion.insert(
            id: id,
            name: name.trim(),
            type: type,
            parentId: Value(parentId),
            icon: icon,
            color: color,
          ),
        );
    final row = await (_db.select(_db.categories)
          ..where((c) => c.id.equals(id)))
        .getSingle();
    return _mapCategory(row);
  }

  Future<void> renameCategory(String id, String newName) async {
    await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      db.CategoriesCompanion(name: Value(newName.trim())),
    );
  }

  Future<void> updateCategory({
    required String id,
    required String name,
    required int color,
    String? icon,
  }) async {
    await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      db.CategoriesCompanion(
        name: Value(name.trim()),
        color: Value(color),
        icon: icon != null ? Value(icon) : const Value.absent(),
      ),
    );
  }

  Future<void> reorderCategories(List<String> orderedIds) async {
    await _db.batch((batch) {
      for (var i = 0; i < orderedIds.length; i++) {
        batch.update(
          _db.categories,
          db.CategoriesCompanion(sortOrder: Value(i)),
          where: (c) => c.id.equals(orderedIds[i]),
        );
      }
    });
  }

  Future<void> setCategoryArchived(String id, bool archived) async {
    await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      db.CategoriesCompanion(isArchived: Value(archived)),
    );
  }

  static const _tagOrderKey = 'tag_order';

  Future<List<TagEntity>> _getOrderedTags() async {
    final rows = await (_db.select(_db.tags)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
    final orderRow = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(_tagOrderKey)))
        .getSingleOrNull();
    final orderIds = <String>[];
    if (orderRow != null && orderRow.value.isNotEmpty) {
      try {
        final decoded = jsonDecode(orderRow.value);
        if (decoded is List) {
          orderIds.addAll(decoded.whereType<String>());
        }
      } catch (_) {}
    }
    final orderMap = {for (var i = 0; i < orderIds.length; i++) orderIds[i]: i};
    final tags = rows.map(_mapTag).toList();
    tags.sort((a, b) {
      final ia = orderMap[a.id];
      final ib = orderMap[b.id];
      if (ia != null && ib != null) return ia.compareTo(ib);
      if (ia != null) return -1;
      if (ib != null) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return tags;
  }

  Stream<List<TagEntity>> watchTags() {
    return _db
        .customSelect(
          'SELECT 1',
          readsFrom: {_db.tags, _db.appSettings},
        )
        .watch()
        .asyncMap((_) => _getOrderedTags());
  }

  Future<void> reorderTags(List<String> orderedIds) async {
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          db.AppSettingsCompanion.insert(
            key: _tagOrderKey,
            value: jsonEncode(orderedIds),
            updatedAt: DateTime.now(),
          ),
        );
  }

  Future<TagEntity> createTag({
    required String name,
    int color = 0xFF3B82F6,
  }) async {
    final id = _uuid.v4();
    final now = DateTime.now();
    await _db.into(_db.tags).insert(
          db.TagsCompanion.insert(
            id: id,
            name: name.trim(),
            color: Value(color),
            createdAt: now,
          ),
        );
    return TagEntity(id: id, name: name.trim(), color: color, createdAt: now);
  }

  Future<void> updateTag({
    required String id,
    required String name,
    required int color,
  }) async {
    await (_db.update(_db.tags)..where((t) => t.id.equals(id))).write(
      db.TagsCompanion(
        name: Value(name.trim()),
        color: Value(color),
      ),
    );
  }

  Future<void> deleteTagSafely(String tagId) async {
    await _db.transaction(() async {
      await (_db.delete(_db.transactionTags)
            ..where((tt) => tt.tagId.equals(tagId)))
          .go();
      await (_db.delete(_db.tags)..where((t) => t.id.equals(tagId))).go();
    });
    await _recordDeletedId('deleted_tag_ids', tagId);
  }

  // ---------------------------------------------------------------------------
  // Saved Locations
  // ---------------------------------------------------------------------------

  static const _savedLocationsKey = 'saved_locations';

  List<SavedLocation> _decodeLocations(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded
            .whereType<Map<String, dynamic>>()
            .map(SavedLocation.fromJson)
            .where((l) => l.name.trim().isNotEmpty)
            .toList();
      }
    } catch (_) {
      // Ignore corrupt JSON.
    }
    return const [];
  }

  Stream<List<SavedLocation>> watchSavedLocations() {
    return (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(_savedLocationsKey)))
        .watchSingleOrNull()
        .map((row) => _decodeLocations(row?.value));
  }

  Future<List<SavedLocation>> getSavedLocations() async {
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(_savedLocationsKey)))
        .getSingleOrNull();
    return _decodeLocations(row?.value);
  }

  Future<void> _writeSavedLocations(List<SavedLocation> locations) async {
    final payload = jsonEncode(locations.map((e) => e.toJson()).toList());
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          db.AppSettingsCompanion.insert(
            key: _savedLocationsKey,
            value: payload,
            updatedAt: DateTime.now(),
          ),
        );
  }

  Future<SavedLocation> createSavedLocation({
    required String name,
    String? address,
    int color = 0xFF2878F0,
    int? startMinutes,
    int? endMinutes,
  }) async {
    final trimmed = name.trim();
    final existing = await getSavedLocations();
    final duplicate = existing
        .where((l) => l.name.toLowerCase() == trimmed.toLowerCase())
        .firstOrNull;
    if (duplicate != null) return duplicate;

    final created = SavedLocation(
      id: _uuid.v4(),
      name: trimmed,
      address: address?.trim().isEmpty == true ? null : address?.trim(),
      color: color,
      startMinutes: startMinutes,
      endMinutes: endMinutes,
      updatedAt: DateTime.now(),
    );
    await _writeSavedLocations([...existing, created]);
    return created;
  }

  Future<void> updateSavedLocation({
    required String id,
    required String name,
    String? address,
    required int color,
    int? startMinutes,
    int? endMinutes,
    bool clearTimeWindow = false,
  }) async {
    final existing = await getSavedLocations();
    final updated = [
      for (final loc in existing)
        if (loc.id == id)
          loc.copyWith(
            name: name.trim(),
            address: address?.trim().isEmpty == true ? null : address?.trim(),
            color: color,
            startMinutes: startMinutes,
            endMinutes: endMinutes,
            updatedAt: DateTime.now(),
            clearTimeWindow: clearTimeWindow,
          )
        else
          loc,
    ];
    await _writeSavedLocations(updated);
  }

  Future<void> deleteSavedLocation(String id) async {
    final existing = await getSavedLocations();
    await _writeSavedLocations(existing.where((l) => l.id != id).toList());
    await _recordDeletedId('deleted_location_ids', id);
  }

  Future<void> reorderSavedLocations(List<String> orderedIds) async {
    final existing = await getSavedLocations();
    final byId = {for (final loc in existing) loc.id: loc};
    final reordered = <SavedLocation>[
      for (final id in orderedIds)
        if (byId.containsKey(id)) byId[id]!,
      for (final loc in existing)
        if (!orderedIds.contains(loc.id)) loc,
    ];
    await _writeSavedLocations(reordered);
  }

  // ---------------------------------------------------------------------------
  // Transactions
  // ---------------------------------------------------------------------------

  Stream<List<TransactionRecord>> watchTransactions({
    bool includeDeleted = false,
  }) {
    final query = _db.select(_db.transactions);
    if (!includeDeleted) {
      query.where((t) => t.deletedAt.isNull());
    }
    query.orderBy([(t) => OrderingTerm.desc(t.transactionAt)]);
    return query.watch().map((rows) => rows.map(_mapTransaction).toList());
  }

  Future<List<TransactionRecord>> getTransactions({
    bool includeDeleted = false,
  }) async {
    final query = _db.select(_db.transactions);
    if (!includeDeleted) {
      query.where((t) => t.deletedAt.isNull());
    }
    query.orderBy([(t) => OrderingTerm.desc(t.transactionAt)]);
    final rows = await query.get();
    return rows.map(_mapTransaction).toList();
  }

  Future<List<String>> getTagIdsForTransaction(String transactionId) async {
    final rows = await (_db.select(_db.transactionTags)
          ..where((tt) => tt.transactionId.equals(transactionId)))
        .get();
    return rows.map((r) => r.tagId).toList();
  }

  /// Checks if a matching transaction (same type, amount, account, category,
  /// description) was logged within 2 minutes (prevents accidental double-taps
  /// without blocking legitimate repeat purchases on the same day).
  Future<bool> hasLikelyDuplicate({
    required TransactionType type,
    required int amountMinor,
    required String accountId,
    String? categoryId,
    required DateTime transactionAt,
    String? description,
  }) async {
    final start = transactionAt.subtract(const Duration(minutes: 2));
    final end = transactionAt.add(const Duration(minutes: 2));
    final candidates = await (_db.select(_db.transactions)
          ..where(
            (t) =>
                t.deletedAt.isNull() &
                t.type.equals(type.name) &
                t.amountMinor.equals(amountMinor) &
                t.accountId.equals(accountId) &
                (categoryId == null
                    ? t.categoryId.isNull()
                    : t.categoryId.equals(categoryId)) &
                t.transactionAt.isBetweenValues(start, end),
          ))
        .get();

    if (candidates.isEmpty) return false;
    final cleanDesc = (description ?? '').trim().toLowerCase();
    return candidates.any(
      (c) => (c.description ?? '').trim().toLowerCase() == cleanDesc,
    );
  }

  Future<TransactionRecord> saveTransaction({
    String? existingId,
    required TransactionType type,
    required int amountMinor,
    required String accountId,
    String? destinationAccountId,
    String? categoryId,
    String? description,
    String? notes,
    required DateTime transactionAt,
    String? paymentMethod,
    String? locationText,
    List<String> tagIds = const [],
    String currencyCode = 'INR',
  }) async {
    final now = DateTime.now();
    final id = existingId ?? _uuid.v4();
    final record = TransactionRecord(
      id: id,
      type: type,
      amountMinor: amountMinor,
      currencyCode: currencyCode,
      accountId: accountId,
      destinationAccountId: destinationAccountId,
      categoryId: categoryId,
      description: description?.trim(),
      notes: notes?.trim(),
      transactionAt: transactionAt,
      paymentMethod: paymentMethod,
      locationText: locationText?.trim(),
      createdAt: now,
      updatedAt: now,
    );

    final validationError = BalanceCalculator.validateTransaction(record);
    if (validationError != null) {
      throw ArgumentError(validationError);
    }

    await _db.transaction(() async {
      if (existingId == null) {
        await _db.into(_db.transactions).insert(
              db.TransactionsCompanion.insert(
                id: id,
                type: type.name,
                amountMinor: amountMinor,
                currencyCode: Value(currencyCode),
                accountId: accountId,
                destinationAccountId: Value(destinationAccountId),
                categoryId: Value(categoryId),
                description: Value(description?.trim()),
                notes: Value(notes?.trim()),
                transactionAt: transactionAt,
                paymentMethod: Value(paymentMethod),
                locationText: Value(locationText?.trim()),
                createdAt: now,
                updatedAt: now,
              ),
            );
      } else {
        await (_db.update(_db.transactions)..where((t) => t.id.equals(id)))
            .write(
          db.TransactionsCompanion(
            type: Value(type.name),
            amountMinor: Value(amountMinor),
            currencyCode: Value(currencyCode),
            accountId: Value(accountId),
            destinationAccountId: Value(destinationAccountId),
            categoryId: Value(categoryId),
            description: Value(description?.trim()),
            notes: Value(notes?.trim()),
            transactionAt: Value(transactionAt),
            paymentMethod: Value(paymentMethod),
            locationText: Value(locationText?.trim()),
            updatedAt: Value(now),
          ),
        );
        await (_db.delete(_db.transactionTags)
              ..where((tt) => tt.transactionId.equals(id)))
            .go();
      }

      for (final tagId in tagIds.toSet()) {
        await _db.into(_db.transactionTags).insert(
              db.TransactionTagsCompanion.insert(
                transactionId: id,
                tagId: tagId,
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    });

    final saved = await (_db.select(_db.transactions)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    return _mapTransaction(saved);
  }

  Future<TransactionRecord> duplicateTransaction(String transactionId) async {
    final source = await (_db.select(_db.transactions)
          ..where((t) => t.id.equals(transactionId)))
        .getSingle();
    final tagIds = await getTagIdsForTransaction(transactionId);
    final mapped = _mapTransaction(source);
    return saveTransaction(
      type: mapped.type,
      amountMinor: mapped.amountMinor,
      accountId: mapped.accountId,
      destinationAccountId: mapped.destinationAccountId,
      categoryId: mapped.categoryId,
      description: mapped.description,
      notes: mapped.notes,
      transactionAt: DateTime.now(),
      paymentMethod: mapped.paymentMethod,
      locationText: mapped.locationText,
      tagIds: tagIds,
      currencyCode: mapped.currencyCode,
    );
  }

  Future<void> softDeleteTransaction(String transactionId) async {
    final now = DateTime.now();
    await (_db.update(_db.transactions)
          ..where((t) => t.id.equals(transactionId)))
        .write(
      db.TransactionsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
      ),
    );
  }

  Stream<Map<String, List<String>>> watchAllTransactionTagIds() {
    return _db.select(_db.transactionTags).watch().map((rows) {
      final map = <String, List<String>>{};
      for (final row in rows) {
        map.putIfAbsent(row.transactionId, () => []).add(row.tagId);
      }
      return map;
    });
  }

  Future<void> bulkSoftDelete(List<String> transactionIds) async {
    if (transactionIds.isEmpty) return;
    final now = DateTime.now();
    await _db.transaction(() async {
      await (_db.update(_db.transactions)
            ..where((t) => t.id.isIn(transactionIds)))
          .write(
        db.TransactionsCompanion(
          deletedAt: Value(now),
          updatedAt: Value(now),
        ),
      );
    });
  }

  /// Atomically updates category for selected income/expense transactions.
  /// Transfers and credit-card settlements are left untouched.
  Future<int> bulkCategorize(
    List<String> transactionIds,
    String categoryId,
  ) async {
    if (transactionIds.isEmpty) return 0;
    return _db.transaction(() async {
      return (_db.update(_db.transactions)
            ..where(
              (t) =>
                  t.id.isIn(transactionIds) &
                  (t.type.equals(TransactionType.income.name) |
                      t.type.equals(TransactionType.expense.name)),
            ))
          .write(
        db.TransactionsCompanion(
          categoryId: Value(categoryId),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }

  Future<void> restoreTransaction(String transactionId) async {
    await (_db.update(_db.transactions)
          ..where((t) => t.id.equals(transactionId)))
        .write(const db.TransactionsCompanion(deletedAt: Value(null)));
  }

  // ---------------------------------------------------------------------------
  // Attachments & Full Reset
  // ---------------------------------------------------------------------------

  Future<void> addAttachment({
    required String transactionId,
    required String localPath,
    required String mimeType,
    required int fileSize,
  }) async {
    await _db.into(_db.attachments).insert(
          db.AttachmentsCompanion.insert(
            id: _uuid.v4(),
            transactionId: transactionId,
            localPath: localPath,
            mimeType: mimeType,
            fileSize: fileSize,
            createdAt: DateTime.now(),
          ),
        );
  }

  Future<List<db.Attachment>> getAttachmentsForTransaction(
    String transactionId,
  ) {
    return (_db.select(_db.attachments)
          ..where((a) => a.transactionId.equals(transactionId)))
        .get();
  }

  Future<void> removeAttachment(String attachmentId) async {
    final existing = await (_db.select(_db.attachments)
          ..where((a) => a.id.equals(attachmentId)))
        .getSingleOrNull();
    await (_db.delete(_db.attachments)
          ..where((a) => a.id.equals(attachmentId)))
        .go();
    if (existing == null) return;

    const tombstoneKey = 'deleted_attachment_items';
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(tombstoneKey)))
        .getSingleOrNull();
    final items = <Map<String, dynamic>>[];
    if (row != null && row.value.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(row.value);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              items.add(Map<String, dynamic>.from(item));
            }
          }
        }
      } catch (_) {}
    }
    if (!items.any((e) => e['id'] == existing.id)) {
      items.add({'id': existing.id, 'localPath': existing.localPath});
      await _db.into(_db.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: tombstoneKey,
              value: jsonEncode(items),
              updatedAt: DateTime.now(),
            ),
          );
    }
  }

  Future<void> deleteAllLocalData() async {
    await _db.transaction(() async {
      await _db.delete(_db.attachments).go();
      await _db.delete(_db.transactionTags).go();
      await _db.delete(_db.recurringOccurrences).go();
      await _db.delete(_db.recurringRules).go();
      await _db.delete(_db.salarySchedules).go();
      await _db.delete(_db.budgets).go();
      await _db.delete(_db.transactions).go();
      await _db.delete(_db.tags).go();
      await _db.delete(_db.accounts).go();
      await _db.delete(_db.appSettings).go();
    });
  }

  // ---------------------------------------------------------------------------
  // Mappers
  // ---------------------------------------------------------------------------

  Account _mapAccount(db.Account row) => Account(
        id: row.id,
        name: row.name,
        type: AccountType.values.byName(row.type),
        openingBalanceMinor: row.openingBalanceMinor,
        currencyCode: row.currencyCode,
        institutionName: row.institutionName,
        cardSuffix: row.cardSuffix,
        creditLimitMinor: row.creditLimitMinor,
        billingDay: row.billingDay,
        dueDay: row.dueDay,
        colorValue: row.color,
        iconName: row.icon,
        includeInTotal: row.includeInTotal,
        isArchived: row.isArchived,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );

  CategoryEntity _mapCategory(db.Category row) => CategoryEntity(
        id: row.id,
        name: row.name,
        type: row.type,
        parentId: row.parentId,
        icon: row.icon,
        color: row.color,
        sortOrder: row.sortOrder,
        isDefault: row.isDefault,
        isArchived: row.isArchived,
      );

  TagEntity _mapTag(db.Tag row) => TagEntity(
        id: row.id,
        name: row.name,
        color: row.color,
        createdAt: row.createdAt,
      );

  TransactionRecord _mapTransaction(db.Transaction row) => TransactionRecord(
        id: row.id,
        type: TransactionType.values.byName(row.type),
        amountMinor: row.amountMinor,
        currencyCode: row.currencyCode,
        accountId: row.accountId,
        destinationAccountId: row.destinationAccountId,
        categoryId: row.categoryId,
        description: row.description,
        notes: row.notes,
        transactionAt: row.transactionAt,
        paymentMethod: row.paymentMethod,
        locationText: row.locationText,
        recurringOccurrenceId: row.recurringOccurrenceId,
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
        deletedAt: row.deletedAt,
      );
}

