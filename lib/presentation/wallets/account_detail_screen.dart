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
import '../../domain/entities/transaction_record.dart';
import '../transactions/add_transaction_screen.dart';
import '../transactions/transaction_detail_screen.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';
import 'add_edit_account_screen.dart';

enum _AccountTxFilter { all, income, expense, transfer }

class AccountDetailScreen extends ConsumerStatefulWidget {
  const AccountDetailScreen({super.key, required this.accountId});

  final String accountId;

  @override
  ConsumerState<AccountDetailScreen> createState() =>
      _AccountDetailScreenState();
}

class _AccountDetailScreenState extends ConsumerState<AccountDetailScreen> {
  _AccountTxFilter _filter = _AccountTxFilter.all;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final accountsAsync = ref.watch(accountsWithBalanceProvider);
    final txsAsync = ref.watch(transactionsStreamProvider);
    final categories =
        ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[];
    final hideBalances = ref.watch(privacyHideBalancesProvider);

    final catById = {for (final c in categories) c.id: c};

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Account Details'),
          actions: [
            IconButton(
              tooltip: 'Edit Wallet',
              onPressed: () {
                final items = accountsAsync.value ?? const [];
                final found = items
                    .where((i) => i.account.id == widget.accountId)
                    .firstOrNull;
                if (found == null) return;
                Navigator.of(context).push(
                  VaultaPageRoute(
                    builder: (_) =>
                        AddEditAccountScreen(existingAccount: found.account),
                  ),
                );
              },
              icon: const Icon(Icons.edit_outlined),
            ),
            IconButton(
              tooltip: 'Delete Wallet',
              onPressed: () async {
                final items = accountsAsync.value ?? const [];
                final found = items
                    .where((i) => i.account.id == widget.accountId)
                    .firstOrNull;
                if (found == null) return;
                final acc = found.account;
                final allTxs = txsAsync.value ?? const <TransactionRecord>[];
                final relatedCount = allTxs
                    .where((t) =>
                        t.accountId == acc.id ||
                        t.destinationAccountId == acc.id)
                    .length;
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('Delete Wallet?'),
                    content: Text(
                      relatedCount > 0
                          ? '"${acc.name}" has $relatedCount transaction(s). Deleting it will permanently remove this wallet and those transactions.'
                          : 'Are you sure you want to permanently remove "${acc.name}"?',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancel'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: colors.danger,
                        ),
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Delete'),
                      ),
                    ],
                  ),
                );
                if (confirm != true || !context.mounted) return;
                await ref
                    .read(walletRepositoryProvider)
                    .deleteAccountCascade(acc.id);
                if (context.mounted) {
                  VaultaToast.info(context, 'Wallet deleted');
                  Navigator.of(context).pop();
                }
              },
              icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
            ),
          ],
        ),
        body: accountsAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Error: $e')),
          data: (items) {
            final item = items
                .where((i) => i.account.id == widget.accountId)
                .firstOrNull;
            if (item == null) {
              return const Center(child: Text('Account not found'));
            }
            final acc = item.account;
            final accountById = {for (final i in items) i.account.id: i.account};

            final allAccTxs = (txsAsync.value ?? const <TransactionRecord>[])
                .where(
                  (t) =>
                      !t.isDeleted &&
                      (t.accountId == widget.accountId ||
                          t.destinationAccountId == widget.accountId),
                )
                .toList()
              ..sort((a, b) => b.transactionAt.compareTo(a.transactionAt));

            var totalInflow = 0;
            var totalOutflow = 0;
            for (final tx in allAccTxs) {
              if (tx.type == TransactionType.income) {
                totalInflow += tx.amountMinor;
              } else if (tx.type == TransactionType.expense) {
                totalOutflow += tx.amountMinor;
              } else if (tx.type == TransactionType.transfer ||
                  tx.type == TransactionType.creditCardSettlement) {
                if (tx.destinationAccountId == widget.accountId) {
                  totalInflow += tx.amountMinor;
                } else {
                  totalOutflow += tx.amountMinor;
                }
              }
            }

            final filteredTxs = allAccTxs.where((tx) {
              switch (_filter) {
                case _AccountTxFilter.all:
                  return true;
                case _AccountTxFilter.income:
                  return tx.type == TransactionType.income;
                case _AccountTxFilter.expense:
                  return tx.type == TransactionType.expense;
                case _AccountTxFilter.transfer:
                  return tx.type == TransactionType.transfer ||
                      tx.type == TransactionType.creditCardSettlement;
              }
            }).toList();

            // Group filtered transactions by calendar date
            final grouped = <DateTime, List<TransactionRecord>>{};
            for (final tx in filteredTxs) {
              final day = DateTime(
                tx.transactionAt.year,
                tx.transactionAt.month,
                tx.transactionAt.day,
              );
              grouped.putIfAbsent(day, () => []).add(tx);
            }
            final sortedDays = grouped.keys.toList()
              ..sort((a, b) => b.compareTo(a));

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                // 1. Hero Account Balance Card
                GlassCard(
                  elevated: true,
                  borderRadius: VaultaRadii.featureCard,
                  padding: const EdgeInsets.all(22),
                  gradientColors: [Color(acc.colorValue)],
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              acc.name,
                              style: Theme.of(context)
                                  .textTheme
                                  .titleLarge
                                  ?.copyWith(
                                    color: Colors.white,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                            child: Text(
                              acc.type.name.toUpperCase(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        hideBalances
                            ? Money.masked()
                            : Money.format(item.summary.currentBalanceMinor),
                        style: Theme.of(context)
                            .textTheme
                            .headlineLarge
                            ?.copyWith(color: Colors.white),
                      ),
                      if (item.summary.availableCreditMinor != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Available Credit: ${hideBalances ? Money.masked() : Money.format(item.summary.availableCreditMinor!)}',
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: Colors.white.withValues(alpha: 0.85),
                                  ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.45),
                                ),
                              ),
                              onPressed: () => Navigator.of(context).push(
                                VaultaPageRoute(
                                  builder: (_) => const AddTransactionScreen(
                                    initialType: TransactionType.transfer,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.swap_horiz_rounded),
                              label: const Text('Transfer'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.45),
                                ),
                              ),
                              onPressed: () async {
                                await ref
                                    .read(walletRepositoryProvider)
                                    .setAccountArchived(acc.id, !acc.isArchived);
                              },
                              icon: Icon(
                                acc.isArchived
                                    ? Icons.unarchive_rounded
                                    : Icons.archive_outlined,
                              ),
                              label:
                                  Text(acc.isArchived ? 'Restore' : 'Archive'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // 2. Account Inflow / Outflow / Count Summary
                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _AccMetric(
                          label: 'Total In',
                          value: hideBalances
                              ? Money.masked()
                              : Money.format(
                                  totalInflow,
                                  trimTrailingZeroDecimals: true,
                                ),
                          color: colors.income,
                        ),
                      ),
                      Expanded(
                        child: _AccMetric(
                          label: 'Total Out',
                          value: hideBalances
                              ? Money.masked()
                              : Money.format(
                                  totalOutflow,
                                  trimTrailingZeroDecimals: true,
                                ),
                          color: colors.expense,
                        ),
                      ),
                      Expanded(
                        child: _AccMetric(
                          label: 'Records',
                          value: '${allAccTxs.length}',
                          color: colors.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),

                // 3. Header + Filter Pills
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Ledger (${filteredTxs.length})',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final f in _AccountTxFilter.values) ...[
                        ChoiceChip(
                          label: Text(switch (f) {
                            _AccountTxFilter.all => 'All',
                            _AccountTxFilter.income => 'Income',
                            _AccountTxFilter.expense => 'Expense',
                            _AccountTxFilter.transfer => 'Transfers',
                          }),
                          selected: _filter == f,
                          onSelected: (_) => setState(() => _filter = f),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                if (filteredTxs.isEmpty)
                  GlassCard(
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: Text(
                        'No matching records for this account.',
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                    ),
                  )
                else
                  for (final day in sortedDays) ...[
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6, top: 6),
                      child: Text(
                        _formatDayHeader(day),
                        style: Theme.of(context).textTheme.labelMedium?.copyWith(
                              color: colors.textSecondary,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    GlassCard(
                      level: GlassSurfaceLevel.standard,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        children: [
                          for (var i = 0; i < grouped[day]!.length; i++) ...[
                            if (i > 0) const Divider(height: 1, indent: 64),
                            _AccountRecordTile(
                              tx: grouped[day]![i],
                              currentAccountId: widget.accountId,
                              catById: catById,
                              accountById: accountById,
                              hideBalances: hideBalances,
                              onTap: () => Navigator.of(context).push(
                                VaultaPageRoute(
                                  builder: (_) => TransactionDetailScreen(
                                    transaction: grouped[day]![i],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }

  String _formatDayHeader(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    if (day == today) return 'Today';
    if (day == yesterday) return 'Yesterday';
    return DateFormat('EEE, dd MMM yyyy').format(day);
  }
}

class _AccMetric extends StatelessWidget {
  const _AccMetric({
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
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: colors.textSecondary,
              ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ],
    );
  }
}

class _AccountRecordTile extends StatelessWidget {
  const _AccountRecordTile({
    required this.tx,
    required this.currentAccountId,
    required this.catById,
    required this.accountById,
    required this.hideBalances,
    required this.onTap,
  });

  final TransactionRecord tx;
  final String currentAccountId;
  final Map<String, CategoryEntity> catById;
  final Map<String, Account> accountById;
  final bool hideBalances;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final cat = tx.categoryId != null ? catById[tx.categoryId] : null;
    final isTransfer = tx.type == TransactionType.transfer ||
        tx.type == TransactionType.creditCardSettlement;
    final isIncoming = tx.type == TransactionType.income ||
        (isTransfer && tx.destinationAccountId == currentAccountId);

    final iconColor = cat != null
        ? Color(cat.color)
        : (isTransfer
            ? colors.transfer
            : (isIncoming ? colors.income : colors.expense));
    final amountColor = isTransfer
        ? colors.transfer
        : (isIncoming ? colors.income : colors.expense);

    String title;
    if (tx.description?.trim().isNotEmpty ?? false) {
      title = tx.description!.trim();
    } else if (isTransfer) {
      final otherId = isIncoming ? tx.accountId : tx.destinationAccountId;
      final otherName = accountById[otherId]?.name ?? 'Wallet';
      title = isIncoming ? 'Transfer from $otherName' : 'Transfer to $otherName';
    } else {
      title = cat?.name ?? (isIncoming ? 'Income' : 'Expense');
    }

    final metaParts = <String>[
      DateFormat('hh:mm a').format(tx.transactionAt),
      if (cat != null && (tx.description?.trim().isNotEmpty ?? false)) cat.name,
      if (tx.locationText?.trim().isNotEmpty ?? false) tx.locationText!.trim(),
      if (tx.paymentMethod?.trim().isNotEmpty ?? false)
        tx.paymentMethod!.trim(),
    ];

    final prefix = isIncoming ? '+' : '-';

    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: iconColor.withValues(alpha: 0.14),
        child: Icon(
          isTransfer
              ? Icons.swap_horiz_rounded
              : (cat != null
                  ? categoryIconFor(cat.icon)
                  : Icons.receipt_long_rounded),
          color: iconColor,
          size: 19,
        ),
      ),
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14.5),
      ),
      subtitle: Text(
        metaParts.join(' • '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: colors.textSecondary),
      ),
      trailing: Text(
        hideBalances
            ? Money.masked()
            : '$prefix${Money.format(tx.amountMinor, trimTrailingZeroDecimals: true)}',
        style: TextStyle(
          fontSize: 14.5,
          fontWeight: FontWeight.w800,
          color: amountColor,
        ),
      ),
    );
  }
}
