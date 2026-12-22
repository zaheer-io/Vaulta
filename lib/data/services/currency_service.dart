import 'dart:convert';
import 'dart:io';

import '../database/app_database.dart' as db;

class CurrencyInfo {
  const CurrencyInfo({
    required this.code,
    required this.symbol,
    required this.name,
    required this.decimalDigits,
    required this.inrPerUnitFallback,
  });

  final String code;
  final String symbol;
  final String name;
  final int decimalDigits;

  /// Approximate INR value of 1 unit of this currency (offline fallback).
  final double inrPerUnitFallback;
}

class FxRatesSnapshot {
  const FxRatesSnapshot({
    required this.ratesFromInr,
    required this.updatedAt,
    required this.isLive,
  });

  /// Map of currency code -> how many units equal 1 INR.
  final Map<String, double> ratesFromInr;
  final DateTime updatedAt;
  final bool isLive;
}

class CurrencyService {
  CurrencyService(this._db);

  final db.AppDatabase _db;

  static const String prefDefaultCurrency = 'vaulta_default_currency';
  static const String prefFxCacheJson = 'vaulta_fx_rates_cache_v1';
  static const String prefFxCacheTs = 'vaulta_fx_rates_ts_v1';

  static const List<CurrencyInfo> supported = [
    CurrencyInfo(
      code: 'INR',
      symbol: '₹',
      name: 'Indian Rupee',
      decimalDigits: 2,
      inrPerUnitFallback: 1.0,
    ),
    CurrencyInfo(
      code: 'USD',
      symbol: '\$',
      name: 'US Dollar',
      decimalDigits: 2,
      inrPerUnitFallback: 84.5,
    ),
    CurrencyInfo(
      code: 'EUR',
      symbol: '€',
      name: 'Euro',
      decimalDigits: 2,
      inrPerUnitFallback: 89.0,
    ),
    CurrencyInfo(
      code: 'GBP',
      symbol: '£',
      name: 'British Pound',
      decimalDigits: 2,
      inrPerUnitFallback: 107.0,
    ),
    CurrencyInfo(
      code: 'AED',
      symbol: 'د.إ',
      name: 'UAE Dirham',
      decimalDigits: 2,
      inrPerUnitFallback: 23.0,
    ),
    CurrencyInfo(
      code: 'SGD',
      symbol: 'S\$',
      name: 'Singapore Dollar',
      decimalDigits: 2,
      inrPerUnitFallback: 63.0,
    ),
    CurrencyInfo(
      code: 'AUD',
      symbol: 'A\$',
      name: 'Australian Dollar',
      decimalDigits: 2,
      inrPerUnitFallback: 54.5,
    ),
    CurrencyInfo(
      code: 'CAD',
      symbol: 'C\$',
      name: 'Canadian Dollar',
      decimalDigits: 2,
      inrPerUnitFallback: 59.5,
    ),
    CurrencyInfo(
      code: 'JPY',
      symbol: '¥',
      name: 'Japanese Yen',
      decimalDigits: 0,
      inrPerUnitFallback: 0.56,
    ),
    CurrencyInfo(
      code: 'SAR',
      symbol: '﷼',
      name: 'Saudi Riyal',
      decimalDigits: 2,
      inrPerUnitFallback: 22.5,
    ),
  ];

  static CurrencyInfo infoFor(String code) {
    final upper = code.toUpperCase();
    for (final c in supported) {
      if (c.code == upper) return c;
    }
    return supported.first;
  }

  static Map<String, double> fallbackRatesFromInr() {
    return {
      for (final c in supported) c.code: 1.0 / c.inrPerUnitFallback,
    };
  }

  Future<String?> _readSetting(String key) async {
    try {
      final row = await (_db.select(_db.appSettings)
            ..where((s) => s.key.equals(key)))
          .getSingleOrNull();
      return row?.value;
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeSetting(String key, String value) async {
    try {
      await _db.into(_db.appSettings).insertOnConflictUpdate(
            db.AppSettingsCompanion.insert(
              key: key,
              value: value,
              updatedAt: DateTime.now(),
            ),
          );
    } catch (_) {}
  }

  Future<String> loadDefaultCurrency() async {
    final saved = await _readSetting(prefDefaultCurrency);
    if (saved != null && saved.isNotEmpty) return saved.toUpperCase();
    return 'INR';
  }

  Future<void> saveDefaultCurrency(String code) async {
    await _writeSetting(prefDefaultCurrency, code.toUpperCase());
  }

  Future<FxRatesSnapshot> loadRates({bool forceRefresh = false}) async {
    final fallback = fallbackRatesFromInr();
    try {
      final cachedJson = await _readSetting(prefFxCacheJson);
      final cachedTsRaw = await _readSetting(prefFxCacheTs);
      final cachedTs = cachedTsRaw != null ? int.tryParse(cachedTsRaw) : null;

      if (!forceRefresh && cachedJson != null && cachedTs != null) {
        final age = DateTime.now()
            .difference(DateTime.fromMillisecondsSinceEpoch(cachedTs));
        if (age < const Duration(hours: 12)) {
          final parsed = _decodeRates(cachedJson, fallback);
          return FxRatesSnapshot(
            ratesFromInr: parsed,
            updatedAt: DateTime.fromMillisecondsSinceEpoch(cachedTs),
            isLive: true,
          );
        }
      }

      final live = await _fetchLiveRatesFromInr();
      if (live != null) {
        final now = DateTime.now();
        await _writeSetting(prefFxCacheJson, jsonEncode(live));
        await _writeSetting(prefFxCacheTs, '${now.millisecondsSinceEpoch}');
        return FxRatesSnapshot(
          ratesFromInr: {...fallback, ...live},
          updatedAt: now,
          isLive: true,
        );
      }

      if (cachedJson != null && cachedTs != null) {
        return FxRatesSnapshot(
          ratesFromInr: _decodeRates(cachedJson, fallback),
          updatedAt: DateTime.fromMillisecondsSinceEpoch(cachedTs),
          isLive: false,
        );
      }
    } catch (_) {}

    return FxRatesSnapshot(
      ratesFromInr: fallback,
      updatedAt: DateTime.now(),
      isLive: false,
    );
  }

  Map<String, double> _decodeRates(
    String raw,
    Map<String, double> fallback,
  ) {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return fallback;
    final out = Map<String, double>.from(fallback);
    for (final entry in decoded.entries) {
      final v = entry.value;
      if (v is num && v > 0) {
        out[entry.key.toString().toUpperCase()] = v.toDouble();
      }
    }
    return out;
  }

  Future<Map<String, double>?> _fetchLiveRatesFromInr() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    try {
      final req = await client
          .getUrl(Uri.parse('https://open.er-api.com/v6/latest/INR'))
          .timeout(const Duration(seconds: 5));
      final res = await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['rates'] is! Map) return null;
      final rawRates = decoded['rates'] as Map;
      final out = <String, double>{'INR': 1.0};
      for (final c in supported) {
        final v = rawRates[c.code];
        if (v is num && v > 0) {
          out[c.code] = v.toDouble();
        }
      }
      return out;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Converts [amountMinor] from [fromCode] minor units to [toCode] minor units.
  static int convertMinor(
    int amountMinor, {
    required String fromCode,
    required String toCode,
    required Map<String, double> ratesFromInr,
  }) {
    final from = infoFor(fromCode);
    final to = infoFor(toCode);
    if (from.code == to.code) return amountMinor;

    final fromPerInr = ratesFromInr[from.code] ?? (1.0 / from.inrPerUnitFallback);
    final toPerInr = ratesFromInr[to.code] ?? (1.0 / to.inrPerUnitFallback);

    final fromScale = _pow10(from.decimalDigits);
    final toScale = _pow10(to.decimalDigits);

    final majorFrom = amountMinor / fromScale;
    final majorInr = majorFrom / fromPerInr;
    final majorTo = majorInr * toPerInr;
    return (majorTo * toScale).round();
  }

  /// Returns how many units of [toCode] equal 1 unit of [fromCode].
  static double rateBetween(
    String fromCode,
    String toCode,
    Map<String, double> ratesFromInr,
  ) {
    final from = infoFor(fromCode);
    final to = infoFor(toCode);
    if (from.code == to.code) return 1.0;
    final fromPerInr = ratesFromInr[from.code] ?? (1.0 / from.inrPerUnitFallback);
    final toPerInr = ratesFromInr[to.code] ?? (1.0 / to.inrPerUnitFallback);
    return toPerInr / fromPerInr;
  }

  static int _pow10(int exp) {
    var result = 1;
    for (var i = 0; i < exp; i++) {
      result *= 10;
    }
    return result;
  }
}
