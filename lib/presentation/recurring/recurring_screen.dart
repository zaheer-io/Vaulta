import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/recurring_rule.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/recurrence_engine.dart';
import '../transactions/transaction_detail_screen.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_popup_menu.dart';
import '../widgets/vaulta_toast.dart';
import 'add_edit_recurring_screen.dart';

enum _RecurringFilter { all, income, bills, subscriptions }

enum _CardMenuAction { payEarly, edit, togglePause, delete }

class RecurringScreen extends ConsumerStatefulWidget {
  const RecurringScreen({super.key});

  @override
  ConsumerState<RecurringScreen> createState() => _RecurringScreenState();
}

class _RecurringScreenState extends ConsumerState<RecurringScreen> {
  _RecurringFilter _filter = _RecurringFilter.all;

  @override
  void initState() {
    super.initState();
    Future.microtask(
      () => ref.read(recurringRepositoryProvider).ensureOpenOccurrences(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final rules = ref.watch(recurringRulesStreamProvider).value ??
        const <RecurringRuleEntity>[];
    final occurrences = ref.watch(recurringOccurrencesStreamProvider).value ??
        const <RecurringOccurrenceEntity>[];
    final salaries = ref.watch(salarySchedulesStreamProvider).value ??
        const <SalaryScheduleEntity>[];
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final accounts =
        ref.watch(accountsStreamProvider).value ?? const <Account>[];
    final txs = ref.watch(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final catById = {for (final c in categories) c.id: c};
    final accountNames = {for (final a in accounts) a.id: a.name};
    final hideBalances = ref.watch(privacyHideBalancesProvider);

    final subSummary = RecurrenceEngine.analyzeSubscriptions(rules);
    final now = DateTime.now();

    final incomeRules = rules
        .where((r) => r.type == RecurringRuleType.expectedIncome)
        .toList();
    final expenseRules = rules
        .where((r) => r.type == RecurringRuleType.expectedExpense)
        .toList();
    final manualBillRules =
        expenseRules.where((r) => !r.autoCreateEnabled).toList();
    final autoDebitRules =
        expenseRules.where((r) => r.autoCreateEnabled).toList();

    final dueSoonMinor = occurrences
        .where(
          (o) =>
              (o.status == OccurrenceStatus.upcoming ||
                  o.status == OccurrenceStatus.overdue) &&
              o.dueDate.difference(now).inDays <= 7 &&
              expenseRules.any((r) => r.id == o.recurringRuleId),
        )
        .fold<int>(0, (sum, o) => sum + o.expectedAmountMinor);
    final expectedIncomeMinor = salaries
            .where((s) => s.status == RecurringStatus.active)
            .fold<int>(0, (sum, s) => sum + s.expectedAmountMinor) +
        incomeRules
            .where((r) => r.status == RecurringStatus.active)
            .fold<int>(0, (sum, r) => sum + r.amountMinor);

    final showIncomeSection =
        (_filter == _RecurringFilter.all ||
            _filter == _RecurringFilter.income) &&
        (salaries.isNotEmpty || incomeRules.isNotEmpty);
    final showBillsSection =
        (_filter == _RecurringFilter.all ||
            _filter == _RecurringFilter.bills) &&
        manualBillRules.isNotEmpty;
    final showSubsSection =
        (_filter == _RecurringFilter.all ||
            _filter == _RecurringFilter.subscriptions) &&
        autoDebitRules.isNotEmpty;

    final totalCount = salaries.length + rules.length;
    final incomeCount = salaries.length + incomeRules.length;
    final billsCount = manualBillRules.length;
    final subsCount = autoDebitRules.length;

    Widget buildRuleCard(RecurringRuleEntity rule) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: _RecurringRuleCard(
          rule: rule,
          category: catById[rule.categoryId],
          openOccurrence: occurrences
              .where(
                (o) =>
                    o.recurringRuleId == rule.id &&
                    (o.status == OccurrenceStatus.upcoming ||
                        o.status == OccurrenceStatus.overdue),
              )
              .firstOrNull,
          hideBalances: hideBalances,
          onTap: () => _openRuleDetailsSheet(
            context,
            rule,
            catById[rule.categoryId],
            occurrences.where((o) => o.recurringRuleId == rule.id).toList(),
            txs,
            accountNames,
            hideBalances,
          ),
          onMarkPaid: (occId) =>
              ref.read(recurringRepositoryProvider).markOccurrencePaid(occId),
          onSkip: (occId) =>
              ref.read(recurringRepositoryProvider).skipOccurrence(occId),
          onEdit: () => _openEditRuleSheet(context, rule),
          onDelete: () => _confirmDeleteRule(context, rule),
          onTogglePause: () => ref
              .read(recurringRepositoryProvider)
              .setRuleStatus(
                rule.id,
                rule.status == RecurringStatus.active
                    ? RecurringStatus.paused
                    : RecurringStatus.active,
              ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Salary & Recurring',
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            FilledButton.tonalIcon(
              onPressed: () => _openAddSheet(context),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('New'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final f in _RecurringFilter.values) ...[
                Builder(
                  builder: (context) {
                    final selected = _filter == f;
                    final (label, count) = switch (f) {
                      _RecurringFilter.all => ('All', totalCount),
                      _RecurringFilter.income => ('Salary & In', incomeCount),
                      _RecurringFilter.bills => ('Bills & EMIs', billsCount),
                      _RecurringFilter.subscriptions =>
                        ('Subscriptions', subsCount),
                    };
                    return GestureDetector(
                      onTap: () => setState(() => _filter = f),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: selected
                              ? colors.primaryAccent
                              : colors.glassSurface,
                          borderRadius: BorderRadius.circular(VaultaRadii.pill),
                          border: Border.all(
                            color: selected
                                ? colors.primaryAccent
                                : colors.glassBorder,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              label,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: selected
                                    ? Colors.white
                                    : colors.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: selected
                                    ? Colors.white.withValues(alpha: 0.22)
                                    : colors.glassBorder.withValues(alpha: 0.5),
                                borderRadius:
                                    BorderRadius.circular(VaultaRadii.pill),
                              ),
                              child: Text(
                                '$count',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  color: selected
                                      ? Colors.white
                                      : colors.textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Subscription & Recurring Cost Analysis Hero Card
        if (subSummary.activeCount > 0 || expectedIncomeMinor > 0) ...[
          GlassCard(
            elevated: true,
            borderRadius: VaultaRadii.featureCard,
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: colors.expense.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.autorenew_rounded,
                            size: 18,
                            color: colors.expense,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Recurring Monthly Outflow',
                              style: Theme.of(context)
                                  .textTheme
                                  .bodyMedium
                                  ?.copyWith(fontWeight: FontWeight.w700),
                            ),
                            Text(
                              'Fixed bills, EMIs & subscriptions',
                              style: Theme.of(context)
                                  .textTheme
                                  .labelSmall
                                  ?.copyWith(color: colors.textSecondary),
                            ),
                          ],
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryAccent.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                      child: Text(
                        '${subSummary.activeCount} Active',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: colors.primaryAccent,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  hideBalances
                      ? Money.masked()
                      : Money.format(subSummary.monthlyEquivalentMinor),
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        color: colors.expense,
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 14),
                const Divider(height: 1),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _SummaryMiniStat(
                        label: 'Yearly Est.',
                        value: hideBalances
                            ? Money.masked()
                            : Money.format(
                                subSummary.annualEquivalentMinor,
                                trimTrailingZeroDecimals: true,
                              ),
                        color: colors.textPrimary,
                      ),
                    ),
                    Expanded(
                      child: _SummaryMiniStat(
                        label: 'Due (7d)',
                        value: hideBalances
                            ? Money.masked()
                            : Money.format(
                                dueSoonMinor,
                                trimTrailingZeroDecimals: true,
                              ),
                        color: dueSoonMinor > 0
                            ? colors.warning
                            : colors.textSecondary,
                      ),
                    ),
                    Expanded(
                      child: _SummaryMiniStat(
                        label: 'Expected In',
                        value: hideBalances
                            ? Money.masked()
                            : Money.format(
                                expectedIncomeMinor,
                                trimTrailingZeroDecimals: true,
                              ),
                        color: colors.income,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        if (salaries.isEmpty && rules.isEmpty)
          GlassCard(
            elevated: true,
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                Icon(
                  Icons.event_repeat_rounded,
                  size: 40,
                  color: colors.primaryAccent,
                ),
                const SizedBox(height: 10),
                Text(
                  'No recurring schedules yet',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Track salary dates, bills, and 28-day mobile or OTT subscriptions with automatic reminders.',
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
                  onPressed: () => _openAddSheet(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add Schedule'),
                ),
              ],
            ),
          ),

        if (showIncomeSection) ...[
          _RecurringSectionHeader(
            title: 'Expected Income & Salary',
            count: incomeCount,
            color: colors.income,
          ),
          const SizedBox(height: 8),
          for (final s in salaries) ...[
            _SalaryCard(
              salary: s,
              isOverdue: RecurrenceEngine.isOverdue(s.nextDueDate, now),
              hideBalances: hideBalances,
              onTap: () => _openSalaryDetailsSheet(
                context,
                s,
                txs,
                accountNames,
                hideBalances,
              ),
              onConfirmReceived: () => _confirmSalaryDialog(context, s),
              onEdit: () => _openEditSalarySheet(context, s),
              onDelete: () => _confirmDeleteSalary(context, s),
              onTogglePause: () => ref
                  .read(recurringRepositoryProvider)
                  .setSalaryStatus(
                    s.id,
                    s.status == RecurringStatus.active
                        ? RecurringStatus.paused
                        : RecurringStatus.active,
                  ),
            ),
            const SizedBox(height: 10),
          ],
          for (final rule in incomeRules) buildRuleCard(rule),
          const SizedBox(height: 8),
        ],

        if (showBillsSection) ...[
          _RecurringSectionHeader(
            title: 'Bills & EMIs',
            count: billsCount,
            color: colors.expense,
          ),
          const SizedBox(height: 8),
          for (final rule in manualBillRules) buildRuleCard(rule),
          const SizedBox(height: 8),
        ],

        if (showSubsSection) ...[
          _RecurringSectionHeader(
            title: 'Subscriptions & Auto-Debit',
            count: subsCount,
            color: colors.primaryAccent,
          ),
          const SizedBox(height: 8),
          for (final rule in autoDebitRules) buildRuleCard(rule),
        ],

        if ((salaries.isNotEmpty || rules.isNotEmpty) &&
            !showIncomeSection &&
            !showBillsSection &&
            !showSubsSection)
          GlassCard(
            level: GlassSurfaceLevel.standard,
            padding: const EdgeInsets.all(20),
            child: Center(
              child: Text(
                'No schedules in this category yet.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colors.textSecondary,
                    ),
              ),
            ),
          ),
      ],
    );
  }

  Future<void> _confirmSalaryDialog(
    BuildContext context,
    SalaryScheduleEntity salary,
  ) async {
    final amountCtrl = TextEditingController(
      text: (salary.expectedAmountMinor / 100).toStringAsFixed(2),
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Confirm ${salary.name}'),
        content: TextField(
          controller: amountCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Actual Received Amount',
            prefixText: '${Money.displaySymbol} ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Mark Received'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        final actualMinor = Money.parseToMinor(amountCtrl.text.trim());
        await ref.read(recurringRepositoryProvider).confirmSalaryReceived(
              salary.id,
              actualAmountMinor: actualMinor,
            );
      } catch (e) {
        if (context.mounted) {
          VaultaToast.error(context, 'Error: $e');
        }
      }
    }
  }

  Future<void> _confirmDeleteRule(
    BuildContext context,
    RecurringRuleEntity rule,
  ) async {
    final colors = context.vaultaColors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Schedule?'),
        content: Text('Remove "${rule.name}" from recurring schedules?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(recurringRepositoryProvider).deleteRule(rule.id);
      if (context.mounted) {
        VaultaToast.info(context, 'Schedule deleted');
      }
    }
  }

  Future<void> _confirmDeleteSalary(
    BuildContext context,
    SalaryScheduleEntity salary,
  ) async {
    final colors = context.vaultaColors;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Salary Schedule?'),
        content: Text('Remove "${salary.name}" from salary schedules?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: colors.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await ref.read(recurringRepositoryProvider).deleteSalarySchedule(salary.id);
      if (context.mounted) {
        VaultaToast.info(context, 'Schedule deleted');
      }
    }
  }

  Future<void> _openAddSheet(BuildContext context) async {
    await Navigator.of(context).push(
      VaultaPageRoute(builder: (_) => const AddEditRecurringScreen()),
    );
  }

  Future<void> _openEditRuleSheet(
    BuildContext context,
    RecurringRuleEntity rule,
  ) async {
    await Navigator.of(context).push(
      VaultaPageRoute(
        builder: (_) => AddEditRecurringScreen(existingRule: rule),
      ),
    );
  }

  Future<void> _openEditSalarySheet(
    BuildContext context,
    SalaryScheduleEntity salary,
  ) async {
    await Navigator.of(context).push(
      VaultaPageRoute(
        builder: (_) => AddEditRecurringScreen(existingSalary: salary),
      ),
    );
  }

  Future<void> _openRuleDetailsSheet(
    BuildContext context,
    RecurringRuleEntity rule,
    CategoryEntity? category,
    List<RecurringOccurrenceEntity> ruleOccurrences,
    List<TransactionRecord> txs,
    Map<String, String> accountNames,
    bool hideBalances,
  ) async {
    final sortedOccs = List<RecurringOccurrenceEntity>.from(ruleOccurrences)
      ..sort((a, b) => b.dueDate.compareTo(a.dueDate));
    final paidOccs = sortedOccs
        .where((o) => o.status == OccurrenceStatus.paid)
        .toList();
    final lastPaid = paidOccs.firstOrNull;
    final openOcc = sortedOccs
        .where(
          (o) =>
              o.status == OccurrenceStatus.upcoming ||
              o.status == OccurrenceStatus.overdue,
        )
        .firstOrNull;
    final isExpense = rule.type == RecurringRuleType.expectedExpense;
    final catColor = category != null
        ? Color(category.color)
        : (isExpense
            ? context.vaultaColors.expense
            : context.vaultaColors.income);

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) {
        final colors = ctx.vaultaColors;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
              ),
              child: GlassCard(
                elevated: true,
                borderRadius: VaultaRadii.sheet,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                          color: colors.textSecondary.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor: catColor.withValues(alpha: 0.16),
                          child: Icon(
                            category != null
                                ? categoryIconFor(category.icon)
                                : Icons.receipt_long_rounded,
                            color: catColor,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rule.name,
                                style: Theme.of(ctx).textTheme.titleLarge,
                              ),
                              Text(
                                '${_frequencyLabel(rule.frequency, rule.intervalValue)} • ${accountNames[rule.accountId] ?? 'Wallet'}',
                                style: Theme.of(ctx).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        Text(
                          hideBalances
                              ? Money.masked()
                              : Money.format(rule.amountMinor),
                          style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                                color: isExpense ? colors.expense : colors.income,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // Last Paid / Last Received Highlight
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.textSecondary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            lastPaid != null
                                ? Icons.check_circle_rounded
                                : Icons.schedule_rounded,
                            color: lastPaid != null
                                ? colors.income
                                : colors.textSecondary,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isExpense ? 'Last Paid' : 'Last Received',
                                  style: Theme.of(ctx).textTheme.labelMedium,
                                ),
                                Text(
                                  lastPaid != null
                                      ? '${DateFormat('dd MMM yyyy').format(lastPaid.completedAt ?? lastPaid.dueDate)} • ${hideBalances ? Money.masked() : Money.format(lastPaid.expectedAmountMinor)}'
                                      : 'No payments recorded yet',
                                  style: Theme.of(ctx)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontSize: 14),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Next Due',
                                style: Theme.of(ctx).textTheme.labelMedium,
                              ),
                              Text(
                                DateFormat('dd MMM').format(rule.nextDueDate),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: colors.primaryAccent,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Schedule History',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: sortedOccs.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Text(
                                'No schedule occurrences yet.',
                                style: Theme.of(ctx).textTheme.bodyMedium,
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: sortedOccs.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, idx) {
                                final occ = sortedOccs[idx];
                                final statusColor = switch (occ.status) {
                                  OccurrenceStatus.paid => colors.income,
                                  OccurrenceStatus.overdue => colors.warning,
                                  OccurrenceStatus.skipped =>
                                    colors.textSecondary,
                                  OccurrenceStatus.cancelled => colors.danger,
                                  OccurrenceStatus.upcoming =>
                                    colors.primaryAccent,
                                };
                                final linkedTx = occ.linkedTransactionId != null
                                    ? txs
                                        .where(
                                          (t) =>
                                              t.id == occ.linkedTransactionId,
                                        )
                                        .firstOrNull
                                    : null;
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    occ.status == OccurrenceStatus.paid
                                        ? Icons.check_circle_outline_rounded
                                        : (occ.status ==
                                                OccurrenceStatus.skipped
                                            ? Icons.skip_next_rounded
                                            : Icons.event_rounded),
                                    color: statusColor,
                                    size: 20,
                                  ),
                                  title: Text(
                                    DateFormat('dd MMM yyyy')
                                        .format(occ.dueDate),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    occ.status.name.toUpperCase(),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: statusColor,
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        hideBalances
                                            ? Money.masked()
                                            : Money.format(
                                                occ.expectedAmountMinor,
                                              ),
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (linkedTx != null) ...[
                                        const SizedBox(width: 4),
                                        const Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                        ),
                                      ],
                                    ],
                                  ),
                                  onTap: linkedTx == null
                                      ? null
                                      : () {
                                          Navigator.pop(ctx);
                                          Navigator.of(context).push(
                                            VaultaPageRoute(
                                              builder: (_) =>
                                                  TransactionDetailScreen(
                                                transaction: linkedTx,
                                              ),
                                            ),
                                          );
                                        },
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        if (openOcc != null &&
                            rule.status == RecurringStatus.active) ...[
                          Expanded(
                            child: FilledButton(
                              onPressed: () async {
                                await ref
                                    .read(recurringRepositoryProvider)
                                    .markOccurrencePaid(openOcc.id);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              child: Text(
                                isExpense ? 'Mark Paid' : 'Mark Received',
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _openEditRuleSheet(context, rule);
                            },
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Edit'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _openSalaryDetailsSheet(
    BuildContext context,
    SalaryScheduleEntity salary,
    List<TransactionRecord> txs,
    Map<String, String> accountNames,
    bool hideBalances,
  ) async {
    final matchingTxs = txs
        .where(
          (t) =>
              t.deletedAt == null &&
              t.type == TransactionType.income &&
              (t.description ?? '').trim().toLowerCase() ==
                  salary.name.trim().toLowerCase(),
        )
        .toList()
      ..sort((a, b) => b.transactionAt.compareTo(a.transactionAt));
    final lastTx = matchingTxs.firstOrNull;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (ctx) {
        final colors = ctx.vaultaColors;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
              ),
              child: GlassCard(
                elevated: true,
                borderRadius: VaultaRadii.sheet,
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                          color: colors.textSecondary.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 22,
                          backgroundColor:
                              colors.income.withValues(alpha: 0.16),
                          child: Icon(
                            Icons.payments_rounded,
                            color: colors.income,
                            size: 22,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                salary.name,
                                style: Theme.of(ctx).textTheme.titleLarge,
                              ),
                              Text(
                                '${_frequencyLabel(salary.frequency, 1)} • ${accountNames[salary.accountId] ?? 'Wallet'}',
                                style: Theme.of(ctx).textTheme.bodyMedium,
                              ),
                            ],
                          ),
                        ),
                        Text(
                          hideBalances
                              ? Money.masked()
                              : '+${Money.format(salary.expectedAmountMinor)}',
                          style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                                color: colors.income,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: colors.textSecondary.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            lastTx != null
                                ? Icons.check_circle_rounded
                                : Icons.schedule_rounded,
                            color: lastTx != null
                                ? colors.income
                                : colors.textSecondary,
                            size: 20,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Last Received',
                                  style: Theme.of(ctx).textTheme.labelMedium,
                                ),
                                Text(
                                  lastTx != null
                                      ? '${DateFormat('dd MMM yyyy').format(lastTx.transactionAt)} • ${hideBalances ? Money.masked() : Money.format(lastTx.amountMinor)}'
                                      : 'No salary receipts recorded yet',
                                  style: Theme.of(ctx)
                                      .textTheme
                                      .titleMedium
                                      ?.copyWith(fontSize: 14),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Next Expected',
                                style: Theme.of(ctx).textTheme.labelMedium,
                              ),
                              Text(
                                DateFormat('dd MMM').format(salary.nextDueDate),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: colors.income,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Receipt History',
                      style: Theme.of(ctx).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Flexible(
                      child: matchingTxs.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Text(
                                'No salary transactions recorded yet.',
                                style: Theme.of(ctx).textTheme.bodyMedium,
                              ),
                            )
                          : ListView.separated(
                              shrinkWrap: true,
                              itemCount: matchingTxs.length,
                              separatorBuilder: (_, _) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, idx) {
                                final tx = matchingTxs[idx];
                                return ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(
                                    Icons.check_circle_outline_rounded,
                                    color: colors.income,
                                    size: 20,
                                  ),
                                  title: Text(
                                    DateFormat('dd MMM yyyy')
                                        .format(tx.transactionAt),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Text(
                                    accountNames[tx.accountId] ?? 'Received',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        hideBalances
                                            ? Money.masked()
                                            : '+${Money.format(tx.amountMinor)}',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: colors.income,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        size: 18,
                                      ),
                                    ],
                                  ),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    Navigator.of(context).push(
                                      VaultaPageRoute(
                                        builder: (_) => TransactionDetailScreen(
                                          transaction: tx,
                                        ),
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        if (salary.status == RecurringStatus.active) ...[
                          Expanded(
                            child: FilledButton(
                              onPressed: () {
                                Navigator.pop(ctx);
                                _confirmSalaryDialog(context, salary);
                              },
                              child: const Text('Mark Received'),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () {
                              Navigator.pop(ctx);
                              _openEditSalarySheet(context, salary);
                            },
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: const Text('Edit'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

String _frequencyLabel(RecurrenceFrequency f, int intervalValue) {
  switch (f) {
    case RecurrenceFrequency.daily:
      return intervalValue > 1 ? 'Every $intervalValue days' : 'Daily';
    case RecurrenceFrequency.weekly:
      return intervalValue > 1 ? 'Every $intervalValue weeks' : 'Weekly';
    case RecurrenceFrequency.biWeekly:
      return 'Every 2 weeks';
    case RecurrenceFrequency.monthly:
      return intervalValue > 1 ? 'Every $intervalValue months' : 'Monthly';
    case RecurrenceFrequency.biMonthly:
      return 'Every 2 months';
    case RecurrenceFrequency.quarterly:
      return 'Quarterly';
    case RecurrenceFrequency.halfYearly:
      return 'Half-Yearly';
    case RecurrenceFrequency.yearly:
      return 'Yearly';
    case RecurrenceFrequency.customDays:
      return 'Every $intervalValue days';
  }
}

String _dueCountdown(DateTime dueDate) {
  final today = DateTime.now();
  final d0 = DateTime(today.year, today.month, today.day);
  final d1 = DateTime(dueDate.year, dueDate.month, dueDate.day);
  final diff = d1.difference(d0).inDays;
  if (diff < 0) return 'Overdue by ${-diff}d';
  if (diff == 0) return 'Due today';
  if (diff == 1) return 'Due tomorrow';
  return 'In $diff days';
}

class _SalaryCard extends StatelessWidget {
  const _SalaryCard({
    required this.salary,
    required this.isOverdue,
    required this.hideBalances,
    required this.onTap,
    required this.onConfirmReceived,
    required this.onTogglePause,
    required this.onEdit,
    required this.onDelete,
  });

  final SalaryScheduleEntity salary;
  final bool isOverdue;
  final bool hideBalances;
  final VoidCallback onTap;
  final VoidCallback onConfirmReceived;
  final VoidCallback onTogglePause;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final paused = salary.status != RecurringStatus.active;
    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: colors.income.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.payments_rounded,
                  color: colors.income,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      salary.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Next: ${DateFormat('dd MMM yyyy').format(salary.nextDueDate)} • ${_dueCountdown(salary.nextDueDate)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: isOverdue && !paused
                                ? colors.warning
                                : colors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                hideBalances
                    ? Money.masked()
                    : '+${Money.format(salary.expectedAmountMinor)}',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: colors.income,
                      fontWeight: FontWeight.w800,
                    ),
              ),
              VaultaPopupMenu<_CardMenuAction>(
                onSelected: (action) {
                  switch (action) {
                    case _CardMenuAction.payEarly:
                      break;
                    case _CardMenuAction.edit:
                      onEdit();
                    case _CardMenuAction.togglePause:
                      onTogglePause();
                    case _CardMenuAction.delete:
                      onDelete();
                  }
                },
                items: [
                  const VaultaMenuItem(
                    value: _CardMenuAction.edit,
                    label: 'Edit',
                    icon: Icons.edit_outlined,
                  ),
                  VaultaMenuItem(
                    value: _CardMenuAction.togglePause,
                    label: paused ? 'Resume' : 'Pause',
                    icon: paused
                        ? Icons.play_circle_outline_rounded
                        : Icons.pause_circle_outline_rounded,
                  ),
                  const VaultaMenuItem(
                    value: _CardMenuAction.delete,
                    label: 'Delete',
                    icon: Icons.delete_outline_rounded,
                    isDestructive: true,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: (paused
                          ? colors.textSecondary
                          : (isOverdue ? colors.warning : colors.income))
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                ),
                child: Text(
                  paused
                      ? 'Paused'
                      : (isOverdue
                          ? 'Pending / Overdue'
                          : _dueCountdown(salary.nextDueDate)),
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: paused
                        ? colors.textSecondary
                        : (isOverdue ? colors.warning : colors.income),
                  ),
                ),
              ),
              const Spacer(),
              if (!paused)
                FilledButton.icon(
                  onPressed: onConfirmReceived,
                  style: FilledButton.styleFrom(
                    backgroundColor: colors.income,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                  ),
                  icon: const Icon(Icons.check_rounded, size: 16),
                  label: const Text('Mark Received'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecurringRuleCard extends StatelessWidget {
  const _RecurringRuleCard({
    required this.rule,
    this.category,
    required this.openOccurrence,
    required this.hideBalances,
    required this.onTap,
    required this.onMarkPaid,
    required this.onSkip,
    required this.onEdit,
    required this.onDelete,
    required this.onTogglePause,
  });

  final RecurringRuleEntity rule;
  final CategoryEntity? category;
  final RecurringOccurrenceEntity? openOccurrence;
  final bool hideBalances;
  final VoidCallback onTap;
  final ValueChanged<String> onMarkPaid;
  final ValueChanged<String> onSkip;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onTogglePause;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isExpense = rule.type == RecurringRuleType.expectedExpense;
    final accent = isExpense ? colors.expense : colors.income;
    final paused = rule.status != RecurringStatus.active;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueDay = DateTime(
      rule.nextDueDate.year,
      rule.nextDueDate.month,
      rule.nextDueDate.day,
    );
    final daysUntilDue = dueDay.difference(today).inDays;
    final overdue = daysUntilDue < 0;
    final isActionableDue = daysUntilDue <= 7;
    final catColor = category != null ? Color(category!.color) : accent;

    final Color statusColor;
    final String statusText;
    if (paused) {
      statusColor = colors.textSecondary;
      statusText = 'Paused';
    } else if (daysUntilDue < 0) {
      statusColor = colors.expense;
      statusText = 'Overdue by ${-daysUntilDue}d';
    } else if (daysUntilDue == 0) {
      statusColor = colors.warning;
      statusText = 'Due Today';
    } else if (daysUntilDue <= 7) {
      statusColor = colors.primaryAccent;
      statusText = 'Due in ${daysUntilDue}d';
    } else {
      statusColor = colors.income;
      statusText =
          'Up to date • Next ${DateFormat('dd MMM').format(rule.nextDueDate)}';
    }

    return GlassCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: catColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  category != null
                      ? categoryIconFor(category!.icon)
                      : Icons.receipt_long_rounded,
                  color: catColor,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rule.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${_frequencyLabel(rule.frequency, rule.intervalValue)} • Next ${DateFormat('dd MMM').format(rule.nextDueDate)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: overdue && !paused
                                ? colors.warning
                                : colors.textSecondary,
                          ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                hideBalances
                    ? Money.masked()
                    : '${isExpense ? '-' : '+'}${Money.format(rule.amountMinor)}',
                style: Theme.of(context)
                    .textTheme
                    .titleMedium
                    ?.copyWith(color: accent, fontWeight: FontWeight.w800),
              ),
              VaultaPopupMenu<_CardMenuAction>(
                onSelected: (action) {
                  switch (action) {
                    case _CardMenuAction.payEarly:
                      if (openOccurrence != null) {
                        onMarkPaid(openOccurrence!.id);
                      }
                    case _CardMenuAction.edit:
                      onEdit();
                    case _CardMenuAction.togglePause:
                      onTogglePause();
                    case _CardMenuAction.delete:
                      onDelete();
                  }
                },
                items: [
                  if (!paused && openOccurrence != null && !isActionableDue)
                    VaultaMenuItem(
                      value: _CardMenuAction.payEarly,
                      label: isExpense ? 'Pay Next Cycle Early' : 'Record Early',
                      icon: Icons.fast_forward_rounded,
                    ),
                  const VaultaMenuItem(
                    value: _CardMenuAction.edit,
                    label: 'Edit',
                    icon: Icons.edit_outlined,
                  ),
                  VaultaMenuItem(
                    value: _CardMenuAction.togglePause,
                    label: paused ? 'Resume' : 'Pause',
                    icon: paused
                        ? Icons.play_circle_outline_rounded
                        : Icons.pause_circle_outline_rounded,
                  ),
                  const VaultaMenuItem(
                    value: _CardMenuAction.delete,
                    label: 'Delete',
                    icon: Icons.delete_outline_rounded,
                    isDestructive: true,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                ),
                child: Text(
                  statusText,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: statusColor,
                  ),
                ),
              ),
              if (rule.autoCreateEnabled && !paused)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: colors.primaryAccent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.bolt_rounded,
                        size: 13,
                        color: colors.primaryAccent,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        'Auto-Debit',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.primaryAccent,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (!paused && openOccurrence != null && isActionableDue) ...[
            const Divider(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => onSkip(openOccurrence!.id),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    child: const Text('Skip'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: () => onMarkPaid(openOccurrence!.id),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: Colors.white,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                    ),
                    icon: const Icon(Icons.check_rounded, size: 16),
                    label: Text(isExpense ? 'Mark Paid' : 'Mark Received'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryMiniStat extends StatelessWidget {
  const _SummaryMiniStat({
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
        Text(label, style: Theme.of(context).textTheme.labelMedium),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
        ),
      ],
    );
  }
}

class _RecurringSectionHeader extends StatelessWidget {
  const _RecurringSectionHeader({
    required this.title,
    required this.count,
    required this.color,
  });

  final String title;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(VaultaRadii.pill),
          ),
          child: Text(
            '$count',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}
