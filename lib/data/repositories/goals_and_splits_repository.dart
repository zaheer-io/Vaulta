import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../domain/entities/savings_goal.dart';
import '../../domain/entities/split_iou.dart';
import '../database/app_database.dart' as db;

class GoalsAndSplitsRepository {
  GoalsAndSplitsRepository(this._db);

  final db.AppDatabase _db;
  static const _uuid = Uuid();

  static const goalsKey = 'savings_goals_v1';
  static const iousKey = 'split_ious_v1';
  static const deletedGoalsKey = 'deleted_goal_ids';
  static const deletedIousKey = 'deleted_iou_ids';

  Stream<List<SavingsGoal>> watchGoals() {
    return (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(goalsKey)))
        .watchSingleOrNull()
        .map((row) => _decodeGoals(row?.value));
  }

  Future<List<SavingsGoal>> getGoals() async {
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(goalsKey)))
        .getSingleOrNull();
    return _decodeGoals(row?.value);
  }

  Future<SavingsGoal> createOrUpdateGoal({
    String? id,
    required String name,
    required int targetMinor,
    required int savedMinor,
    DateTime? targetDate,
    String? accountId,
    int colorValue = 0xFF0A84FF,
  }) async {
    final goals = await getGoals();
    final now = DateTime.now();
    final existingIdx = id != null ? goals.indexWhere((g) => g.id == id) : -1;
    final goal = existingIdx >= 0
        ? goals[existingIdx].copyWith(
            name: name,
            targetMinor: targetMinor,
            savedMinor: savedMinor,
            targetDate: targetDate,
            accountId: accountId,
            colorValue: colorValue,
            updatedAt: now,
          )
        : SavingsGoal(
            id: id ?? _uuid.v4(),
            name: name,
            targetMinor: targetMinor,
            savedMinor: savedMinor,
            targetDate: targetDate,
            accountId: accountId,
            colorValue: colorValue,
            createdAt: now,
            updatedAt: now,
          );
    if (existingIdx >= 0) {
      goals[existingIdx] = goal;
    } else {
      goals.insert(0, goal);
    }
    await _saveJsonList(goalsKey, goals.map((g) => g.toJson()).toList());
    return goal;
  }

  Future<void> contributeToGoal(String goalId, int deltaMinor) async {
    final goals = await getGoals();
    final idx = goals.indexWhere((g) => g.id == goalId);
    if (idx < 0) return;
    final current = goals[idx];
    goals[idx] = current.copyWith(
      savedMinor: (current.savedMinor + deltaMinor).clamp(0, 1 << 50),
      updatedAt: DateTime.now(),
    );
    await _saveJsonList(goalsKey, goals.map((g) => g.toJson()).toList());
  }

  Future<void> deleteGoal(String goalId) async {
    final goals = await getGoals();
    goals.removeWhere((g) => g.id == goalId);
    await _saveJsonList(goalsKey, goals.map((g) => g.toJson()).toList());
    await _appendDeletedId(deletedGoalsKey, goalId);
  }

  Stream<List<SplitIou>> watchSplitIous() {
    return (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(iousKey)))
        .watchSingleOrNull()
        .map((row) => _decodeIous(row?.value));
  }

  Future<List<SplitIou>> getSplitIous() async {
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(iousKey)))
        .getSingleOrNull();
    return _decodeIous(row?.value);
  }

  Future<SplitIou> addSplitIou({
    required String transactionId,
    required String title,
    required int totalMinor,
    required int owedMinor,
    String? counterparty,
  }) async {
    final ious = await getSplitIous();
    final now = DateTime.now();
    final iou = SplitIou(
      id: _uuid.v4(),
      transactionId: transactionId,
      title: title,
      totalMinor: totalMinor,
      owedMinor: owedMinor,
      counterparty: counterparty,
      isSettled: false,
      createdAt: now,
      updatedAt: now,
    );
    ious.insert(0, iou);
    await _saveJsonList(iousKey, ious.map((e) => e.toJson()).toList());
    return iou;
  }

  Future<void> setSplitSettled(String iouId, bool settled) async {
    final ious = await getSplitIous();
    final idx = ious.indexWhere((e) => e.id == iouId);
    if (idx < 0) return;
    ious[idx] = ious[idx].copyWith(
      isSettled: settled,
      updatedAt: DateTime.now(),
    );
    await _saveJsonList(iousKey, ious.map((e) => e.toJson()).toList());
  }

  Future<void> deleteSplitIou(String iouId) async {
    final ious = await getSplitIous();
    ious.removeWhere((e) => e.id == iouId);
    await _saveJsonList(iousKey, ious.map((e) => e.toJson()).toList());
    await _appendDeletedId(deletedIousKey, iouId);
  }

  Future<void> _saveJsonList(
    String key,
    List<Map<String, dynamic>> items,
  ) async {
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          db.AppSettingsCompanion.insert(
            key: key,
            value: jsonEncode(items),
            updatedAt: DateTime.now(),
          ),
        );
  }

  Future<void> _appendDeletedId(String key, String id) async {
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    final ids = <String>{};
    if (row != null && row.value.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(row.value);
        if (decoded is List) {
          ids.addAll(decoded.whereType<String>());
        }
      } catch (_) {}
    }
    if (ids.add(id)) {
      await _db.into(_db.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: key,
              value: jsonEncode(ids.toList()),
              updatedAt: DateTime.now(),
            ),
          );
    }
  }

  static List<SavingsGoal> _decodeGoals(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <SavingsGoal>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <SavingsGoal>[];
      return decoded
          .whereType<Map>()
          .map((m) => SavingsGoal.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return <SavingsGoal>[];
    }
  }

  static List<SplitIou> _decodeIous(String? raw) {
    if (raw == null || raw.trim().isEmpty) return <SplitIou>[];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <SplitIou>[];
      return decoded
          .whereType<Map>()
          .map((m) => SplitIou.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return <SplitIou>[];
    }
  }
}
