import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/domain/entities/category.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/domain/usecases/analytics_calculator.dart';

void main() {
  final now = DateTime(2026, 11, 15, 12, 0);
  const categories = [
    CategoryEntity(
      id: 'cat_exp_food',
      name: 'Food & Dining',
      type: 'expense',
      icon: 'restaurant',
      color: 0xFFEC2E68,
    ),
    CategoryEntity(
      id: 'cat_exp_transport',
      name: 'Transport',
      type: 'expense',
      icon: 'directions_car',
      color: 0xFF3B82F6,
    ),
  ];

  final sampleTxs = [
    TransactionRecord(
      id: 't1',
      type: TransactionType.income,
      amountMinor: 500000, // ₹5,000
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_inc_salary',
      transactionAt: DateTime(2026, 11, 5),
      createdAt: now,
      updatedAt: now,
    ),
    TransactionRecord(
      id: 't2',
      type: TransactionType.expense,
      amountMinor: 150000, // ₹1,500
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_exp_food',
      transactionAt: DateTime(2026, 11, 10),
      createdAt: now,
      updatedAt: now,
    ),
    TransactionRecord(
      id: 't3',
      type: TransactionType.expense,
      amountMinor: 50000, // ₹500
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_exp_transport',
      transactionAt: DateTime(2026, 11, 12),
      createdAt: now,
      updatedAt: now,
    ),
    // Transfer must be excluded from category breakdown and monthly cashflow
    TransactionRecord(
      id: 't4',
      type: TransactionType.transfer,
      amountMinor: 100000,
      currencyCode: 'INR',
      accountId: 'acc_1',
      destinationAccountId: 'acc_2',
      transactionAt: DateTime(2026, 11, 13),
      createdAt: now,
      updatedAt: now,
    ),
    // Previous month expense (Oct 10 vs Oct 25)
    TransactionRecord(
      id: 't5',
      type: TransactionType.expense,
      amountMinor: 100000, // ₹1,000
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_exp_food',
      transactionAt: DateTime(2026, 10, 10),
      createdAt: now,
      updatedAt: now,
    ),
    TransactionRecord(
      id: 't6',
      type: TransactionType.expense,
      amountMinor: 100000, // ₹1,000 (after Nov 15 elapsed cutoff)
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_exp_food',
      transactionAt: DateTime(2026, 10, 25),
      createdAt: now,
      updatedAt: now,
    ),
  ];

  group('AnalyticsCalculator', () {
    test('buildCategoryBreakdown computes percentages and excludes transfers',
        () {
      final novTxs = AnalyticsCalculator.filterByRange(
        sampleTxs,
        DateTime(2026, 11, 1),
        DateTime(2026, 11, 30, 23, 59, 59),
      );
      final slices =
          AnalyticsCalculator.buildCategoryBreakdown(novTxs, categories);

      expect(slices.length, 2);
      expect(slices[0].name, 'Food & Dining');
      expect(slices[0].amountMinor, 150000);
      expect(slices[0].percentage, 75.0);
      expect(slices[1].name, 'Transport');
      expect(slices[1].percentage, 25.0);
    });

    test('compareMonths supports full-month and elapsed-days comparison', () {
      final full = AnalyticsCalculator.compareMonths(
        sampleTxs,
        now,
        elapsedDaysOnly: false,
      );
      expect(full.currentExpenseMinor, 200000);
      expect(full.previousExpenseMinor, 200000);
      expect(full.expenseDeltaPercent, 0.0);

      final elapsed = AnalyticsCalculator.compareMonths(
        sampleTxs,
        now,
        elapsedDaysOnly: true,
      );
      expect(elapsed.currentExpenseMinor, 200000);
      expect(elapsed.previousExpenseMinor, 100000);
      expect(elapsed.expenseDeltaPercent, 100.0);
    });

    test('buildMonthlySeries returns requested number of months', () {
      final series =
          AnalyticsCalculator.buildMonthlySeries(sampleTxs, now, monthCount: 6);
      expect(series.length, 6);
      expect(series.last.incomeMinor, 500000);
      expect(series.last.expenseMinor, 200000);
    });
  });
}

