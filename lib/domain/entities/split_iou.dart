class SplitIou {
  const SplitIou({
    required this.id,
    required this.transactionId,
    required this.title,
    required this.totalMinor,
    required this.owedMinor,
    this.counterparty,
    this.isSettled = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String transactionId;
  final String title;
  final int totalMinor;
  final int owedMinor;
  final String? counterparty;
  final bool isSettled;
  final DateTime createdAt;
  final DateTime updatedAt;

  SplitIou copyWith({
    String? title,
    int? totalMinor,
    int? owedMinor,
    String? counterparty,
    bool? isSettled,
    DateTime? updatedAt,
  }) {
    return SplitIou(
      id: id,
      transactionId: transactionId,
      title: title ?? this.title,
      totalMinor: totalMinor ?? this.totalMinor,
      owedMinor: owedMinor ?? this.owedMinor,
      counterparty: counterparty ?? this.counterparty,
      isSettled: isSettled ?? this.isSettled,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'transactionId': transactionId,
        'title': title,
        'totalMinor': totalMinor,
        'owedMinor': owedMinor,
        'counterparty': counterparty,
        'isSettled': isSettled,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  factory SplitIou.fromJson(Map<String, dynamic> json) {
    return SplitIou(
      id: json['id'] as String,
      transactionId: json['transactionId'] as String? ?? '',
      title: json['title'] as String? ?? 'Shared Expense',
      totalMinor: (json['totalMinor'] as num?)?.toInt() ?? 0,
      owedMinor: (json['owedMinor'] as num?)?.toInt() ?? 0,
      counterparty: json['counterparty'] as String?,
      isSettled: (json['isSettled'] as bool?) ?? false,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse(json['updatedAt']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}
