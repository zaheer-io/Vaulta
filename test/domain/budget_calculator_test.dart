import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/domain/entities/budget.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/domain/usecases/budget_calculator.dart';

void main() {
  final now = DateTime(2026, 11, 15, 12, 0);

  final monthlyBudget = BudgetEntity(
    id: 'b_monthly',
    name: 'Monthly Budget',
    budgetType: BudgetType.monthlyOverall,
    amountMinor: 200000, // ₹2,000
    startDate: DateTime(2026, 11, 1),
    rolloverEnabled: true,
    rolloverCapMinor: 50000, // ₹500 cap
    createdAt: now,
    updatedAt: now,
  );

  test('evaluates rollover with cap and excludes overspending negative rollover',
      () {
    final txs = [
      // Previous month spent ₹1,000 -> ₹1,000 unused, capped at ₹500
      TransactionRecord(
        id: 't_prev',
        type: TransactionType.expense,
        amountMinor: 100000,
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        transactionAt: DateTime(2026, 10, 15),
        createdAt: now,
        updatedAt: now,
      ),
      // Current month spent ₹1,800
      TransactionRecord(
        id: 't_cur',
        type: TransactionType.expense,
        amountMinor: 180000,
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        transactionAt: DateTime(2026, 11, 10),
        createdAt: now,
        updatedAt: now,
      ),
      // Transfer must not count toward budget
      TransactionRecord(
        id: 't_tr',
        type: TransactionType.transfer,
        amountMinor: 50000,
        currencyCode: 'INR',
        accountId: 'acc_1',
        destinationAccountId: 'acc_2',
        transactionAt: DateTime(2026, 11, 11),
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final status = BudgetCalculator.evaluate(monthlyBudget, txs, now);
    expect(status.plannedMinor, 200000);
    expect(status.rolloverMinor, 50000); // capped from 100000
    expect(status.effectiveAllowanceMinor, 250000);
    expect(status.spentMinor, 180000);
    expect(status.remainingMinor, 70000);
    expect(status.usagePercent, 72.0);
    expect(status.crossedThresholds, [50]);

    // Overspending previous month does not reduce next month allowance
    final overspendTxs = [
      TransactionRecord(
        id: 't_over',
        type: TransactionType.expense,
        amountMinor: 260000,
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        transactionAt: DateTime(2026, 10, 20),
        createdAt: now,
        updatedAt: now,
      ),
    ];
    final noNegRollover =
        BudgetCalculator.evaluate(monthlyBudget, overspendTxs, now);
    expect(noNegRollover.rolloverMinor, 0);
    expect(noNegRollover.effectiveAllowanceMinor, 200000);
  });

  test('handles zero budget allowance safely and deduplicates thresholds', () {
    final zeroBudget = BudgetEntity(
      id: 'b_zero',
      name: 'Zero',
      budgetType: BudgetType.weekly,
      amountMinor: 0,
      startDate: now,
      createdAt: now,
      updatedAt: now,
    );
    final zeroStatus = BudgetCalculator.evaluate(zeroBudget, const [], now);
    expect(zeroStatus.usagePercent, 0.0);
    expect(zeroStatus.crossedThresholds, isEmpty);

    final status = BudgetCalculator.evaluate(
      monthlyBudget,
      [
        TransactionRecord(
          id: 't_90',
          type: TransactionType.expense,
          amountMinor: 230000, // 92% of 250000 (200k + 50k rollover)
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
    expect(status.crossedThresholds, [50, 75, 90]);
    expect(
      BudgetCalculator.detectNewThresholds(status, {50, 75}),
      [90],
    );
  });
}
