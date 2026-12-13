import '../../core/utils/date_utils.dart';
import '../../core/utils/money.dart';
import '../entities/budget.dart';
import '../entities/transaction_record.dart';

class BudgetPeriodStatus {
  const BudgetPeriodStatus({
    required this.budget,
    required this.periodStart,
    required this.periodEnd,
    required this.plannedMinor,
    required this.rolloverMinor,
    required this.effectiveAllowanceMinor,
    required this.spentMinor,
    required this.todaySpentMinor,
    required this.remainingMinor,
    required this.usagePercent,
    required this.previousSpentMinor,
    required this.crossedThresholds,
  });

  final BudgetEntity budget;
  final DateTime periodStart;
  final DateTime periodEnd;
  final int plannedMinor;
  final int rolloverMinor;
  final int effectiveAllowanceMinor;
  final int spentMinor;
  final int todaySpentMinor;
  final int remainingMinor;
  final double usagePercent;
  final int previousSpentMinor;
  final List<int> crossedThresholds;

  int get deltaFromPreviousMinor => spentMinor - previousSpentMinor;
  bool get isOverBudget => spentMinor > effectiveAllowanceMinor;
  String get periodKey =>
      '${periodStart.year}-${periodStart.month.toString().padLeft(2, '0')}-${periodStart.day.toString().padLeft(2, '0')}';

  /// Dynamic daily safe-to-spend from today through period end.
  int safeToSpendPerDay(DateTime referenceDate) {
    if (remainingMinor <= 0) return 0;
    final today = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );
    final endDay = DateTime(periodEnd.year, periodEnd.month, periodEnd.day);
    final daysRemaining = (endDay.difference(today).inDays + 1).clamp(1, 3660);
    return remainingMinor ~/ daysRemaining;
  }

  /// Adjusted daily allowance starting tomorrow if user spent today.
  int adjustedTomorrowPerDay(DateTime referenceDate) {
    if (remainingMinor <= 0) return 0;
    final today = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );
    final endDay = DateTime(periodEnd.year, periodEnd.month, periodEnd.day);
    final remainingAfterTodayDays = endDay.difference(today).inDays;
    if (remainingAfterTodayDays <= 0) return 0;
    return remainingMinor ~/ remainingAfterTodayDays;
  }

  /// Projected calendar date when this budget will exceed 100% at current burn
  /// rate, or `null` if already over budget, zero spend, or on track.
  DateTime? projectedExceedDate(DateTime referenceDate) {
    if (isOverBudget || remainingMinor <= 0 || spentMinor <= 0) return null;
    final today = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );
    final startDay = DateTime(
      periodStart.year,
      periodStart.month,
      periodStart.day,
    );
    final endDay = DateTime(periodEnd.year, periodEnd.month, periodEnd.day);
    if (today.isAfter(endDay)) return null;

    final elapsedDays = (today.difference(startDay).inDays + 1).clamp(1, 3660);
    final dailyRate = spentMinor / elapsedDays;
    if (dailyRate <= 0) return null;

    final daysUntilExceed = (remainingMinor / dailyRate).ceil();
    final projectedDay = today.add(Duration(days: daysUntilExceed));
    if (projectedDay.isAfter(endDay)) return null;
    return projectedDay;
  }
}

/// Centralized budget, rollover, scope-filtering, and threshold engine.
class BudgetCalculator {
  const BudgetCalculator._();

  static (DateTime, DateTime) resolvePeriod(
    BudgetEntity budget,
    DateTime referenceDate,
  ) {
    switch (budget.budgetType) {
      case BudgetType.monthlyOverall:
      case BudgetType.categorySpecific:
        return (
          VaultaDateUtils.startOfMonth(referenceDate),
          VaultaDateUtils.endOfMonth(referenceDate),
        );
      case BudgetType.weekly:
        return (
          VaultaDateUtils.startOfWeek(referenceDate),
          VaultaDateUtils.endOfWeek(referenceDate),
        );
      case BudgetType.daily:
        return (
          VaultaDateUtils.startOfDay(referenceDate),
          VaultaDateUtils.endOfDay(referenceDate),
        );
      case BudgetType.custom:
        final start = VaultaDateUtils.startOfDay(budget.startDate);
        final end = VaultaDateUtils.endOfDay(
          budget.endDate ?? VaultaDateUtils.endOfMonth(budget.startDate),
        );
        return (start, end);
    }
  }

  static (DateTime, DateTime)? resolvePreviousPeriod(
    BudgetEntity budget,
    DateTime periodStart,
  ) {
    switch (budget.budgetType) {
      case BudgetType.monthlyOverall:
      case BudgetType.categorySpecific:
        final prev = VaultaDateUtils.addMonthsClamped(periodStart, -1);
        return (
          VaultaDateUtils.startOfMonth(prev),
          VaultaDateUtils.endOfMonth(prev),
        );
      case BudgetType.weekly:
        final prevStart = periodStart.subtract(const Duration(days: 7));
        return (
          VaultaDateUtils.startOfWeek(prevStart),
          VaultaDateUtils.endOfWeek(prevStart),
        );
      case BudgetType.daily:
        final prevDay = periodStart.subtract(const Duration(days: 1));
        return (
          VaultaDateUtils.startOfDay(prevDay),
          VaultaDateUtils.endOfDay(prevDay),
        );
      case BudgetType.custom:
        return null;
    }
  }

  static bool _matchesScope(
    BudgetEntity budget,
    BudgetScopeConfig scope,
    TransactionRecord tx,
    Map<String, List<String>> txTagsByTxId,
  ) {
    final allowedCategories = budget.effectiveCategoryIds;
    if (allowedCategories.isNotEmpty &&
        (tx.categoryId == null || !allowedCategories.contains(tx.categoryId))) {
      return false;
    }
    if (scope.accountIds.isNotEmpty &&
        !scope.accountIds.contains(tx.accountId)) {
      return false;
    }
    if (scope.merchantKeywords.isNotEmpty) {
      final hay = '${tx.description ?? ''} ${tx.notes ?? ''}'.toLowerCase();
      final matched = scope.merchantKeywords.any(hay.contains);
      if (!matched) return false;
    }
    if (scope.tagIds.isNotEmpty) {
      final txTags = txTagsByTxId[tx.id] ?? const <String>[];
      final hasTag = txTags.any(scope.tagIds.contains);
      if (!hasTag) return false;
    }
    return true;
  }

  static bool _isRefundOrCashback(TransactionRecord tx) {
    final hay = '${tx.description ?? ''} ${tx.notes ?? ''}'.toLowerCase();
    return hay.contains('refund') ||
        hay.contains('cashback') ||
        hay.contains('reversal') ||
        hay.contains('return');
  }

  /// Returns true when [tx] counts toward [budget] (scope + expense/refund).
  static bool matchesTransaction(
    BudgetEntity budget,
    TransactionRecord tx, {
    Map<String, List<String>> txTagsByTxId = const {},
  }) {
    if (tx.isDeleted) return false;
    if (tx.type == TransactionType.transfer ||
        tx.type == TransactionType.creditCardSettlement ||
        tx.type == TransactionType.adjustment) {
      return false;
    }
    final scope = budget.scopeConfig;
    if (!_matchesScope(budget, scope, tx, txTagsByTxId)) return false;
    if (tx.type == TransactionType.expense) return true;
    return tx.type == TransactionType.income &&
        scope.includeRefunds &&
        _isRefundOrCashback(tx);
  }

  static int sumEligibleExpenses(
    BudgetEntity budget,
    Iterable<TransactionRecord> transactions,
    DateTime start,
    DateTime end, {
    Map<String, List<String>> txTagsByTxId = const {},
  }) {
    final scope = budget.scopeConfig;
    var total = 0;
    for (final tx in transactions) {
      if (tx.isDeleted) continue;
      if (tx.transactionAt.isBefore(start) || tx.transactionAt.isAfter(end)) {
        continue;
      }
      // Always exclude internal transfers, credit card settlements, adjustments.
      if (tx.type == TransactionType.transfer ||
          tx.type == TransactionType.creditCardSettlement ||
          tx.type == TransactionType.adjustment) {
        continue;
      }
      if (!_matchesScope(budget, scope, tx, txTagsByTxId)) {
        continue;
      }
      if (tx.type == TransactionType.expense) {
        total += tx.amountMinor;
      } else if (tx.type == TransactionType.income &&
          scope.includeRefunds &&
          _isRefundOrCashback(tx)) {
        total -= tx.amountMinor;
      }
    }
    return total < 0 ? 0 : total;
  }

  static BudgetPeriodStatus evaluate(
    BudgetEntity budget,
    Iterable<TransactionRecord> transactions,
    DateTime referenceDate, {
    Map<String, List<String>> txTagsByTxId = const {},
  }) {
    final (start, end) = resolvePeriod(budget, referenceDate);
    final spent = sumEligibleExpenses(
      budget,
      transactions,
      start,
      end,
      txTagsByTxId: txTagsByTxId,
    );

    final todayStart = VaultaDateUtils.startOfDay(referenceDate);
    final todayEnd = VaultaDateUtils.endOfDay(referenceDate);
    final todaySpent = sumEligibleExpenses(
      budget,
      transactions,
      todayStart,
      todayEnd,
      txTagsByTxId: txTagsByTxId,
    );

    var previousSpent = 0;
    var rollover = 0;
    final prevRange = resolvePreviousPeriod(budget, start);
    if (prevRange != null) {
      previousSpent = sumEligibleExpenses(
        budget,
        transactions,
        prevRange.$1,
        prevRange.$2,
        txTagsByTxId: txTagsByTxId,
      );
      if (budget.rolloverEnabled) {
        final rawUnspent = budget.amountMinor - previousSpent;
        if (rawUnspent > 0) {
          rollover = budget.rolloverCapMinor != null
              ? rawUnspent.clamp(0, budget.rolloverCapMinor!)
              : rawUnspent;
        }
      }
    }

    final effective = budget.amountMinor + rollover;
    final remaining = effective - spent;
    final pct = Money.safePercentage(spent, effective);
    final crossed = budget.notificationThresholds
        .where((t) => pct >= t)
        .toList()
      ..sort();

    return BudgetPeriodStatus(
      budget: budget,
      periodStart: start,
      periodEnd: end,
      plannedMinor: budget.amountMinor,
      rolloverMinor: rollover,
      effectiveAllowanceMinor: effective,
      spentMinor: spent,
      todaySpentMinor: todaySpent,
      remainingMinor: remaining,
      usagePercent: pct,
      previousSpentMinor: previousSpent,
      crossedThresholds: crossed,
    );
  }

  static List<int> detectNewThresholds(
    BudgetPeriodStatus status,
    Set<int> alreadyNotifiedThresholds,
  ) {
    return status.crossedThresholds
        .where((t) => !alreadyNotifiedThresholds.contains(t))
        .toList()
      ..sort();
  }
}
