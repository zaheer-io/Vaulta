import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/date_utils.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/analytics_calculator.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';

class MonthlyRecapScreen extends ConsumerStatefulWidget {
  const MonthlyRecapScreen({super.key, this.initialMonth});

  final DateTime? initialMonth;

  @override
  ConsumerState<MonthlyRecapScreen> createState() => _MonthlyRecapScreenState();
}

class _MonthlyRecapScreenState extends ConsumerState<MonthlyRecapScreen> {
  late DateTime _month;
  late final PageController _pageCtrl;
  final GlobalKey _shareCardKey = GlobalKey();
  int _pageIndex = 0;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    final now = widget.initialMonth ?? DateTime.now();
    _month = DateTime(now.year, now.month, 1);
    _pageCtrl = PageController();
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  String _headlineForDelta(CategoryDeltaHighlight? delta) {
    if (delta == null) return 'Steady spending across your categories';
    final absPct = delta.deltaPercent.abs().round();
    final dir = delta.isReduction ? 'less' : 'more';
    return 'You spent $absPct% $dir on ${delta.categoryName} this month';
  }

  String _buildShareText(MonthlyRecapSummary recap, bool hideBalances) {
    final monthLabel = DateFormat('MMMM yyyy').format(recap.monthStart);
    String fmt(int m) => hideBalances
        ? Money.masked()
        : Money.format(m, trimTrailingZeroDecimals: true);
    final buf = StringBuffer()
      ..writeln('Vaulta Monthly Recap • $monthLabel')
      ..writeln('• Income: ${fmt(recap.totalIncomeMinor)}')
      ..writeln('• Spent: ${fmt(recap.totalExpenseMinor)}')
      ..writeln(
        '• Net Savings: ${fmt(recap.netSavingsMinor)} (${recap.savingsRatePercent.toStringAsFixed(0)}%)',
      );
    if (recap.biggestCategoryDelta != null) {
      buf.writeln('• Highlight: ${_headlineForDelta(recap.biggestCategoryDelta)}');
    }
    if (recap.topCategory != null) {
      buf.writeln(
        '• Top Category: ${recap.topCategory!.name} (${fmt(recap.topCategory!.amountMinor)})',
      );
    }
    return buf.toString().trim();
  }

  Future<void> _saveShareCardPng(MonthlyRecapSummary recap) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary = _shareCardKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) {
        if (mounted) VaultaToast.warning(context, 'Swipe to the final slide first');
        return;
      }
      final image = await boundary.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData == null) return;
      final bytes = byteData.buffer.asUint8List();
      final dir = await getApplicationDocumentsDirectory();
      final stamp = DateFormat('yyyy_MM').format(recap.monthStart);
      final outFile = File('${dir.path}/vaulta_recap_$stamp.png');
      await outFile.writeAsBytes(bytes);
      if (mounted) {
        VaultaToast.success(
          context,
          'Recap card saved (${outFile.path.split('/').last})',
        );
      }
    } catch (e) {
      if (mounted) VaultaToast.warning(context, 'Could not export image');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final txs = ref.watch(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final cats =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final hideBalances = ref.watch(privacyHideBalancesProvider);

    final recap = AnalyticsCalculator.buildMonthlyRecap(txs, cats, _month);
    final monthLabel = DateFormat('MMMM yyyy').format(_month);
    final now = DateTime.now();
    final isCurrentOrFutureMonth =
        _month.year > now.year ||
        (_month.year == now.year && _month.month >= now.month);

    String fmt(int m) => hideBalances
        ? Money.masked()
        : Money.format(m, trimTrailingZeroDecimals: true);

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Monthly Recap'),
          actions: [
            IconButton(
              tooltip: 'Copy summary',
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () {
                Clipboard.setData(
                  ClipboardData(text: _buildShareText(recap, hideBalances)),
                );
                VaultaToast.success(context, 'Recap summary copied');
              },
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              // Month Switcher
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.chevron_left_rounded),
                      onPressed: () => setState(() {
                        _month = VaultaDateUtils.addMonthsClamped(_month, -1);
                      }),
                    ),
                    Text(
                      monthLabel,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.chevron_right_rounded),
                      onPressed: isCurrentOrFutureMonth
                          ? null
                          : () => setState(() {
                                _month = VaultaDateUtils.addMonthsClamped(
                                  _month,
                                  1,
                                );
                              }),
                    ),
                  ],
                ),
              ),

              // Story Progress Bars
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Row(
                  children: [
                    for (var i = 0; i < 4; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          height: 4,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(999),
                            color: i <= _pageIndex
                                ? const Color(0xFF2563EB)
                                : colors.glassBorder,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),

              // Swipeable Story Slides
              Expanded(
                child: PageView(
                  controller: _pageCtrl,
                  onPageChanged: (i) => setState(() => _pageIndex = i),
                  children: [
                    // Slide 1: Cashflow Overview
                    _RecapSlideContainer(
                      badge: 'OVERVIEW',
                      headline: recap.netSavingsMinor >= 0
                          ? 'You saved ${recap.savingsRatePercent.clamp(0, 100).toStringAsFixed(0)}% of your income'
                          : 'Spending exceeded income this month',
                      subtitle: recap.expenseDeltaPercent == 0
                          ? 'First tracked month for comparison'
                          : 'Total spending is ${recap.expenseDeltaPercent.abs().toStringAsFixed(0)}% ${recap.expenseDeltaPercent <= 0 ? 'lower' : 'higher'} than last month.',
                      children: [
                        _StatTile(
                          label: 'Total Income',
                          value: fmt(recap.totalIncomeMinor),
                          color: colors.income,
                        ),
                        const SizedBox(height: 10),
                        _StatTile(
                          label: 'Total Spent',
                          value: fmt(recap.totalExpenseMinor),
                          color: colors.expense,
                        ),
                        const SizedBox(height: 10),
                        _StatTile(
                          label: 'Net Savings',
                          value: fmt(recap.netSavingsMinor),
                          color: recap.netSavingsMinor >= 0
                              ? colors.income
                              : colors.danger,
                        ),
                      ],
                    ),

                    // Slide 2: Category Spotlight
                    _RecapSlideContainer(
                      badge: 'CATEGORY SPOTLIGHT',
                      headline: _headlineForDelta(recap.biggestCategoryDelta),
                      subtitle: recap.topCategory != null
                          ? 'Top category: ${recap.topCategory!.name} (${recap.topCategory!.percentage.toStringAsFixed(0)}% of total spend).'
                          : 'No expense categories recorded this month.',
                      children: [
                        if (recap.topCategory != null)
                          _StatTile(
                            label: 'Top Spend Category',
                            value:
                                '${recap.topCategory!.name} • ${fmt(recap.topCategory!.amountMinor)}',
                            color: Color(recap.topCategory!.color),
                          ),
                        if (recap.biggestCategoryDelta != null) ...[
                          const SizedBox(height: 10),
                          _StatTile(
                            label: 'Previous Month',
                            value:
                                '${recap.biggestCategoryDelta!.categoryName}: ${fmt(recap.biggestCategoryDelta!.previousMinor)} -> ${fmt(recap.biggestCategoryDelta!.currentMinor)}',
                            color: recap.biggestCategoryDelta!.isReduction
                                ? colors.income
                                : colors.warning,
                          ),
                        ],
                      ],
                    ),

                    // Slide 3: Habits & Peak Day
                    _RecapSlideContainer(
                      badge: 'SPENDING HABITS',
                      headline: recap.topMerchant != null
                          ? 'Most spent at ${recap.topMerchant}'
                          : '${recap.transactionCount} entries logged',
                      subtitle:
                          'A snapshot of your busiest spending day and frequency.',
                      children: [
                        if (recap.topMerchant != null) ...[
                          _StatTile(
                            label:
                                'Top Merchant (${recap.topMerchantCount}x)',
                            value: fmt(recap.topMerchantMinor),
                            color: const Color(0xFF2563EB),
                          ),
                          const SizedBox(height: 10),
                        ],
                        if (recap.biggestSpendDay != null) ...[
                          _StatTile(
                            label:
                                'Highest Spend Day (${DateFormat('d MMM').format(recap.biggestSpendDay!)})',
                            value: fmt(recap.biggestSpendDayMinor),
                            color: colors.expense,
                          ),
                          const SizedBox(height: 10),
                        ],
                        _StatTile(
                          label: 'Total Transactions',
                          value: '${recap.transactionCount}',
                          color: colors.primaryAccent,
                        ),
                      ],
                    ),

                    // Slide 4: Shareable Wrapped Card
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                      child: Column(
                        children: [
                          RepaintBoundary(
                            key: _shareCardKey,
                            child: GlassCard(
                              elevated: true,
                              borderRadius: VaultaRadii.featureCard,
                              padding: const EdgeInsets.all(22),
                              gradientColors: const [
                                Color(0xFF1D4ED8),
                                Color(0xFF2563EB),
                                Color(0xFF1E3A8A),
                              ],
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(
                                        Icons.auto_awesome_rounded,
                                        color: Colors.white,
                                        size: 18,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'VAULTA RECAP • ${monthLabel.toUpperCase()}',
                                        style: TextStyle(
                                          color: Colors.white
                                              .withValues(alpha: 0.85),
                                          fontSize: 11,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.0,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    _headlineForDelta(
                                      recap.biggestCategoryDelta,
                                    ),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w800,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 18),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _ShareMetric(
                                          label: 'SPENT',
                                          value: fmt(recap.totalExpenseMinor),
                                        ),
                                      ),
                                      Expanded(
                                        child: _ShareMetric(
                                          label: 'SAVED',
                                          value: fmt(recap.netSavingsMinor),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: _ShareMetric(
                                          label: 'TOP CATEGORY',
                                          value:
                                              recap.topCategory?.name ?? '—',
                                        ),
                                      ),
                                      Expanded(
                                        child: _ShareMetric(
                                          label: 'SAVINGS RATE',
                                          value:
                                              '${recap.savingsRatePercent.clamp(-999, 100).toStringAsFixed(0)}%',
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(
                                      ClipboardData(
                                        text: _buildShareText(
                                          recap,
                                          hideBalances,
                                        ),
                                      ),
                                    );
                                    VaultaToast.success(
                                      context,
                                      'Recap text copied',
                                    );
                                  },
                                  icon: const Icon(Icons.copy_rounded, size: 18),
                                  label: const Text('Copy Text'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton.icon(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: const Color(0xFF2563EB),
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: _exporting
                                      ? null
                                      : () => _saveShareCardPng(recap),
                                  icon: const Icon(
                                    Icons.download_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    _exporting ? 'Saving...' : 'Save Card',
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Bottom Next / Done controls
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Swipe or tap Next (${_pageIndex + 1}/4)',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(VaultaRadii.pill),
                        ),
                      ),
                      onPressed: () {
                        if (_pageIndex < 3) {
                          _pageCtrl.nextPage(
                            duration: const Duration(milliseconds: 280),
                            curve: Curves.easeOutCubic,
                          );
                        } else {
                          Navigator.pop(context);
                        }
                      },
                      child: Text(_pageIndex < 3 ? 'Next' : 'Done'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RecapSlideContainer extends StatelessWidget {
  const _RecapSlideContainer({
    required this.badge,
    required this.headline,
    required this.subtitle,
    required this.children,
  });

  final String badge;
  final String headline;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
      child: GlassCard(
        elevated: true,
        borderRadius: VaultaRadii.featureCard,
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(VaultaRadii.pill),
              ),
              child: Text(
                badge,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.9,
                  color: Color(0xFF2563EB),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              headline,
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: colors.textSecondary,
                  ),
            ),
            const SizedBox(height: 18),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: colors.textSecondary,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShareMetric extends StatelessWidget {
  const _ShareMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.72),
            fontSize: 10,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}
