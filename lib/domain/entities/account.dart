enum AccountType {
  bank,
  cash,
  creditCard,
  debitLinked,
  other;

  bool get isLiability => this == AccountType.creditCard;
}

class Account {
  const Account({
    required this.id,
    required this.name,
    required this.type,
    required this.openingBalanceMinor,
    this.currencyCode = 'INR',
    this.institutionName,
    this.cardSuffix,
    this.creditLimitMinor,
    this.billingDay,
    this.dueDay,
    this.colorValue = 0xFF4F9DFF,
    this.iconName = 'account_balance_wallet',
    this.includeInTotal = true,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final AccountType type;
  final int openingBalanceMinor;
  final String currencyCode;
  final String? institutionName;
  final String? cardSuffix;
  final int? creditLimitMinor;
  final int? billingDay;
  final int? dueDay;
  final int colorValue;
  final String iconName;
  final bool includeInTotal;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;
}

