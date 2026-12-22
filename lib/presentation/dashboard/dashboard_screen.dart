import 'package:fl_chart/fl_chart.dart';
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
import '../../domain/entities/budget.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/analytics_calculator.dart';
import '../../domain/usecases/balance_calculator.dart';
import '../ai/vaulta_ai_screen.dart';
import '../insights/insights_screen.dart';
import '../insights/smart_nudges_section.dart';
import '../profile/user_profile_screen.dart';
import '../transactions/add_transaction_screen.dart';
import '../transactions/transaction_detail_screen.dart';
import '../wallets/add_edit_account_screen.dart';
import '../widgets/currency_fx_sheet.dart';
import '../widgets/glass_card.dart';
import '../widgets/money_text.dart';
import 'dashboard_enhancements.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, this.onNavigateToTab});

  final ValueChanged<int>? onNavigateToTab;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _revealCtrl;
  DateTime _selectedMonth = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  void initState() {
    super.initState();
    _revealCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (MediaQuery.maybeDisableAnimationsOf(context) == true) {
        _revealCtrl.value = 1.0;
      } else {
        _revealCtrl.forward();
      }
    });
  }

  @override
  void dispose() {
    _revealCtrl.dispose();
    super.dispose();
  }

  Widget _staggerSection(double begin, double end, Widget child) {
    final disableAnim = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (disableAnim) return child;
    final anim = CurvedAnimation(
      parent: _revealCtrl,
      curve: Interval(begin, end, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (_, c) => Opacity(
        opacity: anim.value,
        child: Transform.translate(
          offset: Offset(0, 16 * (1 - anim.value)),
          child: c,
        ),
      ),
      child: child,
    );
  }

  void _cycleMonth(int delta) {
    setState(() {
      _selectedMonth = DateTime(_selectedMonth.year, _selectedMonth.month + delta);
    });
  }

  void _openAddOrWarn(
    BuildContext context,
    bool hasActiveWallet,
    TransactionType type,
  ) {
    if (!hasActiveWallet) {
      showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Wallet Required'),
          content: const Text(
            'Please add your first wallet (bank, cash, or card) before creating a transaction.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.of(context).push(
                  VaultaPageRoute(
                    builder: (_) => const AddEditAccountScreen(),
                  ),
                );
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add Wallet'),
            ),
          ],
        ),
      );
      return;
    }
    Navigator.of(context).push(
      VaultaPageRoute(
        builder: (_) => AddTransactionScreen(initialType: type),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final accountsAsync = ref.watch(accountsWithBalanceProvider);
    final txsAsync = ref.watch(transactionsStreamProvider);
    final catsAsync = ref.watch(categoriesStreamProvider);
    final hideBalances = ref.watch(privacyHideBalancesProvider);

    if ((!accountsAsync.hasValue && accountsAsync.isLoading) ||
        (!txsAsync.hasValue && txsAsync.isLoading)) {
      return const Center(child: CircularProgressIndicator());
    }

    final accountsWithBal = accountsAsync.value ?? const [];
    final activeWalletCount =
        accountsWithBal.where((e) => !e.account.isArchived).length;
    final allTxs = txsAsync.value ?? const <TransactionRecord>[];
    final categories = catsAsync.value ?? const <CategoryEntity>[];

    var totalAssets = 0;
    var totalLiabilities = 0;
    for (final item in accountsWithBal) {
      if (item.account.isArchived || !item.account.includeInTotal) continue;
      if (item.account.type.isLiability) {
        totalLiabilities += item.summary.currentBalanceMinor;
      } else {
        totalAssets += item.summary.currentBalanceMinor;
      }
    }

    final now = DateTime.now();
    final monthStart = VaultaDateUtils.startOfMonth(_selectedMonth);
    final monthEnd = VaultaDateUtils.endOfMonth(_selectedMonth);
    final monthTxs = AnalyticsCalculator.filterByRange(allTxs, monthStart, monthEnd);
    final cashflow = BalanceCalculator.computeCashflow(monthTxs);
    final incomeCount = monthTxs
        .where((t) => !t.isDeleted && t.type == TransactionType.income)
        .length;
    final expenseCount = monthTxs
        .where((t) => !t.isDeleted && t.type == TransactionType.expense)
        .length;
    final monthlySeries = AnalyticsCalculator.buildMonthlySeries(allTxs, now);
    final topCategories =
        AnalyticsCalculator.buildCategoryBreakdown(monthTxs, categories);
    final recentTxs = allTxs.take(5).toList();
    final budgetStatuses = ref.watch(budgetStatusesProvider);
    final profile = ref.watch(userProfileProvider);
    final overallBudget = budgetStatuses
            .where(
              (s) =>
                  s.budget.budgetType == BudgetType.monthlyOverall &&
                  s.budget.effectiveCategoryIds.isEmpty,
            )
            .firstOrNull ??
        budgetStatuses
            .where((s) => s.budget.budgetType == BudgetType.monthlyOverall)
            .firstOrNull;
    final hour = now.hour;
    final greeting = hour >= 5 && hour < 12
        ? 'Good morning'
        : hour >= 12 && hour < 17
            ? 'Good afternoon'
            : hour >= 17 && hour < 22
                ? 'Good evening'
                : 'Good late night';

    final maxBudgetUsage = budgetStatuses.isEmpty
        ? 0.0
        : budgetStatuses
            .map((b) => b.usagePercent)
            .reduce((a, b) => a > b ? a : b);
    final anyOverBudget = budgetStatuses.any((b) => b.isOverBudget);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 120),
      children: [
        // Compact User Profile Greeting
        _staggerSection(
          0.0,
          0.55,
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.of(context).push(
              VaultaPageRoute(builder: (_) => const UserProfileScreen()),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: Color(profile.avatarColor),
                    child: Text(
                      profile.initials,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$greeting, ${profile.displayName}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          profile.tagline,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.chevron_right_rounded,
                    color: colors.textSecondary,
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        // Metallic Deep-Navy -> Electric-Blue -> Slate Hero Balance Card
        _staggerSection(
          0.12,
          0.72,
          RepaintBoundary(
            child: GlassCard(
              elevated: true,
              borderRadius: VaultaRadii.featureCard,
              padding: const EdgeInsets.all(22),
            gradientColors: const [
              Color(0xFF1E40AF),
              Color(0xFF2563EB),
              Color(0xFF0F172A),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Total Balance',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              color: Colors.white.withValues(alpha: 0.88),
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GestureDetector(
                            onTap: () => _cycleMonth(-1),
                            child: const Icon(
                              Icons.chevron_left_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text(
                              DateFormat('MMM yyyy').format(_selectedMonth),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          GestureDetector(
                            onTap: () => _cycleMonth(1),
                            child: const Icon(
                              Icons.chevron_right_rounded,
                              color: Colors.white,
                              size: 16,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          ref.read(privacyHideBalancesProvider.notifier).toggle(),
                      icon: Icon(
                        hideBalances
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                        color: Colors.white,
                        size: 20,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                MoneyText(
                  minorUnits: totalAssets,
                  masked: hideBalances,
                  deemphasizeDecimals: true,
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                        color: Colors.white,
                        fontSize: 34,
                      ),
                ),
                if (totalLiabilities > 0) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Net Worth: ${hideBalances ? Money.masked() : Money.format(totalAssets - totalLiabilities)}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                NetWorthSparkline(
                  allTxs: allTxs,
                  currentNetWorthMinor: totalAssets - totalLiabilities,
                  hideBalances: hideBalances,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _HeroActionButton(
                        label: 'Add Income',
                        icon: Icons.arrow_downward_rounded,
                        onTap: () => _openAddOrWarn(
                          context,
                          accountsWithBal.any((e) => !e.account.isArchived),
                          TransactionType.income,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _HeroActionButton(
                        label: 'Add Expense',
                        icon: Icons.arrow_upward_rounded,
                        onTap: () => _openAddOrWarn(
                          context,
                          accountsWithBal.any((e) => !e.account.isArchived),
                          TransactionType.expense,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Bento "Overview" Grid: Full-width Accounts/Wallets + 2-column Reports & Budgets
        _staggerSection(
          0.25,
          0.90,
          Column(
            children: [
              GlassCard(
                onTap: () => widget.onNavigateToTab?.call(1),
                level: GlassSurfaceLevel.standard,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: colors.primaryAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(
                        Icons.account_balance_wallet_rounded,
                        color: colors.primaryAccent,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Accounts & Wallets',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            '$activeWalletCount active ${activeWalletCount == 1 ? 'wallet' : 'wallets'}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Text(
                      hideBalances
                          ? Money.masked()
                          : Money.format(totalAssets - totalLiabilities,
                              trimTrailingZeroDecimals: true),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: colors.textSecondary,
                      size: 18,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: GlassCard(
                      onTap: () => Navigator.of(context).push(
                        VaultaPageRoute(builder: (_) => const InsightsScreen()),
                      ),
                      level: GlassSurfaceLevel.standard,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.bar_chart_rounded,
                                size: 17,
                                color: colors.primaryAccent,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Reports',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Builder(
                            builder: (_) {
                              final totalFlow = cashflow.totalIncomeMinor +
                                  cashflow.totalExpenseMinor;
                              final incFrac = totalFlow > 0
                                  ? (cashflow.totalIncomeMinor / totalFlow)
                                      .clamp(0.08, 0.92)
                                  : 0.5;
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: SizedBox(
                                  height: 7,
                                  child: Row(
                                    children: [
                                      Expanded(
                                        flex: (incFrac * 100).round(),
                                        child: Container(color: colors.income),
                                      ),
                                      Expanded(
                                        flex: ((1 - incFrac) * 100).round(),
                                        child: Container(color: colors.expense),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 8),
                          Text(
                            hideBalances
                                ? 'Income vs Expense'
                                : '+${Money.format(cashflow.totalIncomeMinor, trimTrailingZeroDecimals: true)} / -${Money.format(cashflow.totalExpenseMinor, trimTrailingZeroDecimals: true)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(color: colors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GlassCard(
                      onTap: () => widget.onNavigateToTab?.call(2),
                      level: GlassSurfaceLevel.standard,
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                Icons.pie_chart_rounded,
                                size: 17,
                                color: anyOverBudget
                                    ? colors.expense
                                    : colors.income,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Budgets',
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w700),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: (maxBudgetUsage / 100).clamp(0.0, 1.0),
                              minHeight: 7,
                              backgroundColor:
                                  colors.textSecondary.withValues(alpha: 0.14),
                              color: anyOverBudget
                                  ? colors.expense
                                  : colors.primaryAccent,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            budgetStatuses.isEmpty
                                ? 'No budgets yet'
                                : (anyOverBudget
                                    ? '${budgetStatuses.length} active • ${maxBudgetUsage.toStringAsFixed(0)}% spent'
                                    : '${budgetStatuses.length} active • All on track'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .labelSmall
                                ?.copyWith(color: colors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              GlassCard(
                onTap: () => showCurrencySheet(context, initialTab: 1),
                level: GlassSurfaceLevel.standard,
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: colors.primaryAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        Icons.currency_exchange_rounded,
                        color: colors.primaryAccent,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Live FX & Currency',
                            style: Theme.of(context)
                                .textTheme
                                .titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            'Live exchange rates & two-way converter (${Money.displayCode})',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primaryAccent.withValues(alpha: 0.10),
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                      child: Text(
                        Money.displaySymbol,
                        style: TextStyle(
                          color: colors.primaryAccent,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: colors.textSecondary,
                      size: 18,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Contextual Smart Insight Pill (only shown when an actionable insight exists)
        Builder(
          builder: (context) {
            String? insightLabel;
            String? insightPrompt;

            final riskyBudgets = budgetStatuses
                .where((b) => b.usagePercent >= 80)
                .toList()
              ..sort((a, b) => b.usagePercent.compareTo(a.usagePercent));
            if (riskyBudgets.isNotEmpty) {
              final b = riskyBudgets.first;
              insightLabel =
                  '${b.budget.name} is at ${b.usagePercent.toStringAsFixed(0)}% of limit — Ask AI →';
              insightPrompt =
                  'My ${b.budget.name} budget is at ${b.usagePercent.toStringAsFixed(0)}%. Why am I spending so much here and how can I stay within limit?';
            } else if (topCategories.isNotEmpty &&
                topCategories.first.percentage >= 30) {
              final top = topCategories.first;
              insightLabel =
                  '${top.name} is ${top.percentage.toStringAsFixed(0)}% of this month\'s spend — Ask AI →';
              insightPrompt =
                  '${top.name} is ${top.percentage.toStringAsFixed(0)}% of this month\'s spend. Analyze why and suggest how to optimize it.';
            } else if (cashflow.totalIncomeMinor > 0 &&
                cashflow.totalExpenseMinor == 0) {
              insightLabel =
                  'Plan how to split this month\'s income — Ask AI →';
              insightPrompt =
                  'Create a practical salary allocation plan for my income this month across needs, bills/EMIs, budgets, and savings.';
            }

            if (insightLabel == null || insightPrompt == null) {
              return const SizedBox.shrink();
            }

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: GlassCard(
                onTap: () => Navigator.of(context).push(
                  VaultaPageRoute(
                    builder: (_) => VaultaAiScreen(initialPrompt: insightPrompt),
                  ),
                ),
                level: GlassSurfaceLevel.standard,
                borderRadius: VaultaRadii.pill,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.auto_awesome_rounded,
                      size: 16,
                      color: colors.primaryAccent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        insightLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.textPrimary,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        if (!accountsWithBal.any((e) => !e.account.isArchived)) ...[
          GlassCard(
            level: GlassSurfaceLevel.glass,
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    Icons.account_balance_wallet_outlined,
                    color: colors.warning,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'No Wallet Added Yet',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Add your first wallet to record income, expenses, or budgets.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: () => Navigator.of(context).push(
                    VaultaPageRoute(
                      builder: (_) => const AddEditAccountScreen(),
                    ),
                  ),
                  child: const Text('Add'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],

        if (budgetStatuses.isNotEmpty) ...[
          Builder(
            builder: (context) {
              final primary = overallBudget ?? budgetStatuses.first;
              final safeToday = primary.safeToSpendPerDay(now);
              final tomorrowSafe = primary.adjustedTomorrowPerDay(now);
              final overToday =
                  primary.todaySpentMinor > safeToday && safeToday > 0;
              return GlassCard(
                level: GlassSurfaceLevel.standard,
                borderRadius: VaultaRadii.pill,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                onTap: () => widget.onNavigateToTab?.call(2),
                child: Row(
                  children: [
                    Icon(
                      Icons.today_rounded,
                      size: 18,
                      color: overToday ? colors.warning : colors.income,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        hideBalances
                            ? 'Safe to spend today: ${Money.masked()}'
                            : 'Safe today: ${Money.format(safeToday, trimTrailingZeroDecimals: true)}/day',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                      ),
                    ),
                    if (tomorrowSafe > 0 && !hideBalances)
                      Text(
                        'Tomorrow ${Money.format(tomorrowSafe, trimTrailingZeroDecimals: true)}',
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: overToday
                                  ? colors.warning
                                  : colors.textSecondary,
                            ),
                      ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 14),
        ],

        // 2x2 Glassmorphic Summary Grid (↓ = incoming, ↑ = outgoing)
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                label: 'Income',
                value: hideBalances
                    ? Money.masked()
                    : Money.format(
                        cashflow.totalIncomeMinor,
                        trimTrailingZeroDecimals: true,
                      ),
                icon: Icons.arrow_downward_rounded,
                accent: colors.income,
                subtitle: '$incomeCount this month',
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _MetricTile(
                label: 'Expense',
                value: hideBalances
                    ? Money.masked()
                    : Money.format(
                        cashflow.totalExpenseMinor,
                        trimTrailingZeroDecimals: true,
                      ),
                icon: Icons.arrow_upward_rounded,
                accent: colors.expense,
                subtitle: '$expenseCount this month',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _MetricTile(
                label: 'Savings',
                value: hideBalances
                    ? Money.masked()
                    : Money.format(
                        cashflow.netSavingsMinor,
                        trimTrailingZeroDecimals: true,
                      ),
                icon: Icons.savings_rounded,
                accent: cashflow.netSavingsMinor >= 0
                    ? colors.income
                    : colors.danger,
                subtitle: cashflow.totalIncomeMinor > 0
                    ? '${cashflow.savingsRatePercent.toStringAsFixed(0)}% saved'
                    : (cashflow.netSavingsMinor < 0
                        ? 'Net deficit'
                        : 'This month'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: overallBudget != null
                  ? _MetricTile(
                      label: 'Budget Left',
                      value: hideBalances
                          ? Money.masked()
                          : Money.format(overallBudget.remainingMinor),
                      icon: Icons.pie_chart_rounded,
                      accent: overallBudget.isOverBudget
                          ? colors.expense
                          : colors.primaryAccent,
                      subtitle:
                          '${overallBudget.usagePercent.toStringAsFixed(0)}% used',
                    )
                  : _MetricTile(
                      label: 'Top Category',
                      value: topCategories.isEmpty
                          ? '—'
                          : topCategories.first.name,
                      icon: Icons.pie_chart_rounded,
                      accent: colors.primaryAccent,
                      subtitle: topCategories.isEmpty
                          ? 'No spend yet'
                          : (hideBalances
                              ? Money.masked()
                              : Money.format(topCategories.first.amountMinor)),
                    ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        SmartNudgesSection(
          maxItems: 2,
          hideBalances: hideBalances,
          onOpenBudgets: () => widget.onNavigateToTab?.call(2),
          onOpenInsights: () => Navigator.of(context).push(
            VaultaPageRoute(builder: (_) => const InsightsScreen()),
          ),
        ),
        OwedToMeCard(hideBalances: hideBalances),
        SavingsGoalsSection(hideBalances: hideBalances),

        // Empty State or Income vs Expense Chart
        if (allTxs.isEmpty)
          GlassCard(
            elevated: true,
            padding: const EdgeInsets.all(22),
            child: Column(
              children: [
                Icon(
                  Icons.auto_graph_rounded,
                  size: 40,
                  color: colors.primaryAccent,
                ),
                const SizedBox(height: 10),
                Text(
                  'No transactions recorded yet',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 6),
                Text(
                  'Tap Add Income or Add Expense above to see live cashflow charts and spending insights.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ],
            ),
          )
        else ...[
          GlassCard(
            onTap: () => Navigator.of(context).push(
              VaultaPageRoute(builder: (_) => const InsightsScreen()),
            ),
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Income vs Expense',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      'Insights >',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: colors.primaryAccent,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 165,
                  child: Semantics(
                    label:
                        'Six-month income versus expense bar chart. Current month income ${Money.format(cashflow.totalIncomeMinor)}, expense ${Money.format(cashflow.totalExpenseMinor)}.',
                    child: _IncomeExpenseBarChart(
                      series: monthlySeries,
                      incomeColor: colors.income,
                      expenseColor: colors.expense,
                      labelColor: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Recent Transactions',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              TextButton(
                onPressed: () => widget.onNavigateToTab?.call(3),
                child: const Text('View All'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final tx in recentTxs) ...[
            Builder(
              builder: (context) {
                final cat = categories
                    .where((c) => c.id == tx.categoryId)
                    .firstOrNull;
                final title = tx.description?.isNotEmpty == true
                    ? tx.description!
                    : (cat?.name ??
                        (tx.type == TransactionType.transfer ||
                                tx.type == TransactionType.creditCardSettlement
                            ? 'Transfer'
                            : 'Transaction'));
                final badgeColor = cat != null
                    ? Color(cat.color)
                    : _txColor(colors, tx.type);
                return GlassCard(
                  level: GlassSurfaceLevel.standard,
                  onTap: () => Navigator.of(context).push(
                    VaultaPageRoute(
                      builder: (_) =>
                          TransactionDetailScreen(transaction: tx),
                    ),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          cat != null
                              ? categoryIconFor(cat.icon)
                              : _txIcon(tx.type),
                          color: badgeColor,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: Theme.of(context).textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              cat != null && tx.description?.isNotEmpty == true
                                  ? '${cat.name} • ${DateFormat('dd MMM').format(tx.transactionAt)}'
                                  : DateFormat('dd MMM yyyy')
                                      .format(tx.transactionAt),
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                      Text(
                        hideBalances
                            ? Money.masked()
                            : _formattedTxAmount(tx),
                        style: Theme.of(context)
                            .textTheme
                            .titleMedium
                            ?.copyWith(color: _txColor(colors, tx.type)),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 8),
          ],
        ],
      ],
    );
  }

  Color _txColor(VaultaColors colors, TransactionType type) {
    switch (type) {
      case TransactionType.income:
        return colors.income;
      case TransactionType.expense:
        return colors.expense;
      case TransactionType.transfer:
      case TransactionType.creditCardSettlement:
      case TransactionType.adjustment:
        return colors.transfer;
    }
  }

  IconData _txIcon(TransactionType type) {
    switch (type) {
      case TransactionType.income:
        return Icons.arrow_downward_rounded;
      case TransactionType.expense:
        return Icons.arrow_upward_rounded;
      case TransactionType.transfer:
      case TransactionType.creditCardSettlement:
      case TransactionType.adjustment:
        return Icons.swap_horiz_rounded;
    }
  }

  String _formattedTxAmount(TransactionRecord tx) {
    final prefix = tx.type == TransactionType.income
        ? '+'
        : (tx.type == TransactionType.expense ? '-' : '');
    return '$prefix${Money.format(tx.amountMinor)}';
  }
}

class _HeroActionButton extends StatelessWidget {
  const _HeroActionButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white.withValues(alpha: 0.18),
      borderRadius: BorderRadius.circular(VaultaRadii.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(VaultaRadii.pill),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 16),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    this.subtitle,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, color: accent, size: 16),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: Theme.of(context).textTheme.titleLarge,
              maxLines: 1,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ],
        ],
      ),
    );
  }
}

class _IncomeExpenseBarChart extends StatelessWidget {
  const _IncomeExpenseBarChart({
    required this.series,
    required this.incomeColor,
    required this.expenseColor,
    required this.labelColor,
  });

  final List<MonthlySeriesPoint> series;
  final Color incomeColor;
  final Color expenseColor;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    return BarChart(
      BarChartData(
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          show: true,
          drawVerticalLine: false,
          getDrawingHorizontalLine: (_) => FlLine(
            color: labelColor.withValues(alpha: 0.16),
            strokeWidth: 1,
            dashArray: const [4, 4],
          ),
        ),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              getTitlesWidget: (value, meta) {
                if (value == 0) {
                  return Text(
                    '${Money.displaySymbol}0',
                    style: TextStyle(fontSize: 10, color: labelColor),
                  );
                }
                if (value >= 1000) {
                  return Text(
                    '${Money.displaySymbol}${(value / 1000).toStringAsFixed(value % 1000 == 0 ? 0 : 1)}k',
                    style: TextStyle(fontSize: 10, color: labelColor),
                  );
                }
                return Text(
                  '${Money.displaySymbol}${value.toInt()}',
                  style: TextStyle(fontSize: 10, color: labelColor),
                );
              },
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              getTitlesWidget: (value, _) {
                final idx = value.toInt();
                if (idx < 0 || idx >= series.length) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    DateFormat('MMM').format(series[idx].monthStart),
                    style: TextStyle(fontSize: 11, color: labelColor),
                  ),
                );
              },
            ),
          ),
        ),
        barGroups: [
          for (var i = 0; i < series.length; i++)
            BarChartGroupData(
              x: i,
              barsSpace: 4,
              barRods: [
                BarChartRodData(
                  toY: series[i].incomeMinor / 100.0,
                  color: incomeColor,
                  width: 8,
                  borderRadius: BorderRadius.circular(4),
                ),
                BarChartRodData(
                  toY: series[i].expenseMinor / 100.0,
                  color: expenseColor,
                  width: 8,
                  borderRadius: BorderRadius.circular(4),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

