import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/transaction_record.dart';
import '../transactions/add_transaction_screen.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';
import 'add_edit_account_screen.dart';

class AccountDetailScreen extends ConsumerWidget {
  const AccountDetailScreen({super.key, required this.accountId});

  final String accountId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.vaultaColors;
    final accountsAsync = ref.watch(accountsWithBalanceProvider);
    final txsAsync = ref.watch(transactionsStreamProvider);
    final hideBalances = ref.watch(privacyHideBalancesProvider);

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
                final found =
                    items.where((i) => i.account.id == accountId).firstOrNull;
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
                final found =
                    items.where((i) => i.account.id == accountId).firstOrNull;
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
            final item =
                items.where((i) => i.account.id == accountId).firstOrNull;
            if (item == null) {
              return const Center(child: Text('Account not found'));
            }
            final acc = item.account;
            final txs = (txsAsync.value ?? const <TransactionRecord>[])
                .where(
                  (t) =>
                      t.accountId == accountId ||
                      t.destinationAccountId == accountId,
                )
                .toList();

            return ListView(
              padding: const EdgeInsets.all(20),
              children: [
                GlassCard(
                  elevated: true,
                  borderRadius: VaultaRadii.featureCard,
                  padding: const EdgeInsets.all(22),
                  gradientColors: [Color(acc.colorValue)],
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        acc.name,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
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
                const SizedBox(height: 20),
                Text(
                  'Account Activity',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 10),
                if (txs.isEmpty)
                  GlassCard(
                    child: Text(
                      'No transactions recorded for this account yet.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  )
                else
                  for (final tx in txs) ...[
                    GlassCard(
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
                                  tx.description?.isNotEmpty == true
                                      ? tx.description!
                                      : tx.type.name.toUpperCase(),
                                  style:
                                      Theme.of(context).textTheme.titleMedium,
                                ),
                                Text(
                                  DateFormat('dd MMM yyyy').format(
                                    tx.transactionAt,
                                  ),
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                            ),
                          ),
                          Text(
                            Money.format(tx.amountMinor),
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  color: tx.type == TransactionType.income
                                      ? colors.income
                                      : (tx.type == TransactionType.expense
                                          ? colors.expense
                                          : colors.transfer),
                                ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
              ],
            );
          },
        ),
      ),
    );
  }
}

