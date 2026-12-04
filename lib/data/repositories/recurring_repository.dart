import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/recurrence_engine.dart';
import '../database/app_database.dart' as db;

class RecurringRepository {
  RecurringRepository(this._db);

  final db.AppDatabase _db;
  static const _uuid = Uuid();

  // ---------------------------------------------------------------------------
  // Recurring Rules & Occurrences
  // ---------------------------------------------------------------------------

  Stream<List<RecurringRuleEntity>> watchRules() {
    return (_db.select(_db.recurringRules)
          ..orderBy([(r) => OrderingTerm.asc(r.nextDueDate)]))
        .watch()
        .map((rows) => rows.map(_mapRule).toList());
  }

  Stream<List<RecurringOccurrenceEntity>> watchOccurrences() {
    return (_db.select(_db.recurringOccurrences)
          ..orderBy([(o) => OrderingTerm.asc(o.dueDate)]))
        .watch()
        .map((rows) => rows.map(_mapOccurrence).toList());
  }

  Future<List<RecurringRuleEntity>> getRules() async {
    final rows = await (_db.select(_db.recurringRules)
          ..orderBy([(r) => OrderingTerm.asc(r.nextDueDate)]))
        .get();
    return rows.map(_mapRule).toList();
  }

  Future<List<RecurringOccurrenceEntity>> getOccurrencesForRule(
    String ruleId,
  ) async {
    final rows = await (_db.select(_db.recurringOccurrences)
          ..where((o) => o.recurringRuleId.equals(ruleId))
          ..orderBy([(o) => OrderingTerm.asc(o.dueDate)]))
        .get();
    return rows.map(_mapOccurrence).toList();
  }

  Future<RecurringRuleEntity> createRule({
    required String name,
    required RecurringRuleType type,
    required int amountMinor,
    required String accountId,
    required String categoryId,
    required RecurrenceFrequency frequency,
    int intervalValue = 1,
    required DateTime startDate,
    DateTime? endDate,
    int reminderLeadDays = 1,
    bool autoCreateEnabled = false,
  }) async {
    if (amountMinor <= 0) {
      throw ArgumentError('Recurring amount must be greater than zero.');
    }
    final now = DateTime.now();
    final ruleId = _uuid.v4();
    final occId = _uuid.v4();

    await _db.transaction(() async {
      await _db.into(_db.recurringRules).insert(
            db.RecurringRulesCompanion.insert(
              id: ruleId,
              name: name.trim(),
              type: type.name,
              amountMinor: amountMinor,
              accountId: accountId,
              categoryId: categoryId,
              frequency: frequency.name,
              intervalValue: Value(intervalValue),
              startDate: startDate,
              nextDueDate: startDate,
              endDate: Value(endDate),
              reminderConfiguration: Value('$reminderLeadDays'),
              autoCreateEnabled: Value(autoCreateEnabled),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await _db.into(_db.recurringOccurrences).insert(
            db.RecurringOccurrencesCompanion.insert(
              id: occId,
              recurringRuleId: ruleId,
              dueDate: startDate,
              expectedAmountMinor: amountMinor,
              status: Value(
                RecurrenceEngine.isOverdue(startDate, now)
                    ? OccurrenceStatus.overdue.name
                    : OccurrenceStatus.upcoming.name,
              ),
            ),
          );
    });

    final row = await (_db.select(_db.recurringRules)
          ..where((r) => r.id.equals(ruleId)))
        .getSingle();
    return _mapRule(row);
  }

  /// Atomically marks an occurrence paid, creates ONE linked transaction,
  /// and advances the rule's next due date. Safe against duplicate taps.
  Future<String> markOccurrencePaid(
    String occurrenceId, {
    int? actualAmountMinor,
    String? accountId,
  }) async {
    return _db.transaction(() async {
      final occ = await (_db.select(_db.recurringOccurrences)
            ..where((o) => o.id.equals(occurrenceId)))
          .getSingle();

      // Duplicate protection: return existing transaction if already paid.
      if (occ.status == OccurrenceStatus.paid.name &&
          occ.linkedTransactionId != null) {
        return occ.linkedTransactionId!;
      }

      final rule = await (_db.select(_db.recurringRules)
            ..where((r) => r.id.equals(occ.recurringRuleId)))
          .getSingle();

      final amount = actualAmountMinor ?? occ.expectedAmountMinor;
      if (amount <= 0) {
        throw ArgumentError('Paid amount must be greater than zero.');
      }

      final now = DateTime.now();
      final txId = _uuid.v4();
      final txType = rule.type == RecurringRuleType.expectedIncome.name
          ? TransactionType.income.name
          : TransactionType.expense.name;

      await _db.into(_db.transactions).insert(
            db.TransactionsCompanion.insert(
              id: txId,
              type: txType,
              amountMinor: amount,
              accountId: accountId ?? rule.accountId,
              categoryId: Value(rule.categoryId),
              description: Value(rule.name),
              transactionAt: now,
              recurringOccurrenceId: Value(occ.id),
              createdAt: now,
              updatedAt: now,
            ),
          );

      await (_db.update(_db.recurringOccurrences)
            ..where((o) => o.id.equals(occurrenceId)))
          .write(
        db.RecurringOccurrencesCompanion(
          status: Value(OccurrenceStatus.paid.name),
          linkedTransactionId: Value(txId),
          completedAt: Value(now),
        ),
      );

      await _advanceRuleToNextOccurrence(rule, occ.dueDate, now);
      return txId;
    });
  }

  Future<void> skipOccurrence(String occurrenceId) async {
    await _db.transaction(() async {
      final occ = await (_db.select(_db.recurringOccurrences)
            ..where((o) => o.id.equals(occurrenceId)))
          .getSingle();
      if (occ.status == OccurrenceStatus.paid.name) return;

      final rule = await (_db.select(_db.recurringRules)
            ..where((r) => r.id.equals(occ.recurringRuleId)))
          .getSingle();
      final now = DateTime.now();

      await (_db.update(_db.recurringOccurrences)
            ..where((o) => o.id.equals(occurrenceId)))
          .write(
        db.RecurringOccurrencesCompanion(
          status: Value(OccurrenceStatus.skipped.name),
          completedAt: Value(now),
        ),
      );

      await _advanceRuleToNextOccurrence(rule, occ.dueDate, now);
    });
  }

  Future<void> _advanceRuleToNextOccurrence(
    db.RecurringRule rule,
    DateTime currentDueDate,
    DateTime now,
  ) async {
    if (rule.status != RecurringStatus.active.name) return;
    final freq = RecurrenceFrequency.values.byName(rule.frequency);
    final nextDate = RecurrenceEngine.nextDueDate(
      currentDueDate,
      freq,
      intervalValue: rule.intervalValue,
    );

    if (rule.endDate != null && nextDate.isAfter(rule.endDate!)) {
      await (_db.update(_db.recurringRules)
            ..where((r) => r.id.equals(rule.id)))
          .write(
        db.RecurringRulesCompanion(
          status: Value(RecurringStatus.cancelled.name),
          updatedAt: Value(now),
        ),
      );
      return;
    }

    await (_db.update(_db.recurringRules)..where((r) => r.id.equals(rule.id)))
        .write(
      db.RecurringRulesCompanion(
        nextDueDate: Value(nextDate),
        updatedAt: Value(now),
      ),
    );

    await _db.into(_db.recurringOccurrences).insert(
          db.RecurringOccurrencesCompanion.insert(
            id: _uuid.v4(),
            recurringRuleId: rule.id,
            dueDate: nextDate,
            expectedAmountMinor: rule.amountMinor,
            status: Value(
              RecurrenceEngine.isOverdue(nextDate, now)
                  ? OccurrenceStatus.overdue.name
                  : OccurrenceStatus.upcoming.name,
            ),
          ),
        );
  }

  /// Ensures every active recurring rule has an open (`upcoming` or `overdue`)
  /// occurrence row (e.g. after cloud sync / reinstall).
  Future<int> ensureOpenOccurrences() async {
    final now = DateTime.now();
    final activeRules = await (_db.select(_db.recurringRules)
          ..where((r) => r.status.equals(RecurringStatus.active.name)))
        .get();
    if (activeRules.isEmpty) return 0;

    final openOccs = await (_db.select(_db.recurringOccurrences)
          ..where(
            (o) => o.status.isIn([
              OccurrenceStatus.upcoming.name,
              OccurrenceStatus.overdue.name,
            ]),
          ))
        .get();
    final rulesWithOpen = {for (final o in openOccs) o.recurringRuleId};

    var created = 0;
    for (final rule in activeRules) {
      if (rulesWithOpen.contains(rule.id)) continue;
      await _db.into(_db.recurringOccurrences).insert(
            db.RecurringOccurrencesCompanion.insert(
              id: _uuid.v4(),
              recurringRuleId: rule.id,
              dueDate: rule.nextDueDate,
              expectedAmountMinor: rule.amountMinor,
              status: Value(
                RecurrenceEngine.isOverdue(rule.nextDueDate, now)
                    ? OccurrenceStatus.overdue.name
                    : OccurrenceStatus.upcoming.name,
              ),
            ),
          );
      created++;
    }
    return created;
  }

  /// Automatically records transactions for active rules with `autoCreateEnabled`
  /// whose open occurrence is due today or overdue.
  Future<int> processDueAutoDebits() async {
    final now = DateTime.now();
    final endOfToday = DateTime(now.year, now.month, now.day, 23, 59, 59);
    final autoRules = await (_db.select(_db.recurringRules)
          ..where(
            (r) =>
                r.status.equals(RecurringStatus.active.name) &
                r.autoCreateEnabled.equals(true),
          ))
        .get();
    if (autoRules.isEmpty) return 0;

    var processed = 0;
    for (final rule in autoRules) {
      final openOccs = await (_db.select(_db.recurringOccurrences)
            ..where(
              (o) =>
                  o.recurringRuleId.equals(rule.id) &
                  (o.status.equals(OccurrenceStatus.upcoming.name) |
                      o.status.equals(OccurrenceStatus.overdue.name)),
            )
            ..orderBy([(o) => OrderingTerm.asc(o.dueDate)]))
          .get();
      if (openOccs.isEmpty) continue;
      final occ = openOccs.first;
      if (!occ.dueDate.isAfter(endOfToday)) {
        await markOccurrencePaid(occ.id);
        processed++;
      }
    }
    return processed;
  }

  Future<void> setRuleStatus(String ruleId, RecurringStatus status) async {
    await (_db.update(_db.recurringRules)..where((r) => r.id.equals(ruleId)))
        .write(
      db.RecurringRulesCompanion(
        status: Value(status.name),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> updateRule({
    required String id,
    required String name,
    required RecurringRuleType type,
    required int amountMinor,
    required String accountId,
    required String categoryId,
    required RecurrenceFrequency frequency,
    int intervalValue = 1,
    required DateTime nextDueDate,
    bool? autoCreateEnabled,
  }) async {
    final now = DateTime.now();
    await _db.transaction(() async {
      await (_db.update(_db.recurringRules)..where((r) => r.id.equals(id)))
          .write(
        db.RecurringRulesCompanion(
          name: Value(name.trim()),
          type: Value(type.name),
          amountMinor: Value(amountMinor),
          accountId: Value(accountId),
          categoryId: Value(categoryId),
          frequency: Value(frequency.name),
          intervalValue: Value(intervalValue),
          nextDueDate: Value(nextDueDate),
          autoCreateEnabled: autoCreateEnabled != null
              ? Value(autoCreateEnabled)
              : const Value.absent(),
          updatedAt: Value(now),
        ),
      );
      await (_db.update(_db.recurringOccurrences)
            ..where(
              (o) =>
                  o.recurringRuleId.equals(id) &
                  (o.status.equals(OccurrenceStatus.upcoming.name) |
                      o.status.equals(OccurrenceStatus.overdue.name)),
            ))
          .write(
        db.RecurringOccurrencesCompanion(
          dueDate: Value(nextDueDate),
          expectedAmountMinor: Value(amountMinor),
          status: Value(
            RecurrenceEngine.isOverdue(nextDueDate, now)
                ? OccurrenceStatus.overdue.name
                : OccurrenceStatus.upcoming.name,
          ),
        ),
      );
    });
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

  Future<void> deleteRule(String ruleId) async {
    await _db.transaction(() async {
      await (_db.delete(_db.recurringOccurrences)
            ..where((o) => o.recurringRuleId.equals(ruleId)))
          .go();
      await (_db.delete(_db.recurringRules)
            ..where((r) => r.id.equals(ruleId)))
          .go();
    });
    await _recordDeletedId('deleted_rule_ids', ruleId);
  }

  // ---------------------------------------------------------------------------
  // Salary Schedules
  // ---------------------------------------------------------------------------

  Stream<List<SalaryScheduleEntity>> watchSalarySchedules() {
    return (_db.select(_db.salarySchedules)
          ..orderBy([(s) => OrderingTerm.asc(s.nextDueDate)]))
        .watch()
        .map((rows) => rows.map(_mapSalary).toList());
  }

  Future<List<SalaryScheduleEntity>> getSalarySchedules() async {
    final rows = await (_db.select(_db.salarySchedules)
          ..orderBy([(s) => OrderingTerm.asc(s.nextDueDate)]))
        .get();
    return rows.map(_mapSalary).toList();
  }

  Future<SalaryScheduleEntity> createSalarySchedule({
    required String name,
    required int expectedAmountMinor,
    required String accountId,
    String categoryId = 'cat_inc_salary',
    RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
    required DateTime nextDueDate,
    int reminderLeadDays = 1,
  }) async {
    if (expectedAmountMinor <= 0) {
      throw ArgumentError('Expected salary must be greater than zero.');
    }
    final now = DateTime.now();
    final id = _uuid.v4();
    await _db.into(_db.salarySchedules).insert(
          db.SalarySchedulesCompanion.insert(
            id: id,
            name: name.trim(),
            expectedAmountMinor: expectedAmountMinor,
            accountId: accountId,
            categoryId: categoryId,
            recurrenceRule: frequency.name,
            nextDueDate: nextDueDate,
            reminderConfiguration: Value('$reminderLeadDays'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    final row = await (_db.select(_db.salarySchedules)
          ..where((s) => s.id.equals(id)))
        .getSingle();
    return _mapSalary(row);
  }

  Future<void> updateSalarySchedule({
    required String id,
    required String name,
    required int expectedAmountMinor,
    required String accountId,
    required String categoryId,
    required RecurrenceFrequency frequency,
    required DateTime nextDueDate,
  }) async {
    await (_db.update(_db.salarySchedules)..where((s) => s.id.equals(id)))
        .write(
      db.SalarySchedulesCompanion(
        name: Value(name.trim()),
        expectedAmountMinor: Value(expectedAmountMinor),
        accountId: Value(accountId),
        categoryId: Value(categoryId),
        recurrenceRule: Value(frequency.name),
        nextDueDate: Value(nextDueDate),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteSalarySchedule(String id) async {
    await (_db.delete(_db.salarySchedules)..where((s) => s.id.equals(id))).go();
    await _recordDeletedId('deleted_salary_ids', id);
  }

  /// Confirms salary receipt: creates ONE income transaction (supporting an
  /// actual amount different from expected) and advances nextDueDate.
  Future<String> confirmSalaryReceived(
    String salaryId, {
    int? actualAmountMinor,
    String? receivingAccountId,
  }) async {
    return _db.transaction(() async {
      final salary = await (_db.select(_db.salarySchedules)
            ..where((s) => s.id.equals(salaryId)))
          .getSingle();

      final amount = actualAmountMinor ?? salary.expectedAmountMinor;
      if (amount <= 0) {
        throw ArgumentError('Received salary must be greater than zero.');
      }

      // Guard against duplicate receipt confirmation for the same due cycle
      final cycleKey =
          'salary_paid_${salaryId}_${salary.nextDueDate.toIso8601String()}';
      final existingSetting = await (_db.select(_db.appSettings)
            ..where((a) => a.key.equals(cycleKey)))
          .getSingleOrNull();
      if (existingSetting != null) {
        return existingSetting.value;
      }

      final now = DateTime.now();
      final txId = _uuid.v4();
      await _db.into(_db.transactions).insert(
            db.TransactionsCompanion.insert(
              id: txId,
              type: TransactionType.income.name,
              amountMinor: amount,
              accountId: receivingAccountId ?? salary.accountId,
              categoryId: Value(salary.categoryId),
              description: Value(salary.name),
              transactionAt: now,
              createdAt: now,
              updatedAt: now,
            ),
          );

      await _db.into(_db.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: cycleKey,
              value: txId,
              updatedAt: now,
            ),
          );

      final freq = RecurrenceFrequency.values.byName(salary.recurrenceRule);
      final nextDate = RecurrenceEngine.nextDueDate(salary.nextDueDate, freq);
      await (_db.update(_db.salarySchedules)
            ..where((s) => s.id.equals(salaryId)))
          .write(
        db.SalarySchedulesCompanion(
          nextDueDate: Value(nextDate),
          updatedAt: Value(now),
        ),
      );
      return txId;
    });
  }

  Future<void> setSalaryStatus(String salaryId, RecurringStatus status) async {
    await (_db.update(_db.salarySchedules)
          ..where((s) => s.id.equals(salaryId)))
        .write(
      db.SalarySchedulesCompanion(
        status: Value(status.name),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Mappers
  // ---------------------------------------------------------------------------

  RecurringRuleEntity _mapRule(db.RecurringRule row) => RecurringRuleEntity(
        id: row.id,
        name: row.name,
        type: RecurringRuleType.values.byName(row.type),
        amountMinor: row.amountMinor,
        accountId: row.accountId,
        categoryId: row.categoryId,
        frequency: RecurrenceFrequency.values.byName(row.frequency),
        intervalValue: row.intervalValue,
        startDate: row.startDate,
        nextDueDate: row.nextDueDate,
        endDate: row.endDate,
        reminderLeadDays:
            int.tryParse(row.reminderConfiguration ?? '1') ?? 1,
        autoCreateEnabled: row.autoCreateEnabled,
        status: RecurringStatus.values.byName(row.status),
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );

  RecurringOccurrenceEntity _mapOccurrence(db.RecurringOccurrence row) =>
      RecurringOccurrenceEntity(
        id: row.id,
        recurringRuleId: row.recurringRuleId,
        dueDate: row.dueDate,
        expectedAmountMinor: row.expectedAmountMinor,
        status: OccurrenceStatus.values.byName(row.status),
        linkedTransactionId: row.linkedTransactionId,
        completedAt: row.completedAt,
      );

  SalaryScheduleEntity _mapSalary(db.SalarySchedule row) =>
      SalaryScheduleEntity(
        id: row.id,
        name: row.name,
        expectedAmountMinor: row.expectedAmountMinor,
        accountId: row.accountId,
        categoryId: row.categoryId,
        frequency: RecurrenceFrequency.values.byName(row.recurrenceRule),
        nextDueDate: row.nextDueDate,
        reminderLeadDays:
            int.tryParse(row.reminderConfiguration ?? '1') ?? 1,
        status: RecurringStatus.values.byName(row.status),
        createdAt: row.createdAt,
        updatedAt: row.updatedAt,
      );
}

