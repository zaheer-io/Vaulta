import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:vaulta/core/providers/app_providers.dart';
import 'package:vaulta/data/services/app_version_service.dart';
import 'package:vaulta/data/services/security_service.dart';
import 'package:vaulta/domain/entities/account.dart';
import 'package:vaulta/domain/entities/budget.dart';
import 'package:vaulta/domain/entities/category.dart';
import 'package:vaulta/domain/entities/recurring_rule.dart';
import 'package:vaulta/domain/entities/tag.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/main.dart';

void main() {
  final now = DateTime.now();

  SecurityService unlockedSecurity() => SecurityService(
        store: _UnlockedMemoryStore(),
      );

  testWidgets('Vaulta shows onboarding when no accounts exist',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          securityServiceProvider.overrideWithValue(unlockedSecurity()),
          accountsStreamProvider.overrideWith((ref) => Stream.value(const [])),
        ],
        child: const VaultaApp(),
      ),
    );
    await tester.pump();
    expect(find.text('100% On-Device Encrypted'), findsOneWidget);
    expect(find.text('Private & Offline-First'), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    expect(find.text('Smart tracking.\nZero clutter.'), findsOneWidget);
    expect(find.text('Start Quick Setup →'), findsOneWidget);
    expect(find.text('Restore ZIP / Cloud Backup'), findsOneWidget);

    // Walk through Steps 1 -> 5
    await tester.tap(find.text('Start Quick Setup →'));
    await tester.pumpAndSettle();
    expect(find.text('What should we call you?'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Zaheer');
    await tester.pump();
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Where does your money live?'), findsOneWidget);
    expect(find.text('Create 2 Wallets →'), findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), '5000');
    await tester.enterText(find.byType(TextField).at(1), '1000');
    await tester.pump();
    await tester.tap(find.text('Create 2 Wallets →'));
    await tester.pumpAndSettle();
    expect(find.text('Set your monthly rhythm'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Power up your workflow'), findsOneWidget);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Your Vaulta is ready!'), findsOneWidget);
    expect(find.text('Pin Widget to Home Screen'), findsOneWidget);
    expect(find.text('Log My First Expense'), findsOneWidget);
  });

  testWidgets(
      'Vaulta dashboard, floating nav, Add Transaction bottom keypad, and Analytics flow',
      (WidgetTester tester) async {
    final sampleAccount = Account(
      id: 'acc_1',
      name: 'SBI Savings',
      type: AccountType.bank,
      openingBalanceMinor: 12000000, // ₹1,20,000
      createdAt: now,
      updatedAt: now,
    );
    const sampleCategories = [
      CategoryEntity(
        id: 'cat_exp_food',
        name: 'Food & Dining',
        type: 'expense',
        icon: 'restaurant',
        color: 0xFFEC2E68,
      ),
      CategoryEntity(
        id: 'cat_inc_salary',
        name: 'Salary',
        type: 'income',
        icon: 'payments',
        color: 0xFF10D89E,
      ),
    ];
    final sampleTxs = [
      TransactionRecord(
        id: 'tx_1',
        type: TransactionType.expense,
        amountMinor: 64900, // ₹649
        currencyCode: 'INR',
        accountId: 'acc_1',
        categoryId: 'cat_exp_food',
        description: 'Netflix',
        transactionAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    final sampleBudget = BudgetEntity(
      id: 'b_1',
      name: 'Monthly Budget',
      budgetType: BudgetType.monthlyOverall,
      amountMinor: 2000000, // ₹20,000
      startDate: now,
      createdAt: now,
      updatedAt: now,
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          securityServiceProvider.overrideWithValue(unlockedSecurity()),
          accountsStreamProvider
              .overrideWith((ref) => Stream.value([sampleAccount])),
          transactionsStreamProvider
              .overrideWith((ref) => Stream.value(sampleTxs)),
          categoriesStreamProvider
              .overrideWith((ref) => Stream.value(sampleCategories)),
          tagsStreamProvider
              .overrideWith((ref) => Stream.value(const <TagEntity>[])),
          transactionTagIdsStreamProvider
              .overrideWith((ref) => Stream.value(const <String, List<String>>{})),
          budgetsStreamProvider
              .overrideWith((ref) => Stream.value([sampleBudget])),
          recurringRulesStreamProvider
              .overrideWith((ref) => Stream.value(const <RecurringRuleEntity>[])),
          recurringOccurrencesStreamProvider.overrideWith(
              (ref) => Stream.value(const <RecurringOccurrenceEntity>[])),
          salarySchedulesStreamProvider.overrideWith(
              (ref) => Stream.value(const <SalaryScheduleEntity>[])),
          savingsGoalsStreamProvider
              .overrideWith((ref) => Stream.value(const [])),
          splitIousStreamProvider.overrideWith((ref) => Stream.value(const [])),
          appVersionServiceProvider.overrideWithValue(
            AppVersionService(manifestUrl: ''),
          ),
        ],
        child: const VaultaApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();

    // Dashboard displays Total Balance, Budget Left, Income vs Expense chart, and Recent Transactions
    expect(find.text('Total Balance'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Budget Left'), 100);
    expect(find.text('Budget Left'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Income vs Expense'), 200);
    expect(find.text('Income vs Expense'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Netflix'), 200);
    expect(find.text('Recent Transactions'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);

    // Open Analytics & Reports screen
    await tester.tap(find.byTooltip('Analytics & Reports'));
    await tester.pumpAndSettle();
    expect(find.text('Analytics & Reports'), findsOneWidget);
    expect(find.text('Spending by Category'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Switch to Budget tab and open full-page Create Budget screen
    await tester.tap(find.text('Budget'));
    await tester.pumpAndSettle();
    expect(find.text('Budgets'), findsOneWidget);
    expect(find.text('Monthly Budget'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Create Another Budget'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -140));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create Another Budget'));
    await tester.pumpAndSettle();
    expect(find.text('Create Budget'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Categories, Wallets & Advanced Filters'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(
      find.text('Categories, Wallets & Advanced Filters'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categories, Wallets & Advanced Filters'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Alert Thresholds'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Alert Thresholds'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Switch to Activity tab and verify History, Filter & Sort sheet, Calendar, and Recurring
    await tester.tap(find.text('Activity'));
    await tester.pumpAndSettle();
    expect(find.text('History'), findsOneWidget);
    expect(find.text('Calendar'), findsOneWidget);
    expect(find.text('Recurring'), findsOneWidget);

    await tester.tap(find.byTooltip('Filters'));
    await tester.pumpAndSettle();
    expect(find.text('Filter & Sort'), findsOneWidget);
    expect(find.text('This Month'), findsOneWidget);
    await tester.ensureVisible(find.text('Apply Filters'));
    await tester.tap(find.text('Apply Filters'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Calendar'));
    await tester.pumpAndSettle();
    expect(find.text('Today'), findsOneWidget);

    await tester.tap(find.text('Recurring'));
    await tester.pumpAndSettle();
    expect(find.text('Salary & Recurring'), findsOneWidget);

    // Switch to Wallets tab and open full-page New Wallet screen
    await tester.tap(find.text('Wallets'));
    await tester.pumpAndSettle();
    expect(find.text('SBI Savings'), findsOneWidget);

    await tester.tap(find.byTooltip('Add Wallet'));
    await tester.pumpAndSettle();
    expect(find.text('New Wallet / Account'), findsOneWidget);
    expect(find.text('Wallet Name'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Include in Total Balance'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Include in Total Balance'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Open full-page Add Transaction screen and verify bottom keypad
    await tester.tap(find.bySemanticsLabel('Add transaction'));
    await tester.pumpAndSettle();
    expect(find.text('Add Transaction'), findsOneWidget);
    final categoryY = tester.getTopLeft(find.text('Category')).dy;
    final keypadY = tester.getTopLeft(find.text('7')).dy;
    final saveY = tester.getTopLeft(find.text('Save Expense')).dy;
    expect(keypadY, greaterThan(categoryY));
    expect(saveY, greaterThan(keypadY));

    await tester.pageBack();
    await tester.pumpAndSettle();

    // Verify colored AI pill is present in the header
    expect(find.text('AI'), findsOneWidget);
    expect(find.byTooltip('Toggle Light/Dark Theme'), findsNothing);

    // Open Settings & Privacy
    await tester.tap(find.byTooltip('Settings & Privacy'));
    await tester.pumpAndSettle();
    expect(find.text('Settings & Privacy'), findsOneWidget);
    expect(find.text('Offline Mode • Local Encrypted'), findsOneWidget);
    await tester.tap(find.text('Offline Mode • Local Encrypted'));
    await tester.pumpAndSettle();
    expect(find.text('Privacy & Local Vault'), findsOneWidget);
  });

  testWidgets('Vaulta renders cleanly with reduced-motion enabled',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: ProviderScope(
          overrides: [
            securityServiceProvider.overrideWithValue(unlockedSecurity()),
            accountsStreamProvider.overrideWith((ref) => Stream.value(const [])),
          ],
          child: const VaultaApp(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    await tester.pumpAndSettle();
    expect(find.text('Start Quick Setup →'), findsOneWidget);
  });
}

class _UnlockedMemoryStore implements SecureKeyValueStore {
  @override
  Future<void> delete(String key) async {}

  @override
  Future<String?> read(String key) async => null;

  @override
  Future<void> write(String key, String value) async {}
}
