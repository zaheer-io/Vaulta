import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/analytics_calculator.dart';
import '../../domain/usecases/balance_calculator.dart';
import '../widgets/glass_card.dart';

enum InsightsRange { thisMonth, lastMonth, threeMonths, year }

class InsightsScreen extends ConsumerStatefulWidget {
  const InsightsScreen({super.key});

  @override
  ConsumerState<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends ConsumerState<InsightsScreen> {
  InsightsRange _range = InsightsRange.thisMonth;
  bool _elapsedDaysComparison = false;
  int? _selectedSliceIndex;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final txs = ref.watch(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final cats =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final catById = {for (final c in cats) c.id: c};
    final accountsWithBal = ref.watch(accountsWithBalanceProvider).value ?? [];

    final now = DateTime.now();
    final (start, end) = _resolveRange(now);
    final filtered = AnalyticsCalculator.filterByRange(txs, start, end);
    final cashflow = BalanceCalculator.computeCashflow(filtered);
    final slices = AnalyticsCalculator.buildCategoryBreakdown(filtered, cats);
    final totalExpense =
        slices.fold<int>(0, (sum, s) => sum + s.amountMinor);
    final comparison = AnalyticsCalculator.compareMonths(
      txs,
      now,
      elapsedDaysOnly: _elapsedDaysComparison,
    );

    final daySpan = (end.difference(start).inDays + 1).clamp(1, 366);
    final avgDailyMinor = totalExpense ~/ daySpan;

    // Sparkline series (up to 7 buckets across the selected period)
    final dailySpendSeries = _buildSparkline(filtered, start, end, expenseOnly: true);
    final netFlowSeries = _buildSparkline(filtered, start, end, expenseOnly: false);

    // Month-over-month spend delta for badge
    final prevExp = comparison.previousExpenseMinor;
    final curExp = comparison.currentExpenseMinor;
    final spendDeltaPct = prevExp > 0
        ? (((curExp - prevExp) / prevExp) * 100).round()
        : (curExp > 0 ? 100 : 0);

    final selectedSlice = (_selectedSliceIndex != null &&
            _selectedSliceIndex! >= 0 &&
            _selectedSliceIndex! < slices.length)
        ? slices[_selectedSliceIndex!]
        : null;

    final activeAccounts =
        accountsWithBal.where((a) => !a.account.isArchived).toList();
    final maxBal = activeAccounts.fold<int>(
      1,
      (m, a) => a.summary.currentBalanceMinor.abs() > m
          ? a.summary.currentBalanceMinor.abs()
          : m,
    );

    final maxMonthCompare = math.max(
      1,
      math.max(comparison.currentExpenseMinor, comparison.previousExpenseMinor),
    );
    final monthDeltaMinor =
        comparison.currentExpenseMinor - comparison.previousExpenseMinor;

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Analytics & Reports')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            // 1. Unified Segmented Pill Control (Timeframe)
            _SegmentedPillTrack<InsightsRange>(
              values: InsightsRange.values,
              selected: _range,
              labelOf: _rangeLabel,
              onChanged: (r) => setState(() {
                _range = r;
                _selectedSliceIndex = null;
              }),
            ),
            const SizedBox(height: 16),

            // 2. Bento KPI Cards with Trend Sparklines & Delta Badges
            Row(
              children: [
                Expanded(
                  child: _InsightKpiCard(
                    label: 'Net Cash Flow',
                    value: Money.format(
                      cashflow.netSavingsMinor,
                      showSign: true,
                      trimTrailingZeroDecimals: true,
                    ),
                    accent: cashflow.netSavingsMinor >= 0
                        ? colors.income
                        : colors.expense,
                    subtitle: cashflow.totalIncomeMinor > 0
                        ? '${cashflow.savingsRatePercent.toStringAsFixed(0)}% savings rate'
                        : 'No income in period',
                    deltaBadge: cashflow.totalIncomeMinor > 0
                        ? '${cashflow.savingsRatePercent.toStringAsFixed(0)}% saved'
                        : null,
                    deltaPositive: cashflow.netSavingsMinor >= 0,
                    sparkline: netFlowSeries,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _InsightKpiCard(
                    label: 'Avg Daily Spend',
                    value: Money.format(
                      avgDailyMinor,
                      trimTrailingZeroDecimals: true,
                    ),
                    accent: colors.primaryAccent,
                    subtitle: '$daySpan-day window',
                    deltaBadge: prevExp > 0
                        ? '${spendDeltaPct >= 0 ? '+' : ''}$spendDeltaPct% vs last mo'
                        : null,
                    deltaPositive: spendDeltaPct <= 0,
                    sparkline: dailySpendSeries,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            // 3. Interactive Segmented Donut Ring (Rounded Caps) + Icon-Led Rows
            GlassCard(
              elevated: true,
              padding: const EdgeInsets.all(20),
              child: slices.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Column(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: colors.primaryAccent.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Icon(
                              Icons.pie_chart_outline_rounded,
                              size: 26,
                              color: colors.primaryAccent,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'No expenses in this period',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Log a spend or switch to Yearly view to see category breakdowns.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: colors.textSecondary),
                          ),
                          const SizedBox(height: 14),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  Theme.of(context).brightness == Brightness.dark
                                      ? colors.primaryAccent
                                      : const Color(0xFF111827),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius:
                                    BorderRadius.circular(VaultaRadii.pill),
                              ),
                            ),
                            onPressed: () => setState(() {
                              _range = InsightsRange.year;
                              _selectedSliceIndex = null;
                            }),
                            child: const Text('View This Year'),
                          ),
                        ],
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Spending by Category',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            if (selectedSlice != null)
                              GestureDetector(
                                onTap: () =>
                                    setState(() => _selectedSliceIndex = null),
                                child: Text(
                                  'Show Total',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: colors.primaryAccent,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 18),
                        Center(
                          child: SizedBox(
                            width: 196,
                            height: 196,
                            child: Semantics(
                              label:
                                  'Spending by category donut chart. Total expense ${Money.format(totalExpense)}.',
                              child: GestureDetector(
                                onTapUp: (details) {
                                  final idx = _hitTestDonut(
                                    details.localPosition,
                                    const Size(196, 196),
                                    slices,
                                  );
                                  setState(() {
                                    if (idx == null ||
                                        _selectedSliceIndex == idx) {
                                      _selectedSliceIndex = null;
                                    } else {
                                      _selectedSliceIndex = idx;
                                    }
                                  });
                                },
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    CustomPaint(
                                      size: const Size(196, 196),
                                      painter: _RoundedDonutPainter(
                                        slices: slices,
                                        selectedIndex: _selectedSliceIndex,
                                        trackColor: colors.glassBorder
                                            .withValues(alpha: 0.25),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 26,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            selectedSlice?.name ?? 'Total Spend',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            textAlign: TextAlign.center,
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelMedium
                                                ?.copyWith(
                                                  color: selectedSlice != null
                                                      ? Color(
                                                          selectedSlice.color,
                                                        )
                                                      : colors.textSecondary,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            Money.format(
                                              selectedSlice?.amountMinor ??
                                                  totalExpense,
                                              trimTrailingZeroDecimals: true,
                                            ),
                                            style: Theme.of(context)
                                                .textTheme
                                                .titleLarge
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                ),
                                          ),
                                          if (selectedSlice != null) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              '${selectedSlice.percentage.toStringAsFixed(0)}% of spend',
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: colors.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 18),
                        for (var i = 0; i < slices.length; i++) ...[
                          Builder(
                            builder: (context) {
                              final s = slices[i];
                              final cat = catById[s.categoryId];
                              final sliceColor = Color(s.color);
                              final isSelected = _selectedSliceIndex == i;
                              return InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () => setState(() {
                                  _selectedSliceIndex = isSelected ? null : i;
                                }),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 8,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? sliceColor.withValues(alpha: 0.10)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: sliceColor.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(11),
                                        ),
                                        child: Icon(
                                          categoryIconFor(cat?.icon),
                                          size: 18,
                                          color: sliceColor,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    s.name,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(context)
                                                        .textTheme
                                                        .bodyLarge
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                ),
                                                Text(
                                                  '${s.percentage.toStringAsFixed(0)}%',
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .labelMedium,
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  Money.format(s.amountMinor),
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .titleMedium,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(6),
                                              child: LinearProgressIndicator(
                                                value: (s.percentage / 100.0)
                                                    .clamp(0, 1),
                                                minHeight: 8,
                                                backgroundColor: colors
                                                    .textSecondary
                                                    .withValues(alpha: 0.12),
                                                valueColor:
                                                    AlwaysStoppedAnimation<
                                                        Color>(sliceColor),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          const SizedBox(height: 4),
                        ],
                      ],
                    ),
            ),
            const SizedBox(height: 16),

            // 4. Account Balances
            if (activeAccounts.isNotEmpty) ...[
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Account Balances',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 12),
                    for (final item in activeAccounts) ...[
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(item.account.name),
                          Text(
                            Money.format(item.summary.currentBalanceMinor),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(6),
                        child: LinearProgressIndicator(
                          value: (item.summary.currentBalanceMinor.abs() /
                                  maxBal)
                              .clamp(0.04, 1.0),
                          minHeight: 7,
                          backgroundColor:
                              colors.textSecondary.withValues(alpha: 0.12),
                          valueColor: AlwaysStoppedAnimation<Color>(
                            Color(item.account.colorValue),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],

            // 5. Visual Comparison Bar + Segmented Pace Toggle (Monthly Comparison)
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(18),
              borderRadius: VaultaRadii.card,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Monthly Comparison',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  _SegmentedPillTrack<bool>(
                    values: const [false, true],
                    selected: _elapsedDaysComparison,
                    labelOf: (v) => v ? 'Same Day Pace' : 'Full Month',
                    onChanged: (v) =>
                        setState(() => _elapsedDaysComparison = v),
                  ),
                  const SizedBox(height: 14),
                  _ComparisonBarRow(
                    label: 'This Month',
                    amountMinor: comparison.currentExpenseMinor,
                    maxMinor: maxMonthCompare,
                    color: colors.expense,
                  ),
                  const SizedBox(height: 10),
                  _ComparisonBarRow(
                    label: 'Previous Month',
                    amountMinor: comparison.previousExpenseMinor,
                    maxMinor: maxMonthCompare,
                    color: colors.primaryAccent.withValues(alpha: 0.65),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: (monthDeltaMinor > 0
                              ? colors.expense
                              : colors.income)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          monthDeltaMinor > 0
                              ? Icons.trending_up_rounded
                              : Icons.trending_down_rounded,
                          size: 16,
                          color: monthDeltaMinor > 0
                              ? colors.expense
                              : colors.income,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          monthDeltaMinor == 0
                              ? 'Same spend as last month'
                              : '${monthDeltaMinor > 0 ? '▲' : '▼'} ${Money.format(monthDeltaMinor.abs(), trimTrailingZeroDecimals: true)} ${monthDeltaMinor > 0 ? 'more' : 'less'} than last month',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: monthDeltaMinor > 0
                                ? colors.expense
                                : colors.income,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<double> _buildSparkline(
    List<TransactionRecord> txs,
    DateTime start,
    DateTime end, {
    required bool expenseOnly,
  }) {
    const buckets = 7;
    final totalMs = math.max(1, end.difference(start).inMilliseconds);
    final sums = List<double>.filled(buckets, 0);
    for (final t in txs) {
      if (t.deletedAt != null) continue;
      if (expenseOnly && t.type != TransactionType.expense) continue;
      final ratio =
          t.transactionAt.difference(start).inMilliseconds / totalMs;
      final idx = (ratio * buckets).floor().clamp(0, buckets - 1);
      if (expenseOnly) {
        sums[idx] += t.amountMinor / 100.0;
      } else {
        if (t.type == TransactionType.income) sums[idx] += t.amountMinor / 100.0;
        if (t.type == TransactionType.expense) {
          sums[idx] -= t.amountMinor / 100.0;
        }
      }
    }
    return sums;
  }

  int? _hitTestDonut(
    Offset pos,
    Size size,
    List<CategorySpendSlice> slices,
  ) {
    final center = Offset(size.width / 2, size.height / 2);
    final dx = pos.dx - center.dx;
    final dy = pos.dy - center.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    if (dist < 46 || dist > size.width / 2) return null;

    var angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;
    final total = slices.fold<int>(0, (s, e) => s + e.amountMinor);
    if (total <= 0) return null;

    var start = 0.0;
    for (var i = 0; i < slices.length; i++) {
      final sweep = (slices[i].amountMinor / total) * 2 * math.pi;
      if (angle >= start && angle <= start + sweep) {
        return i;
      }
      start += sweep;
    }
    return null;
  }

  (DateTime, DateTime) _resolveRange(DateTime now) {
    switch (_range) {
      case InsightsRange.thisMonth:
        return (
          VaultaDateUtils.startOfMonth(now),
          VaultaDateUtils.endOfMonth(now),
        );
      case InsightsRange.lastMonth:
        final prev = VaultaDateUtils.addMonthsClamped(now, -1);
        return (
          VaultaDateUtils.startOfMonth(prev),
          VaultaDateUtils.endOfMonth(prev),
        );
      case InsightsRange.threeMonths:
        final start = VaultaDateUtils.addMonthsClamped(
          DateTime(now.year, now.month, 1),
          -2,
        );
        return (start, VaultaDateUtils.endOfMonth(now));
      case InsightsRange.year:
        return (DateTime(now.year, 1, 1), VaultaDateUtils.endOfMonth(now));
    }
  }

  String _rangeLabel(InsightsRange r) {
    switch (r) {
      case InsightsRange.thisMonth:
        return 'This Month';
      case InsightsRange.lastMonth:
        return 'Last Month';
      case InsightsRange.threeMonths:
        return '3 Months';
      case InsightsRange.year:
        return 'Year';
    }
  }
}

class _SegmentedPillTrack<T> extends StatelessWidget {
  const _SegmentedPillTrack({
    required this.values,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  final List<T> values;
  final T selected;
  final String Function(T) labelOf;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final idx = values.indexOf(selected).clamp(0, values.length - 1);
    final alignX = values.length <= 1
        ? 0.0
        : -1.0 + (2.0 * idx / (values.length - 1));

    return Container(
      height: 42,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(VaultaRadii.pill),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment(alignX, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / values.length,
              heightFactor: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: colors.surfaceElevated,
                  borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.08),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final v in values)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(v),
                    child: Center(
                      child: Text(
                        labelOf(v),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight:
                              v == selected ? FontWeight.w700 : FontWeight.w500,
                          color: v == selected
                              ? colors.textPrimary
                              : colors.textSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InsightKpiCard extends StatelessWidget {
  const _InsightKpiCard({
    required this.label,
    required this.value,
    required this.accent,
    required this.subtitle,
    this.deltaBadge,
    this.deltaPositive = true,
    this.sparkline = const [],
  });

  final String label;
  final String value;
  final Color accent;
  final String subtitle;
  final String? deltaBadge;
  final bool deltaPositive;
  final List<double> sparkline;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final badgeColor = deltaPositive ? colors.income : colors.expense;
    return GlassCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  label,
                  style: Theme.of(context).textTheme.labelMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (deltaBadge != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    deltaBadge!,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: badgeColor,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            value,
            style: Theme.of(context)
                .textTheme
                .titleLarge
                ?.copyWith(color: accent, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 22,
            width: double.infinity,
            child: CustomPaint(
              painter: _SparklinePainter(values: sparkline, color: accent),
            ),
          ),
          const SizedBox(height: 4),
          Text(subtitle, style: Theme.of(context).textTheme.labelMedium),
        ],
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final minV = values.reduce(math.min);
    final maxV = values.reduce(math.max);
    final span = (maxV - minV).abs();
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width / 2
          : (i / (values.length - 1)) * size.width;
      final norm = span < 0.001 ? 0.5 : (values[i] - minV) / span;
      final y = size.height - (norm * (size.height - 4) + 2);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}

class _RoundedDonutPainter extends CustomPainter {
  const _RoundedDonutPainter({
    required this.slices,
    required this.selectedIndex,
    required this.trackColor,
  });

  final List<CategorySpendSlice> slices;
  final int? selectedIndex;
  final Color trackColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const baseStroke = 22.0;
    final radius = (size.width / 2) - 18;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = baseStroke,
    );

    final total = slices.fold<int>(0, (s, e) => s + e.amountMinor);
    if (total <= 0) return;

    final gapRad = slices.length > 1 ? 0.08 : 0.0;
    var startAngle = -math.pi / 2;

    for (var i = 0; i < slices.length; i++) {
      final rawSweep = (slices[i].amountMinor / total) * 2 * math.pi;
      final sweep = math.max(0.04, rawSweep - gapRad);
      final isSelected = selectedIndex == i;
      final dimmed = selectedIndex != null && !isSelected;

      final paint = Paint()
        ..color = Color(slices[i].color).withValues(alpha: dimmed ? 0.35 : 1.0)
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? baseStroke + 6 : baseStroke
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(rect, startAngle + gapRad / 2, sweep, false, paint);
      startAngle += rawSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _RoundedDonutPainter oldDelegate) =>
      oldDelegate.slices != slices || oldDelegate.selectedIndex != selectedIndex;
}

class _ComparisonBarRow extends StatelessWidget {
  const _ComparisonBarRow({
    required this.label,
    required this.amountMinor,
    required this.maxMinor,
    required this.color,
  });

  final String label;
  final int amountMinor;
  final int maxMinor;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final ratio = (amountMinor / maxMinor).clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label),
            Text(
              Money.format(amountMinor),
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: color),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 8,
            backgroundColor: colors.textSecondary.withValues(alpha: 0.12),
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}
