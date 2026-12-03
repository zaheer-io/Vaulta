import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/services/portability_service.dart';
import 'package:vaulta/domain/entities/account.dart';
import 'package:vaulta/domain/entities/category.dart';
import 'package:vaulta/domain/entities/transaction_record.dart';

void main() {
  final now = DateTime(2026, 11, 25, 10, 30);

  test('exports Excel-compatible CSV with UTF-8 BOM and generates valid PDF bytes',
      () async {
    final acc = Account(
      id: 'acc_1',
      name: 'SBI',
      type: AccountType.bank,
      openingBalanceMinor: 100000,
      createdAt: now,
      updatedAt: now,
    );
    const cat = CategoryEntity(
      id: 'cat_exp_food',
      name: 'Food',
      type: 'expense',
      icon: 'restaurant',
      color: 0xFFF04475,
    );
    final tx = TransactionRecord(
      id: 't1',
      type: TransactionType.expense,
      amountMinor: 45000,
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_exp_food',
      description: 'Coffee',
      transactionAt: now,
      createdAt: now,
      updatedAt: now,
    );

    final csv = PortabilityService.exportTransactionsCsv(
      [tx],
      accountsById: {'acc_1': acc},
      categoriesById: {'cat_exp_food': cat},
    );
    expect(csv.startsWith('\uFEFFDate,Type,Amount'), isTrue);
    expect(csv.contains('"450.00"'), isTrue);
    expect(csv.contains('"Coffee"'), isTrue);

    final pdfBytes = await PortabilityService.buildPdfReport(
      title: 'Nov 2026',
      transactions: [tx],
    );
    expect(pdfBytes.length, greaterThan(100));
    expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
  });

  test('parseAndValidateCsv detects invalid rows and duplicates', () {
    final existing = TransactionRecord(
      id: 't1',
      type: TransactionType.expense,
      amountMinor: 45000,
      currencyCode: 'INR',
      accountId: 'acc_1',
      categoryId: 'cat_exp_food',
      description: 'Coffee',
      transactionAt: DateTime(2026, 11, 25),
      createdAt: now,
      updatedAt: now,
    );

    const csv = '''Date,Type,Amount,Description
2026-11-25,expense,450.00,Coffee
bad-date,expense,100.00,Broken Date
2026-11-26,expense,-50,Negative
2026-11-26,income,75000.00,Salary''';

    final preview = PortabilityService.parseAndValidateCsv(
      csv,
      existingTransactions: [existing],
    );
    expect(preview.validRows.length, 2);
    expect(preview.validRows.first.isLikelyDuplicate, isTrue);
    expect(preview.validRows.last.isLikelyDuplicate, isFalse);
    expect(preview.errors.length, 2);
    expect(preview.errors.first.rowNumber, 3);
    expect(preview.errors.last.rowNumber, 4);
  });
}

