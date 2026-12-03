import '../../core/utils/date_utils.dart';
import '../entities/recurring_rule.dart';

class SubscriptionSummary {
  const SubscriptionSummary({
    required this.activeCount,
    required this.pausedOrCancelledCount,
    required this.monthlyEquivalentMinor,
    required this.annualEquivalentMinor,
  });

  final int activeCount;
  final int pausedOrCancelledCount;
  final int monthlyEquivalentMinor;
  final int annualEquivalentMinor;
}

/// Centralized recurrence date calculation and subscription cost engine.
class RecurrenceEngine {
  const RecurrenceEngine._();

  /// Computes the next due date with month-end (29/30/31) and leap-year clamping.
  static DateTime nextDueDate(
    DateTime current,
    RecurrenceFrequency frequency, {
    int intervalValue = 1,
  }) {
    final interval = intervalValue < 1 ? 1 : intervalValue;
    switch (frequency) {
      case RecurrenceFrequency.daily:
        return current.add(Duration(days: interval));
      case RecurrenceFrequency.weekly:
        return current.add(Duration(days: 7 * interval));
      case RecurrenceFrequency.biWeekly:
        return current.add(Duration(days: 14 * interval));
      case RecurrenceFrequency.monthly:
        return VaultaDateUtils.addMonthsClamped(current, interval);
      case RecurrenceFrequency.biMonthly:
        return VaultaDateUtils.addMonthsClamped(current, 2 * interval);
      case RecurrenceFrequency.quarterly:
        return VaultaDateUtils.addMonthsClamped(current, 3 * interval);
      case RecurrenceFrequency.halfYearly:
        return VaultaDateUtils.addMonthsClamped(current, 6 * interval);
      case RecurrenceFrequency.yearly:
        return VaultaDateUtils.addMonthsClamped(current, 12 * interval);
      case RecurrenceFrequency.customDays:
        return current.add(Duration(days: interval));
    }
  }

  /// True when [dueDate] is strictly before today's local start-of-day.
  static bool isOverdue(DateTime dueDate, DateTime now) {
    final todayStart = VaultaDateUtils.startOfDay(now);
    return VaultaDateUtils.startOfDay(dueDate).isBefore(todayStart);
  }

  /// Integer-rounded monthly equivalent cost in minor units.
  static int monthlyEquivalentMinor(
    int amountMinor,
    RecurrenceFrequency frequency, {
    int intervalValue = 1,
  }) {
    final interval = intervalValue < 1 ? 1 : intervalValue;
    switch (frequency) {
      case RecurrenceFrequency.daily:
        return (amountMinor * 30) ~/ interval;
      case RecurrenceFrequency.weekly:
        return (amountMinor * 52) ~/ (12 * interval);
      case RecurrenceFrequency.biWeekly:
        return (amountMinor * 26) ~/ (12 * interval);
      case RecurrenceFrequency.monthly:
        return amountMinor ~/ interval;
      case RecurrenceFrequency.biMonthly:
        return amountMinor ~/ (2 * interval);
      case RecurrenceFrequency.quarterly:
        return amountMinor ~/ (3 * interval);
      case RecurrenceFrequency.halfYearly:
        return amountMinor ~/ (6 * interval);
      case RecurrenceFrequency.yearly:
        return amountMinor ~/ (12 * interval);
      case RecurrenceFrequency.customDays:
        return (amountMinor * 30) ~/ interval;
    }
  }

  static int annualEquivalentMinor(
    int amountMinor,
    RecurrenceFrequency frequency, {
    int intervalValue = 1,
  }) {
    return monthlyEquivalentMinor(
          amountMinor,
          frequency,
          intervalValue: intervalValue,
        ) *
        12;
  }

  static SubscriptionSummary analyzeSubscriptions(
    Iterable<RecurringRuleEntity> rules,
  ) {
    var active = 0;
    var inactive = 0;
    var monthlyTotal = 0;

    for (final r in rules) {
      if (r.type != RecurringRuleType.expectedExpense) continue;
      if (r.status == RecurringStatus.active) {
        active++;
        monthlyTotal += monthlyEquivalentMinor(
          r.amountMinor,
          r.frequency,
          intervalValue: r.intervalValue,
        );
      } else {
        inactive++;
      }
    }

    return SubscriptionSummary(
      activeCount: active,
      pausedOrCancelledCount: inactive,
      monthlyEquivalentMinor: monthlyTotal,
      annualEquivalentMinor: monthlyTotal * 12,
    );
  }
}

