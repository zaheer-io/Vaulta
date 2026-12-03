import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/database/app_database.dart' as db;
import 'package:vaulta/data/services/backup_service.dart';
import 'package:vaulta/data/services/portability_service.dart';
import 'package:vaulta/domain/entities/account.dart';
import 'package:vaulta/domain/entities/budget.dart';
import 'package:vaulta/domain/entities/category.dart';
import 'package:vaulta/domain/entities/recurring_rule.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';

void main() {
  late db.AppDatabase sourceDb;
  late db.AppDatabase targetDb;

  setUp(() {
    sourceDb = db.AppDatabase.forTesting(NativeDatabase.memory());
    targetDb = db.AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await sourceDb.close();
    await targetDb.close();
  });

  test('exports and imports full JSON backup across all entities', () async {
    final now = DateTime(2026, 12, 3, 10, 0);

    await sourceDb.into(sourceDb.accounts).insert(
          db.AccountsCompanion.insert(
            id: 'acc_1',
            name: 'SBI Savings',
            type: 'bank',
            openingBalanceMinor: 500000,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await sourceDb.into(sourceDb.categories).insert(
          db.CategoriesCompanion.insert(
            id: 'cat_food',
            name: 'Food',
            type: 'expense',
            icon: 'restaurant',
            color: 0xFFF04475,
          ),
        );
    await sourceDb.into(sourceDb.tags).insert(
          db.TagsCompanion.insert(
            id: 'tag_1',
            name: 'Work',
            createdAt: now,
          ),
        );
    await sourceDb.into(sourceDb.transactions).insert(
          db.TransactionsCompanion.insert(
            id: 'tx_1',
            type: 'expense',
            amountMinor: 25000,
            accountId: 'acc_1',
            transactionAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await sourceDb.into(sourceDb.budgets).insert(
          db.BudgetsCompanion.insert(
            id: 'bud_1',
            name: 'Monthly Food',
            budgetType: 'category',
            amountMinor: 300000,
            startDate: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await sourceDb.into(sourceDb.recurringRules).insert(
          db.RecurringRulesCompanion.insert(
            id: 'rec_1',
            name: 'Mobile Plan',
            type: 'subscription',
            amountMinor: 29900,
            accountId: 'acc_1',
            categoryId: 'cat_food',
            frequency: 'customDays',
            startDate: now,
            nextDueDate: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await sourceDb.into(sourceDb.salarySchedules).insert(
          db.SalarySchedulesCompanion.insert(
            id: 'sal_1',
            name: 'Monthly Salary',
            expectedAmountMinor: 8000000,
            accountId: 'acc_1',
            categoryId: 'cat_food',
            recurrenceRule: 'monthly',
            nextDueDate: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    await sourceDb.into(sourceDb.appSettings).insert(
          db.AppSettingsCompanion.insert(
            key: 'saved_locations_v1',
            value: '[{"id":"loc_1","name":"Office"}]',
            updatedAt: now,
          ),
        );

    final jsonStr = await BackupService.exportFullJsonBackup(sourceDb);
    final preview = BackupService.previewFullJsonBackup(
      jsonStr,
      maxSupportedSchemaVersion: sourceDb.schemaVersion,
    );

    expect(preview.isValid, isTrue);
    expect(preview.accountsCount, 1);
    expect(preview.categoriesCount, greaterThanOrEqualTo(1));
    expect(preview.tagsCount, 1);
    expect(preview.transactionsCount, 1);
    expect(preview.budgetsCount, 1);
    expect(preview.recurringRulesCount, 1);
    expect(preview.salarySchedulesCount, 1);
    expect(preview.appSettingsCount, 1);

    final result = await BackupService.importFullJsonBackup(
      targetDb,
      jsonStr,
      maxSupportedSchemaVersion: targetDb.schemaVersion,
      replaceExisting: true,
    );

    expect(result.accountsImported, 1);
    expect(result.transactionsImported, 1);
    expect(result.budgetsImported, 1);
    expect(result.recurringRulesImported, 1);
    expect(result.salarySchedulesImported, 1);

    final restoredAccounts = await targetDb.select(targetDb.accounts).get();
    final restoredBudgets = await targetDb.select(targetDb.budgets).get();
    final restoredRules =
        await targetDb.select(targetDb.recurringRules).get();
    expect(restoredAccounts.single.name, 'SBI Savings');
    expect(restoredBudgets.single.name, 'Monthly Food');
    expect(restoredRules.single.name, 'Mobile Plan');
  });

  test('rejects invalid JSON backup format', () {
    final preview = BackupService.previewFullJsonBackup(
      '{"format":"unknown_app"}',
      maxSupportedSchemaVersion: 2,
    );
    expect(preview.isValid, isFalse);
    expect(preview.error, isNotNull);
  });

  test('builds multi-section PDF report with wallets, budgets, and schedules',
      () async {
    final now = DateTime(2026, 12, 3, 10, 0);
    final acc = Account(
      id: 'acc_1',
      name: 'HDFC Bank',
      type: AccountType.bank,
      openingBalanceMinor: 200000,
      createdAt: now,
      updatedAt: now,
    );
    const cat = CategoryEntity(
      id: 'cat_1',
      name: 'Groceries',
      type: 'expense',
      icon: 'shopping_bag',
      color: 0xFF2878F0,
    );
    final tx = TransactionRecord(
      id: 'tx_1',
      type: TransactionType.expense,
      amountMinor: 50000,
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_1',
      description: 'Weekly groceries',
      transactionAt: now,
      createdAt: now,
      updatedAt: now,
    );
    final budget = BudgetEntity(
      id: 'b_1',
      name: 'Groceries Cap',
      budgetType: BudgetType.categorySpecific,
      amountMinor: 400000,
      categoryId: 'cat_1',
      startDate: now,
      createdAt: now,
      updatedAt: now,
    );
    final rule = RecurringRuleEntity(
      id: 'r_1',
      name: 'Fiber Internet',
      type: RecurringRuleType.expectedExpense,
      amountMinor: 99900,
      accountId: 'acc_1',
      categoryId: 'cat_1',
      frequency: RecurrenceFrequency.monthly,
      intervalValue: 1,
      startDate: now,
      nextDueDate: now,
      createdAt: now,
      updatedAt: now,
    );

    final bytes = await PortabilityService.buildPdfReport(
      title: 'Full Financial Report',
      transactions: [tx],
      accounts: [acc],
      categoriesById: {'cat_1': cat},
      budgets: [budget],
      recurringRules: [rule],
    );

    expect(bytes.length, greaterThan(500));
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
