import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/database/app_database.dart';

void main() {
  test('AndroidManifest declares INTERNET permission for optional cloud sync and Vaulta label',
      () {
    final manifest =
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest.contains('android.permission.INTERNET'), isTrue);
    expect(manifest.contains('android:label="Vaulta"'), isTrue);
  });

  test('SQLite query planner uses idx_transactions_at and idx_transactions_account',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final planByDate = await db
        .customSelect(
          'EXPLAIN QUERY PLAN SELECT * FROM transactions WHERE transaction_at > 0 ORDER BY transaction_at DESC',
        )
        .get();
    final dateDetails =
        planByDate.map((r) => r.data['detail'].toString()).join(' ');
    expect(dateDetails.contains('idx_transactions_at'), isTrue);

    final planByAccount = await db
        .customSelect(
          "EXPLAIN QUERY PLAN SELECT * FROM transactions WHERE account_id = 'acc_1'",
        )
        .get();
    final accDetails =
        planByAccount.map((r) => r.data['detail'].toString()).join(' ');
    expect(accDetails.contains('idx_transactions_account'), isTrue);
  });
}

