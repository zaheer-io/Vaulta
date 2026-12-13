import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../domain/entities/asset_liability.dart';
import '../database/app_database.dart' as db;

class NetWorthRepository {
  NetWorthRepository(this._db);

  final db.AppDatabase _db;
  static const _uuid = Uuid();

  static const itemsKey = 'net_worth_items_v1';
  static const deletedIdsKey = 'deleted_net_worth_ids_v1';

  Stream<List<AssetLiabilityItem>> watchItems() {
    return (_db.select(_db.appSettings)..where((s) => s.key.equals(itemsKey)))
        .watchSingleOrNull()
        .map((row) => _decodeItems(row?.value));
  }

  Future<List<AssetLiabilityItem>> getItems() async {
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(itemsKey)))
        .getSingleOrNull();
    return _decodeItems(row?.value);
  }

  Future<AssetLiabilityItem> saveItem({
    String? existingId,
    required String name,
    required AssetLiabilityKind kind,
    required AssetLiabilityCategory category,
    required int currentValueMinor,
    int? principalMinor,
    int? interestRateBps,
    String? notes,
  }) async {
    if (currentValueMinor < 0) {
      throw ArgumentError('Value cannot be negative.');
    }
    final items = await getItems();
    final now = DateTime.now();
    if (existingId != null) {
      final idx = items.indexWhere((e) => e.id == existingId);
      if (idx >= 0) {
        final updated = items[idx].copyWith(
          name: name.trim(),
          kind: kind,
          category: category,
          currentValueMinor: currentValueMinor,
          principalMinor: principalMinor,
          interestRateBps: interestRateBps,
          notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
          updatedAt: now,
        );
        items[idx] = updated;
        await _saveJsonList(itemsKey, items.map((e) => e.toJson()).toList());
        return updated;
      }
    }

    final item = AssetLiabilityItem(
      id: _uuid.v4(),
      name: name.trim(),
      kind: kind,
      category: category,
      currentValueMinor: currentValueMinor,
      principalMinor: principalMinor,
      interestRateBps: interestRateBps,
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      createdAt: now,
      updatedAt: now,
    );
    items.insert(0, item);
    await _saveJsonList(itemsKey, items.map((e) => e.toJson()).toList());
    return item;
  }

  Future<void> deleteItem(String id) async {
    final items = await getItems();
    items.removeWhere((e) => e.id == id);
    await _saveJsonList(itemsKey, items.map((e) => e.toJson()).toList());

    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(deletedIdsKey)))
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
    await _saveJsonList(deletedIdsKey, ids.toList());
  }

  Future<void> _saveJsonList(String key, List<dynamic> list) async {
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          db.AppSettingsCompanion.insert(
            key: key,
            value: jsonEncode(list),
            updatedAt: DateTime.now(),
          ),
        );
  }

  static List<AssetLiabilityItem> _decodeItems(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <AssetLiabilityItem>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <AssetLiabilityItem>[];
      return decoded
          .whereType<Map>()
          .map((m) => AssetLiabilityItem.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return <AssetLiabilityItem>[];
    }
  }
}
