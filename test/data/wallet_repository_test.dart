import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/database/app_database.dart';
import 'package:vaulta/data/repositories/wallet_repository.dart';
import 'package:vaulta/domain/entities/account.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/domain/usecases/balance_calculator.dart';

void main() {
  late AppDatabase db;
  late WalletRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = WalletRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('account CRUD, archive, and delete protection when transactions exist',
      () async {
    final bank = await repo.createAccount(
      name: 'SBI Savings',
      type: AccountType.bank,
      openingBalanceMinor: 100000,
    );
    expect(await repo.canDeleteAccount(bank.id), isTrue);

    await repo.saveTransaction(
      type: TransactionType.expense,
      amountMinor: 25000,
      accountId: bank.id,
      categoryId: 'cat_exp_food',
      description: 'Lunch',
      transactionAt: DateTime(2026, 11, 25),
    );

    expect(await repo.canDeleteAccount(bank.id), isFalse);
    expect(() => repo.deleteAccountIfEmpty(bank.id), throwsStateError);

    await repo.setAccountArchived(bank.id, true);
    final active = await repo.getAccounts(includeArchived: false);
    final all = await repo.getAccounts(includeArchived: true);
    expect(active, isEmpty);
    expect(all.length, 1);
  });

  test('atomic transfer, duplicate detection, and soft-delete restore', () async {
    final bank = await repo.createAccount(
      name: 'SBI',
      type: AccountType.bank,
      openingBalanceMinor: 200000,
    );
    final cash = await repo.createAccount(
      name: 'Cash',
      type: AccountType.cash,
      openingBalanceMinor: 10000,
    );

    final transfer = await repo.saveTransaction(
      type: TransactionType.transfer,
      amountMinor: 50000,
      accountId: bank.id,
      destinationAccountId: cash.id,
      description: 'ATM Withdrawal',
      transactionAt: DateTime(2026, 11, 25, 10, 0),
    );

    expect(
      await repo.hasLikelyDuplicate(
        type: TransactionType.transfer,
        amountMinor: 50000,
        accountId: bank.id,
        transactionAt: DateTime(2026, 11, 25, 10, 1),
        description: 'atm withdrawal',
      ),
      isTrue,
    );
    expect(
      await repo.hasLikelyDuplicate(
        type: TransactionType.transfer,
        amountMinor: 50000,
        accountId: bank.id,
        categoryId: 'cat_exp_food',
        transactionAt: DateTime(2026, 11, 25, 10, 1),
        description: 'atm withdrawal',
      ),
      isFalse,
    );
    expect(
      await repo.hasLikelyDuplicate(
        type: TransactionType.transfer,
        amountMinor: 50000,
        accountId: bank.id,
        transactionAt: DateTime(2026, 11, 25, 10, 10),
        description: 'atm withdrawal',
      ),
      isFalse,
    );

    var txs = await repo.getTransactions();
    expect(
      BalanceCalculator.computeAccountBalance(bank, txs).currentBalanceMinor,
      150000,
    );
    expect(
      BalanceCalculator.computeAccountBalance(cash, txs).currentBalanceMinor,
      60000,
    );

    await repo.softDeleteTransaction(transfer.id);
    txs = await repo.getTransactions();
    expect(txs, isEmpty);
    expect(
      BalanceCalculator.computeAccountBalance(bank, txs).currentBalanceMinor,
      200000,
    );

    await repo.restoreTransaction(transfer.id);
    txs = await repo.getTransactions();
    expect(txs.length, 1);
  });

  test('tags link to transactions and delete safely without deleting transactions',
      () async {
    final cash = await repo.createAccount(
      name: 'Cash',
      type: AccountType.cash,
      openingBalanceMinor: 50000,
    );
    final tag = await repo.createTag(name: 'Work');
    final tx = await repo.saveTransaction(
      type: TransactionType.expense,
      amountMinor: 12000,
      accountId: cash.id,
      categoryId: 'cat_exp_transport',
      transactionAt: DateTime(2026, 11, 25),
      tagIds: [tag.id],
    );

    expect(await repo.getTagIdsForTransaction(tx.id), [tag.id]);
    await repo.deleteTagSafely(tag.id);
    expect(await repo.getTagIdsForTransaction(tx.id), isEmpty);
    expect((await repo.getTransactions()).length, 1);
  });

  test('softDeleteTransaction bumps updatedAt so cloud sync pushes deletion',
      () async {
    final cash = await repo.createAccount(
      name: 'Cash',
      type: AccountType.cash,
      openingBalanceMinor: 50000,
    );
    final tx = await repo.saveTransaction(
      type: TransactionType.expense,
      amountMinor: 1000,
      accountId: cash.id,
      categoryId: 'cat_exp_food',
      transactionAt: DateTime(2026, 11, 25),
    );

    await Future<void>.delayed(const Duration(milliseconds: 1100));
    await repo.softDeleteTransaction(tx.id);

    final all = await repo.getTransactions(includeDeleted: true);
    final deleted = all.firstWhere((e) => e.id == tx.id);
    expect(deleted.deletedAt, isNotNull);
    expect(deleted.updatedAt.isAfter(tx.updatedAt), isTrue);
  });
}

