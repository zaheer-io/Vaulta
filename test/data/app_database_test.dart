import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/core/constants/default_categories.dart';
import 'package:vaulta/data/database/app_database.dart';

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  test('initializes schema v1 and seeds default income/expense categories', () async {
    expect(db.schemaVersion, 1);

    final seeded = await db.select(db.categories).get();
    expect(seeded.length, defaultCategories.length);
    expect(seeded.any((c) => c.name == 'Salary' && c.type == 'income'), isTrue);
    expect(
      seeded.any((c) => c.name == 'Food & Dining' && c.type == 'expense'),
      isTrue,
    );
  });

  test('enforces foreign key constraints on transactions', () async {
    final now = DateTime(2026, 11, 25);
    expect(
      () => db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              id: 'tx_orphan',
              type: 'expense',
              amountMinor: 1000,
              accountId: 'non_existent_account',
              transactionAt: now,
              createdAt: now,
              updatedAt: now,
            ),
          ),
      throwsA(isA<SqliteException>()),
    );
  });
}

