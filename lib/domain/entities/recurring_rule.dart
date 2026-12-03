enum RecurrenceFrequency {
  daily,
  weekly,
  biWeekly,
  monthly,
  biMonthly,
  quarterly,
  halfYearly,
  yearly,
  customDays,
}

enum RecurringRuleType {
  expectedIncome,
  expectedExpense,
}

enum RecurringStatus {
  active,
  paused,
  cancelled,
}

enum OccurrenceStatus {
  upcoming,
  paid,
  skipped,
  overdue,
  cancelled,
}

class RecurringRuleEntity {
  const RecurringRuleEntity({
    required this.id,
    required this.name,
    required this.type,
    required this.amountMinor,
    required this.accountId,
    required this.categoryId,
    required this.frequency,
    this.intervalValue = 1,
    required this.startDate,
    required this.nextDueDate,
    this.endDate,
    this.reminderLeadDays = 1,
    this.autoCreateEnabled = false,
    this.status = RecurringStatus.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final RecurringRuleType type;
  final int amountMinor;
  final String accountId;
  final String categoryId;
  final RecurrenceFrequency frequency;
  final int intervalValue;
  final DateTime startDate;
  final DateTime nextDueDate;
  final DateTime? endDate;
  final int reminderLeadDays;
  final bool autoCreateEnabled;
  final RecurringStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
}

class RecurringOccurrenceEntity {
  const RecurringOccurrenceEntity({
    required this.id,
    required this.recurringRuleId,
    required this.dueDate,
    required this.expectedAmountMinor,
    required this.status,
    this.linkedTransactionId,
    this.completedAt,
  });

  final String id;
  final String recurringRuleId;
  final DateTime dueDate;
  final int expectedAmountMinor;
  final OccurrenceStatus status;
  final String? linkedTransactionId;
  final DateTime? completedAt;
}

class SalaryScheduleEntity {
  const SalaryScheduleEntity({
    required this.id,
    required this.name,
    required this.expectedAmountMinor,
    required this.accountId,
    required this.categoryId,
    required this.frequency,
    required this.nextDueDate,
    this.reminderLeadDays = 1,
    this.status = RecurringStatus.active,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final int expectedAmountMinor;
  final String accountId;
  final String categoryId;
  final RecurrenceFrequency frequency;
  final DateTime nextDueDate;
  final int reminderLeadDays;
  final RecurringStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
}

