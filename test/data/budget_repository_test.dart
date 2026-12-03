import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/database/app_database.dart';
import 'package:vaulta/data/repositories/budget_repository.dart';
import 'package:vaulta/domain/entities/budget.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/domain/usecases/budget_calculator.dart';

void main() {
  late AppDatabase db;
  late BudgetRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = BudgetRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('budget CRUD and persisted threshold deduplication', () async {
    final now = DateTime(2026, 11, 15);
    final budget = await repo.createBudget(
      name: 'Food Budget',
      budgetType: BudgetType.categorySpecific,
      amountMinor: 100000,
      categoryId: 'cat_exp_food',
      startDate: now,
    );

    expect((await repo.getBudgets()).length, 1);

    final status = BudgetCalculator.evaluate(
      budget,
      [
        TransactionRecord(
          id: 't1',
          type: TransactionType.expense,
          amountMinor: 80000, // 80% -> crosses 50 and 75
          currencyCode: 'INR',
          accountId: 'acc_1',
          categoryId: 'cat_exp_food',
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      ],
      now,
    );

    final firstAlerts = await repo.recordNewThresholdAlerts(status);
    expect(firstAlerts, [50, 75]);

    // Subsequent DB refreshes must not re-trigger already notified thresholds
    final secondAlerts = await repo.recordNewThresholdAlerts(status);
    expect(secondAlerts, isEmpty);

    await repo.setBudgetActive(budget.id, false);
    expect((await repo.getBudgets()).first.isActive, isFalse);

    await repo.deleteBudget(budget.id);
    expect(await repo.getBudgets(), isEmpty);
  });
}

