import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../core/utils/money.dart';
import '../../domain/entities/asset_liability.dart';
import '../widgets/glass_card.dart';
import '../widgets/vaulta_toast.dart';

class NetWorthScreen extends ConsumerStatefulWidget {
  const NetWorthScreen({super.key});

  @override
  ConsumerState<NetWorthScreen> createState() => _NetWorthScreenState();
}

class _NetWorthScreenState extends ConsumerState<NetWorthScreen> {
  AssetLiabilityKind _tabKind = AssetLiabilityKind.asset;

  IconData _categoryIcon(AssetLiabilityCategory cat) {
    switch (cat) {
      case AssetLiabilityCategory.fd:
        return Icons.savings_rounded;
      case AssetLiabilityCategory.mutualFund:
        return Icons.pie_chart_rounded;
      case AssetLiabilityCategory.gold:
        return Icons.workspace_premium_rounded;
      case AssetLiabilityCategory.stock:
        return Icons.show_chart_rounded;
      case AssetLiabilityCategory.property:
        return Icons.home_work_rounded;
      case AssetLiabilityCategory.loan:
        return Icons.account_balance_rounded;
      case AssetLiabilityCategory.emi:
        return Icons.calendar_month_rounded;
      case AssetLiabilityCategory.other:
        return Icons.category_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final hideBalances = ref.watch(privacyHideBalancesProvider);
    final accountsWithBal =
        ref.watch(accountsWithBalanceProvider).value ?? const [];
    final items = ref.watch(assetLiabilityItemsStreamProvider).value ??
        const <AssetLiabilityItem>[];

    final liquidWalletsMinor = accountsWithBal
        .where((a) => !a.account.isArchived)
        .fold<int>(0, (sum, a) => sum + a.summary.currentBalanceMinor);

    final assets =
        items.where((e) => e.kind == AssetLiabilityKind.asset).toList();
    final liabilities =
        items.where((e) => e.kind == AssetLiabilityKind.liability).toList();

    final totalAssetsMinor =
        assets.fold<int>(0, (sum, e) => sum + e.currentValueMinor);
    final totalLiabilitiesMinor =
        liabilities.fold<int>(0, (sum, e) => sum + e.currentValueMinor);
    final netWorthMinor =
        liquidWalletsMinor + totalAssetsMinor - totalLiabilitiesMinor;

    final visibleItems =
        _tabKind == AssetLiabilityKind.asset ? assets : liabilities;

    String fmt(int m) => hideBalances
        ? Money.masked()
        : Money.format(m, trimTrailingZeroDecimals: true);

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Net Worth'),
          actions: [
            TextButton.icon(
              onPressed: () => _openEditorSheet(),
              icon: const Icon(Icons.add_rounded, size: 19),
              label: const Text('Add'),
            ),
          ],
        ),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              // Hero Net Worth Card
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
                    Text(
                      'TOTAL NET WORTH',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.9,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      fmt(netWorthMinor),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: _HeroBreakdownCell(
                            label: 'Wallets',
                            value: fmt(liquidWalletsMinor),
                          ),
                        ),
                        Expanded(
                          child: _HeroBreakdownCell(
                            label: 'Assets (+)',
                            value: fmt(totalAssetsMinor),
                          ),
                        ),
                        Expanded(
                          child: _HeroBreakdownCell(
                            label: 'Liabilities (−)',
                            value: fmt(totalLiabilitiesMinor),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Segmented Control (Assets | Liabilities)
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<AssetLiabilityKind>(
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
                    ButtonSegment(
                      value: AssetLiabilityKind.asset,
                      label: Text('Assets (${assets.length})'),
                    ),
                    ButtonSegment(
                      value: AssetLiabilityKind.liability,
                      label: Text('Liabilities (${liabilities.length})'),
                    ),
                  ],
                  selected: {_tabKind},
                  onSelectionChanged: (sel) {
                    if (sel.isNotEmpty) {
                      setState(() => _tabKind = sel.first);
                    }
                  },
                ),
              ),
              const SizedBox(height: 14),

              if (visibleItems.isEmpty)
                GlassCard(
                  level: GlassSurfaceLevel.standard,
                  padding: const EdgeInsets.all(22),
                  child: Column(
                    children: [
                      Icon(
                        _tabKind == AssetLiabilityKind.asset
                            ? Icons.trending_up_rounded
                            : Icons.account_balance_rounded,
                        size: 36,
                        color: _tabKind == AssetLiabilityKind.asset
                            ? colors.income
                            : colors.expense,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _tabKind == AssetLiabilityKind.asset
                            ? 'No manual assets added yet'
                            : 'No loans or EMIs tracked yet',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _tabKind == AssetLiabilityKind.asset
                            ? 'Track Fixed Deposits, Mutual Funds, Gold, Stocks, or Property.'
                            : 'Track Home Loans, Car Loans, or active EMIs.',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                            ),
                      ),
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                          ),
                        ),
                        onPressed: () =>
                            _openEditorSheet(initialKind: _tabKind),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(
                          _tabKind == AssetLiabilityKind.asset
                              ? 'Add Asset'
                              : 'Add Liability',
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final item in visibleItems) ...[
                  GlassCard(
                    level: GlassSurfaceLevel.standard,
                    padding: const EdgeInsets.all(14),
                    onTap: () => _openEditorSheet(existing: item),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: (item.kind == AssetLiabilityKind.asset
                                    ? colors.income
                                    : colors.expense)
                                .withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            _categoryIcon(item.category),
                            color: item.kind == AssetLiabilityKind.asset
                                ? colors.income
                                : colors.expense,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.name,
                                style: Theme.of(context)
                                    .textTheme
                                    .titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w700),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                item.interestRateBps != null
                                    ? '${item.category.label} • ${(item.interestRateBps! / 100).toStringAsFixed(2)}% p.a.'
                                    : item.category.label,
                                style: Theme.of(context).textTheme.labelMedium,
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              fmt(item.currentValueMinor),
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                color: item.kind == AssetLiabilityKind.asset
                                    ? colors.income
                                    : colors.expense,
                              ),
                            ),
                            const SizedBox(height: 4),
                            GestureDetector(
                              onTap: () async {
                                await ref
                                    .read(netWorthRepositoryProvider)
                                    .deleteItem(item.id);
                                if (context.mounted) {
                                  VaultaToast.info(context, 'Item removed');
                                }
                              },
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
                  ),
                  const SizedBox(height: 10),
                ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openEditorSheet({
    AssetLiabilityItem? existing,
    AssetLiabilityKind? initialKind,
  }) async {
    var kind = existing?.kind ?? initialKind ?? _tabKind;
    var category = existing?.category ??
        AssetLiabilityCategory.forKind(kind).first;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final valueCtrl = TextEditingController(
      text: existing != null
          ? (existing.currentValueMinor / 100.0)
              .toStringAsFixed(existing.currentValueMinor % 100 == 0 ? 0 : 2)
          : '',
    );
    final rateCtrl = TextEditingController(
      text: existing?.interestRateBps != null
          ? (existing!.interestRateBps! / 100.0).toStringAsFixed(2)
          : '',
    );
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final cats = AssetLiabilityCategory.forKind(kind);
          if (!cats.contains(category)) {
            category = cats.first;
          }
          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      existing != null ? 'Update Item' : 'Add to Net Worth',
                      style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 12),
                    SegmentedButton<AssetLiabilityKind>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(
                          value: AssetLiabilityKind.asset,
                          label: Text('Asset'),
                        ),
                        ButtonSegment(
                          value: AssetLiabilityKind.liability,
                          label: Text('Liability'),
                        ),
                      ],
                      selected: {kind},
                      onSelectionChanged: (sel) {
                        if (sel.isNotEmpty) {
                          setSheetState(() {
                            kind = sel.first;
                            category =
                                AssetLiabilityCategory.forKind(kind).first;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        for (final c in cats)
                          ChoiceChip(
                            label: Text(c.label),
                            selected: category == c,
                            onSelected: (_) =>
                                setSheetState(() => category = c),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: InputDecoration(
                        labelText: 'Name',
                        hintText: kind == AssetLiabilityKind.asset
                            ? 'e.g. SBI Fixed Deposit, Nifty 50 SIP'
                            : 'e.g. Home Loan, Laptop EMI',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: TextField(
                            controller: valueCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: InputDecoration(
                              labelText: 'Current Value',
                              prefixText: '${Money.displaySymbol} ',
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: rateCtrl,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Rate (opt.)',
                              suffixText: '%',
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: notesCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Notes (optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 16),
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
                      onPressed: () {
                        if (nameCtrl.text.trim().isEmpty) return;
                        try {
                          final val = Money.parseToMinor(valueCtrl.text.trim());
                          if (val <= 0) return;
                        } catch (_) {
                          return;
                        }
                        Navigator.pop(ctx, true);
                      },
                      child: Text(
                        existing != null ? 'Save Changes' : 'Add Item',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (saved == true && mounted) {
      final valueMinor = Money.parseToMinor(valueCtrl.text.trim());
      final ratePct = double.tryParse(rateCtrl.text.trim());
      final rateBps = ratePct != null ? (ratePct * 100).round() : null;
      await ref.read(netWorthRepositoryProvider).saveItem(
            existingId: existing?.id,
            name: nameCtrl.text.trim(),
            kind: kind,
            category: category,
            currentValueMinor: valueMinor,
            interestRateBps: rateBps,
            notes: notesCtrl.text.trim(),
          );
      setState(() => _tabKind = kind);
    }
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      nameCtrl.dispose();
      valueCtrl.dispose();
      rateCtrl.dispose();
      notesCtrl.dispose();
    });
  }
}

class _HeroBreakdownCell extends StatelessWidget {
  const _HeroBreakdownCell({required this.label, required this.value});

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
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }
}
