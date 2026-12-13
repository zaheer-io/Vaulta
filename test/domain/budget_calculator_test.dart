import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/domain/entities/budget.dart';
import 'package:vaulta/domain/entities/category.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/domain/usecases/analytics_calculator.dart';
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

  test(
      'supports total monthly/daily budgets alongside multi-category budgets',
      () {
    final totalMonthly = BudgetEntity(
      id: 'b_m_total',
      name: 'Monthly Budget',
      budgetType: BudgetType.monthlyOverall,
      amountMinor: 1200000, // ₹12,000
      startDate: now,
      createdAt: now,
      updatedAt: now,
    );
    final totalDaily = BudgetEntity(
      id: 'b_d_total',
      name: 'Daily Budget',
      budgetType: BudgetType.daily,
      amountMinor: 15000, // ₹150
      startDate: now,
      createdAt: now,
      updatedAt: now,
    );
    final foodAndFuelDaily = BudgetEntity(
      id: 'b_d_food_fuel',
      name: 'Food & Fuel Daily',
      budgetType: BudgetType.daily,
      amountMinor: 15000, // ₹150
      recurrenceRule: const BudgetScopeConfig(
        categoryIds: ['cat_exp_food', 'cat_exp_fuel'],
      ).encode(),
      startDate: now,
      createdAt: now,
      updatedAt: now,
    );

    final txs = [
      TransactionRecord(
        id: 't_book',
        type: TransactionType.expense,
        amountMinor: 50000, // ₹500 book
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_books',
        transactionAt: now,
        createdAt: now,
        updatedAt: now,
      ),
      TransactionRecord(
        id: 't_food',
        type: TransactionType.expense,
        amountMinor: 10000, // ₹100 food
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        transactionAt: now,
        createdAt: now,
        updatedAt: now,
      ),
      TransactionRecord(
        id: 't_fuel',
        type: TransactionType.expense,
        amountMinor: 4000, // ₹40 fuel
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_fuel',
        transactionAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final monthlyStatus = BudgetCalculator.evaluate(totalMonthly, txs, now);
    expect(monthlyStatus.spentMinor, 64000); // ₹640 total
    expect(monthlyStatus.isOverBudget, isFalse);

    final dailyStatus = BudgetCalculator.evaluate(totalDaily, txs, now);
    expect(dailyStatus.spentMinor, 64000); // ₹640 exceeds ₹150 daily cap
    expect(dailyStatus.isOverBudget, isTrue);

    final foodFuelStatus =
        BudgetCalculator.evaluate(foodAndFuelDaily, txs, now);
    expect(foodFuelStatus.spentMinor, 14000); // Only Food (₹100) + Fuel (₹40)
    expect(foodFuelStatus.isOverBudget, isFalse);
  });

  test('projects budget exceed date and detects unusual spend anomalies', () {
    final refNow = DateTime(2026, 11, 10, 12, 0);
    final foodBudget = BudgetEntity(
      id: 'b_food',
      name: 'Food Budget',
      budgetType: BudgetType.categorySpecific,
      amountMinor: 300000, // ₹3,000
      categoryId: 'cat_exp_food',
      startDate: DateTime(2026, 11, 1),
      createdAt: refNow,
      updatedAt: refNow,
    );
    final categories = [
      const CategoryEntity(
        id: 'cat_exp_food',
        name: 'Food',
        type: 'expense',
        icon: 'restaurant',
        color: 0xFFF04475,
      ),
    ];

    final txs = [
      // Prior 2 months avg = ₹1,000
      TransactionRecord(
        id: 'p1',
        type: TransactionType.expense,
        amountMinor: 100000,
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        transactionAt: DateTime(2026, 10, 12),
        createdAt: refNow,
        updatedAt: refNow,
      ),
      TransactionRecord(
        id: 'p2',
        type: TransactionType.expense,
        amountMinor: 100000,
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        transactionAt: DateTime(2026, 9, 12),
        createdAt: refNow,
        updatedAt: refNow,
      ),
      // Current month: ₹1,500 spent in 10 days -> ₹150/day -> remaining ₹1,500 -> +10 days = Nov 20
      TransactionRecord(
        id: 'c1',
        type: TransactionType.expense,
        amountMinor: 150000,
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        transactionAt: DateTime(2026, 11, 8),
        createdAt: refNow,
        updatedAt: refNow,
      ),
    ];

    final status = BudgetCalculator.evaluate(foodBudget, txs, refNow);
    expect(status.projectedExceedDate(refNow), DateTime(2026, 11, 20));

    final anomalies = AnalyticsCalculator.detectSpendingAnomalies(
      txs,
      categories,
      refNow,
    );
    expect(anomalies.length, 1);
    expect(anomalies.first.categoryName, 'Food');
    expect(anomalies.first.increasePercent, closeTo(50.0, 0.1));
  });

  test('builds monthly recap summary with category delta and top merchant', () {
    final month = DateTime(2026, 11, 1);
    final cats = [
      const CategoryEntity(
        id: 'cat_exp_food',
        name: 'Food',
        type: 'expense',
        icon: 'restaurant',
        color: 0xFFF04475,
      ),
    ];
    final txs = [
      TransactionRecord(
        id: 'prev_food',
        type: TransactionType.expense,
        amountMinor: 100000, // ₹1,000 in Oct
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        transactionAt: DateTime(2026, 10, 10),
        createdAt: month,
        updatedAt: month,
      ),
      TransactionRecord(
        id: 'cur_inc',
        type: TransactionType.income,
        amountMinor: 500000, // ₹5,000 income in Nov
        currencyCode: 'INR',
        accountId: 'acc_1',
        transactionAt: DateTime(2026, 11, 2),
        createdAt: month,
        updatedAt: month,
      ),
      TransactionRecord(
        id: 'cur_food',
        type: TransactionType.expense,
        amountMinor: 88000, // ₹880 in Nov -> 12% less than Oct
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        description: 'Swiggy',
        transactionAt: DateTime(2026, 11, 14),
        createdAt: month,
        updatedAt: month,
      ),
    ];

    final recap = AnalyticsCalculator.buildMonthlyRecap(txs, cats, month);
    expect(recap.totalIncomeMinor, 500000);
    expect(recap.totalExpenseMinor, 88000);
    expect(recap.netSavingsMinor, 412000);
    expect(recap.topMerchant, 'Swiggy');
    expect(recap.biggestCategoryDelta, isNotNull);
    expect(recap.biggestCategoryDelta!.categoryName, 'Food');
    expect(recap.biggestCategoryDelta!.deltaPercent, closeTo(-12.0, 0.1));
    expect(recap.biggestSpendDay, DateTime(2026, 11, 14));
  });
}
