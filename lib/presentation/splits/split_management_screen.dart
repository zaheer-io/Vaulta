import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/account.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/split_iou.dart';
import '../../domain/entities/transaction_record.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';

class SplitManagementScreen extends ConsumerStatefulWidget {
  const SplitManagementScreen({super.key});

  @override
  ConsumerState<SplitManagementScreen> createState() =>
      _SplitManagementScreenState();
}

class _SplitManagementScreenState extends ConsumerState<SplitManagementScreen> {
  int _tabIndex = 0; // 0 = Expenses (grouped), 1 = By Person, 2 = Settled

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final ious = ref.watch(splitIousStreamProvider).value ?? const <SplitIou>[];
    final hideBalances = ref.watch(privacyHideBalancesProvider);
    final accountsWithBal =
        ref.watch(accountsWithBalanceProvider).value ?? const [];
    final accounts = accountsWithBal
        .map((a) => a.account)
        .where((a) => !a.isArchived)
        .toList();
    final accountById = {for (final a in accounts) a.id: a};
    final balanceByAccountId = {
      for (final a in accountsWithBal)
        a.account.id: a.summary.currentBalanceMinor,
    };
    final txs = ref.watch(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final txById = {for (final t in txs) t.id: t};

    final pending = ious.where((e) => !e.isSettled && e.owedMinor > 0).toList();
    final settled = ious.where((e) => e.isSettled).toList();

    final totalPendingMinor =
        pending.fold<int>(0, (sum, item) => sum + item.owedMinor);
    final totalSettledMinor =
        settled.fold<int>(0, (sum, item) => sum + item.owedMinor);

    // Group ALL splits by transactionId (or fallback to iou.id if unlinked)
    // so each split expense has its own dedicated card!
    final allGroupsMap = <String, List<SplitIou>>{};
    for (final iou in ious) {
      final groupKey =
          iou.transactionId.isNotEmpty ? iou.transactionId : iou.id;
      allGroupsMap.putIfAbsent(groupKey, () => []).add(iou);
    }

    final pendingTxGroups = allGroupsMap.entries
        .where((e) => e.value.any((i) => !i.isSettled && i.owedMinor > 0))
        .toList()
      ..sort(
        (a, b) => b.value.first.createdAt.compareTo(a.value.first.createdAt),
      );

    // Group pending splits by counterparty name
    final byPerson = <String, List<SplitIou>>{};
    for (final iou in pending) {
      final key = (iou.counterparty?.trim().isNotEmpty == true)
          ? iou.counterparty!.trim()
          : 'Unnamed Friend';
      byPerson.putIfAbsent(key, () => []).add(iou);
    }
    final personEntries = byPerson.entries.toList()
      ..sort((a, b) {
        final sumA = a.value.fold<int>(0, (s, i) => s + i.owedMinor);
        final sumB = b.value.fold<int>(0, (s, i) => s + i.owedMinor);
        return sumB.compareTo(sumA);
      });

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(title: const Text('Split Management')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              // Summary Hero Card
              GlassCard(
                elevated: true,
                borderRadius: VaultaRadii.featureCard,
                padding: const EdgeInsets.all(20),
                gradientColors: [
                  colors.heroGradientMid,
                  colors.heroGradientEnd,
                ],
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.call_split_rounded,
                            color: Colors.white,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'TOTAL OWED TO YOU',
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.78),
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.9,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${pendingTxGroups.length} ${pendingTxGroups.length == 1 ? 'expense' : 'expenses'}',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(
                      hideBalances
                          ? Money.masked()
                          : Money.format(
                              totalPendingMinor,
                              trimTrailingZeroDecimals: true,
                            ),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${pending.length} pending shares • Settled: ${hideBalances ? Money.masked() : Money.format(totalSettledMinor, trimTrailingZeroDecimals: true)}',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Segmented Control
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<int>(
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    backgroundColor: colors.surface,
                    selectedBackgroundColor: const Color(0xFF2563EB),
                    selectedForegroundColor: Colors.white,
                    foregroundColor: colors.textSecondary,
                    side: BorderSide(color: colors.glassBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 10,
                    ),
                  ),
                  segments: [
                    ButtonSegment<int>(
                      value: 0,
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Expenses (${pendingTxGroups.length})'),
                      ),
                    ),
                    ButtonSegment<int>(
                      value: 1,
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('By Person (${personEntries.length})'),
                      ),
                    ),
                    ButtonSegment<int>(
                      value: 2,
                      label: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('Settled (${settled.length})'),
                      ),
                    ),
                  ],
                  selected: {_tabIndex},
                  onSelectionChanged: (sel) {
                    if (sel.isNotEmpty) {
                      setState(() => _tabIndex = sel.first);
                    }
                  },
                ),
              ),
              const SizedBox(height: 14),

              if (_tabIndex == 0) ...[
                if (pendingTxGroups.isEmpty)
                  const _EmptySplitsCard(
                    title: 'All settled up!',
                    subtitle:
                        'Enable Split Expense inside Add Expense -> More Details to track shared bills.',
                  )
                else
                  for (final group in pendingTxGroups) ...[
                    Builder(
                      builder: (context) {
                        final items = group.value;
                        final tx = txById[group.key];
                        final sourceAccount =
                            tx != null ? accountById[tx.accountId] : null;
                        return _SplitTransactionCard(
                          items: items,
                          sourceAccountName: sourceAccount?.name,
                          hideBalances: hideBalances,
                          onTap: () => _openGroupDetailSheet(
                            groupKey: group.key,
                            sourceAccountName: sourceAccount?.name,
                            accounts: accounts,
                            balanceByAccountId: balanceByAccountId,
                            hideBalances: hideBalances,
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
              ] else if (_tabIndex == 1) ...[
                if (personEntries.isEmpty)
                  const _EmptySplitsCard(
                    title: 'No pending balances',
                    subtitle: 'Nobody owes you money right now.',
                  )
                else
                  for (final entry in personEntries) ...[
                    _PersonSummaryCard(
                      person: entry.key,
                      items: entry.value,
                      hideBalances: hideBalances,
                      onSettleAll: () => _openSettleDialog(
                        items: entry.value,
                        accounts: accounts,
                        balanceByAccountId: balanceByAccountId,
                        label: entry.key,
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
              ] else ...[
                if (settled.isEmpty)
                  const _EmptySplitsCard(
                    title: 'No settled history yet',
                    subtitle:
                        'Settled split expenses will appear here for your records.',
                  )
                else
                  for (final iou in settled) ...[
                    _SplitIouCard(
                      iou: iou,
                      hideBalances: hideBalances,
                      onReopen: () async {
                        await ref
                            .read(goalsAndSplitsRepositoryProvider)
                            .setSplitSettled(iou.id, false);
                        if (context.mounted) {
                          VaultaToast.info(context, 'Moved back to pending');
                        }
                      },
                      onDelete: () => _deleteSplit(iou),
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openGroupDetailSheet({
    required String groupKey,
    required String? sourceAccountName,
    required List<Account> accounts,
    required Map<String, int> balanceByAccountId,
    required bool hideBalances,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Consumer(
        builder: (ctx, sheetRef, _) {
          final colors = ctx.vaultaColors;
          final allIous = sheetRef.watch(splitIousStreamProvider).value ??
              const <SplitIou>[];
          final items = allIous
              .where(
                (i) =>
                    (i.transactionId.isNotEmpty ? i.transactionId : i.id) ==
                    groupKey,
              )
              .toList();

          if (items.isEmpty) {
            return const SafeArea(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: Text('This split has been removed.')),
              ),
            );
          }

          final first = items.first;
          final totalPaid = first.totalMinor;
          final totalSplitOwed =
              items.fold<int>(0, (s, i) => s + i.owedMinor);
          final yourShare = (totalPaid - totalSplitOwed).clamp(0, totalPaid);
          final pendingItems =
              items.where((i) => !i.isSettled && i.owedMinor > 0).toList();
          final pendingOwed =
              pendingItems.fold<int>(0, (s, i) => s + i.owedMinor);

          String fmt(int m) => hideBalances
              ? Money.masked()
              : Money.format(m, trimTrailingZeroDecimals: true);

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 20,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(ctx).height * 0.78,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                first.title,
                                style: Theme.of(ctx)
                                    .textTheme
                                    .titleLarge
                                    ?.copyWith(fontWeight: FontWeight.w800),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${DateFormat('dd MMM yyyy, hh:mm a').format(first.createdAt)}${sourceAccountName != null ? ' • $sourceAccountName' : ''}',
                                style: Theme.of(ctx).textTheme.labelMedium,
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Delete entire split',
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: colors.danger,
                          ),
                          onPressed: () async {
                            final repo =
                                ref.read(goalsAndSplitsRepositoryProvider);
                            for (final item in items) {
                              await repo.deleteSplitIou(item.id);
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              VaultaToast.info(context, 'Split expense removed');
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Breakdown Strip
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2563EB).withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color:
                              const Color(0xFF2563EB).withValues(alpha: 0.22),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _MiniStat(
                              label: 'Total Paid',
                              value: fmt(totalPaid),
                              color: colors.textPrimary,
                            ),
                          ),
                          Expanded(
                            child: _MiniStat(
                              label: 'Your Share',
                              value: fmt(yourShare),
                              color: colors.textSecondary,
                            ),
                          ),
                          Expanded(
                            child: _MiniStat(
                              label: 'Still Owed',
                              value: fmt(pendingOwed),
                              color: pendingOwed > 0
                                  ? colors.income
                                  : colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    Text(
                      'Participants (${items.length})',
                      style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 8),

                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        itemCount: items.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final iou = items[idx];
                          final name =
                              iou.counterparty?.trim().isNotEmpty == true
                                  ? iou.counterparty!.trim()
                                  : 'Friend ${idx + 1}';
                          return Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surface,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: colors.glassBorder),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 16,
                                  backgroundColor: (iou.isSettled
                                          ? colors.textSecondary
                                          : colors.income)
                                      .withValues(alpha: 0.14),
                                  child: Icon(
                                    iou.isSettled
                                        ? Icons.check_rounded
                                        : Icons.person_outline_rounded,
                                    size: 16,
                                    color: iou.isSettled
                                        ? colors.textSecondary
                                        : colors.income,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        name,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        iou.isSettled
                                            ? 'Settled • ${fmt(iou.owedMinor)}'
                                            : 'Owes ${fmt(iou.owedMinor)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: iou.isSettled
                                              ? colors.textSecondary
                                              : colors.income,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (!iou.isSettled)
                                  FilledButton(
                                    style: FilledButton.styleFrom(
                                      backgroundColor: const Color(0xFF2563EB),
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size(0, 32),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 6,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                    ),
                                    onPressed: () => _openSettleDialog(
                                      items: [iou],
                                      accounts: accounts,
                                      balanceByAccountId: balanceByAccountId,
                                      label: name,
                                    ),
                                    child: const Text(
                                      'Settle',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  )
                                else
                                  OutlinedButton(
                                    style: OutlinedButton.styleFrom(
                                      minimumSize: const Size(0, 30),
                                      tapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 4,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                    ),
                                    onPressed: () => ref
                                        .read(goalsAndSplitsRepositoryProvider)
                                        .setSplitSettled(iou.id, false),
                                    child: const Text(
                                      'Reopen',
                                      style: TextStyle(fontSize: 11.5),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),

                    if (pendingItems.length > 1) ...[
                      const SizedBox(height: 14),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                          ),
                        ),
                        onPressed: () => _openSettleDialog(
                          items: pendingItems,
                          accounts: accounts,
                          balanceByAccountId: balanceByAccountId,
                          label: first.title,
                        ),
                        child: Text(
                          'Settle All Remaining (${fmt(pendingOwed)})',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _deleteSplit(SplitIou iou) async {
    await ref.read(goalsAndSplitsRepositoryProvider).deleteSplitIou(iou.id);
    if (mounted) {
      VaultaToast.info(context, 'Split removed');
    }
  }

  Future<void> _openSettleDialog({
    required List<SplitIou> items,
    required List<Account> accounts,
    required Map<String, int> balanceByAccountId,
    required String label,
  }) async {
    if (items.isEmpty) return;
    final totalOwed = items.fold<int>(0, (s, i) => s + i.owedMinor);
    final txs = ref.read(transactionsStreamProvider).value ??
        const <TransactionRecord>[];
    final sourceTxId = items.first.transactionId;
    final sourceAccountId = txs
        .where((t) => t.id == sourceTxId)
        .map((t) => t.accountId)
        .firstOrNull;
    final nonLiabilityAccount =
        accounts.where((a) => !a.type.isLiability).firstOrNull;
    var selectedAccountId = (sourceAccountId != null &&
            accounts.any((a) => a.id == sourceAccountId))
        ? sourceAccountId
        : (nonLiabilityAccount?.id ??
            (accounts.isNotEmpty ? accounts.first.id : null));
    var recordInWallet = accounts.isNotEmpty;

    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Settle with $label',
                  style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Receiving ${Money.format(totalOwed, trimTrailingZeroDecimals: true)} (${items.length} ${items.length == 1 ? 'share' : 'shares'})',
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                if (accounts.isNotEmpty) ...[
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Add reimbursement to wallet'),
                    subtitle: const Text(
                      'Records an income entry in Activity and increases wallet balance',
                    ),
                    value: recordInWallet,
                    onChanged: (v) => setSheetState(() => recordInWallet = v),
                  ),
                  if (recordInWallet) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: selectedAccountId,
                      decoration: const InputDecoration(
                        labelText: 'Receiving Wallet',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final a in accounts)
                          DropdownMenuItem(
                            value: a.id,
                            child: Text(
                              '${a.name} (${Money.format(balanceByAccountId[a.id] ?? 0, trimTrailingZeroDecimals: true)})',
                            ),
                          ),
                      ],
                      onChanged: (v) =>
                          setSheetState(() => selectedAccountId = v),
                    ),
                  ],
                  const SizedBox(height: 16),
                ],
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                  ),
                  onPressed: () => Navigator.pop(ctx, true),
                  child: Text(
                    'Confirm Settle ${Money.format(totalOwed, trimTrailingZeroDecimals: true)}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (confirmed != true || !mounted) return;
    final splitsRepo = ref.read(goalsAndSplitsRepositoryProvider);
    final walletRepo = ref.read(walletRepositoryProvider);

    try {
      final categories = ref.read(categoriesStreamProvider).value ??
          const <CategoryEntity>[];
      final incomeCatId = categories
              .where((c) => c.id == 'cat_inc_other')
              .firstOrNull
              ?.id ??
          categories.where((c) => c.type == 'income').firstOrNull?.id ??
          'cat_inc_other';

      String? targetWalletName;
      if (selectedAccountId != null) {
        targetWalletName = accounts
            .where((a) => a.id == selectedAccountId)
            .map((a) => a.name)
            .firstOrNull;
      }

      for (final iou in items) {
        if (recordInWallet && selectedAccountId != null && iou.owedMinor > 0) {
          final who = iou.counterparty?.trim().isNotEmpty == true
              ? ' (${iou.counterparty!.trim()})'
              : '';
          await walletRepo.saveTransaction(
            type: TransactionType.income,
            amountMinor: iou.owedMinor,
            accountId: selectedAccountId!,
            categoryId: incomeCatId,
            description: 'Split settled: ${iou.title}$who',
            notes: 'Reimbursement for shared expense',
            transactionAt: DateTime.now(),
          );
        }
        await splitsRepo.setSplitSettled(iou.id, true);
      }
      if (mounted) {
        final amtLabel =
            Money.format(totalOwed, trimTrailingZeroDecimals: true);
        VaultaToast.success(
          context,
          recordInWallet && targetWalletName != null
              ? 'Settled $amtLabel into $targetWalletName'
              : 'Marked $amtLabel as settled',
        );
      }
    } catch (e) {
      if (mounted) {
        VaultaToast.warning(context, 'Could not settle split: $e');
      }
    }
  }
}

class _SplitTransactionCard extends StatelessWidget {
  const _SplitTransactionCard({
    required this.items,
    required this.sourceAccountName,
    required this.hideBalances,
    required this.onTap,
  });

  final List<SplitIou> items;
  final String? sourceAccountName;
  final bool hideBalances;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final first = items.first;
    final totalPaid = first.totalMinor;
    final totalOwed = items.fold<int>(0, (s, i) => s + i.owedMinor);
    final yourShare = (totalPaid - totalOwed).clamp(0, totalPaid);
    final pendingItems =
        items.where((i) => !i.isSettled && i.owedMinor > 0).toList();
    final pendingOwed = pendingItems.fold<int>(0, (s, i) => s + i.owedMinor);
    final settledCount = items.length - pendingItems.length;

    String fmt(int m) => hideBalances
        ? Money.masked()
        : Money.format(m, trimTrailingZeroDecimals: true);

    final pendingNames = pendingItems
        .map(
          (i) => i.counterparty?.trim().isNotEmpty == true
              ? i.counterparty!.trim()
              : 'Friend',
        )
        .toList();

    return GlassCard(
      level: GlassSurfaceLevel.standard,
      onTap: onTap,
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.receipt_long_rounded,
                  color: Color(0xFF2563EB),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      first.title,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${DateFormat('dd MMM, hh:mm a').format(first.createdAt)}${sourceAccountName != null ? ' • $sourceAccountName' : ''}',
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    fmt(pendingOwed),
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: colors.income,
                    ),
                  ),
                  Text(
                    'owed of ${fmt(totalPaid)}',
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: colors.textSecondary,
                        ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.income.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$settledCount/${items.length} settled',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: colors.income,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Your share: ${fmt(yourShare)} • ${pendingNames.take(3).join(', ')}${pendingNames.length > 3 ? ' +${pendingNames.length - 3}' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: colors.textSecondary,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: colors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _SplitIouCard extends StatelessWidget {
  const _SplitIouCard({
    required this.iou,
    required this.hideBalances,
    this.onReopen,
    required this.onDelete,
  });

  final SplitIou iou;
  final bool hideBalances;
  final VoidCallback? onReopen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final hasPerson = iou.counterparty?.trim().isNotEmpty == true;
    return GlassCard(
      level: GlassSurfaceLevel.standard,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: colors.textSecondary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.check_circle_outline_rounded,
              color: colors.textSecondary,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hasPerson ? iou.counterparty!.trim() : iou.title,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  '${hasPerson ? '${iou.title} • ' : ''}Split of ${hideBalances ? Money.masked() : Money.format(iou.totalMinor, trimTrailingZeroDecimals: true)} • ${DateFormat('dd MMM').format(iou.createdAt)}',
                  style: Theme.of(context).textTheme.labelMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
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
                    : Money.format(
                        iou.owedMinor,
                        trimTrailingZeroDecimals: true,
                      ),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: colors.textSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (onReopen != null)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 30),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 4,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      onPressed: onReopen,
                      child: const Text(
                        'Reopen',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  const SizedBox(width: 6),
                  GestureDetector(
                    onTap: onDelete,
                    child: Icon(
                      Icons.delete_outline_rounded,
                      size: 18,
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PersonSummaryCard extends StatelessWidget {
  const _PersonSummaryCard({
    required this.person,
    required this.items,
    required this.hideBalances,
    required this.onSettleAll,
  });

  final String person;
  final List<SplitIou> items;
  final bool hideBalances;
  final VoidCallback onSettleAll;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final totalMinor = items.fold<int>(0, (s, i) => s + i.owedMinor);
    return GlassCard(
      level: GlassSurfaceLevel.standard,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: colors.income.withValues(alpha: 0.14),
            child: Text(
              person.isNotEmpty ? person[0].toUpperCase() : '?',
              style: TextStyle(
                color: colors.income,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  person,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
                Text(
                  '${items.length} pending ${items.length == 1 ? 'split' : 'splits'} • ${items.map((e) => e.title).take(2).join(', ')}',
                  style: Theme.of(context).textTheme.labelMedium,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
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
                    : Money.format(totalMinor, trimTrailingZeroDecimals: true),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: colors.income,
                ),
              ),
              const SizedBox(height: 6),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF2563EB),
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
                onPressed: onSettleAll,
                child: const Text(
                  'Settle All',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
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

class _EmptySplitsCard extends StatelessWidget {
  const _EmptySplitsCard({
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return GlassCard(
      level: GlassSurfaceLevel.standard,
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          Icon(
            Icons.call_split_rounded,
            size: 36,
            color: colors.income,
          ),
          const SizedBox(height: 10),
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.textSecondary,
                ),
          ),
        ],
      ),
    );
  }
}
