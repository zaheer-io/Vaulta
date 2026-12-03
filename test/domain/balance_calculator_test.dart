import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/domain/entities/account.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/domain/usecases/balance_calculator.dart';

void main() {
  final now = DateTime(2026, 11, 25);

  final bankAccount = Account(
    id: 'acc_bank',
    name: 'SBI Savings',
    type: AccountType.bank,
    openingBalanceMinor: 100000, // ₹1,000.00
    createdAt: now,
    updatedAt: now,
  );

  final cashAccount = Account(
    id: 'acc_cash',
    name: 'Cash Wallet',
    type: AccountType.cash,
    openingBalanceMinor: 20000, // ₹200.00
    createdAt: now,
    updatedAt: now,
  );

  final creditCard = Account(
    id: 'acc_cc',
    name: 'HDFC Card',
    type: AccountType.creditCard,
    openingBalanceMinor: 0,
    creditLimitMinor: 500000, // ₹5,000.00
    createdAt: now,
    updatedAt: now,
  );

  group('BalanceCalculator', () {
    test('computes asset balances and excludes transfers from cashflow', () {
      final txs = [
        TransactionRecord(
          id: 't1',
          type: TransactionType.income,
          amountMinor: 50000,
          currencyCode: 'INR',
          accountId: 'acc_bank',
          categoryId: 'cat_inc_salary',
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        TransactionRecord(
          id: 't2',
          type: TransactionType.transfer,
          amountMinor: 30000,
          currencyCode: 'INR',
          accountId: 'acc_bank',
          destinationAccountId: 'acc_cash',
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        TransactionRecord(
          id: 't3',
          type: TransactionType.expense,
          amountMinor: 10000,
          currencyCode: 'INR',
          accountId: 'acc_cash',
          categoryId: 'cat_exp_food',
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      expect(
        BalanceCalculator.computeAccountBalance(bankAccount, txs)
            .currentBalanceMinor,
        120000,
      );
      expect(
        BalanceCalculator.computeAccountBalance(cashAccount, txs)
            .currentBalanceMinor,
        40000,
      );

      final cashflow = BalanceCalculator.computeCashflow(txs);
      expect(cashflow.totalIncomeMinor, 50000);
      expect(cashflow.totalExpenseMinor, 10000);
      expect(cashflow.netSavingsMinor, 40000);
    });

    test('credit card purchase counts as expense once; settlement reduces liability without second expense', () {
      final txs = [
        TransactionRecord(
          id: 't_cc_buy',
          type: TransactionType.expense,
          amountMinor: 150000, // ₹1,500.00
          currencyCode: 'INR',
          accountId: 'acc_cc',
          categoryId: 'cat_exp_shopping',
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
        TransactionRecord(
          id: 't_cc_pay',
          type: TransactionType.creditCardSettlement,
          amountMinor: 50000, // ₹500.00
          currencyCode: 'INR',
          accountId: 'acc_bank',
          destinationAccountId: 'acc_cc',
          transactionAt: now,
          createdAt: now,
          updatedAt: now,
        ),
      ];

      final ccSummary = BalanceCalculator.computeAccountBalance(creditCard, txs);
      expect(ccSummary.currentBalanceMinor, 100000); // ₹1,000.00 owed
      expect(ccSummary.availableCreditMinor, 400000); // ₹4,000.00 available

      final bankSummary =
          BalanceCalculator.computeAccountBalance(bankAccount, txs);
      expect(bankSummary.currentBalanceMinor, 50000); // ₹500.00 left

      final cashflow = BalanceCalculator.computeCashflow(txs);
      expect(cashflow.totalExpenseMinor, 150000); // Counted once!
    });

    test('validates positive amount and distinct transfer accounts', () {
      final invalidZero = TransactionRecord(
        id: 't_zero',
        type: TransactionType.expense,
        amountMinor: 0,
        currencyCode: 'INR',
        accountId: 'acc_bank',
        categoryId: 'cat_exp_food',
        transactionAt: now,
        createdAt: now,
        updatedAt: now,
      );
      expect(BalanceCalculator.validateTransaction(invalidZero), isNotNull);

      final invalidSameTransfer = TransactionRecord(
        id: 't_same',
        type: TransactionType.transfer,
        amountMinor: 1000,
        currencyCode: 'INR',
        accountId: 'acc_bank',
        destinationAccountId: 'acc_bank',
        transactionAt: now,
        createdAt: now,
        updatedAt: now,
      );
      expect(
        BalanceCalculator.validateTransaction(invalidSameTransfer),
        isNotNull,
      );
    });
  });
}

