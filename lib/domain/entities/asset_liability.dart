enum AssetLiabilityKind { asset, liability }

enum AssetLiabilityCategory {
  fd,
  mutualFund,
  gold,
  stock,
  property,
  loan,
  emi,
  other;

  String get label {
    switch (this) {
      case AssetLiabilityCategory.fd:
        return 'Fixed Deposit';
      case AssetLiabilityCategory.mutualFund:
        return 'Mutual Funds';
      case AssetLiabilityCategory.gold:
        return 'Gold';
      case AssetLiabilityCategory.stock:
        return 'Stocks';
      case AssetLiabilityCategory.property:
        return 'Property';
      case AssetLiabilityCategory.loan:
        return 'Loan';
      case AssetLiabilityCategory.emi:
        return 'EMI';
      case AssetLiabilityCategory.other:
        return 'Other';
    }
  }

  static List<AssetLiabilityCategory> forKind(AssetLiabilityKind kind) {
    if (kind == AssetLiabilityKind.asset) {
      return const [
        AssetLiabilityCategory.fd,
        AssetLiabilityCategory.mutualFund,
        AssetLiabilityCategory.gold,
        AssetLiabilityCategory.stock,
        AssetLiabilityCategory.property,
        AssetLiabilityCategory.other,
      ];
    }
    return const [
      AssetLiabilityCategory.loan,
      AssetLiabilityCategory.emi,
      AssetLiabilityCategory.other,
    ];
  }
}

class AssetLiabilityItem {
  const AssetLiabilityItem({
    required this.id,
    required this.name,
    required this.kind,
    required this.category,
    required this.currentValueMinor,
    this.principalMinor,
    this.interestRateBps,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final AssetLiabilityKind kind;
  final AssetLiabilityCategory category;
  final int currentValueMinor;
  final int? principalMinor;
  final int? interestRateBps;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  AssetLiabilityItem copyWith({
    String? name,
    AssetLiabilityKind? kind,
    AssetLiabilityCategory? category,
    int? currentValueMinor,
    int? principalMinor,
    int? interestRateBps,
    String? notes,
    DateTime? updatedAt,
  }) {
    return AssetLiabilityItem(
      id: id,
      name: name ?? this.name,
      kind: kind ?? this.kind,
      category: category ?? this.category,
      currentValueMinor: currentValueMinor ?? this.currentValueMinor,
      principalMinor: principalMinor ?? this.principalMinor,
      interestRateBps: interestRateBps ?? this.interestRateBps,
      notes: notes ?? this.notes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'category': category.name,
        'currentValueMinor': currentValueMinor,
        'principalMinor': principalMinor,
        'interestRateBps': interestRateBps,
        'notes': notes,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory AssetLiabilityItem.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'] as String? ?? 'asset';
    final catName = json['category'] as String? ?? 'other';
    return AssetLiabilityItem(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Asset',
      kind: AssetLiabilityKind.values.firstWhere(
        (e) => e.name == kindName,
        orElse: () => AssetLiabilityKind.asset,
      ),
      category: AssetLiabilityCategory.values.firstWhere(
        (e) => e.name == catName,
        orElse: () => AssetLiabilityCategory.other,
      ),
      currentValueMinor: (json['currentValueMinor'] as num?)?.toInt() ?? 0,
      principalMinor: (json['principalMinor'] as num?)?.toInt(),
      interestRateBps: (json['interestRateBps'] as num?)?.toInt(),
      notes: json['notes'] as String?,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}
