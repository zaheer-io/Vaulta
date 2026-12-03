enum TransactionType {
  income,
  expense,
  transfer,
  adjustment,
  creditCardSettlement,
}

class TransactionRecord {
  const TransactionRecord({
    required this.id,
    required this.type,
    required this.amountMinor,
    required this.currencyCode,
    required this.accountId,
    this.destinationAccountId,
    this.categoryId,
    this.description,
    this.notes,
    required this.transactionAt,
    this.paymentMethod,
    this.locationText,
    this.recurringOccurrenceId,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final TransactionType type;
  final int amountMinor;
  final String currencyCode;
  final String accountId;
  final String? destinationAccountId;
  final String? categoryId;
  final String? description;
  final String? notes;
  final DateTime transactionAt;
  final String? paymentMethod;
  final String? locationText;
  final String? recurringOccurrenceId;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  /// Transfers and credit-card settlements must never inflate income/expense.
  bool get countsAsCashflow =>
      type == TransactionType.income || type == TransactionType.expense;
}

