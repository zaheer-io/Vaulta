import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/core/utils/money.dart';

void main() {
  group('Money', () {
    test('parseToMinor parses whole and decimal INR strings without floats', () {
      expect(Money.parseToMinor('0'), 0);
      expect(Money.parseToMinor('100'), 10000);
      expect(Money.parseToMinor('1,23,456.78'), 12345678);
      expect(Money.parseToMinor('₹ 49.5'), 4950);
    });

    test('parseToMinor rejects invalid or excessive decimal input', () {
      expect(() => Money.parseToMinor(''), throwsFormatException);
      expect(() => Money.parseToMinor('abc'), throwsFormatException);
      expect(() => Money.parseToMinor('12.345'), throwsFormatException);
    });

    test('format uses Indian numbering for INR', () {
      expect(Money.format(12345678), '₹1,23,456.78');
      expect(Money.format(50000, trimTrailingZeroDecimals: true), '₹500');
      expect(Money.format(-25050), '-₹250.50');
      expect(Money.format(10000, showSign: true), '+₹100.00');
    });

    test('safePercentage handles zero denominator safely', () {
      expect(Money.safePercentage(500, 0), 0.0);
      expect(Money.safePercentage(500, -100), 0.0);
      expect(Money.safePercentage(250, 1000), 25.0);
    });
  });
}

