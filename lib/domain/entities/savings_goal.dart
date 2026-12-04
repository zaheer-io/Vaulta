class SavingsGoal {
  const SavingsGoal({
    required this.id,
    required this.name,
    required this.targetMinor,
    required this.savedMinor,
    this.targetDate,
    this.accountId,
    this.colorValue = 0xFF0A84FF,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final int targetMinor;
  final int savedMinor;
  final DateTime? targetDate;
  final String? accountId;
  final int colorValue;
  final DateTime createdAt;
  final DateTime updatedAt;

  double get progress =>
      targetMinor <= 0 ? 0.0 : (savedMinor / targetMinor).clamp(0.0, 1.0);

  int get remainingMinor => (targetMinor - savedMinor).clamp(0, targetMinor);

  bool get isCompleted => targetMinor > 0 && savedMinor >= targetMinor;

  SavingsGoal copyWith({
    String? name,
    int? targetMinor,
    int? savedMinor,
    DateTime? targetDate,
    String? accountId,
    int? colorValue,
    DateTime? updatedAt,
  }) {
    return SavingsGoal(
      id: id,
      name: name ?? this.name,
      targetMinor: targetMinor ?? this.targetMinor,
      savedMinor: savedMinor ?? this.savedMinor,
      targetDate: targetDate ?? this.targetDate,
      accountId: accountId ?? this.accountId,
      colorValue: colorValue ?? this.colorValue,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'targetMinor': targetMinor,
        'savedMinor': savedMinor,
        'targetDate': targetDate?.toIso8601String(),
        'accountId': accountId,
        'colorValue': colorValue,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory SavingsGoal.fromJson(Map<String, dynamic> json) {
    return SavingsGoal(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Goal',
      targetMinor: (json['targetMinor'] as num?)?.toInt() ?? 0,
      savedMinor: (json['savedMinor'] as num?)?.toInt() ?? 0,
      targetDate: json['targetDate'] != null
          ? DateTime.tryParse(json['targetDate'].toString())
          : null,
      accountId: json['accountId'] as String?,
      colorValue: (json['colorValue'] as num?)?.toInt() ?? 0xFF0A84FF,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}
