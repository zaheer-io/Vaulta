import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/database/app_database.dart';
import 'package:vaulta/data/repositories/goals_and_splits_repository.dart';

void main() {
  late AppDatabase db;
  late GoalsAndSplitsRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = GoalsAndSplitsRepository(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('SavingsGoal create, contribute, and delete records tombstone', () async {
    final goal = await repo.createOrUpdateGoal(
      name: 'Emergency Fund',
      targetMinor: 100000,
      savedMinor: 25000,
    );
    expect(goal.progress, closeTo(0.25, 0.001));

    await repo.contributeToGoal(goal.id, 25000);
    final updated = await repo.getGoals();
    expect(updated.single.savedMinor, 50000);
    expect(updated.single.progress, closeTo(0.5, 0.001));

    await repo.deleteGoal(goal.id);
    expect(await repo.getGoals(), isEmpty);

    final tombstoneRow = await (db.select(db.appSettings)
          ..where((s) => s.key.equals(GoalsAndSplitsRepository.deletedGoalsKey)))
        .getSingleOrNull();
    expect(tombstoneRow?.value, contains(goal.id));
  });

  test('SplitIou add, settle, and delete records tombstone', () async {
    final iou = await repo.addSplitIou(
      transactionId: 'tx-1',
      title: 'Dinner',
      totalMinor: 120000,
      owedMinor: 80000,
      counterparty: 'Aman',
    );
    expect(iou.isSettled, isFalse);

    await repo.setSplitSettled(iou.id, true);
    final list = await repo.getSplitIous();
    expect(list.single.isSettled, isTrue);

    await repo.deleteSplitIou(iou.id);
    expect(await repo.getSplitIous(), isEmpty);
  });
}
