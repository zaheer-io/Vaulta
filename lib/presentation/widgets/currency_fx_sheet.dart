import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../data/services/currency_service.dart';
import 'glass_card.dart';
import 'segmented_pill_track.dart';

/// Opens the shared Currency & Live FX bottom sheet.
///
/// [initialTab] = 0 focuses on selecting the Primary Display Currency (Settings),
/// [initialTab] = 1 opens the Live FX Rate Board & Converter (Home Dashboard).
Future<void> showCurrencySheet(
  BuildContext context, {
  int initialTab = 0,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final amountCtrl = TextEditingController(text: '100');
  var fromCode = 'USD';
  var toCode = container.read(defaultCurrencyProvider);
  if (toCode == fromCode) toCode = 'INR';
  var refreshing = false;
  var tabIndex = initialTab.clamp(0, 1);

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (ctx) => Consumer(
      builder: (ctx, ref, _) {
        final colors = ctx.vaultaColors;
        final currentCode = ref.watch(defaultCurrencyProvider);
        final fx = ref.watch(fxRatesProvider);
        const royalBlue = Color(0xFF2563EB);
        final maxH = MediaQuery.of(ctx).size.height * 0.86;

        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final rawAmt = double.tryParse(amountCtrl.text.trim()) ?? 0.0;
            final rate = CurrencyService.rateBetween(
              fromCode,
              toCode,
              fx.ratesFromInr,
            );
            final invRate = rate > 0 ? 1.0 / rate : 0.0;
            final converted = rawAmt * rate;
            final toInfo = CurrencyService.infoFor(toCode);
            final updatedTime = TimeOfDay.fromDateTime(fx.updatedAt).format(ctx);

            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  12,
                  0,
                  12,
                  MediaQuery.of(ctx).viewInsets.bottom + 12,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: maxH),
                  child: GlassCard(
                    elevated: true,
                    borderRadius: VaultaRadii.sheet,
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Container(
                              width: 40,
                              height: 4,
                              margin: const EdgeInsets.only(bottom: 14),
                              decoration: BoxDecoration(
                                color: colors.textSecondary
                                    .withValues(alpha: 0.35),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          // Header
                          Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: royalBlue.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(13),
                                ),
                                child: const Icon(
                                  Icons.currency_exchange_rounded,
                                  color: royalBlue,
                                  size: 21,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      tabIndex == 0
                                          ? 'Primary Currency'
                                          : 'Live FX Rates',
                                      style: Theme.of(ctx).textTheme.titleLarge,
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        Container(
                                          width: 7,
                                          height: 7,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: fx.isLive
                                                ? colors.income
                                                : colors.textSecondary,
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Text(
                                            fx.isLive
                                                ? 'Live FX • Updated $updatedTime'
                                                : 'Offline fallback rates',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: fx.isLive
                                                  ? colors.income
                                                  : colors.textSecondary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: royalBlue,
                                  side: BorderSide(
                                    color: royalBlue.withValues(alpha: 0.35),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 8,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius:
                                        BorderRadius.circular(VaultaRadii.pill),
                                  ),
                                ),
                                onPressed: refreshing
                                    ? null
                                    : () async {
                                        setSheetState(() => refreshing = true);
                                        await ref
                                            .read(fxRatesProvider.notifier)
                                            .refresh(force: true);
                                        if (ctx.mounted) {
                                          setSheetState(
                                            () => refreshing = false,
                                          );
                                        }
                                      },
                                icon: Icon(
                                  refreshing
                                      ? Icons.hourglass_top_rounded
                                      : Icons.refresh_rounded,
                                  size: 16,
                                ),
                                label: Text(
                                  refreshing ? 'Updating' : 'Refresh',
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),

                          // Segmented Toggle
                          SegmentedPillTrack<int>(
                            values: const [0, 1],
                            selected: tabIndex,
                            labelOf: (i) => i == 0
                                ? 'Select Currency'
                                : 'Live FX & Converter',
                            onChanged: (i) => setSheetState(() => tabIndex = i),
                          ),
                          const SizedBox(height: 14),

                          if (tabIndex == 1) ...[
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    royalBlue.withValues(alpha: 0.12),
                                    royalBlue.withValues(alpha: 0.05),
                                  ],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(
                                  color: royalBlue.withValues(alpha: 0.25),
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text(
                                        'TWO-WAY FX CONVERTER',
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.8,
                                          color: royalBlue,
                                        ),
                                      ),
                                      Text(
                                        '1 $fromCode = ${rate.toStringAsFixed(4)} $toCode',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: colors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextField(
                                          controller: amountCtrl,
                                          keyboardType: const TextInputType
                                              .numberWithOptions(decimal: true),
                                          onChanged: (_) =>
                                              setSheetState(() {}),
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                          decoration: InputDecoration(
                                            isDense: true,
                                            hintText: '100',
                                            prefixText:
                                                '${CurrencyService.infoFor(fromCode).symbol} ',
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      _FxCurrencyPill(
                                        code: fromCode,
                                        onTap: () async {
                                          final picked =
                                              await _pickFxCurrencySheet(
                                            ctx,
                                            title: 'Convert From',
                                            selectedCode: fromCode,
                                            ratesFromInr: fx.ratesFromInr,
                                          );
                                          if (picked != null && ctx.mounted) {
                                            setSheetState(
                                              () => fromCode = picked,
                                            );
                                          }
                                        },
                                      ),
                                      IconButton(
                                        tooltip: 'Swap currencies',
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () {
                                          setSheetState(() {
                                            final tmp = fromCode;
                                            fromCode = toCode;
                                            toCode = tmp;
                                          });
                                        },
                                        icon: const Icon(
                                          Icons.swap_horiz_rounded,
                                          color: royalBlue,
                                        ),
                                      ),
                                      _FxCurrencyPill(
                                        code: toCode,
                                        onTap: () async {
                                          final picked =
                                              await _pickFxCurrencySheet(
                                            ctx,
                                            title: 'Convert To',
                                            selectedCode: toCode,
                                            ratesFromInr: fx.ratesFromInr,
                                          );
                                          if (picked != null && ctx.mounted) {
                                            setSheetState(
                                              () => toCode = picked,
                                            );
                                          }
                                        },
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      for (final preset in const [
                                        '1',
                                        '10',
                                        '100',
                                        '1000',
                                      ]) ...[
                                        GestureDetector(
                                          onTap: () {
                                            amountCtrl.text = preset;
                                            setSheetState(() {});
                                          },
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: colors.surface,
                                              borderRadius:
                                                  BorderRadius.circular(
                                                VaultaRadii.pill,
                                              ),
                                              border: Border.all(
                                                color: colors.glassBorder,
                                              ),
                                            ),
                                            child: Text(
                                              preset,
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: colors.textPrimary,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                      ],
                                      const Spacer(),
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            '${toInfo.symbol}${converted.toStringAsFixed(toInfo.decimalDigits)}',
                                            style: const TextStyle(
                                              fontSize: 20,
                                              fontWeight: FontWeight.w800,
                                              color: royalBlue,
                                            ),
                                          ),
                                          Text(
                                            '1 $toCode = ${invRate.toStringAsFixed(4)} $fromCode',
                                            style: TextStyle(
                                              fontSize: 10.5,
                                              color: colors.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 14),
                            Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: Text(
                                '1 $fromCode across supported currencies (tap to load):',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ),
                            for (final c in CurrencyService.supported
                                .where((e) => e.code != fromCode))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 7),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(13),
                                  onTap: () =>
                                      setSheetState(() => toCode = c.code),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colors.surface,
                                      borderRadius: BorderRadius.circular(13),
                                      border: Border.all(
                                        color: colors.glassBorder
                                            .withValues(alpha: 0.7),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Text(
                                          '${c.symbol} ${c.code}',
                                          style: TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: colors.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            c.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: colors.textSecondary,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          '${c.symbol}${CurrencyService.rateBetween(fromCode, c.code, fx.ratesFromInr).toStringAsFixed(c.decimalDigits == 0 ? 2 : 3)}',
                                          style: const TextStyle(
                                            fontSize: 13.5,
                                            fontWeight: FontWeight.w800,
                                            color: royalBlue,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ] else ...[
                            for (final c in CurrencyService.supported)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(14),
                                  onTap: () {
                                    ref
                                        .read(defaultCurrencyProvider.notifier)
                                        .setCurrency(c.code);
                                    setSheetState(() => toCode = c.code);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: currentCode == c.code
                                          ? royalBlue.withValues(alpha: 0.10)
                                          : colors.surface,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: currentCode == c.code
                                            ? royalBlue
                                            : colors.glassBorder
                                                .withValues(alpha: 0.7),
                                        width:
                                            currentCode == c.code ? 1.5 : 1.0,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 38,
                                          height: 38,
                                          decoration: BoxDecoration(
                                            color: currentCode == c.code
                                                ? royalBlue
                                                : royalBlue.withValues(
                                                    alpha: 0.10,
                                                  ),
                                            borderRadius:
                                                BorderRadius.circular(11),
                                          ),
                                          alignment: Alignment.center,
                                          child: Text(
                                            c.symbol,
                                            style: TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.w800,
                                              color: currentCode == c.code
                                                  ? Colors.white
                                                  : royalBlue,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                '${c.code} • ${c.name}',
                                                style: TextStyle(
                                                  fontSize: 13.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: colors.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 1),
                                              Text(
                                                c.code == 'INR'
                                                    ? 'Base ledger currency (₹)'
                                                    : '1 ${c.code} = ₹${CurrencyService.rateBetween(c.code, 'INR', fx.ratesFromInr).toStringAsFixed(2)}',
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: colors.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (currentCode == c.code)
                                          const Icon(
                                            Icons.check_circle_rounded,
                                            color: royalBlue,
                                            size: 20,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    ),
  );
  Future<void>.delayed(
    const Duration(milliseconds: 400),
    amountCtrl.dispose,
  );
}

class _FxCurrencyPill extends StatelessWidget {
  const _FxCurrencyPill({
    required this.code,
    required this.onTap,
  });

  final String code;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final info = CurrencyService.infoFor(code);
    const royalBlue = Color(0xFF2563EB);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: colors.glassBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                info.symbol,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
                  color: royalBlue,
                ),
              ),
              const SizedBox(width: 5),
              Text(
                info.code,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(width: 2),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 16,
                color: colors.textSecondary,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> _pickFxCurrencySheet(
  BuildContext context, {
  required String title,
  required String selectedCode,
  required Map<String, double> ratesFromInr,
}) async {
  final searchCtrl = TextEditingController();
  const royalBlue = Color(0xFF2563EB);

  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black54,
    builder: (ctx) {
      final colors = ctx.vaultaColors;
      final maxH = MediaQuery.of(ctx).size.height * 0.68;

      return StatefulBuilder(
        builder: (ctx, setSheetState) {
          final q = searchCtrl.text.trim().toLowerCase();
          final filtered = CurrencyService.supported.where((c) {
            if (q.isEmpty) return true;
            return c.code.toLowerCase().contains(q) ||
                c.name.toLowerCase().contains(q) ||
                c.symbol.toLowerCase().contains(q);
          }).toList();

          return SafeArea(
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                12,
                0,
                12,
                MediaQuery.of(ctx).viewInsets.bottom + 12,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxH),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: colors.glassBorder),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 38,
                        height: 4,
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          color: colors.textSecondary.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Row(
                        children: [
                          Text(
                            title,
                            style: Theme.of(ctx)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const Spacer(),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => Navigator.pop(ctx),
                            icon: const Icon(Icons.close_rounded, size: 20),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: searchCtrl,
                        onChanged: (_) => setSheetState(() {}),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Search currency code, name, or symbol...',
                          prefixIcon: const Icon(Icons.search_rounded, size: 19),
                          suffixIcon: q.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear_rounded, size: 18),
                                  onPressed: () {
                                    searchCtrl.clear();
                                    setSheetState(() {});
                                  },
                                )
                              : null,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Flexible(
                        child: filtered.isEmpty
                            ? Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 28),
                                child: Text(
                                  'No matching currencies',
                                  style: TextStyle(
                                    color: colors.textSecondary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              )
                            : ListView.separated(
                                shrinkWrap: true,
                                itemCount: filtered.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: 6),
                                itemBuilder: (_, i) {
                                  final c = filtered[i];
                                  final isSelected = c.code == selectedCode;
                                  final inrRate = CurrencyService.rateBetween(
                                    c.code,
                                    'INR',
                                    ratesFromInr,
                                  );
                                  return Material(
                                    color: Colors.transparent,
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(14),
                                      onTap: () => Navigator.pop(ctx, c.code),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 12,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isSelected
                                              ? royalBlue.withValues(alpha: 0.09)
                                              : colors.surface,
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          border: Border.all(
                                            color: isSelected
                                                ? royalBlue
                                                : colors.glassBorder,
                                          ),
                                        ),
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 38,
                                              height: 38,
                                              alignment: Alignment.center,
                                              decoration: BoxDecoration(
                                                color: isSelected
                                                    ? royalBlue
                                                    : colors.surface,
                                                borderRadius:
                                                    BorderRadius.circular(11),
                                              ),
                                              child: Text(
                                                c.symbol,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w800,
                                                  color: isSelected
                                                      ? Colors.white
                                                      : colors.textPrimary,
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 12),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${c.code} · ${c.name}',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: colors.textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    c.code == 'INR'
                                                        ? 'Base currency'
                                                        : '1 ${c.code} = ₹${inrRate.toStringAsFixed(2)}',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      color:
                                                          colors.textSecondary,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            if (isSelected)
                                              const Icon(
                                                Icons.check_circle_rounded,
                                                color: royalBlue,
                                                size: 20,
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      );
    },
  );

  Future<void>.delayed(
    const Duration(milliseconds: 300),
    searchCtrl.dispose,
  );
  return picked;
}
