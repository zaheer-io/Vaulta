import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/transaction_record.dart';
import '../../domain/usecases/analytics_calculator.dart';
import '../widgets/glass_card.dart';

enum _NudgeKind { budgetPace, unusualSpend }

class _ProactiveNudge {
  const _ProactiveNudge({
    required this.id,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.accentColor,
    required this.icon,
  });

  final String id;
  final _NudgeKind kind;
  final String title;
  final String subtitle;
  final Color accentColor;
  final IconData icon;
}

class SmartNudgesSection extends ConsumerStatefulWidget {
  const SmartNudgesSection({
    super.key,
    this.maxItems,
    this.hideBalances = false,
    this.onOpenBudgets,
    this.onOpenInsights,
  });

  final int? maxItems;
  final bool hideBalances;
  final VoidCallback? onOpenBudgets;
  final VoidCallback? onOpenInsights;

  @override
  ConsumerState<SmartNudgesSection> createState() => _SmartNudgesSectionState();
}

class _SmartNudgesSectionState extends ConsumerState<SmartNudgesSection> {
  final Set<String> _dismissedIds = {};

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final statuses = ref.watch(budgetStatusesProvider);
    final txs = ref.watch(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final cats =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];

    final now = DateTime.now();
    final nudges = <_ProactiveNudge>[];

    // 1. Projected budget exceed nudges
    for (final s in statuses) {
      final exceedDate = s.projectedExceedDate(now);
      if (exceedDate == null) continue;
      final id = 'pace_${s.budget.id}';
      if (_dismissedIds.contains(id)) continue;
      final dateLabel = DateFormat('d MMM').format(exceedDate);
      nudges.add(
        _ProactiveNudge(
          id: id,
          kind: _NudgeKind.budgetPace,
          title: '${s.budget.name} pace alert',
          subtitle:
              'At your current pace, you\'ll likely exceed this budget by $dateLabel.',
          accentColor: colors.warning,
          icon: Icons.trending_up_rounded,
        ),
      );
    }

    // 2. Unusual spend anomalies vs 3-month average
    final anomalies = AnalyticsCalculator.detectSpendingAnomalies(txs, cats, now);
    for (final a in anomalies) {
      final id = 'anomaly_${a.categoryId}';
      if (_dismissedIds.contains(id)) continue;
      final curText = widget.hideBalances
          ? Money.masked()
          : Money.format(a.currentMinor, trimTrailingZeroDecimals: true);
      final avgText = widget.hideBalances
          ? Money.masked()
          : Money.format(a.baselineAvgMinor, trimTrailingZeroDecimals: true);
      nudges.add(
        _ProactiveNudge(
          id: id,
          kind: _NudgeKind.unusualSpend,
          title:
              '${a.categoryName} is ${a.increasePercent.toStringAsFixed(0)}% higher',
          subtitle: '$curText this month vs $avgText 3-month avg.',
          accentColor: colors.expense,
          icon: Icons.bolt_rounded,
        ),
      );
    }

    if (nudges.isEmpty) return const SizedBox.shrink();

    final visible = widget.maxItems != null
        ? nudges.take(widget.maxItems!).toList()
        : nudges;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                size: 16,
                color: Color(0xFF2563EB),
              ),
              const SizedBox(width: 6),
              Text(
                'Smart Insights',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
            ],
          ),
        ),
        for (final n in visible) ...[
          GlassCard(
            level: GlassSurfaceLevel.standard,
            borderRadius: VaultaRadii.card,
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            onTap: () {
              if (n.kind == _NudgeKind.budgetPace) {
                widget.onOpenBudgets?.call();
              } else {
                widget.onOpenInsights?.call();
              }
            },
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: n.accentColor.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(
                    n.icon,
                    size: 19,
                    color: n.accentColor,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        n.title,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        n.subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Dismiss',
                  icon: Icon(
                    Icons.close_rounded,
                    size: 17,
                    color: colors.textSecondary,
                  ),
                  onPressed: () => setState(() => _dismissedIds.add(n.id)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}
