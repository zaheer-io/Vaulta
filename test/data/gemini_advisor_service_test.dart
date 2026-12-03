import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/services/gemini_advisor_service.dart';
import 'package:vaulta/domain/entities/account.dart';
import 'package:vaulta/domain/entities/budget.dart';
import 'package:vaulta/domain/entities/category.dart';
import 'package:vaulta/domain/entities/recurring_rule.dart';
import 'package:vaulta/domain/entities/saved_location.dart';
import 'package:vaulta/domain/entities/tag.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/domain/usecases/budget_calculator.dart';

void main() {
  test('buildSnapshot aggregates income, expense, budgets, and bills compactly', () {
    final now = DateTime(2026, 12, 4, 10, 0);
    final accounts = [
      Account(
        id: 'acc-1',
        name: 'HDFC Bank',
        type: AccountType.bank,
        openingBalanceMinor: 500000,
        currencyCode: 'INR',
        colorValue: 0xFF2878F0,
        iconName: 'bank',
        createdAt: now,
        updatedAt: now,
      ),
    ];
    const categories = [
      CategoryEntity(
        id: 'cat-food',
        name: 'Food',
        type: 'expense',
        icon: 'restaurant',
        color: 0xFFFF6B6B,
      ),
    ];
    final txs = [
      TransactionRecord(
        id: 'tx-sal',
        type: TransactionType.income,
        accountId: 'acc-1',
        amountMinor: 8000000,
        currencyCode: 'INR',
        transactionAt: DateTime(2026, 12, 1, 9, 0),
        createdAt: now,
        updatedAt: now,
        description: 'Monthly Salary',
      ),
      TransactionRecord(
        id: 'tx-food',
        type: TransactionType.expense,
        accountId: 'acc-1',
        categoryId: 'cat-food',
        amountMinor: 150000,
        currencyCode: 'INR',
        transactionAt: DateTime(2026, 12, 2, 13, 0),
        createdAt: now,
        updatedAt: now,
        description: 'Lunch',
      ),
    ];
    final budget = BudgetEntity(
      id: 'b-1',
      name: 'Monthly Food',
      budgetType: BudgetType.categorySpecific,
      amountMinor: 500000,
      categoryId: 'cat-food',
      startDate: DateTime(2026, 12, 1),
      createdAt: now,
      updatedAt: now,
    );
    final budgetStatus = BudgetCalculator.evaluate(budget, txs, now);
    final rules = [
      RecurringRuleEntity(
        id: 'r-1',
        name: 'Home EMI',
        type: RecurringRuleType.expectedExpense,
        amountMinor: 2000000,
        frequency: RecurrenceFrequency.monthly,
        startDate: DateTime(2026, 1, 5),
        nextDueDate: DateTime(2026, 12, 5),
        accountId: 'acc-1',
        categoryId: 'cat-food',
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final snapshot = GeminiAdvisorService.buildSnapshot(
      accounts: accounts,
      transactions: txs,
      budgetStatuses: [budgetStatus],
      categories: categories,
      recurringRules: rules,
      salarySchedules: const [],
      nowOverride: now,
    );

    expect(snapshot.monthIncomeMinor, 8000000);
    expect(snapshot.monthExpenseMinor, 150000);
    expect(snapshot.committedMonthlyBillsMinor, 2000000);
    expect(snapshot.activeBudgetCount, 1);
    expect(snapshot.compactPromptContext, contains('HDFC Bank'));
    expect(snapshot.compactPromptContext, contains('Monthly Food'));
    expect(snapshot.compactPromptContext, contains('Home EMI'));
  });

  test('parseResponsePayload extracts text and totalTokens from OpenRouter', () {
    final payload = jsonEncode({
      'choices': [
        {
          'message': {
            'role': 'assistant',
            'content': 'Allocate 50% needs, 30% wants, 20% savings.',
          },
        },
      ],
      'usage': {
        'total_tokens': 312,
      },
    });

    final parsed = GeminiAdvisorService.parseResponsePayload(payload);
    expect(parsed.$1, 'Allocate 50% needs, 30% wants, 20% savings.');
    expect(parsed.$2, 312);
  });

  test('parseResponsePayload throws GeminiAdvisorException on API error', () {
    final payload = jsonEncode({
      'error': {'message': 'API key not valid.'},
    });

    expect(
      () => GeminiAdvisorService.parseResponsePayload(payload, statusCode: 400),
      throwsA(
        isA<GeminiAdvisorException>().having(
          (e) => e.message,
          'message',
          'API key not valid.',
        ),
      ),
    );
  });

  test('buildQueryContext computes exact shop spend and yesterday budget data', () {
    final now = DateTime(2026, 12, 4, 10, 0);
    final yesterday = DateTime(2026, 12, 3, 18, 0);
    final accounts = [
      Account(
        id: 'acc-1',
        name: 'HDFC Bank',
        type: AccountType.bank,
        openingBalanceMinor: 500000,
        currencyCode: 'INR',
        colorValue: 0xFF2878F0,
        iconName: 'bank',
        createdAt: now,
        updatedAt: now,
      ),
    ];
    const categories = [
      CategoryEntity(
        id: 'cat-food',
        name: 'Food',
        type: 'expense',
        icon: 'restaurant',
        color: 0xFFFF6B6B,
      ),
    ];
    final txs = [
      TransactionRecord(
        id: 'tx-1',
        type: TransactionType.expense,
        accountId: 'acc-1',
        categoryId: 'cat-food',
        amountMinor: 25000,
        currencyCode: 'INR',
        locationText: 'Lulu Hypermarket',
        description: 'Groceries',
        transactionAt: yesterday,
        createdAt: now,
        updatedAt: now,
      ),
      TransactionRecord(
        id: 'tx-2',
        type: TransactionType.expense,
        accountId: 'acc-1',
        categoryId: 'cat-food',
        amountMinor: 15000,
        currencyCode: 'INR',
        locationText: 'Lulu Hypermarket',
        description: 'Snacks',
        transactionAt: DateTime(2026, 12, 1, 12, 0),
        createdAt: now,
        updatedAt: now,
      ),
    ];
    final dailyBudget = BudgetEntity(
      id: 'b-daily',
      name: 'Daily Limit',
      budgetType: BudgetType.daily,
      amountMinor: 50000,
      startDate: DateTime(2026, 12, 1),
      createdAt: now,
      updatedAt: now,
    );
    final statuses = [BudgetCalculator.evaluate(dailyBudget, txs, now)];

    final shopCtx = GeminiAdvisorService.buildQueryContext(
      question: 'what is the total money I spend on Lulu shop?',
      transactions: txs,
      categories: categories,
      accounts: accounts,
      budgetStatuses: statuses,
      nowOverride: now,
    );
    expect(shopCtx, contains('count=2'));
    expect(shopCtx, contains('400'));

    final yestCtx = GeminiAdvisorService.buildQueryContext(
      question: 'what was my last day budget?',
      transactions: txs,
      categories: categories,
      accounts: accounts,
      budgetStatuses: statuses,
      nowOverride: now,
    );
    expect(yestCtx, contains('Yesterday='));
    expect(yestCtx, contains('BUDGETS ON YESTERDAY'));
    expect(yestCtx, contains('Daily Limit:'));
  });

  test('buildSnapshot and buildQueryContext include labels, locations, and recent transactions', () {
    final now = DateTime(2026, 12, 4, 10, 0);
    final accounts = [
      Account(
        id: 'acc-1',
        name: 'HDFC Bank',
        type: AccountType.bank,
        openingBalanceMinor: 500000,
        currencyCode: 'INR',
        colorValue: 0xFF2878F0,
        iconName: 'bank',
        createdAt: now,
        updatedAt: now,
      ),
    ];
    const categories = [
      CategoryEntity(
        id: 'cat-food',
        name: 'Food',
        type: 'expense',
        icon: 'restaurant',
        color: 0xFFFF6B6B,
      ),
    ];
    final tags = [
      TagEntity(
        id: 'tag-office',
        name: 'Office',
        color: 0xFF2878F0,
        createdAt: now,
      ),
    ];
    const savedLocations = [
      SavedLocation(id: 'loc-1', name: 'Chai Point'),
    ];
    final txs = [
      TransactionRecord(
        id: 'tx-1',
        type: TransactionType.expense,
        accountId: 'acc-1',
        categoryId: 'cat-food',
        amountMinor: 12000,
        currencyCode: 'INR',
        locationText: 'Chai Point',
        description: 'Evening tea',
        transactionAt: now,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    final txTagIds = {
      'tx-1': ['tag-office'],
    };

    final snapshot = GeminiAdvisorService.buildSnapshot(
      accounts: accounts,
      transactions: txs,
      budgetStatuses: const [],
      categories: categories,
      recurringRules: const [],
      salarySchedules: const [],
      tags: tags,
      savedLocations: savedLocations,
      txTagIds: txTagIds,
      nowOverride: now,
    );

    expect(snapshot.compactPromptContext, contains('App Labels/Tags: #Office'));
    expect(snapshot.compactPromptContext, contains('Label/Tag Spend (All Time): #Office'));
    expect(snapshot.compactPromptContext, contains('Saved Locations: Chai Point'));
    expect(snapshot.compactPromptContext, contains('Location-Based Spend (All Time): Chai Point'));
    expect(snapshot.compactPromptContext, contains('Recent Transactions'));
    expect(snapshot.compactPromptContext, contains('#Office'));

    final tagCtx = GeminiAdvisorService.buildQueryContext(
      question: 'how much did I spend with Office?',
      transactions: txs,
      categories: categories,
      accounts: accounts,
      budgetStatuses: const [],
      tags: tags,
      savedLocations: savedLocations,
      txTagIds: txTagIds,
      nowOverride: now,
    );
    expect(tagCtx, contains('count=1'));
    expect(tagCtx, contains('#Office'));
    expect(tagCtx, contains('Chai Point'));
  });
}
