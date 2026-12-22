import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/providers/app_providers.dart';
import '../../core/utils/money.dart';

/// Displays formatted currency with tabular numerals and optionally
/// de-emphasizes the `.00` decimal portion for high-end banking readability.
class MoneyText extends ConsumerWidget {
  const MoneyText({
    super.key,
    required this.minorUnits,
    required this.style,
    this.deemphasizeDecimals = false,
    this.showSign = false,
    this.masked = false,
  });

  final int minorUnits;
  final TextStyle? style;
  final bool deemphasizeDecimals;
  final bool showSign;
  final bool masked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(defaultCurrencyProvider);
    ref.watch(fxRatesProvider);
    final baseStyle = (style ?? const TextStyle()).copyWith(
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    if (masked) {
      return Text(Money.masked(), style: baseStyle);
    }

    final formatted = Money.format(minorUnits, showSign: showSign);
    if (!deemphasizeDecimals || !formatted.contains('.')) {
      return Text(formatted, style: baseStyle);
    }

    final dotIdx = formatted.lastIndexOf('.');
    final whole = formatted.substring(0, dotIdx);
    final decimals = formatted.substring(dotIdx);
    final baseSize = baseStyle.fontSize ?? 16.0;

    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: whole, style: baseStyle),
          TextSpan(
            text: decimals,
            style: baseStyle.copyWith(
              fontSize: baseSize * 0.68,
              color: (baseStyle.color ?? Colors.white).withValues(alpha: 0.65),
            ),
          ),
        ],
      ),
    );
  }
}

