import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/budget.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/tag.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/budget_calculator.dart';
import '../transactions/transaction_detail_screen.dart';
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
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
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
    final categoryNames = {for (final c in categories) c.id: c.name};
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
                      style: FilledButton.styleFrom(
                        backgroundColor:
                            Theme.of(context).brightness == Brightness.dark
                                ? colors.primaryAccent
                                : const Color(0xFF111827),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        ),
                      ),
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
                  categoryNames: categoryNames,
                  tagNames: tagNames,
                  onTap: () => Navigator.of(context).push(
                    VaultaPageRoute(
                      builder: (_) =>
                          _BudgetDetailPage(budgetId: status.budget.id),
                    ),
                  ),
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
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) => _BudgetDetailPage(budgetId: b.id),
                      ),
                    ),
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
            .where(
              (s) =>
                  s.budget.budgetType == BudgetType.monthlyOverall &&
                  s.budget.effectiveCategoryIds.isEmpty,
            )
            .firstOrNull ??
        statuses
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
    required this.categoryNames,
    required this.tagNames,
    required this.onTap,
    required this.onToggleActive,
    required this.onDelete,
  });

  final BudgetPeriodStatus status;
  final bool hideBalances;
  final Map<String, String> accountNames;
  final Map<String, String> categoryNames;
  final Map<String, String> tagNames;
  final VoidCallback onTap;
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

    final effectiveCats = status.budget.effectiveCategoryIds;
    final scopePills = <String>[
      for (final cid in effectiveCats)
        if (categoryNames.containsKey(cid)) categoryNames[cid]!,
      if (scope.zeroBasedBucket != null)
        '50/30/20: ${scope.zeroBasedBucket!.toUpperCase()}',
      for (final aid in scope.accountIds)
        if (accountNames.containsKey(aid)) 'Wallet: ${accountNames[aid]}',
      if (scope.merchantKeywords.isNotEmpty)
        'Merchant: ${scope.merchantKeywords.join(', ')}',
      for (final tid in scope.tagIds)
        if (tagNames.containsKey(tid)) '#${tagNames[tid]}',
    ];

    final isOverallMonthly =
        status.budget.budgetType == BudgetType.monthlyOverall &&
            effectiveCats.isEmpty;

    return GlassCard(
      onTap: onTap,
      level: isOverallMonthly
          ? GlassSurfaceLevel.glass
          : GlassSurfaceLevel.standard,
      elevated: isOverallMonthly,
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

class _BudgetDetailPage extends ConsumerStatefulWidget {
  const _BudgetDetailPage({required this.budgetId});

  final String budgetId;

  @override
  ConsumerState<_BudgetDetailPage> createState() => _BudgetDetailPageState();
}

enum _BudgetTxPeriodFilter { current, previous, all }

class _BudgetDetailPageState extends ConsumerState<_BudgetDetailPage> {
  _BudgetTxPeriodFilter _periodFilter = _BudgetTxPeriodFilter.current;
  late DateTime _focusedMonth;
  late DateTime _selectedDay;
  bool _filterBySelectedDay = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDay = DateTime(now.year, now.month, now.day);
  }

  void _shiftMonth(int delta) {
    final next = DateTime(_focusedMonth.year, _focusedMonth.month + delta, 1);
    final daysInNext = DateTime(next.year, next.month + 1, 0).day;
    setState(() {
      _focusedMonth = next;
      _selectedDay = DateTime(
        next.year,
        next.month,
        _selectedDay.day.clamp(1, daysInNext),
      );
      _filterBySelectedDay = false;
    });
  }

  void _selectMonth(DateTime month) {
    final daysInM = DateTime(month.year, month.month + 1, 0).day;
    setState(() {
      _focusedMonth = month;
      _selectedDay = DateTime(
        month.year,
        month.month,
        _selectedDay.day.clamp(1, daysInM),
      );
      _filterBySelectedDay = false;
    });
  }

  Future<void> _openMonthPicker(BuildContext context) async {
    var pickerYear = _focusedMonth.year;
    final colors = context.vaultaColors;
    final picked = await showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocalState) => Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          decoration: BoxDecoration(
            color: Theme.of(ctx).scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: colors.glassBorder),
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      onPressed: () => setLocalState(() => pickerYear--),
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    Text(
                      '$pickerYear',
                      style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    IconButton(
                      onPressed: () => setLocalState(() => pickerYear++),
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                GridView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: 12,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 2.3,
                  ),
                  itemBuilder: (_, index) {
                    final m = DateTime(pickerYear, index + 1, 1);
                    final isSelected = m.year == _focusedMonth.year &&
                        m.month == _focusedMonth.month;
                    return InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => Navigator.pop(ctx, m),
                      child: Container(
                        decoration: BoxDecoration(
                          color: isSelected
                              ? colors.primaryAccent
                              : colors.glassSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: isSelected
                                ? colors.primaryAccent
                                : colors.glassBorder,
                          ),
                        ),
                        child: Center(
                          child: Text(
                            DateFormat('MMM').format(m),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: isSelected
                                  ? Colors.white
                                  : colors.textPrimary,
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () {
                    final now = DateTime.now();
                    Navigator.pop(ctx, DateTime(now.year, now.month, 1));
                  },
                  child: const Text('Jump to Current Month'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (picked != null) {
      _selectMonth(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final allBudgets =
        ref.watch(budgetsStreamProvider).value ?? const <BudgetEntity>[];
    final budgetEntity =
        allBudgets.where((b) => b.id == widget.budgetId).firstOrNull;
    final hideBalances = ref.watch(privacyHideBalancesProvider);
    final allTxs =
        ref.watch(transactionsStreamProvider).value ?? const <TransactionRecord>[];
    final accounts = ref.watch(accountsStreamProvider).value ?? const <Account>[];
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final tags = ref.watch(tagsStreamProvider).value ?? const <TagEntity>[];
    final txTagMap =
        ref.watch(transactionTagIdsStreamProvider).value ??
            const <String, List<String>>{};

    if (budgetEntity == null) {
      return VaultaBackdrop(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('Budget Details')),
          body: const Center(child: Text('Budget not found.')),
        ),
      );
    }

    final status = BudgetCalculator.evaluate(
      budgetEntity,
      allTxs,
      _selectedDay,
      txTagsByTxId: txTagMap,
    );

    final budget = status.budget;
    final scope = budget.scopeConfig;
    final accountById = {for (final a in accounts) a.id: a};
    final catById = {for (final c in categories) c.id: c};
    final tagById = {for (final t in tags) t.id: t};

    final prevRange =
        BudgetCalculator.resolvePreviousPeriod(budget, status.periodStart);

    final now = DateTime.now();
    final isTodaySelected = _selectedDay.year == now.year &&
        _selectedDay.month == now.month &&
        _selectedDay.day == now.day;
    final dayFilterActive = _periodFilter == _BudgetTxPeriodFilter.current &&
        _filterBySelectedDay &&
        budget.budgetType != BudgetType.daily;
    final dayStart = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
    );
    final dayEnd = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
      23,
      59,
      59,
    );

    final matchingTxs = allTxs.where((tx) {
      if (!BudgetCalculator.matchesTransaction(
        budget,
        tx,
        txTagsByTxId: txTagMap,
      )) {
        return false;
      }
      switch (_periodFilter) {
        case _BudgetTxPeriodFilter.current:
          if (dayFilterActive) {
            return !tx.transactionAt.isBefore(dayStart) &&
                !tx.transactionAt.isAfter(dayEnd);
          }
          return !tx.transactionAt.isBefore(status.periodStart) &&
              !tx.transactionAt.isAfter(status.periodEnd);
        case _BudgetTxPeriodFilter.previous:
          if (prevRange == null) return false;
          return !tx.transactionAt.isBefore(prevRange.$1) &&
              !tx.transactionAt.isAfter(prevRange.$2);
        case _BudgetTxPeriodFilter.all:
          return true;
      }
    }).toList()
      ..sort((a, b) => b.transactionAt.compareTo(a.transactionAt));

    final filteredNetMinor = matchingTxs.fold<int>(0, (sum, tx) {
      if (tx.type == TransactionType.expense) return sum + tx.amountMinor;
      return sum - tx.amountMinor;
    });

    // Month calendar data scoped strictly to this budget's matching transactions
    final monthStart = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    final monthEnd =
        DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0, 23, 59, 59);
    final daysInMonth =
        DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0).day;
    final firstWeekdayOffset = (monthStart.weekday - DateTime.monday) % 7;
    final dailyTotals = <int, int>{};
    for (final tx in allTxs) {
      if (!BudgetCalculator.matchesTransaction(
        budget,
        tx,
        txTagsByTxId: txTagMap,
      )) {
        continue;
      }
      if (!tx.transactionAt.isBefore(monthStart) &&
          !tx.transactionAt.isAfter(monthEnd)) {
        final d = tx.transactionAt.day;
        final signed =
            tx.type == TransactionType.expense ? tx.amountMinor : -tx.amountMinor;
        dailyTotals[d] = (dailyTotals[d] ?? 0) + signed;
      }
    }

    final periodDays =
        status.periodEnd.difference(status.periodStart).inDays + 1;
    final dailyTargetCapMinor = budget.budgetType == BudgetType.daily
        ? status.effectiveAllowanceMinor
        : (periodDays > 0 ? (status.effectiveAllowanceMinor ~/ periodDays) : 0);

    final isCurrentMonth =
        _focusedMonth.year == now.year && _focusedMonth.month == now.month;

    final pct = status.usagePercent.clamp(0.0, 100.0);
    final barColor = status.isOverBudget || status.usagePercent >= 90
        ? colors.expense
        : (status.usagePercent >= 75 ? colors.warning : colors.income);
    final rangeLabel =
        '${DateFormat('dd MMM yyyy').format(status.periodStart)} – ${DateFormat('dd MMM yyyy').format(status.periodEnd)}';
    final dailySafe = status.safeToSpendPerDay(_selectedDay);

    final currentLabel = switch (budget.budgetType) {
      BudgetType.daily =>
        isTodaySelected ? 'Today' : DateFormat('dd MMM').format(_selectedDay),
      BudgetType.weekly => 'Selected Week',
      BudgetType.monthlyOverall || BudgetType.categorySpecific =>
        DateFormat('MMM yy').format(_focusedMonth),
      BudgetType.custom => 'Period',
    };
    final previousLabel = switch (budget.budgetType) {
      BudgetType.daily =>
        isTodaySelected ? 'Yesterday' : 'Prev Day',
      BudgetType.weekly => 'Prev Week',
      BudgetType.monthlyOverall || BudgetType.categorySpecific =>
        prevRange != null
            ? DateFormat('MMM yy').format(prevRange.$1)
            : 'Last Month',
      BudgetType.custom => 'Previous',
    };

    final compareTitle = switch (budget.budgetType) {
      BudgetType.daily => 'Day-over-Day Comparison',
      BudgetType.weekly => 'Week-over-Week Comparison',
      BudgetType.monthlyOverall ||
      BudgetType.categorySpecific =>
        'Month-over-Month Comparison',
      BudgetType.custom => 'Period Comparison',
    };
    final currentCompareName = switch (budget.budgetType) {
      BudgetType.daily => DateFormat('dd MMM yyyy').format(_selectedDay),
      BudgetType.monthlyOverall ||
      BudgetType.categorySpecific =>
        DateFormat('MMM yyyy').format(status.periodStart),
      BudgetType.weekly || BudgetType.custom =>
        '${DateFormat('dd MMM').format(status.periodStart)} – ${DateFormat('dd MMM').format(status.periodEnd)}',
    };
    final prevCompareName = prevRange == null
        ? ''
        : switch (budget.budgetType) {
            BudgetType.daily => DateFormat('dd MMM yyyy').format(prevRange.$1),
            BudgetType.monthlyOverall ||
            BudgetType.categorySpecific =>
              DateFormat('MMM yyyy').format(prevRange.$1),
            BudgetType.weekly || BudgetType.custom =>
              '${DateFormat('dd MMM').format(prevRange.$1)} – ${DateFormat('dd MMM').format(prevRange.$2)}',
          };
    final maxCompare = [
      status.spentMinor,
      status.previousSpentMinor,
      1,
    ].reduce((a, b) => a > b ? a : b);
    final deltaMinor = status.deltaFromPreviousMinor;

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(budget.name),
          actions: [
            IconButton(
              tooltip: budget.isActive ? 'Pause Budget' : 'Resume Budget',
              onPressed: () async {
                await ref
                    .read(budgetRepositoryProvider)
                    .setBudgetActive(budget.id, !budget.isActive);
                if (context.mounted) Navigator.pop(context);
              },
              icon: Icon(
                budget.isActive
                    ? Icons.pause_circle_outline_rounded
                    : Icons.play_circle_outline_rounded,
              ),
            ),
            IconButton(
              tooltip: 'Delete Budget',
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete Budget?'),
                    content: Text('Delete "${budget.name}"?'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await ref
                      .read(budgetRepositoryProvider)
                      .deleteBudget(budget.id);
                  if (context.mounted) Navigator.pop(context);
                }
              },
              icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            // 1. Clean Single-Row Month Selector
            GlassCard(
              level: GlassSurfaceLevel.standard,
              borderRadius: VaultaRadii.pill,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Previous Month',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _shiftMonth(-1),
                    icon: const Icon(Icons.chevron_left_rounded),
                  ),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      onTap: () => _openMonthPicker(context),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.calendar_month_rounded,
                              size: 16,
                              color: colors.primaryAccent,
                            ),
                            const SizedBox(width: 7),
                            Text(
                              DateFormat('MMMM yyyy').format(_focusedMonth),
                              style: Theme.of(context)
                                  .textTheme
                                  .titleSmall
                                  ?.copyWith(fontWeight: FontWeight.w800),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 18,
                              color: colors.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (!isCurrentMonth)
                    TextButton(
                      onPressed: () {
                        final today = DateTime.now();
                        setState(() {
                          _focusedMonth = DateTime(today.year, today.month, 1);
                          _selectedDay =
                              DateTime(today.year, today.month, today.day);
                          _filterBySelectedDay = false;
                        });
                      },
                      style: TextButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: const Text('Today'),
                    ),
                  IconButton(
                    tooltip: 'Next Month',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _shiftMonth(1),
                    icon: const Icon(Icons.chevron_right_rounded),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. Progress & KPI Card
            GlassCard(
              elevated: true,
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        rangeLabel,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: barColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        ),
                        child: Text(
                          '${status.usagePercent.toStringAsFixed(0)}% used',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: barColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: pct / 100.0,
                      minHeight: 10,
                      backgroundColor: colors.glassBorder,
                      valueColor: AlwaysStoppedAnimation<Color>(barColor),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: _MetricTile(
                          label: 'Spent',
                          value: hideBalances
                              ? Money.masked()
                              : Money.format(status.spentMinor),
                          color: barColor,
                        ),
                      ),
                      Expanded(
                        child: _MetricTile(
                          label: 'Limit',
                          value: hideBalances
                              ? Money.masked()
                              : Money.format(status.effectiveAllowanceMinor),
                          color: colors.textPrimary,
                        ),
                      ),
                      Expanded(
                        child: _MetricTile(
                          label: status.remainingMinor < 0
                              ? 'Over by'
                              : 'Remaining',
                          value: hideBalances
                              ? Money.masked()
                              : Money.format(status.remainingMinor.abs()),
                          color: status.remainingMinor < 0
                              ? colors.danger
                              : colors.income,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 22),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        budget.budgetType == BudgetType.daily
                            ? (isTodaySelected
                                ? 'Today Spent'
                                : 'Spent on ${DateFormat('dd MMM').format(_selectedDay)}')
                            : 'Daily Safe-to-Spend',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                      Text(
                        hideBalances
                            ? Money.masked()
                            : (budget.budgetType == BudgetType.daily
                                ? Money.format(status.todaySpentMinor)
                                : '${Money.format(dailySafe)} / day'),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: colors.primaryAccent,
                            ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // 3. Period Comparison Card
            if (prevRange != null) ...[
              const SizedBox(height: 14),
              GlassCard(
                elevated: true,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            compareTitle,
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 9,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: (deltaMinor <= 0
                                    ? colors.income
                                    : colors.expense)
                                .withValues(alpha: 0.14),
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                          ),
                          child: Text(
                            hideBalances
                                ? Money.masked()
                                : (deltaMinor <= 0
                                    ? '▼ ${Money.format(deltaMinor.abs(), trimTrailingZeroDecimals: true)} less'
                                    : '▲ ${Money.format(deltaMinor, trimTrailingZeroDecimals: true)} more'),
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: deltaMinor <= 0
                                  ? colors.income
                                  : colors.expense,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    _ComparisonBarRow(
                      label: currentCompareName,
                      amountText: hideBalances
                          ? Money.masked()
                          : Money.format(status.spentMinor),
                      fraction: status.spentMinor / maxCompare,
                      color: colors.primaryAccent,
                    ),
                    const SizedBox(height: 8),
                    _ComparisonBarRow(
                      label: prevCompareName,
                      amountText: hideBalances
                          ? Money.masked()
                          : Money.format(status.previousSpentMinor),
                      fraction: status.previousSpentMinor / maxCompare,
                      color: colors.textSecondary.withValues(alpha: 0.55),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 14),
            // 4. Interactive Budget Calendar Grid
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '${DateFormat('MMMM yyyy').format(_focusedMonth)} Calendar',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      Text(
                        budget.budgetType == BudgetType.daily
                            ? 'Tap a day to inspect'
                            : 'Tap a day to filter',
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: const [
                      _CalWeekday('M'),
                      _CalWeekday('T'),
                      _CalWeekday('W'),
                      _CalWeekday('T'),
                      _CalWeekday('F'),
                      _CalWeekday('S'),
                      _CalWeekday('S'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: firstWeekdayOffset + daysInMonth,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                      childAspectRatio: 0.92,
                    ),
                    itemBuilder: (context, index) {
                      if (index < firstWeekdayOffset) {
                        return const SizedBox.shrink();
                      }
                      final day = index - firstWeekdayOffset + 1;
                      final cellDate = DateTime(
                        _focusedMonth.year,
                        _focusedMonth.month,
                        day,
                      );
                      final isSelected = cellDate.year == _selectedDay.year &&
                          cellDate.month == _selectedDay.month &&
                          cellDate.day == _selectedDay.day;
                      final spent = dailyTotals[day] ?? 0;

                      Color? statusDot;
                      if (spent > 0) {
                        if (dailyTargetCapMinor > 0 &&
                            spent > dailyTargetCapMinor) {
                          statusDot = colors.expense;
                        } else if (dailyTargetCapMinor > 0 &&
                            spent >= (dailyTargetCapMinor * 0.75)) {
                          statusDot = colors.warning;
                        } else {
                          statusDot = colors.income;
                        }
                      }

                      return GestureDetector(
                        onTap: () => setState(() {
                          final sameDay = _selectedDay.year == cellDate.year &&
                              _selectedDay.month == cellDate.month &&
                              _selectedDay.day == cellDate.day;
                          _selectedDay = cellDate;
                          if (budget.budgetType != BudgetType.daily) {
                            _filterBySelectedDay =
                                sameDay ? !_filterBySelectedDay : true;
                            _periodFilter = _BudgetTxPeriodFilter.current;
                          }
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? colors.primaryAccent
                                : (spent > 0
                                    ? colors.glassSurface
                                    : Colors.transparent),
                            borderRadius: BorderRadius.circular(10),
                            border: isSelected
                                ? null
                                : Border.all(
                                    color: spent > 0
                                        ? colors.glassBorder
                                        : Colors.transparent,
                                  ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 4,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$day',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: isSelected
                                      ? Colors.white
                                      : colors.textPrimary,
                                ),
                              ),
                              if (spent > 0) ...[
                                const SizedBox(height: 2),
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isSelected
                                        ? Colors.white
                                        : (statusDot ?? colors.primaryAccent),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),

            // 5. Scope & Filters Summary
            if (budget.effectiveCategoryIds.isNotEmpty ||
                scope.accountIds.isNotEmpty ||
                scope.tagIds.isNotEmpty ||
                (scope.merchantQuery?.isNotEmpty ?? false) ||
                budget.rolloverEnabled) ...[
              const SizedBox(height: 14),
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final cid in budget.effectiveCategoryIds)
                      if (catById.containsKey(cid))
                        Chip(
                          avatar: Icon(
                            categoryIconFor(catById[cid]!.icon),
                            size: 16,
                          ),
                          label: Text(catById[cid]!.name),
                        ),
                    for (final accId in scope.accountIds)
                      if (accountById.containsKey(accId))
                        Chip(
                          avatar: const Icon(
                            Icons.account_balance_wallet_outlined,
                            size: 16,
                          ),
                          label: Text(accountById[accId]!.name),
                        ),
                    for (final tid in scope.tagIds)
                      if (tagById.containsKey(tid))
                        Chip(label: Text('#${tagById[tid]!.name}')),
                    if (scope.merchantQuery?.isNotEmpty ?? false)
                      Chip(label: Text('Filter: "${scope.merchantQuery}"')),
                    if (budget.rolloverEnabled)
                      const Chip(label: Text('Rollover Enabled')),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 18),
            // 6. Period Filter Bar + Matching Transactions
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  dayFilterActive
                      ? '${DateFormat('dd MMM').format(_selectedDay)} (${matchingTxs.length})'
                      : 'Transactions (${matchingTxs.length})',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                Row(
                  children: [
                    if (dayFilterActive) ...[
                      TextButton.icon(
                        onPressed: () =>
                            setState(() => _filterBySelectedDay = false),
                        icon: const Icon(Icons.close_rounded, size: 16),
                        label: const Text('Full Period'),
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Text(
                      hideBalances
                          ? Money.masked()
                          : Money.format(
                              filteredNetMinor < 0 ? 0 : filteredNetMinor,
                            ),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.expense,
                          ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            GlassCard(
              padding: const EdgeInsets.all(4),
              borderRadius: VaultaRadii.pill,
              child: Row(
                children: [
                  _PeriodPill(
                    label: currentLabel,
                    selected: _periodFilter == _BudgetTxPeriodFilter.current,
                    accent: colors.primaryAccent,
                    onTap: () => setState(() {
                      _periodFilter = _BudgetTxPeriodFilter.current;
                      _filterBySelectedDay = false;
                    }),
                  ),
                  if (prevRange != null)
                    _PeriodPill(
                      label: previousLabel,
                      selected: _periodFilter == _BudgetTxPeriodFilter.previous,
                      accent: colors.primaryAccent,
                      onTap: () => setState(() {
                        _periodFilter = _BudgetTxPeriodFilter.previous;
                        _filterBySelectedDay = false;
                      }),
                    ),
                  _PeriodPill(
                    label: 'All Time',
                    selected: _periodFilter == _BudgetTxPeriodFilter.all,
                    accent: colors.primaryAccent,
                    onTap: () => setState(() {
                      _periodFilter = _BudgetTxPeriodFilter.all;
                      _filterBySelectedDay = false;
                    }),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (matchingTxs.isEmpty)
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: Text(
                    'No matching transactions for this period.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: colors.textSecondary,
                        ),
                  ),
                ),
              )
            else
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (var i = 0; i < matchingTxs.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 64),
                      Builder(
                        builder: (context) {
                          final tx = matchingTxs[i];
                          final cat = tx.categoryId != null
                              ? catById[tx.categoryId]
                              : null;
                          final acc = accountById[tx.accountId];
                          final isRefund = tx.type == TransactionType.income;
                          final catColor = cat != null
                              ? Color(cat.color)
                              : (isRefund ? colors.income : colors.expense);
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: catColor.withValues(alpha: 0.16),
                              child: Icon(
                                cat != null
                                    ? categoryIconFor(cat.icon)
                                    : Icons.receipt_long_rounded,
                                color: catColor,
                                size: 20,
                              ),
                            ),
                            title: Text(
                              tx.description?.isNotEmpty == true
                                  ? tx.description!
                                  : (cat?.name ??
                                      (isRefund ? 'Refund' : 'Expense')),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${acc?.name ?? 'Wallet'} • ${DateFormat('dd MMM, hh:mm a').format(tx.transactionAt)}',
                            ),
                            trailing: Text(
                              hideBalances
                                  ? Money.masked()
                                  : '${isRefund ? '+' : '-'}${Money.format(tx.amountMinor)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: isRefund ? colors.income : colors.expense,
                              ),
                            ),
                            onTap: () => Navigator.of(context).push(
                              VaultaPageRoute(
                                builder: (_) =>
                                    TransactionDetailScreen(transaction: tx),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PeriodPill extends StatelessWidget {
  const _PeriodPill({
    required this.label,
    required this.selected,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
          decoration: BoxDecoration(
            color: selected ? accent : Colors.transparent,
            borderRadius: BorderRadius.circular(VaultaRadii.pill),
          ),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 12,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: selected ? Colors.white : colors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _BudgetCalendarComparePage extends ConsumerStatefulWidget {
  const _BudgetCalendarComparePage();

  @override
  ConsumerState<_BudgetCalendarComparePage> createState() =>
      _BudgetCalendarComparePageState();
}

class _BudgetCalendarComparePageState
    extends ConsumerState<_BudgetCalendarComparePage> {
  late DateTime _focusedMonth;
  late DateTime _selectedDay;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _focusedMonth = DateTime(now.year, now.month, 1);
    _selectedDay = DateTime(now.year, now.month, now.day);
  }

  void _shiftMonth(int delta) {
    final next = DateTime(_focusedMonth.year, _focusedMonth.month + delta, 1);
    final daysInNext = DateTime(next.year, next.month + 1, 0).day;
    setState(() {
      _focusedMonth = next;
      _selectedDay = DateTime(
        next.year,
        next.month,
        _selectedDay.day.clamp(1, daysInNext),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final budgets =
        ref.watch(budgetsStreamProvider).value ?? const <BudgetEntity>[];
    final allTxs =
        ref.watch(transactionsStreamProvider).value ?? const <TransactionRecord>[];
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final accounts = ref.watch(accountsStreamProvider).value ?? const <Account>[];
    final txTagMap =
        ref.watch(transactionTagIdsStreamProvider).value ??
            const <String, List<String>>{};
    final hideBalances = ref.watch(privacyHideBalancesProvider);

    final catById = {for (final c in categories) c.id: c};
    final accountById = {for (final a in accounts) a.id: a};

    final activeBudgets = budgets.where((b) => b.isActive).toList();
    final monthStart = DateTime(_focusedMonth.year, _focusedMonth.month, 1);
    final monthEnd =
        DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0, 23, 59, 59);
    final prevMonthStart =
        DateTime(_focusedMonth.year, _focusedMonth.month - 1, 1);
    final prevMonthEnd =
        DateTime(_focusedMonth.year, _focusedMonth.month, 0, 23, 59, 59);

    // Evaluate all budgets for the selected day/month
    final evaluated = [
      for (final b in activeBudgets)
        BudgetCalculator.evaluate(
          b,
          allTxs,
          _selectedDay,
          txTagsByTxId: txTagMap,
        ),
    ];

    // Month-over-Month aggregate expense comparison
    var thisMonthSpent = 0;
    var prevMonthSpent = 0;
    final dailyTotals = <int, int>{};
    for (final tx in allTxs) {
      if (tx.isDeleted || tx.type != TransactionType.expense) continue;
      if (!tx.transactionAt.isBefore(monthStart) &&
          !tx.transactionAt.isAfter(monthEnd)) {
        thisMonthSpent += tx.amountMinor;
        final d = tx.transactionAt.day;
        dailyTotals[d] = (dailyTotals[d] ?? 0) + tx.amountMinor;
      } else if (!tx.transactionAt.isBefore(prevMonthStart) &&
          !tx.transactionAt.isAfter(prevMonthEnd)) {
        prevMonthSpent += tx.amountMinor;
      }
    }

    final maxCompare = [thisMonthSpent, prevMonthSpent, 1].reduce(
      (a, b) => a > b ? a : b,
    );
    final deltaMinor = thisMonthSpent - prevMonthSpent;

    // Daily budget reference cap (if user has a daily or monthly overall budget)
    final dailyBudget = activeBudgets
        .where((b) => b.budgetType == BudgetType.daily)
        .firstOrNull;
    final monthlyOverall = activeBudgets
        .where((b) => b.budgetType == BudgetType.monthlyOverall)
        .firstOrNull;
    final daysInMonth =
        DateTime(_focusedMonth.year, _focusedMonth.month + 1, 0).day;
    final dailyTargetCapMinor = dailyBudget?.amountMinor ??
        (monthlyOverall != null
            ? (monthlyOverall.amountMinor ~/ daysInMonth)
            : 0);

    // Selected day transactions
    final dayStart = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
    );
    final dayEnd = DateTime(
      _selectedDay.year,
      _selectedDay.month,
      _selectedDay.day,
      23,
      59,
      59,
    );
    final selectedDayTxs = allTxs
        .where(
          (tx) =>
              !tx.isDeleted &&
              tx.type == TransactionType.expense &&
              !tx.transactionAt.isBefore(dayStart) &&
              !tx.transactionAt.isAfter(dayEnd),
        )
        .toList()
      ..sort((a, b) => b.transactionAt.compareTo(a.transactionAt));

    // Recent 6 months quick chips
    final now = DateTime.now();
    final recentMonths = [
      for (var i = 0; i < 6; i++) DateTime(now.year, now.month - i, 1),
    ];

    final firstWeekdayOffset = (monthStart.weekday - DateTime.monday) % 7;

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Budget Calendar & Compare')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            // 1. Month Switcher + Quick Chips
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                        tooltip: 'Previous Month',
                        onPressed: () => _shiftMonth(-1),
                        icon: const Icon(Icons.chevron_left_rounded),
                      ),
                      GestureDetector(
                        onTap: () {
                          final today = DateTime.now();
                          setState(() {
                            _focusedMonth = DateTime(today.year, today.month, 1);
                            _selectedDay =
                                DateTime(today.year, today.month, today.day);
                          });
                        },
                        child: Text(
                          DateFormat('MMMM yyyy').format(_focusedMonth),
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Next Month',
                        onPressed: () => _shiftMonth(1),
                        icon: const Icon(Icons.chevron_right_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final m in recentMonths) ...[
                          ChoiceChip(
                            label: Text(DateFormat('MMM yy').format(m)),
                            selected: m.year == _focusedMonth.year &&
                                m.month == _focusedMonth.month,
                            onSelected: (_) {
                              final daysInM =
                                  DateTime(m.year, m.month + 1, 0).day;
                              setState(() {
                                _focusedMonth = m;
                                _selectedDay = DateTime(
                                  m.year,
                                  m.month,
                                  _selectedDay.day.clamp(1, daysInM),
                                );
                              });
                            },
                          ),
                          const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 2. Month-over-Month Comparison Card
            GlassCard(
              elevated: true,
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Month Comparison',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: (deltaMinor <= 0
                                  ? colors.income
                                  : colors.expense)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        ),
                        child: Text(
                          hideBalances
                              ? Money.masked()
                              : (deltaMinor <= 0
                                  ? '▼ ${Money.format(deltaMinor.abs(), trimTrailingZeroDecimals: true)} less'
                                  : '▲ ${Money.format(deltaMinor, trimTrailingZeroDecimals: true)} more'),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: deltaMinor <= 0
                                ? colors.income
                                : colors.expense,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _ComparisonBarRow(
                    label: DateFormat('MMM yyyy').format(monthStart),
                    amountText: hideBalances
                        ? Money.masked()
                        : Money.format(thisMonthSpent),
                    fraction: thisMonthSpent / maxCompare,
                    color: colors.primaryAccent,
                  ),
                  const SizedBox(height: 8),
                  _ComparisonBarRow(
                    label: DateFormat('MMM yyyy').format(prevMonthStart),
                    amountText: hideBalances
                        ? Money.masked()
                        : Money.format(prevMonthSpent),
                    fraction: prevMonthSpent / maxCompare,
                    color: colors.textSecondary.withValues(alpha: 0.55),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),

            // 3. Interactive Month Calendar Grid
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    children: const [
                      _CalWeekday('M'),
                      _CalWeekday('T'),
                      _CalWeekday('W'),
                      _CalWeekday('T'),
                      _CalWeekday('F'),
                      _CalWeekday('S'),
                      _CalWeekday('S'),
                    ],
                  ),
                  const SizedBox(height: 6),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: firstWeekdayOffset + daysInMonth,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 7,
                      mainAxisSpacing: 4,
                      crossAxisSpacing: 4,
                      childAspectRatio: 0.92,
                    ),
                    itemBuilder: (context, index) {
                      if (index < firstWeekdayOffset) {
                        return const SizedBox.shrink();
                      }
                      final day = index - firstWeekdayOffset + 1;
                      final cellDate = DateTime(
                        _focusedMonth.year,
                        _focusedMonth.month,
                        day,
                      );
                      final isSelected = cellDate.year == _selectedDay.year &&
                          cellDate.month == _selectedDay.month &&
                          cellDate.day == _selectedDay.day;
                      final spent = dailyTotals[day] ?? 0;

                      Color? statusDot;
                      if (spent > 0) {
                        if (dailyTargetCapMinor > 0 &&
                            spent > dailyTargetCapMinor) {
                          statusDot = colors.expense;
                        } else if (dailyTargetCapMinor > 0 &&
                            spent >= (dailyTargetCapMinor * 0.75)) {
                          statusDot = colors.warning;
                        } else {
                          statusDot = colors.income;
                        }
                      }

                      return GestureDetector(
                        onTap: () => setState(() => _selectedDay = cellDate),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? colors.primaryAccent
                                : (spent > 0
                                    ? colors.glassSurface
                                    : Colors.transparent),
                            borderRadius: BorderRadius.circular(10),
                            border: isSelected
                                ? null
                                : Border.all(
                                    color: spent > 0
                                        ? colors.glassBorder
                                        : Colors.transparent,
                                  ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 2,
                            vertical: 4,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                '$day',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: isSelected
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: isSelected
                                      ? Colors.white
                                      : colors.textPrimary,
                                ),
                              ),
                              if (spent > 0) ...[
                                const SizedBox(height: 2),
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: isSelected
                                        ? Colors.white
                                        : (statusDot ?? colors.primaryAccent),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),

            // 4. All Budgets Comparison for Selected Month/Day
            Text(
              'Budgets Comparison (${DateFormat('dd MMM').format(_selectedDay)})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 10),
            if (evaluated.isEmpty)
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(16),
                child: const Text('No active budgets to compare.'),
              )
            else
              for (final st in evaluated) ...[
                Builder(
                  builder: (context) {
                    final delta = st.deltaFromPreviousMinor;
                    final pct = (st.usagePercent / 100.0).clamp(0.0, 1.0);
                    final barColor = st.isOverBudget || st.usagePercent >= 90
                        ? colors.expense
                        : (st.usagePercent >= 75
                            ? colors.warning
                            : colors.income);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: GlassCard(
                        onTap: () => Navigator.of(context).push(
                          VaultaPageRoute(
                            builder: (_) =>
                                _BudgetDetailPage(budgetId: st.budget.id),
                          ),
                        ),
                        level: GlassSurfaceLevel.standard,
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    st.budget.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: (delta <= 0
                                            ? colors.income
                                            : colors.expense)
                                        .withValues(alpha: 0.14),
                                    borderRadius:
                                        BorderRadius.circular(VaultaRadii.pill),
                                  ),
                                  child: Text(
                                    hideBalances
                                        ? Money.masked()
                                        : (delta <= 0
                                            ? '▼ ${Money.format(delta.abs(), trimTrailingZeroDecimals: true)} vs prev'
                                            : '▲ ${Money.format(delta, trimTrailingZeroDecimals: true)} vs prev'),
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: delta <= 0
                                          ? colors.income
                                          : colors.expense,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: pct,
                                minHeight: 7,
                                backgroundColor: colors.glassBorder,
                                valueColor:
                                    AlwaysStoppedAnimation<Color>(barColor),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  hideBalances
                                      ? Money.masked()
                                      : '${Money.format(st.spentMinor)} / ${Money.format(st.effectiveAllowanceMinor)}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                Text(
                                  hideBalances
                                      ? Money.masked()
                                      : 'Prev: ${Money.format(st.previousSpentMinor)}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodySmall
                                      ?.copyWith(color: colors.textSecondary),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],

            const SizedBox(height: 10),
            // 5. Selected Day Transactions
            Text(
              'Expenses on ${DateFormat('dd MMM yyyy').format(_selectedDay)} (${selectedDayTxs.length})',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
            const SizedBox(height: 10),
            if (selectedDayTxs.isEmpty)
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(16),
                child: Text(
                  'No expenses recorded on this day.',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: colors.textSecondary,
                      ),
                ),
              )
            else
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  children: [
                    for (var i = 0; i < selectedDayTxs.length; i++) ...[
                      if (i > 0) const Divider(height: 1, indent: 64),
                      Builder(
                        builder: (context) {
                          final tx = selectedDayTxs[i];
                          final cat = tx.categoryId != null
                              ? catById[tx.categoryId]
                              : null;
                          final acc = accountById[tx.accountId];
                          final catColor = cat != null
                              ? Color(cat.color)
                              : colors.expense;
                          return ListTile(
                            leading: CircleAvatar(
                              backgroundColor: catColor.withValues(alpha: 0.16),
                              child: Icon(
                                cat != null
                                    ? categoryIconFor(cat.icon)
                                    : Icons.receipt_long_rounded,
                                color: catColor,
                                size: 20,
                              ),
                            ),
                            title: Text(
                              tx.description?.isNotEmpty == true
                                  ? tx.description!
                                  : (cat?.name ?? 'Expense'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              '${acc?.name ?? 'Wallet'} • ${DateFormat('hh:mm a').format(tx.transactionAt)}',
                            ),
                            trailing: Text(
                              hideBalances
                                  ? Money.masked()
                                  : '-${Money.format(tx.amountMinor)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: colors.expense,
                              ),
                            ),
                            onTap: () => Navigator.of(context).push(
                              VaultaPageRoute(
                                builder: (_) =>
                                    TransactionDetailScreen(transaction: tx),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ComparisonBarRow extends StatelessWidget {
  const _ComparisonBarRow({
    required this.label,
    required this.amountText,
    required this.fraction,
    required this.color,
  });

  final String label;
  final String amountText;
  final double fraction;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
            Text(
              amountText,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: fraction.clamp(0.0, 1.0),
            minHeight: 8,
            backgroundColor: colors.glassBorder,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class _CalWeekday extends StatelessWidget {
  const _CalWeekday(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Expanded(
      child: Center(
        child: Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.textSecondary,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}
