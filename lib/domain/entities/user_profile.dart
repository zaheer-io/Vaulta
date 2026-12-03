class UserProfile {
  const UserProfile({
    this.displayName = 'Vaulta User',
    this.tagline = 'Personal Finance',
    this.avatarColor = 0xFF2878F0,
    this.avatarIconIndex = 0,
    this.monthlySavingsGoalMinor = 0,
    this.currencyCode = 'INR',
    this.updatedAt,
  });

  final String displayName;
  final String tagline;
  final int avatarColor;
  final int avatarIconIndex;
  final int monthlySavingsGoalMinor;
  final String currencyCode;
  final DateTime? updatedAt;

  String get initials {
    final trimmed = displayName.trim();
    if (trimmed.isEmpty) return 'VU';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  UserProfile copyWith({
    String? displayName,
    String? tagline,
    int? avatarColor,
    int? avatarIconIndex,
    int? monthlySavingsGoalMinor,
    String? currencyCode,
    DateTime? updatedAt,
  }) {
    return UserProfile(
      displayName: displayName ?? this.displayName,
      tagline: tagline ?? this.tagline,
      avatarColor: avatarColor ?? this.avatarColor,
      avatarIconIndex: avatarIconIndex ?? this.avatarIconIndex,
      monthlySavingsGoalMinor:
          monthlySavingsGoalMinor ?? this.monthlySavingsGoalMinor,
      currencyCode: currencyCode ?? this.currencyCode,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'displayName': displayName,
        'tagline': tagline,
        'avatarColor': avatarColor,
        'avatarIconIndex': avatarIconIndex,
        'monthlySavingsGoalMinor': monthlySavingsGoalMinor,
        'currencyCode': currencyCode,
        if (updatedAt != null) 'updatedAt': updatedAt!.toIso8601String(),
      };

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawUpdated = json['updatedAt'];
    DateTime? parsedUpdated;
    if (rawUpdated is String) {
      parsedUpdated = DateTime.tryParse(rawUpdated);
    }
    return UserProfile(
      displayName: (json['displayName'] as String?)?.trim().isNotEmpty == true
          ? (json['displayName'] as String).trim()
          : 'Vaulta User',
      tagline: (json['tagline'] as String?)?.trim().isNotEmpty == true
          ? (json['tagline'] as String).trim()
          : 'Personal Finance',
      avatarColor: (json['avatarColor'] as int?) ?? 0xFF2878F0,
      avatarIconIndex: (json['avatarIconIndex'] as int?) ?? 0,
      monthlySavingsGoalMinor: (json['monthlySavingsGoalMinor'] as int?) ?? 0,
      currencyCode: (json['currencyCode'] as String?) ?? 'INR',
      updatedAt: parsedUpdated,
    );
  }
}

