class SavedLocation {
  const SavedLocation({
    required this.id,
    required this.name,
    this.address,
    this.color = 0xFF2878F0,
    this.startMinutes,
    this.endMinutes,
    this.updatedAt,
  });

  final String id;
  final String name;
  final String? address;
  final int color;

  /// Optional minutes from midnight (0..1439) for smart time-based suggestion.
  final int? startMinutes;
  final int? endMinutes;
  final DateTime? updatedAt;

  bool get hasTimeWindow => startMinutes != null && endMinutes != null;

  bool matchesTime(DateTime dt) {
    if (!hasTimeWindow) return false;
    final mins = dt.hour * 60 + dt.minute;
    final s = startMinutes!;
    final e = endMinutes!;
    if (s <= e) {
      return mins >= s && mins <= e;
    }
    // Overnight window, e.g. 20:00 (1200) -> 00:00 (0) or 02:00 (120)
    return mins >= s || mins <= e;
  }

  String? formattedTimeWindow() {
    if (!hasTimeWindow) return null;
    return '${_fmt(startMinutes!)} – ${_fmt(endMinutes!)}';
  }

  static String _fmt(int totalMins) {
    final h24 = (totalMins ~/ 60) % 24;
    final m = totalMins % 60;
    final period = h24 >= 12 ? 'PM' : 'AM';
    final h12 = h24 % 12 == 0 ? 12 : h24 % 12;
    return '$h12:${m.toString().padLeft(2, '0')} $period';
  }

  SavedLocation copyWith({
    String? id,
    String? name,
    String? address,
    int? color,
    int? startMinutes,
    int? endMinutes,
    DateTime? updatedAt,
    bool clearTimeWindow = false,
  }) {
    return SavedLocation(
      id: id ?? this.id,
      name: name ?? this.name,
      address: address ?? this.address,
      color: color ?? this.color,
      startMinutes: clearTimeWindow ? null : (startMinutes ?? this.startMinutes),
      endMinutes: clearTimeWindow ? null : (endMinutes ?? this.endMinutes),
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'address': address,
        'color': color,
        'startMinutes': startMinutes,
        'endMinutes': endMinutes,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  factory SavedLocation.fromJson(Map<String, dynamic> json) {
    return SavedLocation(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      address: json['address'] as String?,
      color: (json['color'] as int?) ?? 0xFF2878F0,
      startMinutes: json['startMinutes'] as int?,
      endMinutes: json['endMinutes'] as int?,
      updatedAt: json['updatedAt'] is String
          ? DateTime.tryParse(json['updatedAt'] as String)
          : null,
    );
  }
}
