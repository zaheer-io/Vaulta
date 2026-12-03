import '../entities/account.dart';
import '../entities/transaction_record.dart';

class BalanceSummary {
  const BalanceSummary({
    required this.currentBalanceMinor,
    required this.availableCreditMinor,
  });

  /// For asset accounts: current positive/negative balance.
  /// For credit cards: positive value represents outstanding liability.
  final int currentBalanceMinor;

  /// Only populated for credit card accounts (`creditLimit - outstanding`).
  final int? availableCreditMinor;
}

class CashflowSummary {
  const CashflowSummary({
    required this.totalIncomeMinor,
    required this.totalExpenseMinor,
  });

  final int totalIncomeMinor;
  final int totalExpenseMinor;

  int get netSavingsMinor => totalIncomeMinor - totalExpenseMinor;

  double get savingsRatePercent {
    if (totalIncomeMinor <= 0) return 0.0;
    return ((totalIncomeMinor - totalExpenseMinor) / totalIncomeMinor) * 100.0;
  }
}

/// Centralized financial calculation and validation rules (Spec Section 6, 7, 16).
class BalanceCalculator {
  const BalanceCalculator._();

  /// Validates a transaction before persistence.
  static String? validateTransaction(TransactionRecord tx) {
    if (tx.amountMinor <= 0) {
      return 'Transaction amount must be greater than zero.';
    }
    if (tx.type == TransactionType.transfer ||
        tx.type == TransactionType.creditCardSettlement) {
      if (tx.destinationAccountId == null ||
          tx.destinationAccountId!.isEmpty) {
        return 'Destination account is required for transfers.';
      }
      if (tx.accountId == tx.destinationAccountId) {
        return 'Source and destination accounts must be different.';
      }
    }
    if ((tx.type == TransactionType.income ||
            tx.type == TransactionType.expense) &&
        (tx.categoryId == null || tx.categoryId!.isEmpty)) {
      return 'Category is required for income and expense transactions.';
    }
    return null;
  }

  /// Computes current balance (or outstanding liability for credit cards)
  /// from opening balance and non-deleted transactions.
  static BalanceSummary computeAccountBalance(
    Account account,
    Iterable<TransactionRecord> transactions,
  ) {
    var balance = account.openingBalanceMinor;

    for (final tx in transactions) {
      if (tx.isDeleted) continue;

      if (account.type.isLiability) {
        // Credit card liability model:
        // - Expense on card increases outstanding liability.
        // - Settlement/incoming transfer to card reduces outstanding liability.
        if (tx.accountId == account.id) {
          switch (tx.type) {
            case TransactionType.expense:
              balance += tx.amountMinor;
            case TransactionType.income:
            case TransactionType.adjustment:
              balance -= tx.amountMinor;
            case TransactionType.transfer:
            case TransactionType.creditCardSettlement:
              balance += tx.amountMinor;
          }
        }
        if (tx.destinationAccountId == account.id &&
            (tx.type == TransactionType.transfer ||
                tx.type == TransactionType.creditCardSettlement)) {
          balance -= tx.amountMinor;
        }
      } else {
        // Normal asset account model:
        // Opening + Income + Incoming transfers - Expenses - Outgoing transfers
        if (tx.accountId == account.id) {
          switch (tx.type) {
            case TransactionType.income:
            case TransactionType.adjustment:
              balance += tx.amountMinor;
            case TransactionType.expense:
            case TransactionType.transfer:
            case TransactionType.creditCardSettlement:
              balance -= tx.amountMinor;
          }
        }
        if (tx.destinationAccountId == account.id &&
            (tx.type == TransactionType.transfer ||
                tx.type == TransactionType.creditCardSettlement)) {
          balance += tx.amountMinor;
        }
      }
    }

    int? availableCredit;
    if (account.type.isLiability && account.creditLimitMinor != null) {
      availableCredit = account.creditLimitMinor! - balance;
    }

    return BalanceSummary(
      currentBalanceMinor: balance,
      availableCreditMinor: availableCredit,
    );
  }

  /// Computes income and expense totals while excluding transfers,
  /// adjustments, and credit-card settlements.
  static CashflowSummary computeCashflow(
    Iterable<TransactionRecord> transactions,
  ) {
    var income = 0;
    var expense = 0;

    for (final tx in transactions) {
      if (tx.isDeleted) continue;
      if (tx.type == TransactionType.income) {
        income += tx.amountMinor;
      } else if (tx.type == TransactionType.expense) {
        expense += tx.amountMinor;
      }
    }

    return CashflowSummary(
      totalIncomeMinor: income,
      totalExpenseMinor: expense,
    );
  }
}

