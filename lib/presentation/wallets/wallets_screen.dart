import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/router/vaulta_page_route.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../data/repositories/wallet_repository.dart';
import '../../domain/entities/account.dart';
import '../widgets/glass_card.dart';
import '../widgets/money_text.dart';
import 'account_detail_screen.dart';
import 'add_edit_account_screen.dart';
import 'net_worth_screen.dart';

class WalletsScreen extends ConsumerStatefulWidget {
  const WalletsScreen({super.key});

  @override
  ConsumerState<WalletsScreen> createState() => _WalletsScreenState();
}

class _WalletsScreenState extends ConsumerState<WalletsScreen> {
  bool _showArchived = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final accountsAsync = ref.watch(accountsWithBalanceProvider);
    final hideBalances = ref.watch(privacyHideBalancesProvider);

    return accountsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text('Error loading wallets: $err')),
      data: (items) {
        final active = items.where((i) => !i.account.isArchived).toList();
        final archived = items.where((i) => i.account.isArchived).toList();

        var totalAssets = 0;
        var totalLiabilities = 0;
        for (final item in active) {
          if (!item.account.includeInTotal) continue;
          if (item.account.type.isLiability) {
            totalLiabilities += item.summary.currentBalanceMinor;
          } else {
            totalAssets += item.summary.currentBalanceMinor;
          }
        }
        final netBalance = totalAssets - totalLiabilities;

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 120),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Wallets',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      onPressed: () => Navigator.of(context).push(
                        VaultaPageRoute(
                          builder: (_) => const NetWorthScreen(),
                        ),
                      ),
                      icon: const Icon(Icons.trending_up_rounded, size: 18),
                      label: const Text('Net Worth'),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filledTonal(
                      tooltip: 'Add Wallet',
                      onPressed: () => _openAccountForm(context, ref),
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 14),
            GlassCard(
              elevated: true,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Total Assets',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      Text(
                        hideBalances
                            ? Money.masked()
                            : Money.format(totalAssets),
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              color: colors.income,
                            ),
                      ),
                    ],
                  ),
                  if (totalLiabilities > 0) ...[
                    const SizedBox(height: 8),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Credit Card Liabilities',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        Text(
                          hideBalances
                              ? Money.masked()
                              : '-${Money.format(totalLiabilities)}',
                          style:
                              Theme.of(context).textTheme.titleMedium?.copyWith(
                                    color: colors.expense,
                                  ),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Net Worth',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        Text(
                          hideBalances
                              ? Money.masked()
                              : Money.format(netBalance),
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            for (final item in active) ...[
              _AccountCard(
                item: item,
                hideBalances: hideBalances,
                onTap: () => Navigator.of(context).push(
                  VaultaPageRoute(
                    builder: (_) =>
                        AccountDetailScreen(accountId: item.account.id),
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (archived.isNotEmpty) ...[
              TextButton.icon(
                onPressed: () => setState(() => _showArchived = !_showArchived),
                icon: Icon(
                  _showArchived
                      ? Icons.expand_less_rounded
                      : Icons.expand_more_rounded,
                ),
                label: Text('Archived (${archived.length})'),
              ),
              if (_showArchived)
                for (final item in archived) ...[
                  _AccountCard(
                    item: item,
                    hideBalances: hideBalances,
                    onTap: () => Navigator.of(context).push(
                      VaultaPageRoute(
                        builder: (_) =>
                            AccountDetailScreen(accountId: item.account.id),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
            ],
          ],
        );
      },
    );
  }

  Future<void> _openAccountForm(BuildContext context, WidgetRef ref) async {
    await Navigator.of(context).push(
      VaultaPageRoute(builder: (_) => const AddEditAccountScreen()),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.item,
    required this.hideBalances,
    required this.onTap,
  });

  final AccountWithBalance item;
  final bool hideBalances;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final acc = item.account;
    final isCard = acc.type.isLiability;
    final balance = item.summary.currentBalanceMinor;
    final cardColor = Color(acc.colorValue);
    final creditLimit = acc.creditLimitMinor;
    final usedRatio = (isCard && creditLimit != null && creditLimit > 0)
        ? (balance.clamp(0, creditLimit) / creditLimit).clamp(0.0, 1.0)
        : null;

    return GlassCard(
      elevated: true,
      borderRadius: VaultaRadii.featureCard,
      onTap: onTap,
      padding: const EdgeInsets.all(20),
      gradientColors: [cardColor],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                ),
                child: Icon(
                  _iconForType(acc.type),
                  color: Colors.white,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      acc.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      acc.institutionName?.isNotEmpty == true
                          ? '${acc.institutionName!} • ${_labelForType(acc.type)}'
                          : _labelForType(acc.type),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 12,
                      ),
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
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  acc.cardSuffix != null && acc.cardSuffix!.isNotEmpty
                      ? '•••• ${acc.cardSuffix}'
                      : _badgeForType(acc.type),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Icon(
                Icons.chevron_right_rounded,
                color: Colors.white.withValues(alpha: 0.8),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Container(
            height: 1,
            color: Colors.white.withValues(alpha: 0.14),
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isCard ? 'OUTSTANDING' : 'AVAILABLE BALANCE',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.72),
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                    ),
                  ),
                  const SizedBox(height: 4),
                  MoneyText(
                    minorUnits: isCard && balance > 0 ? -balance : balance,
                    masked: hideBalances,
                    deemphasizeDecimals: true,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontSize: 25,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                ],
              ),
              if (isCard && item.summary.availableCreditMinor != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    hideBalances
                        ? 'Avail: ${Money.masked()}'
                        : 'Avail: ${Money.format(item.summary.availableCreditMinor!, trimTrailingZeroDecimals: true)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                )
              else
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        acc.includeInTotal
                            ? Icons.check_circle_outline_rounded
                            : Icons.visibility_off_outlined,
                        color: Colors.white.withValues(alpha: 0.9),
                        size: 13,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        acc.includeInTotal ? 'In Net Worth' : 'Excluded',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          if (usedRatio != null) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: usedRatio,
                minHeight: 5,
                backgroundColor: Colors.white.withValues(alpha: 0.18),
                valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _badgeForType(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return 'BANK';
      case AccountType.cash:
        return 'CASH';
      case AccountType.creditCard:
        return 'CREDIT';
      case AccountType.debitLinked:
        return 'DEBIT';
      case AccountType.other:
        return 'WALLET';
    }
  }

  IconData _iconForType(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return Icons.account_balance_rounded;
      case AccountType.cash:
        return Icons.wallet_rounded;
      case AccountType.creditCard:
        return Icons.credit_card_rounded;
      case AccountType.debitLinked:
        return Icons.payment_rounded;
      case AccountType.other:
        return Icons.account_balance_wallet_rounded;
    }
  }

  String _labelForType(AccountType type) {
    switch (type) {
      case AccountType.bank:
        return 'Bank Account';
      case AccountType.cash:
        return 'Cash Wallet';
      case AccountType.creditCard:
        return 'Credit Card';
      case AccountType.debitLinked:
        return 'Debit Card';
      case AccountType.other:
        return 'Wallet';
    }
  }
}

