import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/core/utils/date_utils.dart';

void main() {
  group('VaultaDateUtils', () {
    test('startOfMonth and endOfMonth cover full local calendar month', () {
      final date = DateTime(2026, 2, 15, 14, 30);
      expect(VaultaDateUtils.startOfMonth(date), DateTime(2026, 2, 1));
      expect(
        VaultaDateUtils.endOfMonth(date),
        DateTime(2026, 2, 28, 23, 59, 59, 999),
      );
    });

    test('addMonthsClamped handles month-end 29/30/31 and leap years', () {
      final jan31NonLeap = DateTime(2025, 1, 31);
      expect(
        VaultaDateUtils.addMonthsClamped(jan31NonLeap, 1),
        DateTime(2025, 2, 28),
      );

      final jan31Leap = DateTime(2024, 1, 31);
      expect(
        VaultaDateUtils.addMonthsClamped(jan31Leap, 1),
        DateTime(2024, 2, 29),
      );

      final mar31 = DateTime(2026, 3, 31);
      expect(
        VaultaDateUtils.addMonthsClamped(mar31, 1),
        DateTime(2026, 4, 30),
      );
    });

    test('startOfWeek respects firstDayOfWeek', () {
      // 2026-11-25 is a Wednesday
      final wed = DateTime(2026, 11, 25, 18, 0);
      expect(
        VaultaDateUtils.startOfWeek(wed, firstDayOfWeek: DateTime.monday),
        DateTime(2026, 11, 23),
      );
      expect(
        VaultaDateUtils.startOfWeek(wed, firstDayOfWeek: DateTime.sunday),
        DateTime(2026, 11, 22),
      );
    });
  });
}

