import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:drift/drift.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../domain/entities/saved_location.dart';
import '../../domain/entities/savings_goal.dart';
import '../../domain/entities/split_iou.dart';
import '../../domain/entities/user_profile.dart';
import '../database/app_database.dart' as db;
import '../repositories/goals_and_splits_repository.dart';
import '../repositories/recurring_repository.dart';
import 'cloud_auth_service.dart';
import 'receipt_storage_service.dart';
import 'tigris_storage_service.dart';
import 'user_profile_service.dart';

class CloudSyncResult {
  const CloudSyncResult({
    required this.pushedCount,
    required this.pulledCount,
    required this.syncedAt,
  });

  final int pushedCount;
  final int pulledCount;
  final DateTime syncedAt;
}

/// Bidirectional Last-Write-Wins sync between Vaulta's local SQLite database
/// and Cloud Firestore under `/users/{uid}/...` for multi-device use.
class CloudSyncService {
  CloudSyncService(
    this._db,
    this._profileService, {
    this.receiptStorage,
    this.tigrisStorage,
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final db.AppDatabase _db;
  final UserProfileService _profileService;
  final ReceiptStorageService? receiptStorage;
  final TigrisStorageService? tigrisStorage;
  final FlutterSecureStorage _secureStorage;

  static const String _lastSyncStorageKey = 'vaulta_last_successful_sync_at_v1';
  static const String _pendingOverwriteUidKey =
      'vaulta_pending_cloud_overwrite_uid_v1';

  bool _isSyncing = false;
  bool _syncPending = false;
  bool _suppressAutoSync = false;
  String? _lastKnownAuthUid;
  Future<CloudSyncResult>? _inFlightSync;
  DateTime? _lastSyncCompletedAt;
  Timer? _debounceTimer;
  StreamSubscription<void>? _dbSub;
  StreamSubscription<User?>? _authSub;
  CloudAuthService? _autoSyncAuth;
  void Function(DateTime syncedAt)? _autoSyncOnSynced;

  bool get isAvailable => Firebase.apps.isNotEmpty;

  /// Temporarily pauses background auto-sync listeners (e.g., during sign-in
  /// conflict resolution, sign-out, or local data wipe) to prevent race
  /// conditions and redundant UI rebuilds.
  void setAutoSyncSuppressed(bool suppressed) {
    _suppressAutoSync = suppressed;
    if (suppressed) {
      _debounceTimer?.cancel();
      _syncPending = false;
    } else {
      _lastKnownAuthUid = _autoSyncAuth?.currentUser?.uid;
    }
  }

  void startAutoSync(
    CloudAuthService authService, {
    void Function(DateTime syncedAt)? onSynced,
  }) {
    if (!isAvailable) return;
    stopAutoSync();
    _autoSyncAuth = authService;
    _autoSyncOnSynced = onSynced;
    _lastKnownAuthUid = authService.currentUser?.uid;

    _authSub = authService.authStateChanges().listen((user) {
      if (_suppressAutoSync) {
        _lastKnownAuthUid = user?.uid;
        return;
      }
      final prevUid = _lastKnownAuthUid;
      _lastKnownAuthUid = user?.uid;
      if (user != null && user.uid != prevUid) {
        _runAutoSync(user.uid, onSynced);
      }
    });

    _dbSub = _db.customSelect(
      'SELECT 1',
      readsFrom: {
        _db.accounts,
        _db.transactions,
        _db.transactionTags,
        _db.attachments,
        _db.categories,
        _db.tags,
        _db.budgets,
        _db.recurringRules,
        _db.salarySchedules,
        _db.appSettings,
      },
    ).watch().listen((_) {
      if (_suppressAutoSync || _isSyncing) {
        return;
      }
      final lastDone = _lastSyncCompletedAt;
      if (lastDone != null &&
          DateTime.now().difference(lastDone) <
              const Duration(milliseconds: 2500)) {
        return;
      }
      final user = authService.currentUser;
      if (user == null) return;
      _debounceTimer?.cancel();
      _debounceTimer = Timer(const Duration(milliseconds: 800), () {
        if (!_suppressAutoSync && !_isSyncing) {
          _runAutoSync(user.uid, onSynced);
        }
      });
    });
  }

  Future<void> _runAutoSync(
    String uid,
    void Function(DateTime syncedAt)? onSynced,
  ) async {
    try {
      final result = await syncAll(uid);
      onSynced?.call(result.syncedAt);
    } catch (_) {
      // Offline or transient network/rules error: retry on next change/resume.
    }
  }

  void stopAutoSync() {
    _debounceTimer?.cancel();
    _debounceTimer = null;
    _dbSub?.cancel();
    _dbSub = null;
    _authSub?.cancel();
    _authSub = null;
    _autoSyncAuth = null;
    _autoSyncOnSynced = null;
    _syncPending = false;
  }

  DocumentReference<Map<String, dynamic>> _userRoot(String uid) =>
      FirebaseFirestore.instance.collection('users').doc(uid);

  DateTime _parseDate(dynamic v, [DateTime? fallback]) {
    if (v is Timestamp) return v.toDate();
    if (v is String) {
      final parsed = DateTime.tryParse(v);
      if (parsed != null) return parsed;
    }
    return fallback ?? DateTime.now();
  }

  DateTime? _parseNullableDate(dynamic v) {
    if (v == null) return null;
    if (v is Timestamp) return v.toDate();
    if (v is String) return DateTime.tryParse(v);
    return null;
  }

  Future<Set<String>> _peekDeletedIds(String settingsKey) async {
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(settingsKey)))
        .getSingleOrNull();
    if (row == null || row.value.trim().isEmpty) return const {};
    final ids = <String>{};
    try {
      final decoded = jsonDecode(row.value);
      if (decoded is List) {
        ids.addAll(decoded.whereType<String>());
      }
    } catch (_) {}
    return ids;
  }

  Future<void> _clearDeletedIds(String settingsKey) async {
    await (_db.delete(_db.appSettings)
          ..where((s) => s.key.equals(settingsKey)))
        .go();
  }

  Future<DateTime?> getLastSuccessfulSyncAt() async {
    try {
      final raw = await _secureStorage.read(key: _lastSyncStorageKey);
      if (raw == null || raw.trim().isEmpty) return null;
      return DateTime.tryParse(raw.trim());
    } catch (_) {
      return null;
    }
  }

  Future<void> _setLastSuccessfulSyncAt(DateTime time) async {
    try {
      await _secureStorage.write(
        key: _lastSyncStorageKey,
        value: time.toIso8601String(),
      );
    } catch (_) {}
  }

  Future<void> clearLastSuccessfulSyncAt() async {
    try {
      await _secureStorage.delete(key: _lastSyncStorageKey);
    } catch (_) {}
  }

  Future<void> setPendingCloudOverwriteUid(String? uid) async {
    try {
      if (uid == null || uid.trim().isEmpty) {
        await _secureStorage.delete(key: _pendingOverwriteUidKey);
      } else {
        await _secureStorage.write(
          key: _pendingOverwriteUidKey,
          value: uid.trim(),
        );
      }
    } catch (_) {}
  }

  Future<String?> takePendingCloudOverwriteUid() async {
    try {
      final uid = await _secureStorage.read(key: _pendingOverwriteUidKey);
      if (uid != null && uid.trim().isNotEmpty) {
        await _secureStorage.delete(key: _pendingOverwriteUidKey);
        return uid.trim();
      }
    } catch (_) {}
    return null;
  }

  Future<bool> hasLocalGuestData() async {
    final accs = await _db.select(_db.accounts).get();
    if (accs.isNotEmpty) return true;
    final txs = await _db.select(_db.transactions).get();
    if (txs.isNotEmpty) return true;
    final budgets = await _db.select(_db.budgets).get();
    return budgets.isNotEmpty;
  }

  Future<bool> hasUnsyncedLocalChanges() async {
    final lastSync = await getLastSuccessfulSyncAt();
    final accs = await _db.select(_db.accounts).get();
    final txs = await _db.select(_db.transactions).get();
    final budgets = await _db.select(_db.budgets).get();
    final rules = await _db.select(_db.recurringRules).get();
    final salaries = await _db.select(_db.salarySchedules).get();
    final settings = await _db.select(_db.appSettings).get();

    if (lastSync == null) {
      return accs.isNotEmpty ||
          txs.isNotEmpty ||
          budgets.isNotEmpty ||
          rules.isNotEmpty ||
          salaries.isNotEmpty;
    }

    if (accs.any((a) => a.updatedAt.isAfter(lastSync))) return true;
    if (txs.any(
      (t) =>
          t.updatedAt.isAfter(lastSync) ||
          (t.deletedAt != null && t.deletedAt!.isAfter(lastSync)),
    )) {
      return true;
    }
    if (budgets.any((b) => b.updatedAt.isAfter(lastSync))) return true;
    if (rules.any((r) => r.updatedAt.isAfter(lastSync))) return true;
    if (salaries.any((s) => s.updatedAt.isAfter(lastSync))) return true;
    const syncedSettingKeys = {
      'user_locations',
      GoalsAndSplitsRepository.goalsKey,
      GoalsAndSplitsRepository.iousKey,
    };
    if (settings.any(
      (s) => syncedSettingKeys.contains(s.key) && s.updatedAt.isAfter(lastSync),
    )) {
      return true;
    }
    return false;
  }

  /// Remaps any local non-default categories that duplicate a canonical default
  /// category (same lowercase name + type) so merging doesn't duplicate defaults.
  Future<void> remapDuplicateDefaultCategories() async {
    final cats = await _db.select(_db.categories).get();
    final defaultsByKey = <String, db.Category>{};
    for (final c in cats.where((c) => c.isDefault)) {
      defaultsByKey['${c.type}:${c.name.trim().toLowerCase()}'] = c;
    }
    if (defaultsByKey.isEmpty) return;

    await _db.transaction(() async {
      for (final c in cats.where((c) => !c.isDefault)) {
        final key = '${c.type}:${c.name.trim().toLowerCase()}';
        final canonical = defaultsByKey[key];
        if (canonical == null || canonical.id == c.id) continue;

        await (_db.update(_db.transactions)
              ..where((t) => t.categoryId.equals(c.id)))
            .write(db.TransactionsCompanion(categoryId: Value(canonical.id)));
        await (_db.update(_db.budgets)
              ..where((b) => b.categoryId.equals(c.id)))
            .write(db.BudgetsCompanion(categoryId: Value(canonical.id)));
        await (_db.update(_db.recurringRules)
              ..where((r) => r.categoryId.equals(c.id)))
            .write(db.RecurringRulesCompanion(categoryId: Value(canonical.id)));
        await (_db.delete(_db.categories)..where((x) => x.id.equals(c.id))).go();
      }
    });
  }

  /// Assigns fresh `updatedAt` timestamps to all local records so a restored
  /// backup pushes cleanly over older/newer cloud records on the next sync.
  Future<void> bumpAllUpdatedAt() async {
    final now = DateTime.now();
    await _db.transaction(() async {
      await _db.update(_db.accounts).write(
            db.AccountsCompanion(updatedAt: Value(now)),
          );
      await _db.update(_db.transactions).write(
            db.TransactionsCompanion(updatedAt: Value(now)),
          );
      await _db.update(_db.budgets).write(
            db.BudgetsCompanion(updatedAt: Value(now)),
          );
      await _db.update(_db.recurringRules).write(
            db.RecurringRulesCompanion(updatedAt: Value(now)),
          );
      await _db.update(_db.salarySchedules).write(
            db.SalarySchedulesCompanion(updatedAt: Value(now)),
          );
      await _db.update(_db.appSettings).write(
            db.AppSettingsCompanion(updatedAt: Value(now)),
          );
    });
  }

  /// Permanently deletes all Firestore subcollections and Tigris receipt objects
  /// for [uid]. Must be called BEFORE deleting the FirebaseAuth user.
  Future<void> deleteCloudUserData(String uid) async {
    if (!isAvailable) return;
    final root = _userRoot(uid);

    // 1. Delete Tigris receipt objects referenced by Firestore attachments.
    if (tigrisStorage != null && tigrisStorage!.isConfigured) {
      final attSnap = await root.collection('attachments').get();
      for (final doc in attSnap.docs) {
        final key = doc.data()['remoteKey'] as String?;
        if (key != null && key.trim().isNotEmpty) {
          try {
            await tigrisStorage!.deleteFile(objectKey: key);
          } catch (_) {}
        }
      }
    }

    // 2. Delete all Firestore user subcollections.
    const subcollections = [
      'attachments',
      'transactions',
      'budgets',
      'recurringRules',
      'salarySchedules',
      'savedLocations',
      'savingsGoals',
      'iouRecords',
      'accounts',
      'categories',
      'profile',
    ];
    for (final col in subcollections) {
      final snap = await root.collection(col).get();
      for (final doc in snap.docs) {
        await doc.reference.delete();
      }
    }
    await clearLastSuccessfulSyncAt();
  }

  Future<CloudSyncResult> syncAll(String uid) async {
    if (!isAvailable) {
      return CloudSyncResult(
        pushedCount: 0,
        pulledCount: 0,
        syncedAt: DateTime.now(),
      );
    }
    if (_isSyncing && _inFlightSync != null) {
      return _inFlightSync!;
    }

    final future = _performSyncAll(uid);
    _inFlightSync = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightSync, future)) {
        _inFlightSync = null;
      }
    }
  }

  Future<CloudSyncResult> _performSyncAll(String uid) async {
    _isSyncing = true;
    try {
      var pushed = 0;
      var pulled = 0;
      final root = _userRoot(uid);

    // 1. User Profile (bidirectional Last-Write-Wins)
    final localProfile = await _profileService.load();
    final profileRef = root.collection('profile').doc('main');
    final profileSnap = await profileRef.get();
    if (profileSnap.exists && profileSnap.data() != null) {
      final remoteData = profileSnap.data()!;
      final remoteUpdated = _parseNullableDate(remoteData['updatedAt']);
      final remote = UserProfile.fromJson({
        ...remoteData,
        if (remoteUpdated != null) 'updatedAt': remoteUpdated.toIso8601String(),
      });
      final localUpdated = localProfile.updatedAt;
      final localIsDefault = localProfile.displayName == 'Vaulta User';
      final remoteIsDefault = remote.displayName == 'Vaulta User';
      final shouldPull = (localIsDefault && !remoteIsDefault) ||
          (!remoteIsDefault &&
              remoteUpdated != null &&
              localUpdated != null &&
              remoteUpdated.isAfter(localUpdated));
      if (shouldPull) {
        await _profileService.save(remote);
        pulled++;
      } else {
        final effectiveTime = localUpdated ?? DateTime.now();
        final stampedLocal = localUpdated == null
            ? localProfile.copyWith(updatedAt: effectiveTime)
            : localProfile;
        if (localUpdated == null) {
          await _profileService.save(stampedLocal);
        }
        await profileRef.set({
          ...stampedLocal.toJson(),
          'updatedAt': effectiveTime.toIso8601String(),
        });
        pushed++;
      }
    } else {
      final effectiveUpdated =
          (localProfile.updatedAt ?? DateTime.now()).toIso8601String();
      await profileRef.set({
        ...localProfile.toJson(),
        'updatedAt': effectiveUpdated,
      });
      pushed++;
    }

    // 2. Categories (custom non-default or all)
    final localCats = await _db.select(_db.categories).get();
    final catsRef = root.collection('categories');
    final remoteCatsSnap = await catsRef.get();
    final localCatIds = {for (final c in localCats) c.id};

    for (final c in localCats.where((c) => !c.isDefault)) {
      await catsRef.doc(c.id).set({
        'id': c.id,
        'name': c.name,
        'type': c.type,
        'icon': c.icon,
        'color': c.color,
        'sortOrder': c.sortOrder,
        'isDefault': c.isDefault,
        'isArchived': c.isArchived,
      });
      pushed++;
    }
    for (final doc in remoteCatsSnap.docs) {
      final d = doc.data();
      final id = d['id'] as String? ?? doc.id;
      if (!localCatIds.contains(id)) {
        await _db.into(_db.categories).insertOnConflictUpdate(
              db.CategoriesCompanion.insert(
                id: id,
                name: d['name'] as String? ?? 'Category',
                type: d['type'] as String? ?? 'expense',
                icon: d['icon'] as String? ?? 'label',
                color: (d['color'] as int?) ?? 0xFF2878F0,
                sortOrder: Value((d['sortOrder'] as int?) ?? 99),
                isDefault: Value((d['isDefault'] as bool?) ?? false),
                isArchived: Value((d['isArchived'] as bool?) ?? false),
              ),
            );
        pulled++;
      }
    }

    // 3. Tags
    final localTags = await _db.select(_db.tags).get();
    final tagsRef = root.collection('tags');
    final remoteTagsSnap = await tagsRef.get();
    final remoteTagsMap = {for (final d in remoteTagsSnap.docs) d.id: d.data()};
    final localTagIds = {for (final t in localTags) t.id};
    for (final t in localTags) {
      await tagsRef.doc(t.id).set({
        'id': t.id,
        'name': t.name,
        'color': t.color,
        'createdAt': t.createdAt.toIso8601String(),
      });
      pushed++;
    }
    final deletedTagIds = await _peekDeletedIds('deleted_tag_ids');
    for (final delId in deletedTagIds) {
      if (remoteTagsMap.containsKey(delId)) {
        await tagsRef.doc(delId).delete();
        remoteTagsMap.remove(delId);
        pushed++;
      }
    }
    if (deletedTagIds.isNotEmpty) {
      await _clearDeletedIds('deleted_tag_ids');
    }
    for (final entry in remoteTagsMap.entries) {
      final d = entry.value;
      final id = d['id'] as String? ?? entry.key;
      if (deletedTagIds.contains(id)) continue;
      if (!localTagIds.contains(id)) {
        await _db.into(_db.tags).insertOnConflictUpdate(
              db.TagsCompanion.insert(
                id: id,
                name: d['name'] as String? ?? 'Tag',
                color: Value((d['color'] as int?) ?? 0xFF2878F0),
                createdAt: _parseDate(d['createdAt']),
              ),
            );
        pulled++;
      }
    }

    // 4. Accounts
    final localAccounts = await _db.select(_db.accounts).get();
    final accountsRef = root.collection('accounts');
    final remoteAccountsSnap = await accountsRef.get();
    final remoteAccountsMap = {
      for (final d in remoteAccountsSnap.docs) d.id: d.data(),
    };
    final localAccountsMap = {for (final a in localAccounts) a.id: a};

    for (final a in localAccounts) {
      final remote = remoteAccountsMap[a.id];
      final remoteUpdated =
          remote != null ? _parseNullableDate(remote['updatedAt']) : null;
      if (remoteUpdated == null || a.updatedAt.isAfter(remoteUpdated)) {
        await accountsRef.doc(a.id).set({
          'id': a.id,
          'name': a.name,
          'type': a.type,
          'openingBalanceMinor': a.openingBalanceMinor,
          'currencyCode': a.currencyCode,
          'institutionName': a.institutionName,
          'cardSuffix': a.cardSuffix,
          'creditLimitMinor': a.creditLimitMinor,
          'billingDay': a.billingDay,
          'dueDay': a.dueDay,
          'colorValue': a.color,
          'includeInTotal': a.includeInTotal,
          'isArchived': a.isArchived,
          'createdAt': remote?['createdAt'] ?? a.createdAt.toIso8601String(),
          'updatedAt': a.updatedAt.toIso8601String(),
        });
        pushed++;
      }
    }
    final deletedAccIds = await _peekDeletedIds('deleted_account_ids');
    for (final delId in deletedAccIds) {
      if (remoteAccountsMap.containsKey(delId)) {
        await accountsRef.doc(delId).delete();
        remoteAccountsMap.remove(delId);
        pushed++;
      }
    }
    if (deletedAccIds.isNotEmpty) {
      await _clearDeletedIds('deleted_account_ids');
    }

    await _db.transaction(() async {
      for (final entry in remoteAccountsMap.entries) {
        final d = entry.value;
        final id = d['id'] as String? ?? entry.key;
        if (deletedAccIds.contains(id)) continue;
        final remoteUpdated = _parseDate(d['updatedAt']);
        final local = localAccountsMap[id];
        if (local == null || remoteUpdated.isAfter(local.updatedAt)) {
          await _db.into(_db.accounts).insertOnConflictUpdate(
                db.AccountsCompanion.insert(
                  id: id,
                  name: d['name'] as String? ?? 'Wallet',
                  type: d['type'] as String? ?? 'bank',
                  openingBalanceMinor: (d['openingBalanceMinor'] as int?) ?? 0,
                  currencyCode: Value(d['currencyCode'] as String? ?? 'INR'),
                  institutionName: Value(d['institutionName'] as String?),
                  cardSuffix: Value(d['cardSuffix'] as String?),
                  creditLimitMinor: Value(d['creditLimitMinor'] as int?),
                  billingDay: Value(d['billingDay'] as int?),
                  dueDay: Value(d['dueDay'] as int?),
                  color: Value((d['colorValue'] as int?) ?? 0xFF1E40AF),
                  includeInTotal: Value((d['includeInTotal'] as bool?) ?? true),
                  isArchived: Value((d['isArchived'] as bool?) ?? false),
                  createdAt: _parseDate(d['createdAt']),
                  updatedAt: remoteUpdated,
                ),
              );
          pulled++;
        }
      }
    });

    // 5. Transactions + Tag links
    final localTxs = await _db.select(_db.transactions).get();
    final localTxTags = await _db.select(_db.transactionTags).get();
    final txTagMap = <String, List<String>>{};
    for (final tt in localTxTags) {
      txTagMap.putIfAbsent(tt.transactionId, () => []).add(tt.tagId);
    }

    final txsRef = root.collection('transactions');
    final remoteTxsSnap = await txsRef.get();
    final remoteTxsMap = {for (final d in remoteTxsSnap.docs) d.id: d.data()};
    final localTxsMap = {for (final t in localTxs) t.id: t};

    for (final t in localTxs) {
      final remote = remoteTxsMap[t.id];
      final remoteUpdated =
          remote != null ? _parseNullableDate(remote['updatedAt']) : null;
      if (t.deletedAt != null) {
        if (remoteUpdated == null || t.updatedAt.isAfter(remoteUpdated)) {
          await txsRef.doc(t.id).set({
            'id': t.id,
            'type': t.type,
            'amountMinor': t.amountMinor,
            'currencyCode': t.currencyCode,
            'accountId': t.accountId,
            'destinationAccountId':
                t.destinationAccountId?.isEmpty == true
                    ? null
                    : t.destinationAccountId,
            'categoryId': t.categoryId?.isEmpty == true ? null : t.categoryId,
            'description': t.description,
            'notes': t.notes,
            'location': t.locationText,
            'paymentMethod': t.paymentMethod,
            'tagIds': txTagMap[t.id] ?? const <String>[],
            'isDeleted': true,
            'deletedAt': t.deletedAt!.toIso8601String(),
            'transactionAt': t.transactionAt.toIso8601String(),
            'createdAt': remote?['createdAt'] ?? t.createdAt.toIso8601String(),
            'updatedAt': t.updatedAt.toIso8601String(),
          });
          pushed++;
        }
        continue;
      }
      if (remoteUpdated == null || t.updatedAt.isAfter(remoteUpdated)) {
        await txsRef.doc(t.id).set({
          'id': t.id,
          'type': t.type,
          'amountMinor': t.amountMinor,
          'currencyCode': t.currencyCode,
          'accountId': t.accountId,
          'destinationAccountId':
              t.destinationAccountId?.isEmpty == true ? null : t.destinationAccountId,
          'categoryId': t.categoryId?.isEmpty == true ? null : t.categoryId,
          'description': t.description,
          'notes': t.notes,
          'location': t.locationText,
          'paymentMethod': t.paymentMethod,
          'tagIds': txTagMap[t.id] ?? const <String>[],
          'isDeleted': false,
          'deletedAt': null,
          'transactionAt': t.transactionAt.toIso8601String(),
          'createdAt': remote?['createdAt'] ?? t.createdAt.toIso8601String(),
          'updatedAt': t.updatedAt.toIso8601String(),
        });
        pushed++;
      }
    }
    await _db.transaction(() async {
      for (final entry in remoteTxsMap.entries) {
        final d = entry.value;
        final id = d['id'] as String? ?? entry.key;
        final remoteUpdated = _parseDate(d['updatedAt']);
        final local = localTxsMap[id];
        if (local == null || remoteUpdated.isAfter(local.updatedAt)) {
          await _db.into(_db.transactions).insertOnConflictUpdate(
                db.TransactionsCompanion.insert(
                  id: id,
                  type: d['type'] as String? ?? 'expense',
                  amountMinor: (d['amountMinor'] as int?) ?? 0,
                  currencyCode: Value(d['currencyCode'] as String? ?? 'INR'),
                  accountId: d['accountId'] as String? ?? '',
                  destinationAccountId:
                      Value(d['destinationAccountId'] as String?),
                  categoryId: Value(d['categoryId'] as String?),
                  description: Value(d['description'] as String?),
                  notes: Value(d['notes'] as String?),
                  locationText: Value(d['location'] as String?),
                  paymentMethod: Value(d['paymentMethod'] as String?),
                  deletedAt: Value(
                    d['deletedAt'] != null
                        ? _parseNullableDate(d['deletedAt'])
                        : ((d['isDeleted'] as bool?) == true
                            ? DateTime.now()
                            : null),
                  ),
                  transactionAt: _parseDate(d['transactionAt']),
                  createdAt: _parseDate(d['createdAt']),
                  updatedAt: remoteUpdated,
                ),
              );
          final tagIds = (d['tagIds'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList();
          await (_db.delete(_db.transactionTags)
                ..where((tt) => tt.transactionId.equals(id)))
              .go();
          for (final tid in tagIds) {
            await _db.into(_db.transactionTags).insertOnConflictUpdate(
                  db.TransactionTagsCompanion.insert(
                    transactionId: id,
                    tagId: tid,
                  ),
                );
          }
          pulled++;
        }
      }
    });

    // 6. Budgets
    final localBudgets = await _db.select(_db.budgets).get();
    final budgetsRef = root.collection('budgets');
    final remoteBudgetsSnap = await budgetsRef.get();
    final remoteBudgetsMap = {
      for (final d in remoteBudgetsSnap.docs) d.id: d.data(),
    };
    final localBudgetsMap = {for (final b in localBudgets) b.id: b};

    for (final b in localBudgets) {
      final remote = remoteBudgetsMap[b.id];
      final remoteUpdated =
          remote != null ? _parseNullableDate(remote['updatedAt']) : null;
      if (remoteUpdated == null || b.updatedAt.isAfter(remoteUpdated)) {
        await budgetsRef.doc(b.id).set({
          'id': b.id,
          'name': b.name,
          'budgetType': b.budgetType,
          'amountMinor': b.amountMinor,
          'categoryId': b.categoryId?.isEmpty == true ? null : b.categoryId,
          'startDate': b.startDate.toIso8601String(),
          'endDate': b.endDate?.toIso8601String(),
          'recurrenceRule': b.recurrenceRule,
          'rolloverEnabled': b.rolloverEnabled,
          'rolloverCapMinor': b.rolloverCapMinor,
          'notificationThresholds': b.notificationThresholds,
          'isActive': b.isActive,
          'createdAt': remote?['createdAt'] ?? b.createdAt.toIso8601String(),
          'updatedAt': b.updatedAt.toIso8601String(),
        });
        pushed++;
      }
    }
    final deletedBudgetIds = await _peekDeletedIds('deleted_budget_ids');
    for (final delId in deletedBudgetIds) {
      if (remoteBudgetsMap.containsKey(delId)) {
        await budgetsRef.doc(delId).delete();
        remoteBudgetsMap.remove(delId);
        pushed++;
      }
    }
    if (deletedBudgetIds.isNotEmpty) {
      await _clearDeletedIds('deleted_budget_ids');
    }

    for (final entry in remoteBudgetsMap.entries) {
      final d = entry.value;
      final id = d['id'] as String? ?? entry.key;
      if (deletedBudgetIds.contains(id)) continue;
      final remoteUpdated = _parseDate(d['updatedAt']);
      final local = localBudgetsMap[id];
      if (local == null || remoteUpdated.isAfter(local.updatedAt)) {
        await _db.into(_db.budgets).insertOnConflictUpdate(
              db.BudgetsCompanion.insert(
                id: id,
                name: d['name'] as String? ?? 'Budget',
                budgetType: d['budgetType'] as String? ?? 'monthlyOverall',
                amountMinor: (d['amountMinor'] as int?) ?? 0,
                categoryId: Value(d['categoryId'] as String?),
                startDate: _parseDate(d['startDate']),
                endDate: Value(_parseNullableDate(d['endDate'])),
                recurrenceRule: Value(d['recurrenceRule'] as String?),
                rolloverEnabled:
                    Value((d['rolloverEnabled'] as bool?) ?? false),
                rolloverCapMinor: Value(d['rolloverCapMinor'] as int?),
                notificationThresholds: Value(
                  d['notificationThresholds'] is List
                      ? (d['notificationThresholds'] as List)
                          .map((e) => e.toString())
                          .join(',')
                      : (d['notificationThresholds'] as String? ??
                          '50,75,90,100'),
                ),
                isActive: Value((d['isActive'] as bool?) ?? true),
                createdAt: _parseDate(d['createdAt']),
                updatedAt: remoteUpdated,
              ),
            );
        pulled++;
      }
    }

    // 7. Recurring Rules
    final localRules = await _db.select(_db.recurringRules).get();
    final rulesRef = root.collection('recurring_rules');
    final remoteRulesSnap = await rulesRef.get();
    final remoteRulesMap = {
      for (final d in remoteRulesSnap.docs) d.id: d.data(),
    };
    final localRulesMap = {for (final r in localRules) r.id: r};

    for (final r in localRules) {
      final remote = remoteRulesMap[r.id];
      final remoteUpdated =
          remote != null ? _parseNullableDate(remote['updatedAt']) : null;
      if (remoteUpdated == null || r.updatedAt.isAfter(remoteUpdated)) {
        await rulesRef.doc(r.id).set({
          'id': r.id,
          'name': r.name,
          'type': r.type,
          'amountMinor': r.amountMinor,
          'accountId': r.accountId,
          'categoryId': r.categoryId,
          'frequency': r.frequency,
          'intervalValue': r.intervalValue,
          'startDate': r.startDate.toIso8601String(),
          'nextDueDate': r.nextDueDate.toIso8601String(),
          'endDate': r.endDate?.toIso8601String(),
          'autoCreateEnabled': r.autoCreateEnabled,
          'status': r.status,
          'createdAt': remote?['createdAt'] ?? r.createdAt.toIso8601String(),
          'updatedAt': r.updatedAt.toIso8601String(),
        });
        pushed++;
      }
    }
    final deletedRuleIds = await _peekDeletedIds('deleted_rule_ids');
    for (final delId in deletedRuleIds) {
      if (remoteRulesMap.containsKey(delId)) {
        await rulesRef.doc(delId).delete();
        remoteRulesMap.remove(delId);
        pushed++;
      }
    }
    if (deletedRuleIds.isNotEmpty) {
      await _clearDeletedIds('deleted_rule_ids');
    }

    for (final entry in remoteRulesMap.entries) {
      final d = entry.value;
      final id = d['id'] as String? ?? entry.key;
      if (deletedRuleIds.contains(id)) continue;
      final remoteUpdated = _parseDate(d['updatedAt']);
      final local = localRulesMap[id];
      if (local == null || remoteUpdated.isAfter(local.updatedAt)) {
        await _db.into(_db.recurringRules).insertOnConflictUpdate(
              db.RecurringRulesCompanion.insert(
                id: id,
                name: d['name'] as String? ?? 'Recurring',
                type: d['type'] as String? ?? 'expense',
                amountMinor: (d['amountMinor'] as int?) ?? 0,
                accountId: d['accountId'] as String? ?? '',
                categoryId: d['categoryId'] as String? ?? '',
                frequency: d['frequency'] as String? ?? 'monthly',
                intervalValue: Value((d['intervalValue'] as int?) ?? 1),
                startDate: _parseDate(d['startDate']),
                nextDueDate: _parseDate(d['nextDueDate']),
                endDate: Value(_parseNullableDate(d['endDate'])),
                autoCreateEnabled:
                    Value((d['autoCreateEnabled'] as bool?) ?? false),
                status: Value(d['status'] as String? ?? 'active'),
                createdAt: _parseDate(d['createdAt']),
                updatedAt: remoteUpdated,
              ),
            );
        pulled++;
      }
    }

    // Ensure every pulled active recurring rule has an open occurrence so
    // Skip / Mark Paid / Mark Received / Due (7d) work immediately after reinstall.
    await RecurringRepository(_db).ensureOpenOccurrences();

    // 8. Salary Schedules
    final localSalaries = await _db.select(_db.salarySchedules).get();
    final salariesRef = root.collection('salary_schedules');
    final remoteSalariesSnap = await salariesRef.get();
    final remoteSalariesMap = {
      for (final d in remoteSalariesSnap.docs) d.id: d.data(),
    };
    final localSalariesMap = {for (final s in localSalaries) s.id: s};

    for (final s in localSalaries) {
      final remote = remoteSalariesMap[s.id];
      final remoteUpdated =
          remote != null ? _parseNullableDate(remote['updatedAt']) : null;
      if (remoteUpdated == null || s.updatedAt.isAfter(remoteUpdated)) {
        await salariesRef.doc(s.id).set({
          'id': s.id,
          'name': s.name,
          'expectedAmountMinor': s.expectedAmountMinor,
          'accountId': s.accountId,
          'categoryId': s.categoryId,
          'recurrenceRule': s.recurrenceRule,
          'nextDueDate': s.nextDueDate.toIso8601String(),
          'reminderConfiguration': s.reminderConfiguration,
          'status': s.status,
          'createdAt': remote?['createdAt'] ?? s.createdAt.toIso8601String(),
          'updatedAt': s.updatedAt.toIso8601String(),
        });
        pushed++;
      }
    }
    final deletedSalaryIds = await _peekDeletedIds('deleted_salary_ids');
    for (final delId in deletedSalaryIds) {
      if (remoteSalariesMap.containsKey(delId)) {
        await salariesRef.doc(delId).delete();
        remoteSalariesMap.remove(delId);
        pushed++;
      }
    }
    if (deletedSalaryIds.isNotEmpty) {
      await _clearDeletedIds('deleted_salary_ids');
    }

    for (final entry in remoteSalariesMap.entries) {
      final d = entry.value;
      final id = d['id'] as String? ?? entry.key;
      if (deletedSalaryIds.contains(id)) continue;
      final remoteUpdated = _parseDate(d['updatedAt']);
      final local = localSalariesMap[id];
      if (local == null || remoteUpdated.isAfter(local.updatedAt)) {
        await _db.into(_db.salarySchedules).insertOnConflictUpdate(
              db.SalarySchedulesCompanion.insert(
                id: id,
                name: d['name'] as String? ?? 'Salary',
                expectedAmountMinor: (d['expectedAmountMinor'] as int?) ?? 0,
                accountId: d['accountId'] as String? ?? '',
                categoryId: d['categoryId'] as String? ?? '',
                recurrenceRule: d['recurrenceRule'] as String? ?? 'monthly',
                nextDueDate: _parseDate(d['nextDueDate']),
                reminderConfiguration:
                    Value(d['reminderConfiguration'] as String?),
                status: Value(d['status'] as String? ?? 'active'),
                createdAt: _parseDate(d['createdAt']),
                updatedAt: remoteUpdated,
              ),
            );
        pulled++;
      }
    }

    // 9. Saved Locations (stored in AppSettings['saved_locations'])
    const savedLocKey = 'saved_locations';
    final locSetting = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(savedLocKey)))
        .getSingleOrNull();
    final localLocations = <SavedLocation>[];
    if (locSetting != null && locSetting.value.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(locSetting.value);
        if (decoded is List) {
          localLocations.addAll(
            decoded
                .whereType<Map<String, dynamic>>()
                .map(SavedLocation.fromJson),
          );
        }
      } catch (_) {}
    }
    final locsRef = root.collection('locations');
    final remoteLocsSnap = await locsRef.get();
    final localLocMap = {for (final l in localLocations) l.id: l};
    final remoteLocMap = {for (final d in remoteLocsSnap.docs) d.id: d.data()};

    final deletedLocIds = await _peekDeletedIds('deleted_location_ids');
    for (final delId in deletedLocIds) {
      if (remoteLocMap.containsKey(delId)) {
        await locsRef.doc(delId).delete();
        remoteLocMap.remove(delId);
        pushed++;
      }
    }
    if (deletedLocIds.isNotEmpty) {
      await _clearDeletedIds('deleted_location_ids');
    }

    for (final l in localLocations) {
      final remote = remoteLocMap[l.id];
      final remoteUpdated =
          remote != null ? _parseNullableDate(remote['updatedAt']) : null;
      final localUpdated = l.updatedAt;
      if (remote == null ||
          remoteUpdated == null ||
          (localUpdated != null && localUpdated.isAfter(remoteUpdated))) {
        final effectiveUpdated =
            (localUpdated ?? DateTime.now()).toIso8601String();
        await locsRef.doc(l.id).set({
          'id': l.id,
          'name': l.name,
          'address': l.address,
          'color': l.color,
          'startMinutes': l.startMinutes,
          'endMinutes': l.endMinutes,
          'updatedAt': effectiveUpdated,
        });
        pushed++;
      }
    }
    var locationsChanged = false;
    final mergedMap = {for (final l in localLocations) l.id: l};
    for (final entry in remoteLocMap.entries) {
      final d = entry.value;
      final id = d['id'] as String? ?? entry.key;
      if (deletedLocIds.contains(id)) continue;
      final remoteUpdated = _parseNullableDate(d['updatedAt']);
      final local = localLocMap[id];
      final localUpdated = local?.updatedAt;
      final shouldPull = local == null ||
          (remoteUpdated != null &&
              (localUpdated == null || remoteUpdated.isAfter(localUpdated)));
      if (shouldPull) {
        mergedMap[id] = SavedLocation(
          id: id,
          name: d['name'] as String? ?? 'Location',
          address: d['address'] as String?,
          color: (d['color'] as int?) ?? 0xFF2878F0,
          startMinutes: d['startMinutes'] as int?,
          endMinutes: d['endMinutes'] as int?,
          updatedAt: remoteUpdated ?? DateTime.now(),
        );
        locationsChanged = true;
        pulled++;
      }
    }
    if (locationsChanged) {
      final mergedLocations = mergedMap.values.toList();
      await _db.into(_db.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: savedLocKey,
              value: jsonEncode(mergedLocations.map((e) => e.toJson()).toList()),
              updatedAt: DateTime.now(),
            ),
          );
    }

    // 10. Attachments (metadata in Firestore, binary files in Tigris S3)
    const deletedAttKey = 'deleted_attachment_items';
    final deletedAttRow = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(deletedAttKey)))
        .getSingleOrNull();
    final deletedAttItems = <Map<String, String>>[];
    if (deletedAttRow != null && deletedAttRow.value.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(deletedAttRow.value);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map && item['id'] != null) {
              deletedAttItems.add({
                'id': item['id'].toString(),
                'localPath': (item['localPath'] ?? '').toString(),
              });
            }
          }
        }
      } catch (_) {}
    }

    final localAttachments = await _db.select(_db.attachments).get();
    final attsRef = root.collection('attachments');
    final remoteAttsSnap = await attsRef.get();
    final remoteAttMap = {
      for (final d in remoteAttsSnap.docs) d.id: d.data(),
    };
    final localAttIds = {for (final a in localAttachments) a.id};

    if (deletedAttItems.isNotEmpty) {
      for (final item in deletedAttItems) {
        final delId = item['id']!;
        final delPath = item['localPath'] ?? '';
        final remoteKey = (remoteAttMap[delId]?['remoteKey'] as String?) ??
            (delPath.isNotEmpty
                ? TigrisStorageService.buildReceiptKey(uid, delPath)
                : '');
        if (remoteKey.isNotEmpty &&
            tigrisStorage != null &&
            tigrisStorage!.isConfigured) {
          try {
            await tigrisStorage!.deleteFile(objectKey: remoteKey);
          } catch (_) {
            // Best-effort remote object cleanup.
          }
        }
        if (remoteAttMap.containsKey(delId)) {
          await attsRef.doc(delId).delete();
          remoteAttMap.remove(delId);
          pushed++;
        }
      }
      await _clearDeletedIds(deletedAttKey);
    }

    final allLocalTxsAfterSync = await _db.select(_db.transactions).get();
    final activeTxIds = {
      for (final t in allLocalTxsAfterSync)
        if (t.deletedAt == null) t.id,
    };
    final deletedTxIds = {
      for (final t in allLocalTxsAfterSync)
        if (t.deletedAt != null) t.id,
    };

    for (final att in localAttachments) {
      if (deletedTxIds.contains(att.transactionId)) {
        final remoteKey = (remoteAttMap[att.id]?['remoteKey'] as String?) ??
            TigrisStorageService.buildReceiptKey(uid, att.localPath);
        if (tigrisStorage != null && tigrisStorage!.isConfigured) {
          try {
            await tigrisStorage!.deleteFile(objectKey: remoteKey);
          } catch (_) {}
        }
        if (remoteAttMap.containsKey(att.id)) {
          await attsRef.doc(att.id).delete();
          remoteAttMap.remove(att.id);
          pushed++;
        }
        continue;
      }
      if (!activeTxIds.contains(att.transactionId)) continue;
      if (!remoteAttMap.containsKey(att.id)) {
        final remoteKey =
            TigrisStorageService.buildReceiptKey(uid, att.localPath);
        if (receiptStorage != null &&
            tigrisStorage != null &&
            tigrisStorage!.isConfigured) {
          final file =
              await receiptStorage!.resolveReceiptFile(att.localPath);
          if (file != null) {
            try {
              await tigrisStorage!.uploadFile(
                objectKey: remoteKey,
                file: file,
                contentType: att.mimeType,
              );
            } catch (_) {
              // Non-fatal: an un-uploadable local image must not block
              // Firestore sync or falsely mark the session as unsynced.
              continue;
            }
          }
        }
        await attsRef.doc(att.id).set({
          'id': att.id,
          'transactionId': att.transactionId,
          'localPath': att.localPath,
          'remoteKey': remoteKey,
          'mimeType': att.mimeType,
          'fileSize': att.fileSize,
          'createdAt': att.createdAt.toIso8601String(),
        });
        pushed++;
      }
    }

    for (final entry in remoteAttMap.entries.toList()) {
      final d = entry.value;
      final id = d['id'] as String? ?? entry.key;
      final txId = d['transactionId'] as String?;
      final localPath = d['localPath'] as String?;
      if (txId != null && deletedTxIds.contains(txId)) {
        final remoteKey = (d['remoteKey'] as String?) ??
            (localPath != null
                ? TigrisStorageService.buildReceiptKey(uid, localPath)
                : '');
        if (remoteKey.isNotEmpty &&
            tigrisStorage != null &&
            tigrisStorage!.isConfigured) {
          try {
            await tigrisStorage!.deleteFile(objectKey: remoteKey);
          } catch (_) {}
        }
        await attsRef.doc(id).delete();
        pushed++;
        continue;
      }
      if (txId == null ||
          localPath == null ||
          !activeTxIds.contains(txId)) {
        continue;
      }
      if (!localAttIds.contains(id)) {
        await _db.into(_db.attachments).insertOnConflictUpdate(
              db.AttachmentsCompanion.insert(
                id: id,
                transactionId: txId,
                localPath: localPath,
                mimeType: d['mimeType'] as String? ?? 'image/jpeg',
                fileSize: (d['fileSize'] as int?) ?? 0,
                createdAt: _parseDate(d['createdAt']),
              ),
            );
        if (receiptStorage != null) {
          await receiptStorage!.resolveOrDownloadReceiptFile(
            localPath,
            uid: uid,
          );
        }
        pulled++;
      }
    }

    // 11. Savings Goals (appSettings <-> /users/{uid}/savings_goals)
    final goalsRepo = GoalsAndSplitsRepository(_db);
    final localGoals = await goalsRepo.getGoals();
    final deletedGoalIds =
        await _peekDeletedIds(GoalsAndSplitsRepository.deletedGoalsKey);
    final goalsRef = root.collection('savings_goals');
    final remoteGoalsSnap = await goalsRef.get();
    final remoteGoalsMap = {
      for (final d in remoteGoalsSnap.docs) d.id: d.data(),
    };
    if (deletedGoalIds.isNotEmpty) {
      for (final delId in deletedGoalIds) {
        if (remoteGoalsMap.containsKey(delId)) {
          await goalsRef.doc(delId).delete();
          remoteGoalsMap.remove(delId);
          pushed++;
        }
      }
      await _clearDeletedIds(GoalsAndSplitsRepository.deletedGoalsKey);
    }
    final localGoalsMap = {for (final g in localGoals) g.id: g};
    for (final g in localGoals) {
      final remote = remoteGoalsMap[g.id];
      final remoteUpdated =
          remote != null ? _parseNullableDate(remote['updatedAt']) : null;
      if (remoteUpdated == null || g.updatedAt.isAfter(remoteUpdated)) {
        await goalsRef.doc(g.id).set(g.toJson());
        pushed++;
      }
    }
    var goalsChanged = false;
    final mergedGoalsMap = {for (final g in localGoals) g.id: g};
    for (final entry in remoteGoalsMap.entries) {
      final d = entry.value;
      final id = d['id'] as String? ?? entry.key;
      if (deletedGoalIds.contains(id)) continue;
      final remoteUpdated = _parseNullableDate(d['updatedAt']);
      final local = localGoalsMap[id];
      if (local == null ||
          (remoteUpdated != null && remoteUpdated.isAfter(local.updatedAt))) {
        mergedGoalsMap[id] = SavingsGoal.fromJson({...d, 'id': id});
        goalsChanged = true;
        pulled++;
      }
    }
    if (goalsChanged) {
      await _db.into(_db.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: GoalsAndSplitsRepository.goalsKey,
              value: jsonEncode(
                mergedGoalsMap.values.map((e) => e.toJson()).toList(),
              ),
              updatedAt: DateTime.now(),
            ),
          );
    }

    // 12. Split IOUs (appSettings <-> /users/{uid}/split_ious)
    final localIous = await goalsRepo.getSplitIous();
    final deletedIouIds =
        await _peekDeletedIds(GoalsAndSplitsRepository.deletedIousKey);
    final iousRef = root.collection('split_ious');
    final remoteIousSnap = await iousRef.get();
    final remoteIousMap = {
      for (final d in remoteIousSnap.docs) d.id: d.data(),
    };
    if (deletedIouIds.isNotEmpty) {
      for (final delId in deletedIouIds) {
        if (remoteIousMap.containsKey(delId)) {
          await iousRef.doc(delId).delete();
          remoteIousMap.remove(delId);
          pushed++;
        }
      }
      await _clearDeletedIds(GoalsAndSplitsRepository.deletedIousKey);
    }
    final localIousMap = {for (final e in localIous) e.id: e};
    for (final iou in localIous) {
      final remote = remoteIousMap[iou.id];
      final remoteUpdated =
          remote != null ? _parseNullableDate(remote['updatedAt']) : null;
      if (remoteUpdated == null || iou.updatedAt.isAfter(remoteUpdated)) {
        await iousRef.doc(iou.id).set(iou.toJson());
        pushed++;
      }
    }
    var iousChanged = false;
    final mergedIousMap = {for (final e in localIous) e.id: e};
    for (final entry in remoteIousMap.entries) {
      final d = entry.value;
      final id = d['id'] as String? ?? entry.key;
      if (deletedIouIds.contains(id)) continue;
      final remoteUpdated = _parseNullableDate(d['updatedAt']);
      final local = localIousMap[id];
      if (local == null ||
          (remoteUpdated != null && remoteUpdated.isAfter(local.updatedAt))) {
        mergedIousMap[id] = SplitIou.fromJson({...d, 'id': id});
        iousChanged = true;
        pulled++;
      }
    }
    if (iousChanged) {
      await _db.into(_db.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: GoalsAndSplitsRepository.iousKey,
              value: jsonEncode(
                mergedIousMap.values.map((e) => e.toJson()).toList(),
              ),
              updatedAt: DateTime.now(),
            ),
          );
    }

      final completedAt = DateTime.now();
      await _setLastSuccessfulSyncAt(completedAt);
      return CloudSyncResult(
        pushedCount: pushed,
        pulledCount: pulled,
        syncedAt: completedAt,
      );
    } finally {
      _lastSyncCompletedAt = DateTime.now();
      _isSyncing = false;
      if (_syncPending) {
        _syncPending = false;
        final pendingUser = _autoSyncAuth?.currentUser;
        if (pendingUser != null) {
          _debounceTimer?.cancel();
          _debounceTimer = Timer(const Duration(milliseconds: 300), () {
            _runAutoSync(pendingUser.uid, _autoSyncOnSynced);
          });
        }
      }
    }
  }
}
