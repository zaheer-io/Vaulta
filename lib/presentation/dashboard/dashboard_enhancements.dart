import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/savings_goal.dart';
import '../../domain/entities/split_iou.dart';
import '../../domain/entities/transaction_record.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';

/// Minimal 30-day net-worth trend sparkline rendered inside the Total Balance card.
class NetWorthSparkline extends StatelessWidget {
  const NetWorthSparkline({
    super.key,
    required this.allTxs,
    required this.currentNetWorthMinor,
    required this.hideBalances,
  });

  final List<TransactionRecord> allTxs;
  final int currentNetWorthMinor;
  final bool hideBalances;

  @override
  Widget build(BuildContext context) {
    if (hideBalances) return const SizedBox.shrink();

    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dailyNet = List<int>.filled(30, 0);

    for (final tx in allTxs) {
      if (tx.isDeleted) continue;
      final txDay = DateTime(
        tx.transactionAt.year,
        tx.transactionAt.month,
        tx.transactionAt.day,
      );
      final daysAgo = today.difference(txDay).inDays;
      if (daysAgo < 0 || daysAgo >= 30) continue;
      final idx = 29 - daysAgo;
      if (tx.type == TransactionType.income) {
        dailyNet[idx] += tx.amountMinor;
      } else if (tx.type == TransactionType.expense) {
        dailyNet[idx] -= tx.amountMinor;
      }
    }

    // Reconstruct running net worth backwards from today.
    final points = List<double>.filled(30, currentNetWorthMinor.toDouble());
    var running = currentNetWorthMinor.toDouble();
    for (var i = 29; i > 0; i--) {
      running -= dailyNet[i];
      points[i - 1] = running;
    }

    final deltaMinor = (points.last - points.first).round();
    final deltaPrefix = deltaMinor >= 0 ? '+' : '-';
    final deltaLabel =
        '$deltaPrefix${Money.format(deltaMinor.abs(), trimTrailingZeroDecimals: true)} (30d)';

    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: 22,
            child: CustomPaint(
              painter: _SparklinePainter(points),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(VaultaRadii.pill),
          ),
          child: Text(
            deltaLabel,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter(this.points);

  final List<double> points;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.width <= 0 || size.height <= 0) return;
    var minV = points.first;
    var maxV = points.first;
    for (final v in points) {
      if (v < minV) minV = v;
      if (v > maxV) maxV = v;
    }
    final range = (maxV - minV).abs();
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final x = (i / (points.length - 1)) * size.width;
      final norm = range < 0.001 ? 0.5 : (points[i] - minV) / range;
      final y = size.height - (norm * (size.height - 4)) - 2;
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final fillPath = Path.from(path)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.9)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_SparklinePainter oldDelegate) =>
      oldDelegate.points != points;
}

/// 1-tap "Repeat Frequent" quick-log chips for daily habits on Home.
class QuickLogFrequentStrip extends ConsumerWidget {
  const QuickLogFrequentStrip({
    super.key,
    required this.allTxs,
    required this.defaultAccount,
  });

  final List<TransactionRecord> allTxs;
  final Account? defaultAccount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = defaultAccount;
    if (account == null) return const SizedBox.shrink();

    final freq = <String, ({TransactionRecord sample, int count})>{};
    for (final tx in allTxs) {
      if (tx.isDeleted || tx.type != TransactionType.expense) continue;
      final desc = tx.description?.trim() ?? '';
      if (desc.isEmpty || tx.amountMinor <= 0) continue;
      final key = '${desc.toLowerCase()}|${tx.amountMinor}';
      final cur = freq[key];
      freq[key] = (sample: cur?.sample ?? tx, count: (cur?.count ?? 0) + 1);
    }

    if (freq.isEmpty) return const SizedBox.shrink();

    final top = freq.values.toList()
      ..sort((a, b) => b.count.compareTo(a.count));
    final chips = top.take(3).map((e) => e.sample).toList();

    final colors = context.vaultaColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final item in chips)
            Builder(
              builder: (context) {
                final amountLabel = Money.format(
                  item.amountMinor,
                  trimTrailingZeroDecimals: true,
                );
                return ActionChip(
                  avatar: Icon(
                    Icons.bolt_rounded,
                    size: 15,
                    color: colors.primaryAccent,
                  ),
                  label: Text(
                    '${item.description!.trim()} $amountLabel',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: colors.textPrimary,
                    ),
                  ),
                  backgroundColor: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.white,
                  side: BorderSide(color: colors.glassBorder),
                  visualDensity: VisualDensity.compact,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(VaultaRadii.pill),
                  ),
                  onPressed: () async {
                    final repo = ref.read(walletRepositoryProvider);
                    final saved = await repo.saveTransaction(
                      type: TransactionType.expense,
                      amountMinor: item.amountMinor,
                      accountId: item.accountId.isNotEmpty
                          ? item.accountId
                          : account.id,
                      categoryId: item.categoryId,
                      description: item.description,
                      paymentMethod: item.paymentMethod ?? 'UPI',
                      transactionAt: DateTime.now(),
                    );
                    if (!context.mounted) return;
                    VaultaToast.success(
                      context,
                      'Logged ${item.description!.trim()} ($amountLabel)',
                    );
                    assert(saved.id.isNotEmpty);
                  },
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Compact "Owed to Me" pill/card for unsettled split expenses (IOUs).
class OwedToMeCard extends ConsumerWidget {
  const OwedToMeCard({super.key, required this.hideBalances});

  final bool hideBalances;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ious = ref.watch(splitIousStreamProvider).value ?? const <SplitIou>[];
    final pending = ious.where((e) => !e.isSettled && e.owedMinor > 0).toList();
    if (pending.isEmpty) return const SizedBox.shrink();

    final colors = context.vaultaColors;
    final totalOwedMinor =
        pending.fold<int>(0, (sum, item) => sum + item.owedMinor);

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: GlassCard(
        level: GlassSurfaceLevel.standard,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        onTap: () => _showSettleSheet(context, ref, pending),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: colors.income.withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(
                Icons.call_split_rounded,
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
                    'Owed to Me (${pending.length})',
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                  Text(
                    pending.map((e) => e.counterparty?.trim().isNotEmpty == true ? e.counterparty! : e.title).take(2).join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  hideBalances
                      ? Money.masked()
                      : Money.format(totalOwedMinor, trimTrailingZeroDecimals: true),
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: colors.income,
                  ),
                ),
                Text(
                  'Tap to settle',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.textSecondary,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showSettleSheet(
    BuildContext context,
    WidgetRef ref,
    List<SplitIou> pending,
  ) {
    final repo = ref.read(goalsAndSplitsRepositoryProvider);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Split Expenses (Owed to Me)',
                style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 10),
              for (final iou in pending)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    iou.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    iou.counterparty?.trim().isNotEmpty == true
                        ? 'From ${iou.counterparty} • Split of ${Money.format(iou.totalMinor, trimTrailingZeroDecimals: true)}'
                        : 'Split of ${Money.format(iou.totalMinor, trimTrailingZeroDecimals: true)}',
                  ),
                  trailing: FilledButton(
                    onPressed: () async {
                      await repo.setSplitSettled(iou.id, true);
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        VaultaToast.success(context, 'Marked as settled');
                      }
                    },
                    child: Text(
                      'Settle ${Money.format(iou.owedMinor, trimTrailingZeroDecimals: true)}',
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Savings Goals / Sinking Funds card on Home.
class SavingsGoalsSection extends ConsumerWidget {
  const SavingsGoalsSection({super.key, required this.hideBalances});

  final bool hideBalances;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goals =
        ref.watch(savingsGoalsStreamProvider).value ?? const <SavingsGoal>[];
    final colors = context.vaultaColors;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Savings Goals',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton.icon(
                onPressed: () => _openAddGoalDialog(context, ref),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New Goal'),
              ),
            ],
          ),
          if (goals.isEmpty)
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(14),
              onTap: () => _openAddGoalDialog(context, ref),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: colors.primaryAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(11),
                    ),
                    child: Icon(
                      Icons.flag_rounded,
                      color: colors.primaryAccent,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Create a sinking fund (Emergency, Trip, Gadget) separate from monthly budgets.',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: colors.textSecondary,
                          ),
                    ),
                  ),
                ],
              ),
            )
          else
            for (final goal in goals) ...[
              GlassCard(
                level: GlassSurfaceLevel.standard,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: Color(goal.colorValue).withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(
                            Icons.flag_rounded,
                            color: Color(goal.colorValue),
                            size: 18,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                goal.name,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleSmall
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              if (goal.targetDate != null)
                                Text(
                                  'Target ${DateFormat('dd MMM yyyy').format(goal.targetDate!)}',
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelSmall
                                      ?.copyWith(color: colors.textSecondary),
                                ),
                            ],
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              _openContributeDialog(context, ref, goal),
                          child: const Text('+ Add'),
                        ),
                        IconButton(
                          tooltip: 'Delete Goal',
                          visualDensity: VisualDensity.compact,
                          onPressed: () => ref
                              .read(goalsAndSplitsRepositoryProvider)
                              .deleteGoal(goal.id),
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            size: 18,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: goal.progress,
                        minHeight: 7,
                        backgroundColor:
                            colors.textSecondary.withValues(alpha: 0.14),
                        valueColor:
                            AlwaysStoppedAnimation(Color(goal.colorValue)),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          hideBalances
                              ? Money.masked()
                              : '${Money.format(goal.savedMinor, trimTrailingZeroDecimals: true)} saved',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          hideBalances
                              ? Money.masked()
                              : 'of ${Money.format(goal.targetMinor, trimTrailingZeroDecimals: true)} (${(goal.progress * 100).toStringAsFixed(0)}%)',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  Future<void> _openAddGoalDialog(BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController();
    final targetCtrl = TextEditingController();
    final savedCtrl = TextEditingController(text: '0');
    DateTime? targetDate;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('New Savings Goal'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Goal Name (e.g. Emergency Fund)',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: targetCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Target Amount',
                  prefixText: '₹ ',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: savedCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                  labelText: 'Already Saved (optional)',
                  prefixText: '₹ ',
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate:
                          DateTime.now().add(const Duration(days: 90)),
                      firstDate: DateTime.now(),
                      lastDate: DateTime(2100),
                    );
                    if (picked != null) {
                      setDialogState(() => targetDate = picked);
                    }
                  },
                  icon: const Icon(Icons.calendar_today_rounded, size: 16),
                  label: Text(
                    targetDate == null
                        ? 'Set Target Date (optional)'
                        : 'Target: ${DateFormat('dd MMM yyyy').format(targetDate!)}',
                  ),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                final targetVal =
                    double.tryParse(targetCtrl.text.trim()) ?? 0;
                final savedVal = double.tryParse(savedCtrl.text.trim()) ?? 0;
                if (name.isEmpty || targetVal <= 0) return;
                await ref
                    .read(goalsAndSplitsRepositoryProvider)
                    .createOrUpdateGoal(
                      name: name,
                      targetMinor: (targetVal * 100).round(),
                      savedMinor: (savedVal * 100).round(),
                      targetDate: targetDate,
                    );
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Create'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openContributeDialog(
    BuildContext context,
    WidgetRef ref,
    SavingsGoal goal,
  ) async {
    final amountCtrl = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Add to ${goal.name}'),
        content: TextField(
          controller: amountCtrl,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Contribution Amount',
            prefixText: '₹ ',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              final val = double.tryParse(amountCtrl.text.trim()) ?? 0;
              if (val <= 0) return;
              await ref
                  .read(goalsAndSplitsRepositoryProvider)
                  .contributeToGoal(goal.id, (val * 100).round());
              if (ctx.mounted) Navigator.pop(ctx);
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }
}
