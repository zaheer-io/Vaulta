import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/balance_calculator.dart';

class CsvImportRowError {
  const CsvImportRowError({required this.rowNumber, required this.reason});

  final int rowNumber;
  final String reason;
}

class CsvParsedRow {
  const CsvParsedRow({
    required this.date,
    required this.type,
    required this.amountMinor,
    required this.description,
    required this.isLikelyDuplicate,
  });

  final DateTime date;
  final TransactionType type;
  final int amountMinor;
  final String description;
  final bool isLikelyDuplicate;
}

class CsvImportPreview {
  const CsvImportPreview({required this.validRows, required this.errors});

  final List<CsvParsedRow> validRows;
  final List<CsvImportRowError> errors;
}

/// CSV export/import (Excel-compatible UTF-8 BOM) and PDF report generator.
class PortabilityService {
  const PortabilityService._();

  static const sampleCsvTemplate =
      'Date,Type,Amount,Description\n2026-11-25,expense,450.00,Coffee\n2026-11-01,income,75000.00,Salary\n';

  static String exportTransactionsCsv(
    Iterable<TransactionRecord> transactions, {
    required Map<String, Account> accountsById,
    required Map<String, CategoryEntity> categoriesById,
  }) {
    final buf = StringBuffer('\uFEFF'); // UTF-8 BOM for Excel compatibility
    buf.writeln('Date,Type,Amount,Currency,Account,Category,Description,Notes');
    for (final tx in transactions) {
      if (tx.isDeleted) continue;
      final dateStr = DateFormat('yyyy-MM-dd HH:mm').format(tx.transactionAt);
      final amountStr = (tx.amountMinor / 100).toStringAsFixed(2);
      final accName = accountsById[tx.accountId]?.name ?? tx.accountId;
      final catName =
          tx.categoryId != null ? (categoriesById[tx.categoryId]?.name ?? '') : '';
      buf.writeln(
        [
          _csvCell(dateStr),
          _csvCell(tx.type.name),
          _csvCell(amountStr),
          _csvCell(tx.currencyCode),
          _csvCell(accName),
          _csvCell(catName),
          _csvCell(tx.description ?? ''),
          _csvCell(tx.notes ?? ''),
        ].join(','),
      );
    }
    return buf.toString();
  }

  /// Parses & validates CSV rows without writing anything to the database.
  static CsvImportPreview parseAndValidateCsv(
    String csvContent, {
    required Iterable<TransactionRecord> existingTransactions,
  }) {
    final lines = csvContent
        .replaceFirst('\uFEFF', '')
        .split(RegExp(r'\r?\n'))
        .where((l) => l.trim().isNotEmpty)
        .toList();

    if (lines.length <= 1) {
      return const CsvImportPreview(
        validRows: [],
        errors: [CsvImportRowError(rowNumber: 1, reason: 'CSV has no data rows')],
      );
    }

    final validRows = <CsvParsedRow>[];
    final errors = <CsvImportRowError>[];

    for (var i = 1; i < lines.length; i++) {
      final cols = _splitCsvLine(lines[i]);
      final rowNum = i + 1;
      if (cols.length < 3) {
        errors.add(
          CsvImportRowError(
            rowNumber: rowNum,
            reason: 'Expected at least 3 columns (Date, Type, Amount)',
          ),
        );
        continue;
      }

      DateTime? date;
      try {
        date = DateTime.parse(cols[0].trim());
      } catch (_) {
        errors.add(
          CsvImportRowError(rowNumber: rowNum, reason: 'Invalid date: ${cols[0]}'),
        );
        continue;
      }

      final typeRaw = cols[1].trim().toLowerCase();
      TransactionType? type;
      if (typeRaw == 'income') {
        type = TransactionType.income;
      } else if (typeRaw == 'expense') {
        type = TransactionType.expense;
      } else {
        errors.add(
          CsvImportRowError(
            rowNumber: rowNum,
            reason: 'Unsupported type "$typeRaw" (use income or expense)',
          ),
        );
        continue;
      }

      int amountMinor;
      try {
        amountMinor = Money.parseToMinor(cols[2].trim());
        if (amountMinor <= 0) throw const FormatException();
      } catch (_) {
        errors.add(
          CsvImportRowError(
            rowNumber: rowNum,
            reason: 'Amount must be > 0: ${cols[2]}',
          ),
        );
        continue;
      }

      final desc = cols.length > 3 ? cols[3].trim() : '';
      final isDup = existingTransactions.any(
        (t) =>
            !t.isDeleted &&
            t.type == type &&
            t.amountMinor == amountMinor &&
            t.transactionAt.year == date!.year &&
            t.transactionAt.month == date.month &&
            t.transactionAt.day == date.day,
      );

      validRows.add(
        CsvParsedRow(
          date: date,
          type: type,
          amountMinor: amountMinor,
          description: desc,
          isLikelyDuplicate: isDup,
        ),
      );
    }

    return CsvImportPreview(validRows: validRows, errors: errors);
  }

  /// Generates a styled, multi-page offline PDF financial report covering
  /// KPI summary cards, wallets, category breakdown, budgets, recurring
  /// schedules, and the full paginated transaction ledger.
  static Future<Uint8List> buildPdfReport({
    required String title,
    required Iterable<TransactionRecord> transactions,
    Iterable<Account> accounts = const [],
    Map<String, CategoryEntity> categoriesById = const {},
    Iterable<BudgetEntity> budgets = const [],
    Iterable<RecurringRuleEntity> recurringRules = const [],
    Iterable<SalaryScheduleEntity> salarySchedules = const [],
  }) async {
    final doc = pw.Document();
    final txList = transactions.where((t) => !t.isDeleted).toList()
      ..sort((a, b) => b.transactionAt.compareTo(a.transactionAt));
    final accountList = accounts.toList();
    final accountsById = {for (final a in accountList) a.id: a};
    final budgetList = budgets.toList();
    final ruleList = recurringRules.toList();
    final salaryList = salarySchedules.toList();

    final cashflow = BalanceCalculator.computeCashflow(txList);
    final accountBalances = <String, int>{
      for (final a in accountList)
        a.id: BalanceCalculator.computeAccountBalance(a, txList)
            .currentBalanceMinor,
    };
    final totalWalletBalanceMinor = accountList
        .where((a) => !a.isArchived && a.includeInTotal)
        .fold<int>(0, (sum, a) => sum + (accountBalances[a.id] ?? 0));

    // Category spending breakdown (expenses only)
    final catTotals = <String, int>{};
    final catCounts = <String, int>{};
    for (final tx in txList) {
      if (tx.type != TransactionType.expense) continue;
      final catKey = tx.categoryId ?? '_uncategorized';
      catTotals[catKey] = (catTotals[catKey] ?? 0) + tx.amountMinor;
      catCounts[catKey] = (catCounts[catKey] ?? 0) + 1;
    }
    final sortedCategories = catTotals.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    const brandBlue = PdfColor.fromInt(0xFF2878F0);
    const darkNavy = PdfColor.fromInt(0xFF0F172A);
    const slateMuted = PdfColor.fromInt(0xFF64748B);
    const borderGray = PdfColor.fromInt(0xFFE2E8F0);
    const surfaceSoft = PdfColor.fromInt(0xFFF8FAFC);
    const incomeGreen = PdfColor.fromInt(0xFF10B981);
    const incomeSoft = PdfColor.fromInt(0xFFECFDF5);
    const expenseRed = PdfColor.fromInt(0xFFEF4444);
    const expenseSoft = PdfColor.fromInt(0xFFFEF2F2);
    const blueSoft = PdfColor.fromInt(0xFFEFF6FF);

    final generatedLabel = DateFormat(
      'dd MMM yyyy, hh:mm a',
    ).format(DateTime.now());

    pw.Widget sectionHeading(String text) {
      return pw.Padding(
        padding: const pw.EdgeInsets.only(top: 16, bottom: 8),
        child: pw.Row(
          children: [
            pw.Container(
              width: 4,
              height: 14,
              decoration: const pw.BoxDecoration(
                color: brandBlue,
                borderRadius: pw.BorderRadius.all(pw.Radius.circular(2)),
              ),
            ),
            pw.SizedBox(width: 8),
            pw.Text(
              text,
              style: pw.TextStyle(
                fontSize: 13,
                fontWeight: pw.FontWeight.bold,
                color: darkNavy,
              ),
            ),
          ],
        ),
      );
    }

    pw.Widget kpiCard({
      required String label,
      required String value,
      required PdfColor bg,
      required PdfColor accent,
    }) {
      return pw.Expanded(
        child: pw.Container(
          padding: const pw.EdgeInsets.all(10),
          decoration: pw.BoxDecoration(
            color: bg,
            borderRadius: const pw.BorderRadius.all(pw.Radius.circular(8)),
            border: pw.Border.all(color: borderGray, width: 0.6),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                label,
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: pw.FontWeight.bold,
                  color: slateMuted,
                ),
              ),
              pw.SizedBox(height: 4),
              pw.Text(
                value,
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                  color: accent,
                ),
              ),
            ],
          ),
        ),
      );
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 32),
        footer: (ctx) => pw.Container(
          padding: const pw.EdgeInsets.only(top: 8),
          decoration: const pw.BoxDecoration(
            border: pw.Border(
              top: pw.BorderSide(color: borderGray, width: 0.6),
            ),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(
                'Vaulta Offline-First Personal Finance',
                style: const pw.TextStyle(fontSize: 8.5, color: slateMuted),
              ),
              pw.Text(
                'Page ${ctx.pageNumber} of ${ctx.pagesCount}',
                style: const pw.TextStyle(fontSize: 8.5, color: slateMuted),
              ),
            ],
          ),
        ),
        build: (ctx) => [
          // Branded Header Banner
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(16),
            decoration: const pw.BoxDecoration(
              color: darkNavy,
              borderRadius: pw.BorderRadius.all(pw.Radius.circular(10)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              crossAxisAlignment: pw.CrossAxisAlignment.center,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'VAULTA FINANCIAL REPORT',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: brandBlue,
                        letterSpacing: 1.2,
                      ),
                    ),
                    pw.SizedBox(height: 4),
                    pw.Text(
                      title,
                      style: pw.TextStyle(
                        fontSize: 18,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.white,
                      ),
                    ),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.end,
                  children: [
                    pw.Text(
                      'Generated',
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: PdfColors.grey400,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      generatedLabel,
                      style: pw.TextStyle(
                        fontSize: 9.5,
                        fontWeight: pw.FontWeight.bold,
                        color: PdfColors.white,
                      ),
                    ),
                    pw.SizedBox(height: 2),
                    pw.Text(
                      '${txList.length} transactions | ${accountList.length} wallets',
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: PdfColors.grey400,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 12),

          // Executive KPI Cards
          pw.Row(
            children: [
              kpiCard(
                label: 'TOTAL INCOME',
                value: Money.format(cashflow.totalIncomeMinor, symbol: 'INR '),
                bg: incomeSoft,
                accent: incomeGreen,
              ),
              pw.SizedBox(width: 8),
              kpiCard(
                label: 'TOTAL EXPENSE',
                value: Money.format(cashflow.totalExpenseMinor, symbol: 'INR '),
                bg: expenseSoft,
                accent: expenseRed,
              ),
              pw.SizedBox(width: 8),
              kpiCard(
                label: 'NET CASH FLOW',
                value: Money.format(cashflow.netSavingsMinor, symbol: 'INR '),
                bg: blueSoft,
                accent: brandBlue,
              ),
              if (accountList.isNotEmpty) ...[
                pw.SizedBox(width: 8),
                kpiCard(
                  label: 'WALLET BALANCE',
                  value: Money.format(totalWalletBalanceMinor, symbol: 'INR '),
                  bg: surfaceSoft,
                  accent: darkNavy,
                ),
              ],
            ],
          ),

          // Wallets & Accounts Section
          if (accountList.isNotEmpty) ...[
            sectionHeading('Wallets & Accounts'),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: darkNavy),
              cellStyle: const pw.TextStyle(fontSize: 9, color: darkNavy),
              oddRowDecoration: const pw.BoxDecoration(color: surfaceSoft),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              headers: ['Wallet Name', 'Type', 'Opening', 'Current Balance', 'Status'],
              data: [
                for (final acc in accountList)
                  [
                    acc.name,
                    acc.type.name,
                    Money.format(acc.openingBalanceMinor, symbol: 'INR '),
                    Money.format(accountBalances[acc.id] ?? 0, symbol: 'INR '),
                    acc.isArchived ? 'Archived' : 'Active',
                  ],
              ],
            ),
          ],

          // Category Spending Breakdown
          if (sortedCategories.isNotEmpty) ...[
            sectionHeading('Spending by Category'),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: darkNavy),
              cellStyle: const pw.TextStyle(fontSize: 9, color: darkNavy),
              oddRowDecoration: const pw.BoxDecoration(color: surfaceSoft),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              headers: ['Category', 'Transactions', 'Total Spent', 'Share'],
              data: [
                for (final entry in sortedCategories.take(12))
                  [
                    categoriesById[entry.key]?.name ?? 'Uncategorized',
                    '${catCounts[entry.key] ?? 0}',
                    Money.format(entry.value, symbol: 'INR '),
                    cashflow.totalExpenseMinor > 0
                        ? '${((entry.value / cashflow.totalExpenseMinor) * 100).toStringAsFixed(1)}%'
                        : '0.0%',
                  ],
              ],
            ),
          ],

          // Budgets Overview
          if (budgetList.isNotEmpty) ...[
            sectionHeading('Budgets Overview'),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: darkNavy),
              cellStyle: const pw.TextStyle(fontSize: 9, color: darkNavy),
              oddRowDecoration: const pw.BoxDecoration(color: surfaceSoft),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              headers: ['Budget Name', 'Type', 'Limit', 'Start Date', 'Status'],
              data: [
                for (final b in budgetList)
                  [
                    b.name,
                    b.budgetType.name,
                    Money.format(b.amountMinor, symbol: 'INR '),
                    DateFormat('dd MMM yyyy').format(b.startDate),
                    b.isActive ? 'Active' : 'Inactive',
                  ],
              ],
            ),
          ],

          // Recurring & Salary Schedules
          if (ruleList.isNotEmpty || salaryList.isNotEmpty) ...[
            sectionHeading('Recurring Schedules & Subscriptions'),
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 9,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: darkNavy),
              cellStyle: const pw.TextStyle(fontSize: 9, color: darkNavy),
              oddRowDecoration: const pw.BoxDecoration(color: surfaceSoft),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              headers: ['Schedule Name', 'Kind', 'Amount', 'Frequency', 'Next Due'],
              data: [
                for (final s in salaryList)
                  [
                    s.name,
                    'Salary',
                    Money.format(s.expectedAmountMinor, symbol: 'INR '),
                    s.frequency.name,
                    DateFormat('dd MMM yyyy').format(s.nextDueDate),
                  ],
                for (final r in ruleList)
                  [
                    r.name,
                    r.type.name,
                    Money.format(r.amountMinor, symbol: 'INR '),
                    r.intervalValue > 1
                        ? 'Every ${r.intervalValue} ${r.frequency.name}'
                        : r.frequency.name,
                    DateFormat('dd MMM yyyy').format(r.nextDueDate),
                  ],
              ],
            ),
          ],

          // Full Paginated Transaction Ledger
          sectionHeading('Transaction Ledger (${txList.length})'),
          if (txList.isEmpty)
            pw.Text(
              'No transactions recorded for this report.',
              style: const pw.TextStyle(fontSize: 10, color: slateMuted),
            )
          else
            pw.TableHelper.fromTextArray(
              headerStyle: pw.TextStyle(
                fontSize: 8.5,
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.white,
              ),
              headerDecoration: const pw.BoxDecoration(color: brandBlue),
              cellStyle: const pw.TextStyle(fontSize: 8.5, color: darkNavy),
              oddRowDecoration: const pw.BoxDecoration(color: surfaceSoft),
              cellPadding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 5,
              ),
              headers: [
                'Date',
                'Type',
                'Wallet',
                'Category',
                'Description',
                'Amount',
              ],
              data: [
                for (final tx in txList)
                  [
                    DateFormat('dd MMM yy').format(tx.transactionAt),
                    tx.type.name,
                    accountsById[tx.accountId]?.name ?? '-',
                    tx.categoryId != null
                        ? (categoriesById[tx.categoryId]?.name ?? '-')
                        : '-',
                    tx.description ?? '-',
                    Money.format(tx.amountMinor, symbol: 'INR '),
                  ],
              ],
            ),
        ],
      ),
    );
    return doc.save();
  }

  static String _csvCell(String value) {
    final escaped = value.replaceAll('"', '""');
    return '"$escaped"';
  }

  static List<String> _splitCsvLine(String line) {
    final result = <String>[];
    final current = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < line.length; i++) {
      final ch = line[i];
      if (ch == '"') {
        if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
          current.write('"');
          i++;
        } else {
          inQuotes = !inQuotes;
        }
      } else if (ch == ',' && !inQuotes) {
        result.add(current.toString());
        current.clear();
      } else {
        current.write(ch);
      }
    }
    result.add(current.toString());
    return result;
  }
}
