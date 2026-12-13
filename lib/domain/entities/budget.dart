import 'dart:convert';

enum BudgetType {
  monthlyOverall,
  categorySpecific,
  weekly,
  daily,
  custom,
}

/// Optional scoping & advanced budgeting metadata persisted in `recurrenceRule`.
class BudgetScopeConfig {
  const BudgetScopeConfig({
    this.categoryIds = const [],
    this.accountIds = const [],
    this.merchantQuery,
    this.tagIds = const [],
    this.dailyTargetMinor,
    this.includeRefunds = true,
    this.autoArchiveExpired = true,
    this.zeroBasedBucket,
  });

  final List<String> categoryIds;
  final List<String> accountIds;
  final String? merchantQuery;
  final List<String> tagIds;
  final int? dailyTargetMinor;
  final bool includeRefunds;
  final bool autoArchiveExpired;
  final String? zeroBasedBucket;

  List<String> get merchantKeywords => (merchantQuery ?? '')
      .split(',')
      .map((s) => s.trim().toLowerCase())
      .where((s) => s.isNotEmpty)
      .toList();

  bool get hasAdvancedFilters =>
      categoryIds.isNotEmpty ||
      accountIds.isNotEmpty ||
      merchantKeywords.isNotEmpty ||
      tagIds.isNotEmpty ||
      dailyTargetMinor != null ||
      zeroBasedBucket != null;

  String encode() => jsonEncode({
        'categoryIds': categoryIds,
        'accountIds': accountIds,
        'merchantQuery': merchantQuery,
        'tagIds': tagIds,
        'dailyTargetMinor': dailyTargetMinor,
        'includeRefunds': includeRefunds,
        'autoArchiveExpired': autoArchiveExpired,
        'zeroBasedBucket': zeroBasedBucket,
      });

  factory BudgetScopeConfig.decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) {
      return const BudgetScopeConfig();
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return BudgetScopeConfig(
          categoryIds: (decoded['categoryIds'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
          accountIds: (decoded['accountIds'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
          merchantQuery: decoded['merchantQuery'] as String?,
          tagIds: (decoded['tagIds'] as List<dynamic>? ?? const [])
              .map((e) => e.toString())
              .toList(),
          dailyTargetMinor: decoded['dailyTargetMinor'] as int?,
          includeRefunds: (decoded['includeRefunds'] as bool?) ?? true,
          autoArchiveExpired: (decoded['autoArchiveExpired'] as bool?) ?? true,
          zeroBasedBucket: decoded['zeroBasedBucket'] as String?,
        );
      }
    } catch (_) {
      // Ignore legacy non-JSON recurrenceRule values.
    }
    return const BudgetScopeConfig();
  }
}

class BudgetEntity {
  const BudgetEntity({
    required this.id,
    required this.name,
    required this.budgetType,
    required this.amountMinor,
    this.categoryId,
    required this.startDate,
    this.endDate,
    this.recurrenceRule,
    this.rolloverEnabled = false,
    this.rolloverCapMinor,
    this.notificationThresholds = const [50, 75, 90, 100],
    this.isActive = true,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final BudgetType budgetType;
  final int amountMinor;
  final String? categoryId;
  final DateTime startDate;
  final DateTime? endDate;
  final String? recurrenceRule;
  final bool rolloverEnabled;
  final int? rolloverCapMinor;
  final List<int> notificationThresholds;
  final bool isActive;
  final DateTime createdAt;
  final DateTime updatedAt;

  BudgetScopeConfig get scopeConfig => BudgetScopeConfig.decode(recurrenceRule);

  /// All category IDs this budget is scoped to (empty = all expense categories).
  List<String> get effectiveCategoryIds {
    final ids = <String>{
      if (categoryId != null && categoryId!.trim().isNotEmpty) categoryId!,
      ...scopeConfig.categoryIds.where((id) => id.trim().isNotEmpty),
    };
    return ids.toList();
  }
}
