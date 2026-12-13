import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/database/app_database.dart';
import 'package:vaulta/data/repositories/recurring_repository.dart';
import 'package:vaulta/data/repositories/wallet_repository.dart';
import 'package:vaulta/domain/entities/account.dart';
import 'package:vaulta/domain/entities/recurring_rule.dart';
import 'package:vaulta/domain/usecases/balance_calculator.dart';

void main() {
  late AppDatabase db;
  late WalletRepository walletRepo;
  late RecurringRepository recurringRepo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    walletRepo = WalletRepository(db);
    recurringRepo = RecurringRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('pending salary does not affect balance; confirming creates one transaction with actual amount',
      () async {
    final bank = await walletRepo.createAccount(
      name: 'SBI',
      type: AccountType.bank,
      openingBalanceMinor: 100000,
    );

    final salary = await recurringRepo.createSalarySchedule(
      name: 'Acme Salary',
      expectedAmountMinor: 7500000,
      accountId: bank.id,
      nextDueDate: DateTime(2026, 11, 1),
    );

    // Pending salary must not inflate actual balance or transactions
    var txs = await walletRepo.getTransactions();
    expect(txs, isEmpty);
    expect(
      BalanceCalculator.computeAccountBalance(bank, txs).currentBalanceMinor,
      100000,
    );

    // Confirm with different actual amount (e.g. bonus included)
    final txId1 = await recurringRepo.confirmSalaryReceived(
      salary.id,
      actualAmountMinor: 8000000,
    );
    txs = await walletRepo.getTransactions();
    expect(txs.length, 1);
    expect(txs.first.id, txId1);
    expect(txs.first.amountMinor, 8000000);
    expect(
      BalanceCalculator.computeAccountBalance(bank, txs).currentBalanceMinor,
      8100000,
    );

    // Next due date advanced to December 1
    final updated = (await recurringRepo.getSalarySchedules()).first;
    expect(updated.nextDueDate, DateTime(2026, 12, 1));
  });

  test('markOccurrencePaid is idempotent and prevents duplicate transactions',
      () async {
    final bank = await walletRepo.createAccount(
      name: 'SBI',
      type: AccountType.bank,
      openingBalanceMinor: 500000,
    );

    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day);
    final expectedNext = DateTime(now.year, now.month + 1, now.day);
    final rule = await recurringRepo.createRule(
      name: 'Netflix',
      type: RecurringRuleType.expectedExpense,
      amountMinor: 64900,
      accountId: bank.id,
      categoryId: 'cat_exp_subscriptions',
      frequency: RecurrenceFrequency.monthly,
      startDate: start,
    );

    final occs = await recurringRepo.getOccurrencesForRule(rule.id);
    expect(occs.length, 1);

    // Calling markOccurrencePaid twice on the same occurrence must create only ONE transaction
    final txId1 = await recurringRepo.markOccurrencePaid(occs.first.id);
    final txId2 = await recurringRepo.markOccurrencePaid(occs.first.id);
    expect(txId1, txId2);

    final txs = await walletRepo.getTransactions();
    expect(txs.length, 1);

    // Next occurrence was generated for next month
    final afterOccs = await recurringRepo.getOccurrencesForRule(rule.id);
    expect(afterOccs.length, 2);
    expect(afterOccs.last.status, OccurrenceStatus.upcoming);
    expect(afterOccs.last.dueDate, expectedNext);

    // Skip the next occurrence
    await recurringRepo.skipOccurrence(afterOccs.last.id);
    final skippedOccs = await recurringRepo.getOccurrencesForRule(rule.id);
    expect(skippedOccs[1].status, OccurrenceStatus.skipped);
    expect(skippedOccs.length, 3);
  });

  test('ensureOpenOccurrences restores missing open occurrence after cloud sync',
      () async {
    final bank = await walletRepo.createAccount(
      name: 'Bank',
      type: AccountType.bank,
      openingBalanceMinor: 500000,
    );
    final rule = await recurringRepo.createRule(
      name: 'JIO Recharge',
      type: RecurringRuleType.expectedExpense,
      amountMinor: 34900,
      accountId: bank.id,
      categoryId: 'cat_exp_subscriptions',
      frequency: RecurrenceFrequency.customDays,
      intervalValue: 28,
      startDate: DateTime(2026, 12, 5),
    );

    // Simulate fresh reinstall + cloud sync where rule exists but occurrences table is empty
    await db.delete(db.recurringOccurrences).go();
    expect(await recurringRepo.getOccurrencesForRule(rule.id), isEmpty);

    final created = await recurringRepo.ensureOpenOccurrences();
    expect(created, 1);

    final restored = await recurringRepo.getOccurrencesForRule(rule.id);
    expect(restored.length, 1);
    expect(restored.first.dueDate, DateTime(2026, 12, 5));
    expect(restored.first.expectedAmountMinor, 34900);

    // Calling again is idempotent
    expect(await recurringRepo.ensureOpenOccurrences(), 0);
  });
}

