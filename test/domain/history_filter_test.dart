import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/domain/entities/tag.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';
import 'package:vaulta/domain/usecases/history_filter.dart';

void main() {
  final now = DateTime(2026, 11, 26, 10, 0);
  final tagOffice = TagEntity(
    id: 'tag_office',
    name: 'Office',
    color: 0xFF2878F0,
    createdAt: now,
  );

  final txs = [
    TransactionRecord(
      id: 't1',
      type: TransactionType.expense,
      amountMinor: 45000,
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_exp_food',
      description: 'Blue Tokai Coffee',
      notes: 'Client meeting',
      transactionAt: DateTime(2026, 11, 20, 11, 0),
      createdAt: now,
      updatedAt: now,
    ),
    TransactionRecord(
      id: 't2',
      type: TransactionType.income,
      amountMinor: 500000,
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_inc_salary',
      description: 'Bonus',
      transactionAt: DateTime(2026, 11, 20, 16, 0),
      createdAt: now,
      updatedAt: now,
    ),
    TransactionRecord(
      id: 't3',
      type: TransactionType.transfer,
      amountMinor: 100000,
      currencyCode: 'INR',
      accountId: 'acc_1',
      destinationAccountId: 'acc_2',
      description: 'ATM',
      transactionAt: DateTime(2026, 11, 21, 9, 0),
      createdAt: now,
      updatedAt: now,
    ),
  ];

  final txTags = {
    't1': [tagOffice],
  };

  group('HistoryFilterEngine', () {
    test('searches across description, notes, and tag names offline', () {
      expect(
        HistoryFilterEngine.apply(
          txs,
          const HistoryFilterCriteria(query: 'tokai'),
          transactionTags: txTags,
        ).map((e) => e.id),
        ['t1'],
      );
      expect(
        HistoryFilterEngine.apply(
          txs,
          const HistoryFilterCriteria(query: 'client'),
          transactionTags: txTags,
        ).map((e) => e.id),
        ['t1'],
      );
      expect(
        HistoryFilterEngine.apply(
          txs,
          const HistoryFilterCriteria(query: 'office'),
          transactionTags: txTags,
        ).map((e) => e.id),
        ['t1'],
      );
    });

    test('filters by type, tag, and sorts by amount', () {
      final result = HistoryFilterEngine.apply(
        txs,
        const HistoryFilterCriteria(
          sortOrder: TransactionSortOrder.amountHighToLow,
        ),
        transactionTags: txTags,
      );
      expect(result.map((e) => e.id), ['t2', 't3', 't1']);

      final tagged = HistoryFilterEngine.apply(
        txs,
        const HistoryFilterCriteria(tagId: 'tag_office'),
        transactionTags: txTags,
      );
      expect(tagged.map((e) => e.id), ['t1']);
    });

    test('groupByDay and buildCalendarMonth exclude transfers from cashflow totals',
        () {
      final groups = HistoryFilterEngine.groupByDay(txs);
      expect(groups.length, 2);
      // Nov 21 only has transfer -> 0 income, 0 expense
      expect(groups.first.day, DateTime(2026, 11, 21));
      expect(groups.first.incomeMinor, 0);
      expect(groups.first.expenseMinor, 0);

      // Nov 20 has 500000 income, 45000 expense
      expect(groups.last.incomeMinor, 500000);
      expect(groups.last.expenseMinor, 45000);

      final cal =
          HistoryFilterEngine.buildCalendarMonth(txs, DateTime(2026, 11));
      expect(cal[20]?.incomeMinor, 500000);
      expect(cal[20]?.expenseMinor, 45000);
      expect(cal[21]?.count, 1);
      expect(cal[21]?.expenseMinor, 0);
    });
  });
}

