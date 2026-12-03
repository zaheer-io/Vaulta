import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/budget_calculator.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_popup_menu.dart';
import '../widgets/vaulta_toast.dart';
import 'add_budget_screen.dart';

class BudgetsScreen extends ConsumerStatefulWidget {
  const BudgetsScreen({super.key});

  @override
  ConsumerState<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends ConsumerState<BudgetsScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() async {
      await ref
          .read(budgetRepositoryProvider)
          .archiveExpiredCustomBudgets(DateTime.now());
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final budgetsAsync = ref.watch(budgetsStreamProvider);
    final statuses = ref.watch(budgetStatusesProvider);
    final hideBalances = ref.watch(privacyHideBalancesProvider);
    final accounts = ref.watch(accountsStreamProvider).value ?? const <Account>[];
    final tags = ref.watch(tagsStreamProvider).value ?? const <TagEntity>[];
    final txs =
        ref.watch(transactionsStreamProvider).value ?? const <TransactionRecord>[];
    final activeBills = (ref.watch(recurringRulesStreamProvider).value ??
            const <RecurringRuleEntity>[])
        .where(
          (r) =>
              r.status == RecurringStatus.active &&
              r.type == RecurringRuleType.expectedExpense,
        )
        .toList();
    final committedMonthlyMinor = activeBills.fold<int>(0, (sum, r) {
      switch (r.frequency) {
        case RecurrenceFrequency.daily:
          return sum + (r.amountMinor * 30 ~/ r.intervalValue);
        case RecurrenceFrequency.weekly:
          return sum + (r.amountMinor * 4 ~/ r.intervalValue);
        case RecurrenceFrequency.biWeekly:
          return sum + (r.amountMinor * 2 ~/ r.intervalValue);
        case RecurrenceFrequency.monthly:
          return sum + (r.amountMinor ~/ r.intervalValue);
        case RecurrenceFrequency.biMonthly:
          return sum + (r.amountMinor ~/ 2);
        case RecurrenceFrequency.quarterly:
          return sum + (r.amountMinor ~/ 3);
        case RecurrenceFrequency.halfYearly:
          return sum + (r.amountMinor ~/ 6);
        case RecurrenceFrequency.yearly:
          return sum + (r.amountMinor ~/ 12);
        case RecurrenceFrequency.customDays:
          final days = r.intervalValue < 1 ? 1 : r.intervalValue;
          return sum + (r.amountMinor * 30 ~/ days);
      }
    });

    final accountNames = {for (final a in accounts) a.id: a.name};
    final tagNames = {for (final t in tags) t.id: t.name};

    return budgetsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Error loading budgets: $e')),
      data: (allBudgets) {
        final inactive = allBudgets.where((b) => !b.isActive).toList();
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Budgets',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                ),
                if (allBudgets.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => _openZeroBasedSplit(context, txs),
                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                    label: const Text('50/30/20'),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            if (statuses.isEmpty && inactive.isEmpty)
              GlassCard(
                elevated: true,
                padding: const EdgeInsets.all(22),
                child: Column(
                  children: [
                    Icon(
                      Icons.pie_chart_rounded,
                      size: 40,
                      color: colors.primaryAccent,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No budgets configured yet',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Create a monthly spending cap, trip/event budget, or category limit with daily safe-to-spend tracking.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _openAddBudgetSheet(context),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Create Budget'),
                    ),
                  ],
                ),
              )
            else ...[
              if (statuses.isNotEmpty) ...[
                _DailySafeToSpendPill(
                  statuses: statuses,
                  hideBalances: hideBalances,
                ),
                const SizedBox(height: 12),
                _BudgetOverviewBanner(
                  statuses: statuses,
                  hideBalances: hideBalances,
                ),
                if (activeBills.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: colors.transfer.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.autorenew_rounded,
                            size: 18,
                            color: colors.transfer,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Committed Bills & Subscriptions (${activeBills.length})',
                                style: Theme.of(context)
                                    .textTheme
                                    .labelLarge
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                              Text(
                                'Paid or auto-debited bills count automatically toward matching budgets.',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: colors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          hideBalances
                              ? Money.masked()
                              : Money.format(
                                  committedMonthlyMinor,
                                  trimTrailingZeroDecimals: true,
                                ),
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    color: colors.transfer,
                                  ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
              ],
              for (final status in statuses) ...[
                _BudgetCard(
                  status: status,
                  hideBalances: hideBalances,
                  accountNames: accountNames,
                  tagNames: tagNames,
                  onToggleActive: () => ref
                      .read(budgetRepositoryProvider)
                      .setBudgetActive(status.budget.id, false),
                  onDelete: () => ref
                      .read(budgetRepositoryProvider)
                      .deleteBudget(status.budget.id),
                ),
                const SizedBox(height: 12),
              ],
              Center(
                child: OutlinedButton.icon(
                  onPressed: () => _openAddBudgetSheet(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Create Another Budget'),
                ),
              ),
              const SizedBox(height: 8),
              if (inactive.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  'Paused & Archived (${inactive.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                for (final b in inactive) ...[
                  GlassCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                b.name,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Text(
                                b.budgetType == BudgetType.custom &&
                                        b.endDate != null &&
                                        b.endDate!.isBefore(DateTime.now())
                                    ? '${Money.format(b.amountMinor)} • Ended'
                                    : Money.format(b.amountMinor),
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () => ref
                              .read(budgetRepositoryProvider)
                              .setBudgetActive(b.id, true),
                          child: const Text('Resume'),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          ],
        );
      },
    );
  }

  Future<void> _openAddBudgetSheet(BuildContext context) async {
    await Navigator.of(context).push(
      VaultaPageRoute(builder: (_) => const AddBudgetScreen()),
    );
  }

  Future<void> _openZeroBasedSplit(
    BuildContext context,
    List<TransactionRecord> txs,
  ) async {
    final now = DateTime.now();
    final monthStart = VaultaDateUtils.startOfMonth(now);
    final monthEnd = VaultaDateUtils.endOfMonth(now);
    var monthlyIncome = 0;
    for (final tx in txs) {
      if (tx.isDeleted || tx.type != TransactionType.income) continue;
      if (tx.transactionAt.isBefore(monthStart) ||
          tx.transactionAt.isAfter(monthEnd)) {
        continue;
      }
      monthlyIncome += tx.amountMinor;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _ZeroBasedSplitSheet(initialIncomeMinor: monthlyIncome),
    );
  }
}

class _DailySafeToSpendPill extends StatelessWidget {
  const _DailySafeToSpendPill({
    required this.statuses,
    required this.hideBalances,
  });

  final List<BudgetPeriodStatus> statuses;
  final bool hideBalances;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final now = DateTime.now();
    final primary = statuses
            .where((s) => s.budget.budgetType == BudgetType.monthlyOverall)
            .firstOrNull ??
        statuses.first;

    final safeToday = primary.safeToSpendPerDay(now);
    final tomorrowSafe = primary.adjustedTomorrowPerDay(now);
    final spentToday = primary.todaySpentMinor;
    final overToday = spentToday > safeToday && safeToday > 0;

    return GlassCard(
      elevated: true,
      borderRadius: VaultaRadii.pill,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: (overToday ? colors.warning : colors.income)
                  .withValues(alpha: 0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.today_rounded,
              color: overToday ? colors.warning : colors.income,
              size: 18,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Safe to Spend Today (${primary.budget.name})',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  hideBalances
                      ? Money.masked()
                      : '${Money.format(safeToday, trimTrailingZeroDecimals: true)} / day',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: safeToday > 0 ? colors.income : colors.danger,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'Today: ${hideBalances ? Money.masked() : Money.format(spentToday, trimTrailingZeroDecimals: true)}',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              if (tomorrowSafe > 0)
                Text(
                  'Tomorrow: ${hideBalances ? Money.masked() : Money.format(tomorrowSafe, trimTrailingZeroDecimals: true)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: overToday ? colors.warning : colors.textSecondary,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ZeroBasedSplitSheet extends ConsumerStatefulWidget {
  const _ZeroBasedSplitSheet({required this.initialIncomeMinor});

  final int initialIncomeMinor;

  @override
  ConsumerState<_ZeroBasedSplitSheet> createState() =>
      _ZeroBasedSplitSheetState();
}

class _ZeroBasedSplitSheetState extends ConsumerState<_ZeroBasedSplitSheet> {
  late final TextEditingController _incomeCtrl;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _incomeCtrl = TextEditingController(
      text: widget.initialIncomeMinor > 0
          ? (widget.initialIncomeMinor / 100).toStringAsFixed(0)
          : '',
    );
  }

  @override
  void dispose() {
    _incomeCtrl.dispose();
    super.dispose();
  }

  int get _parsedIncomeMinor {
    try {
      return Money.parseToMinor(_incomeCtrl.text.trim());
    } catch (_) {
      return 0;
    }
  }

  Future<void> _createSplit() async {
    final incomeMinor = _parsedIncomeMinor;
    if (incomeMinor <= 0) {
      VaultaToast.warning(context, 'Enter your monthly income to split');
      return;
    }
    setState(() => _creating = true);
    try {
      final repo = ref.read(budgetRepositoryProvider);
      final now = DateTime.now();
      final needsMinor = (incomeMinor * 0.50).round();
      final wantsMinor = (incomeMinor * 0.30).round();
      final savingsMinor = incomeMinor - needsMinor - wantsMinor;

      await repo.createBudget(
        name: 'Needs (50%)',
        budgetType: BudgetType.monthlyOverall,
        amountMinor: needsMinor,
        startDate: now,
        recurrenceRule:
            const BudgetScopeConfig(zeroBasedBucket: 'needs').encode(),
      );
      await repo.createBudget(
        name: 'Wants (30%)',
        budgetType: BudgetType.monthlyOverall,
        amountMinor: wantsMinor,
        startDate: now,
        recurrenceRule:
            const BudgetScopeConfig(zeroBasedBucket: 'wants').encode(),
      );
      await repo.createBudget(
        name: 'Savings (20%)',
        budgetType: BudgetType.monthlyOverall,
        amountMinor: savingsMinor,
        startDate: now,
        recurrenceRule:
            const BudgetScopeConfig(zeroBasedBucket: 'savings').encode(),
      );
      if (ref.read(budgetAlertsProvider)) {
        await ref.read(notificationServiceProvider).requestPermission();
      }
      if (mounted) {
        Navigator.pop(context);
        VaultaToast.success(context, 'Created 50/30/20 zero-based budgets');
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final incomeMinor = _parsedIncomeMinor;
    final needsMinor = (incomeMinor * 0.50).round();
    final wantsMinor = (incomeMinor * 0.30).round();
    final savingsMinor = incomeMinor - needsMinor - wantsMinor;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        14,
        0,
        14,
        MediaQuery.viewInsetsOf(context).bottom + 18,
      ),
      child: GlassCard(
        elevated: true,
        borderRadius: VaultaRadii.sheet,
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 14),
                decoration: BoxDecoration(
                  color: colors.textSecondary.withValues(alpha: 0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Text(
              '50/30/20 Zero-Based Split',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            Text(
              'Automatically allocate your monthly income into Needs, Wants, and Savings.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _incomeCtrl,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: 'Monthly Income (INR)',
                hintText: 'e.g. 50000',
                prefixText: '₹ ',
                prefixIcon: const Icon(Icons.currency_rupee_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(VaultaRadii.input),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _SplitPreviewTile(
                    label: 'Needs 50%',
                    value: Money.format(
                      needsMinor,
                      trimTrailingZeroDecimals: true,
                    ),
                    color: colors.primaryAccent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SplitPreviewTile(
                    label: 'Wants 30%',
                    value: Money.format(
                      wantsMinor,
                      trimTrailingZeroDecimals: true,
                    ),
                    color: colors.warning,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SplitPreviewTile(
                    label: 'Savings 20%',
                    value: Money.format(
                      savingsMinor,
                      trimTrailingZeroDecimals: true,
                    ),
                    color: colors.income,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: colors.primaryAccent,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                ),
              ),
              onPressed: _creating ? null : _createSplit,
              child: Text(
                _creating ? 'Creating...' : 'Create 3 Budgets',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplitPreviewTile extends StatelessWidget {
  const _SplitPreviewTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: color,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _BudgetOverviewBanner extends StatelessWidget {
  const _BudgetOverviewBanner({
    required this.statuses,
    required this.hideBalances,
  });

  final List<BudgetPeriodStatus> statuses;
  final bool hideBalances;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final totalPlanned = statuses.fold<int>(
      0,
      (sum, s) => sum + s.effectiveAllowanceMinor,
    );
    final totalSpent = statuses.fold<int>(0, (sum, s) => sum + s.spentMinor);
    final totalRemaining = totalPlanned - totalSpent;
    final overCount = statuses.where((s) => s.isOverBudget).length;

    return GlassCard(
      level: GlassSurfaceLevel.standard,
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          Expanded(
            child: _SummaryCol(
              label: 'Total Limit',
              value: hideBalances
                  ? Money.masked()
                  : Money.format(totalPlanned, trimTrailingZeroDecimals: true),
              valueColor: colors.textPrimary,
            ),
          ),
          Expanded(
            child: _SummaryCol(
              label: 'Spent',
              value: hideBalances
                  ? Money.masked()
                  : Money.format(totalSpent, trimTrailingZeroDecimals: true),
              valueColor: colors.expense,
            ),
          ),
          Expanded(
            child: _SummaryCol(
              label: totalRemaining >= 0 ? 'Remaining' : 'Over Limit',
              value: hideBalances
                  ? Money.masked()
                  : Money.format(
                      totalRemaining.abs(),
                      trimTrailingZeroDecimals: true,
                    ),
              valueColor: totalRemaining >= 0 ? colors.income : colors.danger,
            ),
          ),
          if (overCount > 0)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$overCount over',
                style: TextStyle(
                  color: colors.danger,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryCol extends StatelessWidget {
  const _SummaryCol({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  final String label;
  final String value;
  final Color valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: valueColor,
                fontWeight: FontWeight.w700,
              ),
        ),
      ],
    );
  }
}

class _BudgetCard extends StatelessWidget {
  const _BudgetCard({
    required this.status,
    required this.hideBalances,
    required this.accountNames,
    required this.tagNames,
    required this.onToggleActive,
    required this.onDelete,
  });

  final BudgetPeriodStatus status;
  final bool hideBalances;
  final Map<String, String> accountNames;
  final Map<String, String> tagNames;
  final VoidCallback onToggleActive;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final scope = status.budget.scopeConfig;
    final pct = status.usagePercent.clamp(0.0, 100.0);
    final barColor = status.isOverBudget || status.usagePercent >= 90
        ? colors.expense
        : (status.usagePercent >= 75 ? colors.warning : colors.income);

    final highestThreshold = status.crossedThresholds.isEmpty
        ? null
        : status.crossedThresholds.last;

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final startDay = DateTime(
      status.periodStart.year,
      status.periodStart.month,
      status.periodStart.day,
    );
    final endDay = DateTime(
      status.periodEnd.year,
      status.periodEnd.month,
      status.periodEnd.day,
    );

    final totalDays = (endDay.difference(startDay).inDays + 1).clamp(1, 3660);
    final elapsedDays =
        (today.difference(startDay).inDays + 1).clamp(1, totalDays);
    final daysRemaining =
        (endDay.difference(today).inDays + 1).clamp(0, totalDays);

    final dailyTargetMinor =
        scope.dailyTargetMinor ?? (status.effectiveAllowanceMinor ~/ totalDays);
    final dailySafeMinor = status.safeToSpendPerDay(now);
    final actualAvgPerDayMinor = status.spentMinor ~/ elapsedDays;
    final projectedEndMinor = actualAvgPerDayMinor * totalDays;

    final expectedRatio = (elapsedDays / totalDays).clamp(0.0, 1.0);
    final expectedByNowMinor =
        (status.effectiveAllowanceMinor * expectedRatio).round();

    final String paceLabel;
    final Color paceColor;
    if (status.isOverBudget) {
      paceLabel = 'Over Budget';
      paceColor = colors.danger;
    } else if (status.spentMinor > expectedByNowMinor) {
      paceLabel = 'Spending Fast';
      paceColor = colors.warning;
    } else {
      paceLabel = 'On Track';
      paceColor = colors.income;
    }

    final rangeLabel =
        '${DateFormat('dd MMM').format(status.periodStart)} – ${DateFormat('dd MMM').format(status.periodEnd)}';

    final scopePills = <String>[
      if (scope.zeroBasedBucket != null)
        '50/30/20: ${scope.zeroBasedBucket!.toUpperCase()}',
      for (final aid in scope.accountIds)
        if (accountNames.containsKey(aid)) 'Wallet: ${accountNames[aid]}',
      if (scope.merchantKeywords.isNotEmpty)
        'Merchant: ${scope.merchantKeywords.join(', ')}',
      for (final tid in scope.tagIds)
        if (tagNames.containsKey(tid)) '#${tagNames[tid]}',
    ];

    return GlassCard(
      level: status.budget.budgetType == BudgetType.monthlyOverall
          ? GlassSurfaceLevel.glass
          : GlassSurfaceLevel.standard,
      elevated: status.budget.budgetType == BudgetType.monthlyOverall,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      status.budget.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_typeBadge(status.budget.budgetType)} • $rangeLabel',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                margin: const EdgeInsets.only(right: 6),
                decoration: BoxDecoration(
                  color: paceColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  paceLabel,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: paceColor,
                  ),
                ),
              ),
              Text(
                '${status.usagePercent.toStringAsFixed(0)}%',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: barColor,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              VaultaPopupMenu<String>(
                onSelected: (v) {
                  if (v == 'pause') onToggleActive();
                  if (v == 'delete') onDelete();
                },
                items: const [
                  VaultaMenuItem(
                    value: 'pause',
                    label: 'Pause budget',
                    icon: Icons.pause_circle_outline_rounded,
                  ),
                  VaultaMenuItem(
                    value: 'delete',
                    label: 'Delete budget',
                    icon: Icons.delete_outline_rounded,
                    isDestructive: true,
                  ),
                ],
              ),
            ],
          ),
          if (scopePills.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final pill in scopePills)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      pill,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: colors.primaryAccent,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  hideBalances
                      ? Money.masked()
                      : '${Money.format(status.spentMinor)} of ${Money.format(status.effectiveAllowanceMinor)}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (highestThreshold != null)
                Text(
                  '$highestThreshold%+ alert',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: barColor,
                  ),
                ),
            ],
          ),
          if (status.rolloverMinor > 0) ...[
            const SizedBox(height: 2),
            Text(
              'Base ${Money.format(status.plannedMinor)} + Rollover ${Money.format(status.rolloverMinor)}',
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: colors.income,
                  ),
            ),
          ],
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final markerX = (constraints.maxWidth * expectedRatio)
                  .clamp(2.0, constraints.maxWidth - 2.0);
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: LinearProgressIndicator(
                      value: pct / 100.0,
                      minHeight: 10,
                      backgroundColor:
                          colors.glassBorder.withValues(alpha: 0.35),
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
                    ),
                  ),
                  Positioned(
                    left: markerX - 1,
                    top: -2,
                    bottom: -2,
                    child: Container(
                      width: 2,
                      decoration: BoxDecoration(
                        color: colors.textPrimary.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(1),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: colors.backgroundStart.withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: colors.glassBorder.withValues(alpha: 0.5),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _MetricTile(
                    label: 'Daily Target',
                    value: hideBalances
                        ? Money.masked()
                        : Money.format(
                            dailyTargetMinor,
                            trimTrailingZeroDecimals: true,
                          ),
                    color: colors.textPrimary,
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    label: 'Safe / Day',
                    value: hideBalances
                        ? Money.masked()
                        : Money.format(
                            dailySafeMinor,
                            trimTrailingZeroDecimals: true,
                          ),
                    color: dailySafeMinor > 0 ? colors.income : colors.danger,
                  ),
                ),
                Expanded(
                  child: _MetricTile(
                    label: 'Avg Spend/Day',
                    value: hideBalances
                        ? Money.masked()
                        : Money.format(
                            actualAvgPerDayMinor,
                            trimTrailingZeroDecimals: true,
                          ),
                    color: actualAvgPerDayMinor <= dailyTargetMinor
                        ? colors.textPrimary
                        : colors.warning,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  status.remainingMinor >= 0
                      ? 'Projected: ${hideBalances ? Money.masked() : Money.format(projectedEndMinor, trimTrailingZeroDecimals: true)} • $daysRemaining ${daysRemaining == 1 ? 'day' : 'days'} left'
                      : 'Over by ${hideBalances ? Money.masked() : Money.format(status.remainingMinor.abs(), trimTrailingZeroDecimals: true)}',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: status.remainingMinor >= 0
                            ? colors.textSecondary
                            : colors.expense,
                      ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (status.previousSpentMinor > 0)
                Text(
                  'Prev: ${hideBalances ? Money.masked() : Money.format(status.previousSpentMinor, trimTrailingZeroDecimals: true)}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
            ],
          ),
        ],
      ),
    );
  }

  String _typeBadge(BudgetType type) {
    switch (type) {
      case BudgetType.monthlyOverall:
        return 'Monthly';
      case BudgetType.categorySpecific:
        return 'Category';
      case BudgetType.weekly:
        return 'Weekly';
      case BudgetType.daily:
        return 'Daily';
      case BudgetType.custom:
        return 'Event / Trip';
    }
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
                fontSize: 10.5,
              ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );
  }
}
