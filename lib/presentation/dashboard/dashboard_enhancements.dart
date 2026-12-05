import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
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
                onPressed: () => _openGoalSheet(context, ref),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('New Goal'),
              ),
            ],
          ),
          if (goals.isEmpty)
            GlassCard(
              level: GlassSurfaceLevel.standard,
              padding: const EdgeInsets.all(14),
              onTap: () => _openGoalSheet(context, ref),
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
              Builder(
                builder: (context) {
                  final gColor = Color(goal.colorValue);
                  final pct = (goal.progress * 100).round();
                  return GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(16),
                    onTap: () => _openGoalSheet(context, ref, existing: goal),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: gColor.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                goal.isCompleted
                                    ? Icons.check_circle_rounded
                                    : Icons.flag_rounded,
                                color: gColor,
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    goal.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    goal.targetDate != null
                                        ? 'Target ${DateFormat('dd MMM yyyy').format(goal.targetDate!)}'
                                        : (goal.isCompleted
                                            ? 'Goal reached!'
                                            : 'Sinking fund'),
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelSmall
                                        ?.copyWith(color: colors.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: gColor.withValues(alpha: 0.12),
                                borderRadius:
                                    BorderRadius.circular(VaultaRadii.pill),
                              ),
                              child: Text(
                                '$pct%',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: gColor,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            InkWell(
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                              onTap: () =>
                                  _openContributeDialog(context, ref, goal),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).brightness ==
                                          Brightness.dark
                                      ? Colors.white.withValues(alpha: 0.10)
                                      : const Color(0xFF111827),
                                  borderRadius:
                                      BorderRadius.circular(VaultaRadii.pill),
                                ),
                                child: const Text(
                                  '+ Add',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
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
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: goal.progress,
                            minHeight: 8,
                            backgroundColor:
                                colors.textSecondary.withValues(alpha: 0.12),
                            valueColor: AlwaysStoppedAnimation(gColor),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              hideBalances
                                  ? Money.masked()
                                  : '${Money.format(goal.savedMinor, trimTrailingZeroDecimals: true)} saved',
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              hideBalances
                                  ? Money.masked()
                                  : (goal.isCompleted
                                      ? 'Completed ✓'
                                      : '${Money.format(goal.remainingMinor, trimTrailingZeroDecimals: true)} left of ${Money.format(goal.targetMinor, trimTrailingZeroDecimals: true)}'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: goal.isCompleted
                                    ? gColor
                                    : colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 10),
            ],
        ],
      ),
    );
  }

  static const _goalColors = [
    0xFF0A84FF,
    0xFF059669,
    0xFF7C3AED,
    0xFFD97706,
    0xFFE11D48,
    0xFF111827,
  ];

  static const _goalPresets = [
    'Emergency Fund',
    'Vacation',
    'New Phone',
    'Bike / Car',
    'Education',
  ];

  Future<void> _openGoalSheet(
    BuildContext context,
    WidgetRef ref, {
    SavingsGoal? existing,
  }) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final targetCtrl = TextEditingController(
      text: existing != null
          ? (existing.targetMinor / 100).toStringAsFixed(
              existing.targetMinor % 100 == 0 ? 0 : 2,
            )
          : '',
    );
    final savedCtrl = TextEditingController(
      text: existing != null
          ? (existing.savedMinor / 100).toStringAsFixed(
              existing.savedMinor % 100 == 0 ? 0 : 2,
            )
          : '0',
    );
    var targetDate = existing?.targetDate;
    var selectedColor = existing?.colorValue ?? _goalColors.first;
    var selectedAccountId = existing?.accountId;
    final accounts = (ref.read(accountsStreamProvider).value ?? const [])
        .where((a) => !a.isArchived)
        .toList();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final colors = ctx.vaultaColors;
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final surfaceBg =
              isDark ? const Color(0xFF0F172A) : const Color(0xFFF9F8F6);
          final fieldBg =
              isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white;
          final borderCol = isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFE5E7EB);
          final primaryBtn =
              isDark ? colors.primaryAccent : const Color(0xFF111827);
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;

          final targetVal = double.tryParse(targetCtrl.text.trim()) ?? 0;
          final savedVal = double.tryParse(savedCtrl.text.trim()) ?? 0;
          final remaining = (targetVal - savedVal).clamp(0.0, double.infinity);
          String? monthlyHint;
          if (targetDate != null && remaining > 0) {
            final days =
                targetDate!.difference(DateTime.now()).inDays.clamp(1, 36500);
            final months = (days / 30.0).clamp(1.0, 1200.0);
            final perMonth = (remaining / months).ceil();
            monthlyHint =
                'Save ${Money.format(perMonth * 100, trimTrailingZeroDecimals: true)}/month to reach your goal on time';
          }

          return Container(
            decoration: BoxDecoration(
              color: surfaceBg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: borderCol)),
            ),
            padding: EdgeInsets.fromLTRB(20, 10, 20, 18 + bottomInset),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: colors.textSecondary.withValues(alpha: 0.32),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          existing == null
                              ? 'New Savings Goal'
                              : 'Edit Savings Goal',
                          style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.pop(ctx),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  if (existing == null) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final preset in _goalPresets)
                          ActionChip(
                            label: Text(
                              preset,
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            backgroundColor: fieldBg,
                            side: BorderSide(color: borderCol),
                            visualDensity: VisualDensity.compact,
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            onPressed: () {
                              setSheetState(() {
                                nameCtrl.text = preset;
                              });
                            },
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: 'Goal Name',
                      hintText: 'e.g. Emergency Fund',
                      prefixIcon: const Icon(Icons.flag_outlined, size: 20),
                      filled: true,
                      fillColor: fieldBg,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderCol),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: borderCol),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: targetCtrl,
                          onChanged: (_) => setSheetState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Target',
                            prefixText: '₹ ',
                            filled: true,
                            fillColor: fieldBg,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: borderCol),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: borderCol),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: savedCtrl,
                          onChanged: (_) => setSheetState(() {}),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Saved So Far',
                            prefixText: '₹ ',
                            filled: true,
                            fillColor: fieldBg,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: borderCol),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: borderCol),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  // Color Picker Row
                  Row(
                    children: [
                      Text(
                        'Color',
                        style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: colors.textSecondary,
                            ),
                      ),
                      const SizedBox(width: 12),
                      for (final c in _goalColors)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: GestureDetector(
                            onTap: () => setSheetState(() => selectedColor = c),
                            child: Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: Color(c),
                                shape: BoxShape.circle,
                                border: selectedColor == c
                                    ? Border.all(
                                        color: isDark
                                            ? Colors.white
                                            : const Color(0xFF111827),
                                        width: 2.5,
                                      )
                                    : null,
                              ),
                              child: selectedColor == c
                                  ? const Icon(
                                      Icons.check_rounded,
                                      size: 14,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                          ),
                        ),
                    ],
                  ),
                  if (accounts.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Link Wallet (optional)',
                      style: Theme.of(ctx).textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.textSecondary,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final acc in accounts)
                          ChoiceChip(
                            label: Text(acc.name),
                            selected: selectedAccountId == acc.id,
                            onSelected: (sel) => setSheetState(
                              () => selectedAccountId = sel ? acc.id : null,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            side: BorderSide(color: borderCol),
                          ),
                          onPressed: () async {
                            final picked = await showDatePicker(
                              context: ctx,
                              initialDate: targetDate ??
                                  DateTime.now().add(const Duration(days: 90)),
                              firstDate: DateTime.now(),
                              lastDate: DateTime(2100),
                            );
                            if (picked != null) {
                              setSheetState(() => targetDate = picked);
                            }
                          },
                          icon: const Icon(
                            Icons.calendar_today_rounded,
                            size: 16,
                          ),
                          label: Text(
                            targetDate == null
                                ? 'Set Target Date (optional)'
                                : 'Target: ${DateFormat('dd MMM yyyy').format(targetDate!)}',
                          ),
                        ),
                      ),
                      if (targetDate != null) ...[
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Clear Date',
                          onPressed: () =>
                              setSheetState(() => targetDate = null),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ],
                  ),
                  if (monthlyHint != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: Color(selectedColor).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.auto_graph_rounded,
                            size: 16,
                            color: Color(selectedColor),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              monthlyHint,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(selectedColor),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: primaryBtn,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(VaultaRadii.pill),
                      ),
                    ),
                    onPressed: () async {
                      final name = nameCtrl.text.trim();
                      final tVal =
                          double.tryParse(targetCtrl.text.trim()) ?? 0;
                      final sVal =
                          double.tryParse(savedCtrl.text.trim()) ?? 0;
                      if (name.isEmpty || tVal <= 0) return;
                      await ref
                          .read(goalsAndSplitsRepositoryProvider)
                          .createOrUpdateGoal(
                            id: existing?.id,
                            name: name,
                            targetMinor: (tVal * 100).round(),
                            savedMinor: (sVal * 100).round(),
                            targetDate: targetDate,
                            accountId: selectedAccountId,
                            colorValue: selectedColor,
                          );
                      if (ctx.mounted) Navigator.pop(ctx);
                    },
                    child: Text(
                      existing == null ? 'Create Goal' : 'Save Changes',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _openContributeDialog(
    BuildContext context,
    WidgetRef ref,
    SavingsGoal goal,
  ) async {
    final amountCtrl = TextEditingController();
    final gColor = Color(goal.colorValue);
    final remRupees = goal.remainingMinor / 100.0;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final colors = ctx.vaultaColors;
          final isDark = Theme.of(ctx).brightness == Brightness.dark;
          final surfaceBg =
              isDark ? const Color(0xFF0F172A) : const Color(0xFFF9F8F6);
          final fieldBg =
              isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white;
          final borderCol = isDark
              ? Colors.white.withValues(alpha: 0.12)
              : const Color(0xFFE5E7EB);
          final primaryBtn =
              isDark ? colors.primaryAccent : const Color(0xFF111827);
          final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom;

          final typed = double.tryParse(amountCtrl.text.trim()) ?? 0;
          final newSavedMinor = goal.savedMinor + (typed * 100).round();
          final newPct = goal.targetMinor <= 0
              ? 0
              : ((newSavedMinor / goal.targetMinor).clamp(0.0, 1.0) * 100)
                  .round();

          return Container(
            decoration: BoxDecoration(
              color: surfaceBg,
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(24)),
              border: Border(top: BorderSide(color: borderCol)),
            ),
            padding: EdgeInsets.fromLTRB(20, 10, 20, 20 + bottomInset),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withValues(alpha: 0.32),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: gColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.savings_outlined, color: gColor, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Add to ${goal.name}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          Text(
                            '${Money.format(goal.savedMinor, trimTrailingZeroDecimals: true)} saved of ${Money.format(goal.targetMinor, trimTrailingZeroDecimals: true)}',
                            style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                                  color: colors.textSecondary,
                                ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: amountCtrl,
                  autofocus: true,
                  onChanged: (_) => setSheetState(() {}),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                  ),
                  decoration: InputDecoration(
                    labelText: 'Contribution Amount',
                    prefixText: '₹ ',
                    filled: true,
                    fillColor: fieldBg,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: borderCol),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide(color: borderCol),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final quick in [500, 1000, 2500, 5000])
                      ActionChip(
                        label: Text(
                          '+₹$quick',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        backgroundColor: fieldBg,
                        side: BorderSide(color: borderCol),
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(VaultaRadii.pill),
                        ),
                        onPressed: () {
                          setSheetState(() {
                            amountCtrl.text = quick.toString();
                          });
                        },
                      ),
                    if (remRupees > 0)
                      ActionChip(
                        label: Text(
                          'Complete (${Money.format(goal.remainingMinor, trimTrailingZeroDecimals: true)})',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: gColor,
                          ),
                        ),
                        backgroundColor: gColor.withValues(alpha: 0.12),
                        side: BorderSide(color: gColor.withValues(alpha: 0.3)),
                        visualDensity: VisualDensity.compact,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(VaultaRadii.pill),
                        ),
                        onPressed: () {
                          setSheetState(() {
                            amountCtrl.text = goal.remainingMinor % 100 == 0
                                ? (goal.remainingMinor ~/ 100).toString()
                                : remRupees.toStringAsFixed(2);
                          });
                        },
                      ),
                  ],
                ),
                if (typed > 0) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: gColor.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Progress will update from ${(goal.progress * 100).round()}% → $newPct%',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: gColor,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: primaryBtn,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                  ),
                  onPressed: () async {
                    final val = double.tryParse(amountCtrl.text.trim()) ?? 0;
                    if (val <= 0) return;
                    await ref
                        .read(goalsAndSplitsRepositoryProvider)
                        .contributeToGoal(goal.id, (val * 100).round());
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text(
                    'Add Contribution',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
