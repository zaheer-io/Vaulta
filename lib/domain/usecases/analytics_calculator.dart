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

class SpendingAnomaly {
  const SpendingAnomaly({
    required this.categoryId,
    required this.categoryName,
    required this.color,
    required this.currentMinor,
    required this.baselineAvgMinor,
    required this.increasePercent,
  });

  final String categoryId;
  final String categoryName;
  final int color;
  final int currentMinor;
  final int baselineAvgMinor;
  final double increasePercent;
}

class CategoryDeltaHighlight {
  const CategoryDeltaHighlight({
    required this.categoryId,
    required this.categoryName,
    required this.currentMinor,
    required this.previousMinor,
    required this.deltaPercent,
  });

  final String categoryId;
  final String categoryName;
  final int currentMinor;
  final int previousMinor;
  final double deltaPercent;

  bool get isReduction => deltaPercent < 0;
}

class MonthlyRecapSummary {
  const MonthlyRecapSummary({
    required this.monthStart,
    required this.totalIncomeMinor,
    required this.totalExpenseMinor,
    required this.netSavingsMinor,
    required this.savingsRatePercent,
    required this.expenseDeltaPercent,
    required this.topCategory,
    required this.biggestCategoryDelta,
    required this.topMerchant,
    required this.topMerchantMinor,
    required this.topMerchantCount,
    required this.biggestSpendDay,
    required this.biggestSpendDayMinor,
    required this.transactionCount,
  });

  final DateTime monthStart;
  final int totalIncomeMinor;
  final int totalExpenseMinor;
  final int netSavingsMinor;
  final double savingsRatePercent;
  final double expenseDeltaPercent;
  final CategorySpendSlice? topCategory;
  final CategoryDeltaHighlight? biggestCategoryDelta;
  final String? topMerchant;
  final int topMerchantMinor;
  final int topMerchantCount;
  final DateTime? biggestSpendDay;
  final int biggestSpendDayMinor;
  final int transactionCount;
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

  /// Detects categories whose current-month spend is at least [minIncreaseRatio]
  /// (default 25%) above their prior 3-month rolling average.
  static List<SpendingAnomaly> detectSpendingAnomalies(
    Iterable<TransactionRecord> transactions,
    List<CategoryEntity> categories,
    DateTime referenceDate, {
    double minIncreaseRatio = 0.25,
    int minDeltaMinor = 20000, // ₹200
  }) {
    final curStart = VaultaDateUtils.startOfMonth(referenceDate);
    final curEnd = VaultaDateUtils.endOfDay(referenceDate);
    final curByCat = <String, int>{};

    for (final tx in filterByRange(transactions, curStart, curEnd)) {
      if (tx.type != TransactionType.expense) continue;
      final catId = tx.categoryId ?? 'cat_exp_other';
      curByCat[catId] = (curByCat[catId] ?? 0) + tx.amountMinor;
    }
    if (curByCat.isEmpty) return const [];

    // Aggregate prior 3 months per category
    final priorTotalsByCat = <String, int>{};
    final activeMonthsByCat = <String, int>{};
    for (var i = 1; i <= 3; i++) {
      final m = VaultaDateUtils.addMonthsClamped(curStart, -i);
      final mStart = VaultaDateUtils.startOfMonth(m);
      final mEnd = VaultaDateUtils.endOfMonth(m);
      final monthCats = <String, int>{};
      for (final tx in filterByRange(transactions, mStart, mEnd)) {
        if (tx.type != TransactionType.expense) continue;
        final catId = tx.categoryId ?? 'cat_exp_other';
        monthCats[catId] = (monthCats[catId] ?? 0) + tx.amountMinor;
      }
      for (final e in monthCats.entries) {
        priorTotalsByCat[e.key] = (priorTotalsByCat[e.key] ?? 0) + e.value;
        activeMonthsByCat[e.key] = (activeMonthsByCat[e.key] ?? 0) + 1;
      }
    }

    final catMap = {for (final c in categories) c.id: c};
    final anomalies = <SpendingAnomaly>[];

    for (final entry in curByCat.entries) {
      final monthsCount = activeMonthsByCat[entry.key] ?? 0;
      if (monthsCount == 0) continue;
      final baselineAvg = (priorTotalsByCat[entry.key]! / monthsCount).round();
      if (baselineAvg < 10000) continue; // Ignore < ₹100 baselines

      final delta = entry.value - baselineAvg;
      if (delta < minDeltaMinor) continue;
      final ratio = delta / baselineAvg;
      if (ratio < minIncreaseRatio) continue;

      final cat = catMap[entry.key];
      anomalies.add(
        SpendingAnomaly(
          categoryId: entry.key,
          categoryName: cat?.name ?? 'Other',
          color: cat?.color ?? 0xFF64748B,
          currentMinor: entry.value,
          baselineAvgMinor: baselineAvg,
          increasePercent: ratio * 100.0,
        ),
      );
    }

    anomalies.sort((a, b) => b.increasePercent.compareTo(a.increasePercent));
    return anomalies;
  }

  /// Builds a shareable "Monthly Recap" summary for [month].
  static MonthlyRecapSummary buildMonthlyRecap(
    Iterable<TransactionRecord> transactions,
    List<CategoryEntity> categories,
    DateTime month,
  ) {
    final start = VaultaDateUtils.startOfMonth(month);
    final end = VaultaDateUtils.endOfMonth(month);
    final curTxs = filterByRange(transactions, start, end);
    final comparison = compareMonths(transactions, start);

    final cashflow = BalanceCalculator.computeCashflow(curTxs);
    final netSavings = cashflow.totalIncomeMinor - cashflow.totalExpenseMinor;
    final savingsRate = cashflow.totalIncomeMinor > 0
        ? (netSavings / cashflow.totalIncomeMinor) * 100.0
        : 0.0;

    final curSlices = buildCategoryBreakdown(curTxs, categories);
    final topCategory = curSlices.isNotEmpty ? curSlices.first : null;

    // Previous month category totals for highlight delta
    final prevMonth = VaultaDateUtils.addMonthsClamped(start, -1);
    final prevTxs = filterByRange(
      transactions,
      VaultaDateUtils.startOfMonth(prevMonth),
      VaultaDateUtils.endOfMonth(prevMonth),
    );
    final prevSlices = buildCategoryBreakdown(prevTxs, categories);
    final prevByCat = {for (final s in prevSlices) s.categoryId: s};
    final curByCat = {for (final s in curSlices) s.categoryId: s};

    CategoryDeltaHighlight? biggestDelta;
    for (final prev in prevSlices) {
      if (prev.amountMinor < 10000) continue; // Ignore < ₹100
      final curAmt = curByCat[prev.categoryId]?.amountMinor ?? 0;
      final pct = ((curAmt - prev.amountMinor) / prev.amountMinor) * 100.0;
      if (pct.abs() < 1.0) continue;
      if (biggestDelta == null ||
          pct.abs() > biggestDelta.deltaPercent.abs()) {
        biggestDelta = CategoryDeltaHighlight(
          categoryId: prev.categoryId,
          categoryName: prev.name,
          currentMinor: curAmt,
          previousMinor: prev.amountMinor,
          deltaPercent: pct,
        );
      }
    }
    // If no prior-month reduction/increase matched, check top current category
    if (biggestDelta == null && topCategory != null) {
      final prevAmt = prevByCat[topCategory.categoryId]?.amountMinor ?? 0;
      if (prevAmt > 0) {
        final pct =
            ((topCategory.amountMinor - prevAmt) / prevAmt) * 100.0;
        biggestDelta = CategoryDeltaHighlight(
          categoryId: topCategory.categoryId,
          categoryName: topCategory.name,
          currentMinor: topCategory.amountMinor,
          previousMinor: prevAmt,
          deltaPercent: pct,
        );
      }
    }

    // Top merchant & biggest spend day
    final merchantTotals = <String, int>{};
    final merchantCounts = <String, int>{};
    final merchantLabels = <String, String>{};
    final dayTotals = <DateTime, int>{};
    var txCount = 0;

    for (final tx in curTxs) {
      if (tx.type == TransactionType.transfer ||
          tx.type == TransactionType.creditCardSettlement ||
          tx.type == TransactionType.adjustment) {
        continue;
      }
      txCount++;
      if (tx.type != TransactionType.expense) continue;

      final dayKey = DateTime(
        tx.transactionAt.year,
        tx.transactionAt.month,
        tx.transactionAt.day,
      );
      dayTotals[dayKey] = (dayTotals[dayKey] ?? 0) + tx.amountMinor;

      final rawDesc = tx.description?.trim() ?? '';
      if (rawDesc.isNotEmpty) {
        final key = rawDesc.toLowerCase();
        merchantLabels.putIfAbsent(key, () => rawDesc);
        merchantTotals[key] = (merchantTotals[key] ?? 0) + tx.amountMinor;
        merchantCounts[key] = (merchantCounts[key] ?? 0) + 1;
      }
    }

    String? topMerchant;
    var topMerchantMinor = 0;
    var topMerchantCount = 0;
    for (final e in merchantTotals.entries) {
      if (e.value > topMerchantMinor) {
        topMerchantMinor = e.value;
        topMerchant = merchantLabels[e.key];
        topMerchantCount = merchantCounts[e.key] ?? 1;
      }
    }

    DateTime? biggestDay;
    var biggestDayMinor = 0;
    for (final e in dayTotals.entries) {
      if (e.value > biggestDayMinor) {
        biggestDayMinor = e.value;
        biggestDay = e.key;
      }
    }

    return MonthlyRecapSummary(
      monthStart: start,
      totalIncomeMinor: cashflow.totalIncomeMinor,
      totalExpenseMinor: cashflow.totalExpenseMinor,
      netSavingsMinor: netSavings,
      savingsRatePercent: savingsRate,
      expenseDeltaPercent: comparison.expenseDeltaPercent,
      topCategory: topCategory,
      biggestCategoryDelta: biggestDelta,
      topMerchant: topMerchant,
      topMerchantMinor: topMerchantMinor,
      topMerchantCount: topMerchantCount,
      biggestSpendDay: biggestDay,
      biggestSpendDayMinor: biggestDayMinor,
      transactionCount: txCount,
    );
  }
}

