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

  static String _displayCode = 'INR';
  static String _displaySymbol = '₹';
  static int _displayDecimalDigits = 2;
  static double _inrToDisplayRate = 1.0;

  static String get displayCode => _displayCode;
  static String get displaySymbol => _displaySymbol;
  static int get displayDecimalDigits => _displayDecimalDigits;

  /// Configures the app-wide display currency and INR -> display FX rate.
  static void configureDisplay({
    required String currencyCode,
    required String symbol,
    required int decimalDigits,
    required double inrToDisplayRate,
  }) {
    _displayCode = currencyCode;
    _displaySymbol = symbol;
    _displayDecimalDigits = decimalDigits;
    _inrToDisplayRate = inrToDisplayRate > 0 ? inrToDisplayRate : 1.0;
  }

  static void resetDisplay() {
    _displayCode = 'INR';
    _displaySymbol = '₹';
    _displayDecimalDigits = 2;
    _inrToDisplayRate = 1.0;
  }

  /// Converts stored base `INR` minor units (2 decimals) to active display
  /// currency minor units.
  static int toDisplayMinor(int baseInrMinor) {
    if (_displayCode == 'INR' && _inrToDisplayRate == 1.0) {
      return baseInrMinor;
    }
    final displayScale = _pow10(_displayDecimalDigits);
    final majorInr = baseInrMinor / 100.0;
    return (majorInr * _inrToDisplayRate * displayScale).round();
  }

  /// Converts user-entered display currency minor units back to base `INR`
  /// minor units (2 decimals) for storage.
  static int toBaseMinor(int displayMinor) {
    if (_displayCode == 'INR' && _inrToDisplayRate == 1.0) {
      return displayMinor;
    }
    final displayScale = _pow10(_displayDecimalDigits);
    final majorDisplay = displayMinor / displayScale;
    final majorInr = majorDisplay / _inrToDisplayRate;
    return (majorInr * 100.0).round();
  }

  /// Formats [minorUnits] into a human-readable currency string.
  ///
  /// When [currencyCode], [symbol], and [decimalDigits] are omitted, formats
  /// stored base `INR` minor units in the active display currency.
  static String format(
    int minorUnits, {
    String? currencyCode,
    String? symbol,
    int? decimalDigits,
    bool showSign = false,
    bool trimTrailingZeroDecimals = false,
    bool convertFromBase = true,
  }) {
    final useActiveDisplay =
        currencyCode == null && symbol == null && decimalDigits == null;
    final effectiveCode = currencyCode ?? _displayCode;
    final effectiveSymbol = symbol ?? _displaySymbol;
    final effectiveDigits = decimalDigits ?? _displayDecimalDigits;
    final effectiveMinor = (useActiveDisplay && convertFromBase)
        ? toDisplayMinor(minorUnits)
        : minorUnits;

    final isNegative = effectiveMinor < 0;
    final absMinor = effectiveMinor.abs();
    final divisor = _pow10(effectiveDigits);
    final whole = absMinor ~/ divisor;
    final frac = absMinor % divisor;

    final locale = effectiveCode == 'INR' ? 'en_IN' : 'en_US';
    final wholeFormatted = NumberFormat.decimalPattern(locale).format(whole);

    final prefix = isNegative
        ? '-'
        : (showSign && effectiveMinor > 0 ? '+' : '');

    if (effectiveDigits == 0 || (trimTrailingZeroDecimals && frac == 0)) {
      return '$prefix$effectiveSymbol$wholeFormatted';
    }

    final fracStr = frac.toString().padLeft(effectiveDigits, '0');
    return '$prefix$effectiveSymbol$wholeFormatted.$fracStr';
  }

  /// Returns masked placeholder when privacy mode is active.
  static String masked({String? symbol}) => '${symbol ?? _displaySymbol}•••••';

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

