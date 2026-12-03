import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/database/app_database.dart';
import 'package:vaulta/data/repositories/wallet_repository.dart';
import 'package:vaulta/domain/entities/account.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';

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

  test('bulkCategorize updates expenses/income safely and skips transfers; bulkSoftDelete removes atomically',
      () async {
    final bank = await repo.createAccount(
      name: 'SBI',
      type: AccountType.bank,
      openingBalanceMinor: 500000,
    );
    final cash = await repo.createAccount(
      name: 'Cash',
      type: AccountType.cash,
      openingBalanceMinor: 10000,
    );

    final exp = await repo.saveTransaction(
      type: TransactionType.expense,
      amountMinor: 20000,
      accountId: bank.id,
      categoryId: 'cat_exp_food',
      transactionAt: DateTime(2026, 11, 25),
    );
    final tr = await repo.saveTransaction(
      type: TransactionType.transfer,
      amountMinor: 50000,
      accountId: bank.id,
      destinationAccountId: cash.id,
      transactionAt: DateTime(2026, 11, 25),
    );

    final updatedCount = await repo.bulkCategorize(
      [exp.id, tr.id],
      'cat_exp_shopping',
    );
    expect(updatedCount, 1);

    final afterCat = await repo.getTransactions();
    final updatedExp = afterCat.firstWhere((t) => t.id == exp.id);
    final untouchedTr = afterCat.firstWhere((t) => t.id == tr.id);
    expect(updatedExp.categoryId, 'cat_exp_shopping');
    expect(untouchedTr.categoryId, isNull);

    await repo.bulkSoftDelete([exp.id, tr.id]);
    expect(await repo.getTransactions(), isEmpty);
  });
}

