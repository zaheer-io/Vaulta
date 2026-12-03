import '../../core/utils/date_utils.dart';
import '../entities/tag.dart';
import '../entities/transaction_record.dart';

enum TransactionSortOrder {
  newestFirst,
  oldestFirst,
  amountHighToLow,
  amountLowToHigh,
}

class HistoryFilterCriteria {
  const HistoryFilterCriteria({
    this.query = '',
    this.accountId,
    this.categoryId,
    this.type,
    this.paymentMethod,
    this.tagId,
    this.startDate,
    this.endDate,
    this.sortOrder = TransactionSortOrder.newestFirst,
  });

  final String query;
  final String? accountId;
  final String? categoryId;
  final TransactionType? type;
  final String? paymentMethod;
  final String? tagId;
  final DateTime? startDate;
  final DateTime? endDate;
  final TransactionSortOrder sortOrder;

  bool get hasActiveFilters =>
      query.trim().isNotEmpty ||
      accountId != null ||
      categoryId != null ||
      type != null ||
      paymentMethod != null ||
      tagId != null ||
      startDate != null ||
      endDate != null;

  HistoryFilterCriteria copyWith({
    String? query,
    String? Function()? accountId,
    String? Function()? categoryId,
    TransactionType? Function()? type,
    String? Function()? paymentMethod,
    String? Function()? tagId,
    DateTime? Function()? startDate,
    DateTime? Function()? endDate,
    TransactionSortOrder? sortOrder,
  }) {
    return HistoryFilterCriteria(
      query: query ?? this.query,
      accountId: accountId != null ? accountId() : this.accountId,
      categoryId: categoryId != null ? categoryId() : this.categoryId,
      type: type != null ? type() : this.type,
      paymentMethod:
          paymentMethod != null ? paymentMethod() : this.paymentMethod,
      tagId: tagId != null ? tagId() : this.tagId,
      startDate: startDate != null ? startDate() : this.startDate,
      endDate: endDate != null ? endDate() : this.endDate,
      sortOrder: sortOrder ?? this.sortOrder,
    );
  }
}

class DailyTransactionGroup {
  const DailyTransactionGroup({
    required this.day,
    required this.transactions,
    required this.incomeMinor,
    required this.expenseMinor,
  });

  final DateTime day;
  final List<TransactionRecord> transactions;
  final int incomeMinor;
  final int expenseMinor;
}

class CalendarDaySummary {
  const CalendarDaySummary({
    required this.day,
    required this.incomeMinor,
    required this.expenseMinor,
    required this.count,
  });

  final DateTime day;
  final int incomeMinor;
  final int expenseMinor;
  final int count;
}

/// Offline search, multi-filter, daily grouping, and calendar aggregation.
class HistoryFilterEngine {
  const HistoryFilterEngine._();

  static List<TransactionRecord> apply(
    Iterable<TransactionRecord> transactions,
    HistoryFilterCriteria criteria, {
    Map<String, List<TagEntity>> transactionTags = const {},
  }) {
    final q = criteria.query.trim().toLowerCase();
    final start = criteria.startDate != null
        ? VaultaDateUtils.startOfDay(criteria.startDate!)
        : null;
    final end = criteria.endDate != null
        ? VaultaDateUtils.endOfDay(criteria.endDate!)
        : null;

    final filtered = transactions.where((tx) {
      if (tx.isDeleted) return false;
      if (criteria.accountId != null &&
          tx.accountId != criteria.accountId &&
          tx.destinationAccountId != criteria.accountId) {
        return false;
      }
      if (criteria.categoryId != null && tx.categoryId != criteria.categoryId) {
        return false;
      }
      if (criteria.type != null && tx.type != criteria.type) {
        return false;
      }
      if (criteria.paymentMethod != null &&
          tx.paymentMethod != criteria.paymentMethod) {
        return false;
      }
      if (start != null && tx.transactionAt.isBefore(start)) {
        return false;
      }
      if (end != null && tx.transactionAt.isAfter(end)) {
        return false;
      }

      final tags = transactionTags[tx.id] ?? const <TagEntity>[];
      if (criteria.tagId != null &&
          !tags.any((t) => t.id == criteria.tagId)) {
        return false;
      }

      if (q.isNotEmpty) {
        final descMatch = (tx.description ?? '').toLowerCase().contains(q);
        final notesMatch = (tx.notes ?? '').toLowerCase().contains(q);
        final tagMatch = tags.any((t) => t.name.toLowerCase().contains(q));
        if (!descMatch && !notesMatch && !tagMatch) {
          return false;
        }
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      switch (criteria.sortOrder) {
        case TransactionSortOrder.newestFirst:
          return b.transactionAt.compareTo(a.transactionAt);
        case TransactionSortOrder.oldestFirst:
          return a.transactionAt.compareTo(b.transactionAt);
        case TransactionSortOrder.amountHighToLow:
          return b.amountMinor.compareTo(a.amountMinor);
        case TransactionSortOrder.amountLowToHigh:
          return a.amountMinor.compareTo(b.amountMinor);
      }
    });

    return filtered;
  }

  static List<DailyTransactionGroup> groupByDay(
    Iterable<TransactionRecord> transactions,
  ) {
    final map = <DateTime, List<TransactionRecord>>{};
    for (final tx in transactions) {
      if (tx.isDeleted) continue;
      final day = VaultaDateUtils.startOfDay(tx.transactionAt);
      map.putIfAbsent(day, () => []).add(tx);
    }

    final days = map.keys.toList()..sort((a, b) => b.compareTo(a));
    return days.map((day) {
      final list = map[day]!;
      var income = 0;
      var expense = 0;
      for (final tx in list) {
        if (tx.type == TransactionType.income) {
          income += tx.amountMinor;
        } else if (tx.type == TransactionType.expense) {
          expense += tx.amountMinor;
        }
      }
      return DailyTransactionGroup(
        day: day,
        transactions: list,
        incomeMinor: income,
        expenseMinor: expense,
      );
    }).toList();
  }

  static Map<int, CalendarDaySummary> buildCalendarMonth(
    Iterable<TransactionRecord> transactions,
    DateTime month,
  ) {
    final start = VaultaDateUtils.startOfMonth(month);
    final end = VaultaDateUtils.endOfMonth(month);
    final result = <int, CalendarDaySummary>{};

    for (final tx in transactions) {
      if (tx.isDeleted) continue;
      if (tx.transactionAt.isBefore(start) || tx.transactionAt.isAfter(end)) {
        continue;
      }
      final dayNum = tx.transactionAt.day;
      final prev = result[dayNum];
      final inc = tx.type == TransactionType.income ? tx.amountMinor : 0;
      final exp = tx.type == TransactionType.expense ? tx.amountMinor : 0;
      result[dayNum] = CalendarDaySummary(
        day: DateTime(month.year, month.month, dayNum),
        incomeMinor: (prev?.incomeMinor ?? 0) + inc,
        expenseMinor: (prev?.expenseMinor ?? 0) + exp,
        count: (prev?.count ?? 0) + 1,
      );
    }
    return result;
  }
}

