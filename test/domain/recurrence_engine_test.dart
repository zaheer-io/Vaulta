import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/domain/entities/recurring_rule.dart';
import 'package:vaulta/domain/usecases/recurrence_engine.dart';

void main() {
  group('RecurrenceEngine', () {
    test('handles month-end 29/30/31 clamping and leap years', () {
      expect(
        RecurrenceEngine.nextDueDate(
          DateTime(2025, 1, 31),
          RecurrenceFrequency.monthly,
        ),
        DateTime(2025, 2, 28),
      );
      expect(
        RecurrenceEngine.nextDueDate(
          DateTime(2024, 1, 31),
          RecurrenceFrequency.monthly,
        ),
        DateTime(2024, 2, 29),
      );
      expect(
        RecurrenceEngine.nextDueDate(
          DateTime(2024, 2, 29),
          RecurrenceFrequency.yearly,
        ),
        DateTime(2025, 2, 28),
      );
    });

    test('computes subscription monthly and annual equivalents', () {
      final now = DateTime(2026, 11, 25);
      final rules = [
        RecurringRuleEntity(
          id: 'r1',
          name: 'Netflix',
          type: RecurringRuleType.expectedExpense,
          amountMinor: 64900, // ₹649/mo
          accountId: 'acc_1',
          categoryId: 'cat_exp_subscriptions',
          frequency: RecurrenceFrequency.monthly,
          startDate: now,
          nextDueDate: now,
          createdAt: now,
          updatedAt: now,
        ),
        RecurringRuleEntity(
          id: 'r2',
          name: 'Prime',
          type: RecurringRuleType.expectedExpense,
          amountMinor: 149900, // ₹1,499/yr (~₹124.91/mo -> 12491 paise)
          accountId: 'acc_1',
          categoryId: 'cat_exp_subscriptions',
          frequency: RecurrenceFrequency.yearly,
          startDate: now,
          nextDueDate: now,
          createdAt: now,
          updatedAt: now,
        ),
        RecurringRuleEntity(
          id: 'r3',
          name: 'Paused Gym',
          type: RecurringRuleType.expectedExpense,
          amountMinor: 100000,
          accountId: 'acc_1',
          categoryId: 'cat_exp_health',
          frequency: RecurrenceFrequency.monthly,
          startDate: now,
          nextDueDate: now,
          status: RecurringStatus.paused,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final summary = RecurrenceEngine.analyzeSubscriptions(rules);
      expect(summary.activeCount, 2);
      expect(summary.pausedOrCancelledCount, 1);
      expect(summary.monthlyEquivalentMinor, 64900 + (149900 ~/ 12));
      expect(summary.annualEquivalentMinor, summary.monthlyEquivalentMinor * 12);
    });

    test('isOverdue compares local calendar day boundaries', () {
      final now = DateTime(2026, 11, 26, 15, 0);
      expect(RecurrenceEngine.isOverdue(DateTime(2026, 11, 25, 23, 0), now), isTrue);
      expect(RecurrenceEngine.isOverdue(DateTime(2026, 11, 26, 9, 0), now), isFalse);
    });
  });
}

