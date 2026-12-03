import 'package:intl/intl.dart';

/// Decimal-safe currency utility storing all amounts as integer minor units
/// (for example, paise for INR). Never uses binary floating-point for totals.
class Money {
  const Money._();

  /// Parses a user-entered decimal string (e.g. "1234.50", "1,234.5") into
  /// integer minor units without using floating-point arithmetic.
  ///
  /// Throws [FormatException] if [input] is not a valid positive/zero decimal.
  static int parseToMinor(String input, {int decimalDigits = 2}) {
    final cleaned = input.trim().replaceAll(',', '').replaceAll('₹', '').trim();
    if (cleaned.isEmpty) {
      throw const FormatException('Amount cannot be empty');
    }

    final isNegative = cleaned.startsWith('-');
    final unsigned = isNegative ? cleaned.substring(1) : cleaned;
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(unsigned)) {
      throw FormatException('Invalid money format: "$input"');
    }

    final parts = unsigned.split('.');
    final wholePart = int.parse(parts[0]);
    final fracRaw = parts.length > 1 ? parts[1] : '';

    if (fracRaw.length > decimalDigits) {
      throw FormatException(
        'Too many decimal places (max $decimalDigits): "$input"',
      );
    }

    final fracPadded = fracRaw.padRight(decimalDigits, '0');
    final fracPart = decimalDigits == 0 ? 0 : int.parse(fracPadded);
    final multiplier = _pow10(decimalDigits);
    final minor = wholePart * multiplier + fracPart;
    return isNegative ? -minor : minor;
  }

  /// Formats [minorUnits] into a human-readable currency string.
  ///
  /// Uses Indian numbering (`en_IN`) by default for `INR`.
  static String format(
    int minorUnits, {
    String currencyCode = 'INR',
    String symbol = '₹',
    int decimalDigits = 2,
    bool showSign = false,
    bool trimTrailingZeroDecimals = false,
  }) {
    final isNegative = minorUnits < 0;
    final absMinor = minorUnits.abs();
    final divisor = _pow10(decimalDigits);
    final whole = absMinor ~/ divisor;
    final frac = absMinor % divisor;

    final locale = currencyCode == 'INR' ? 'en_IN' : 'en_US';
    final wholeFormatted = NumberFormat.decimalPattern(locale).format(whole);

    final prefix = isNegative
        ? '-'
        : (showSign && minorUnits > 0 ? '+' : '');

    if (decimalDigits == 0 || (trimTrailingZeroDecimals && frac == 0)) {
      return '$prefix$symbol$wholeFormatted';
    }

    final fracStr = frac.toString().padLeft(decimalDigits, '0');
    return '$prefix$symbol$wholeFormatted.$fracStr';
  }

  /// Returns masked placeholder when privacy mode is active.
  static String masked({String symbol = '₹'}) => '$symbol•••••';

  /// Zero-safe percentage calculation (`numerator / denominator * 100`).
  static double safePercentage(int numerator, int denominator) {
    if (denominator <= 0) return 0.0;
    return (numerator / denominator) * 100.0;
  }

  static int _pow10(int exp) {
    var result = 1;
    for (var i = 0; i < exp; i++) {
      result *= 10;
    }
    return result;
  }
}

