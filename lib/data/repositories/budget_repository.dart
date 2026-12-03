import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/entities/budget.dart';
import '../../domain/usecases/budget_calculator.dart';
import '../database/app_database.dart' as db;

class BudgetRepository {
  BudgetRepository(this._db);

  final db.AppDatabase _db;
  static const _uuid = Uuid();

  Stream<List<BudgetEntity>> watchBudgets() {
    return (_db.select(_db.budgets)
          ..orderBy([(b) => OrderingTerm.desc(b.createdAt)]))
        .watch()
        .map((rows) => rows.map(_mapBudget).toList());
  }

  Future<List<BudgetEntity>> getBudgets() async {
    final rows = await (_db.select(_db.budgets)
          ..orderBy([(b) => OrderingTerm.desc(b.createdAt)]))
        .get();
    return rows.map(_mapBudget).toList();
  }

  Future<BudgetEntity> createBudget({
    required String name,
    required BudgetType budgetType,
    required int amountMinor,
    String? categoryId,
    required DateTime startDate,
    DateTime? endDate,
    String? recurrenceRule,
    bool rolloverEnabled = false,
    int? rolloverCapMinor,
    List<int> notificationThresholds = const [50, 75, 90, 100],
  }) async {
    if (amountMinor < 0) {
      throw ArgumentError('Budget amount cannot be negative.');
    }
    final id = _uuid.v4();
    final now = DateTime.now();
    await _db.into(_db.budgets).insert(
          db.BudgetsCompanion.insert(
            id: id,
            name: name.trim(),
            budgetType: budgetType.name,
            amountMinor: amountMinor,
            categoryId: Value(categoryId),
            startDate: startDate,
            endDate: Value(endDate),
            recurrenceRule: Value(recurrenceRule),
            rolloverEnabled: Value(rolloverEnabled),
            rolloverCapMinor: Value(rolloverCapMinor),
            notificationThresholds: Value(notificationThresholds.join(',')),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await (_db.select(_db.budgets)..where((b) => b.id.equals(id)))
        .getSingle();
    return _mapBudget(row);
  }

  Future<int> archiveExpiredCustomBudgets(DateTime now) async {
    final today = DateTime(now.year, now.month, now.day);
    final activeCustom = await (_db.select(_db.budgets)
          ..where(
            (b) =>
                b.isActive.equals(true) &
                b.budgetType.equals(BudgetType.custom.name),
          ))
        .get();
    var count = 0;
    for (final row in activeCustom) {
      final mapped = _mapBudget(row);
      if (!mapped.scopeConfig.autoArchiveExpired || row.endDate == null) {
        continue;
      }
      final endDay = DateTime(
        row.endDate!.year,
        row.endDate!.month,
        row.endDate!.day,
      );
      if (today.isAfter(endDay)) {
        await setBudgetActive(row.id, false);
        count++;
      }
    }
    return count;
  }

  Future<void> setBudgetActive(String id, bool isActive) async {
    await (_db.update(_db.budgets)..where((b) => b.id.equals(id))).write(
      db.BudgetsCompanion(
        isActive: Value(isActive),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteBudget(String id) async {
    await (_db.delete(_db.budgets)..where((b) => b.id.equals(id))).go();
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals('deleted_budget_ids')))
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
            key: 'deleted_budget_ids',
            value: jsonEncode(ids.toList()),
            updatedAt: DateTime.now(),
          ),
        );
  }

  /// Persists notified threshold percentages per budget period so refreshes
  /// never emit duplicate threshold alerts.
  Future<Set<int>> getNotifiedThresholds(
    String budgetId,
    String periodKey,
  ) async {
    final key = 'budget_alert_${budgetId}_$periodKey';
    final row = await (_db.select(_db.appSettings)
          ..where((s) => s.key.equals(key)))
        .getSingleOrNull();
    if (row == null || row.value.trim().isEmpty) return <int>{};
    return row.value
        .split(',')
        .map((e) => int.tryParse(e.trim()))
        .whereType<int>()
        .toSet();
  }

  Future<List<int>> recordNewThresholdAlerts(
    BudgetPeriodStatus status,
  ) async {
    final existing = await getNotifiedThresholds(
      status.budget.id,
      status.periodKey,
    );
    final newlyCrossed =
        BudgetCalculator.detectNewThresholds(status, existing);
    if (newlyCrossed.isEmpty) return const [];

    final updated = {...existing, ...newlyCrossed}.toList()..sort();
    final key = 'budget_alert_${status.budget.id}_${status.periodKey}';
    await _db.into(_db.appSettings).insertOnConflictUpdate(
          db.AppSettingsCompanion.insert(
            key: key,
            value: updated.join(','),
            updatedAt: DateTime.now(),
          ),
        );
    return newlyCrossed;
  }

  BudgetEntity _mapBudget(db.Budget row) {
    final thresholds = row.notificationThresholds
        .split(',')
        .map((s) => int.tryParse(s.trim()))
        .whereType<int>()
        .toList();
    return BudgetEntity(
      id: row.id,
      name: row.name,
      budgetType: BudgetType.values.byName(row.budgetType),
      amountMinor: row.amountMinor,
      categoryId: row.categoryId,
      startDate: row.startDate,
      endDate: row.endDate,
      recurrenceRule: row.recurrenceRule,
      rolloverEnabled: row.rolloverEnabled,
      rolloverCapMinor: row.rolloverCapMinor,
      notificationThresholds:
          thresholds.isEmpty ? const [50, 75, 90, 100] : thresholds,
      isActive: row.isActive,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
    );
  }
}

