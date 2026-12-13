import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/database/app_database.dart';
import 'package:vaulta/data/repositories/net_worth_repository.dart';
import 'package:vaulta/domain/entities/asset_liability.dart';

void main() {
  late AppDatabase db;
  late NetWorthRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = NetWorthRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('NetWorthRepository create, update, and delete records tombstone',
      () async {
    final fd = await repo.saveItem(
      name: 'SBI FD',
      kind: AssetLiabilityKind.asset,
      category: AssetLiabilityCategory.fd,
      currentValueMinor: 5000000, // ₹50,000
      interestRateBps: 710,
    );
    final loan = await repo.saveItem(
      name: 'Bike Loan',
      kind: AssetLiabilityKind.liability,
      category: AssetLiabilityCategory.loan,
      currentValueMinor: 1500000, // ₹15,000
    );

    final updatedFd = await repo.saveItem(
      existingId: fd.id,
      name: 'SBI FD',
      kind: AssetLiabilityKind.asset,
      category: AssetLiabilityCategory.fd,
      currentValueMinor: 5200000,
      interestRateBps: 710,
    );
    expect(updatedFd.currentValueMinor, 5200000);

    final items = await repo.getItems();
    expect(items.length, 2);

    await repo.deleteItem(loan.id);
    final afterDelete = await repo.getItems();
    expect(afterDelete.length, 1);
    expect(afterDelete.first.id, fd.id);
  });
}
