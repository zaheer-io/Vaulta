import '../../core/utils/date_utils.dart';
import '../entities/category.dart';
import '../entities/transaction_record.dart';
import 'balance_calculator.dart';

class MonthlySeriesPoint {
  const MonthlySeriesPoint({
    required this.monthStart,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  final DateTime monthStart;
  final int incomeMinor;
  final int expenseMinor;
}

class CategorySpendSlice {
  const CategorySpendSlice({
    required this.categoryId,
    required this.name,
    required this.color,
    required this.amountMinor,
    required this.percentage,
  });

  final String categoryId;
  final String name;
  final int color;
  final int amountMinor;
  final double percentage;
}

class MonthlyComparison {
  const MonthlyComparison({
    required this.currentIncomeMinor,
    required this.currentExpenseMinor,
    required this.previousIncomeMinor,
    required this.previousExpenseMinor,
    required this.expenseDeltaPercent,
  });

  final int currentIncomeMinor;
  final int currentExpenseMinor;
  final int previousIncomeMinor;
  final int previousExpenseMinor;
  final double expenseDeltaPercent;
}

/// Pure-Dart analytics engine derived strictly from local transaction records.
/// Transfers, adjustments, and credit-card settlements are excluded from cashflow.
class AnalyticsCalculator {
  const AnalyticsCalculator._();

  static List<TransactionRecord> filterByRange(
    Iterable<TransactionRecord> transactions,
    DateTime start,
    DateTime end,
  ) {
    return transactions.where((tx) {
      if (tx.isDeleted) return false;
      return !tx.transactionAt.isBefore(start) && !tx.transactionAt.isAfter(end);
    }).toList();
  }

  static List<MonthlySeriesPoint> buildMonthlySeries(
    Iterable<TransactionRecord> transactions,
    DateTime anchorMonth, {
    int monthCount = 6,
  }) {
    final points = <MonthlySeriesPoint>[];
    for (var i = monthCount - 1; i >= 0; i--) {
      final target = VaultaDateUtils.addMonthsClamped(
        DateTime(anchorMonth.year, anchorMonth.month, 1),
        -i,
      );
      final start = VaultaDateUtils.startOfMonth(target);
      final end = VaultaDateUtils.endOfMonth(target);
      final slice = filterByRange(transactions, start, end);
      final cashflow = BalanceCalculator.computeCashflow(slice);
      points.add(
        MonthlySeriesPoint(
          monthStart: start,
          incomeMinor: cashflow.totalIncomeMinor,
          expenseMinor: cashflow.totalExpenseMinor,
        ),
      );
    }
    return points;
  }

  static List<CategorySpendSlice> buildCategoryBreakdown(
    Iterable<TransactionRecord> transactions,
    List<CategoryEntity> categories,
  ) {
    final byCategory = <String, int>{};
    var totalExpense = 0;

    for (final tx in transactions) {
      if (tx.isDeleted || tx.type != TransactionType.expense) continue;
      final catId = tx.categoryId ?? 'cat_exp_other';
      byCategory[catId] = (byCategory[catId] ?? 0) + tx.amountMinor;
      totalExpense += tx.amountMinor;
    }

    if (totalExpense == 0) return const [];

    final catMap = {for (final c in categories) c.id: c};
    final slices = byCategory.entries.map((entry) {
      final cat = catMap[entry.key];
      return CategorySpendSlice(
        categoryId: entry.key,
        name: cat?.name ?? 'Other',
        color: cat?.color ?? 0xFF64748B,
        amountMinor: entry.value,
        percentage: (entry.value / totalExpense) * 100.0,
      );
    }).toList()
      ..sort((a, b) => b.amountMinor.compareTo(a.amountMinor));

    return slices;
  }

  static MonthlyComparison compareMonths(
    Iterable<TransactionRecord> transactions,
    DateTime referenceDate, {
    bool elapsedDaysOnly = false,
  }) {
    final curStart = VaultaDateUtils.startOfMonth(referenceDate);
    final curEnd = elapsedDaysOnly
        ? VaultaDateUtils.endOfDay(referenceDate)
        : VaultaDateUtils.endOfMonth(referenceDate);

    final prevMonth = VaultaDateUtils.addMonthsClamped(curStart, -1);
    final prevStart = VaultaDateUtils.startOfMonth(prevMonth);
    final prevEnd = elapsedDaysOnly
        ? VaultaDateUtils.endOfDay(
            DateTime(
              prevStart.year,
              prevStart.month,
              referenceDate.day.clamp(
                1,
                VaultaDateUtils.daysInMonth(prevStart.year, prevStart.month),
              ),
            ),
          )
        : VaultaDateUtils.endOfMonth(prevMonth);

    final curFlow = BalanceCalculator.computeCashflow(
      filterByRange(transactions, curStart, curEnd),
    );
    final prevFlow = BalanceCalculator.computeCashflow(
      filterByRange(transactions, prevStart, prevEnd),
    );

    final delta = prevFlow.totalExpenseMinor <= 0
        ? 0.0
        : ((curFlow.totalExpenseMinor - prevFlow.totalExpenseMinor) /
                prevFlow.totalExpenseMinor) *
            100.0;

    return MonthlyComparison(
      currentIncomeMinor: curFlow.totalIncomeMinor,
      currentExpenseMinor: curFlow.totalExpenseMinor,
      previousIncomeMinor: prevFlow.totalIncomeMinor,
      previousExpenseMinor: prevFlow.totalExpenseMinor,
      expenseDeltaPercent: delta,
    );
  }
}

