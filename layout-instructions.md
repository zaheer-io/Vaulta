# Vaulta Layout Instructions

## 1. Sliding Segmented Pill Track (`_SegmentedPillTrack<T>`)

### What It Is
The timeframe selector at the top of **Analytics & Reports** (`This Month`, `Last Month`, `3 Months`, `Year`) is a custom **Sliding Segmented Pill Track** (`_SegmentedPillTrack<T>` in `lib/presentation/insights/insights_screen.dart`).  
Unlike Material 3's static `SegmentedButton`, this is an iOS-style `Stack` + `AnimatedAlign` sliding thumb control where an elevated pill smoothly glides behind equal-width labels.

### Exact Styling Specs
- **Outer Track Container:**
  - `height: 42`
  - `padding: const EdgeInsets.all(4)`
  - `borderRadius: BorderRadius.circular(VaultaRadii.pill)`
  - Track color: `Colors.white.withValues(alpha: 0.08)` in Dark Mode, `Colors.black.withValues(alpha: 0.06)` in Light Mode
- **Sliding Active Thumb:**
  - `AnimatedAlign` with `duration: const Duration(milliseconds: 240)` and `curve: Curves.easeOutCubic`
  - Horizontal alignment formula: `alignX = values.length <= 1 ? 0.0 : -1.0 + (2.0 * idx / (values.length - 1))`
  - `FractionallySizedBox(widthFactor: 1 / values.length, heightFactor: 1)`
  - Decoration: `color: colors.surfaceElevated`, `borderRadius: BorderRadius.circular(VaultaRadii.pill)`, `BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 6, offset: const Offset(0, 2))`
- **Segment Labels (`Row` of `Expanded` `GestureDetector`s):**
  - `HitTestBehavior.opaque`
  - `Text` with `maxLines: 1`, `overflow: TextOverflow.ellipsis`, `fontSize: 12`
  - Active: `FontWeight.w700`, `color: colors.textPrimary`
  - Inactive: `FontWeight.w500`, `color: colors.textSecondary`

### Prompt / Instructions to Reuse This Pattern
> Build a generic `_SegmentedPillTrack<T>` widget using a `42px`-tall pill-rounded `Container` (`EdgeInsets.all(4)`, subtle translucent track fill: `white @ 8%` dark / `black @ 6%` light). Inside a `Stack`, place an `AnimatedAlign` (`240ms`, `Curves.easeOutCubic`) wrapping a `FractionallySizedBox(widthFactor: 1 / values.length, heightFactor: 1)` as the sliding active thumb (`colors.surfaceElevated`, `VaultaRadii.pill`, soft `blurRadius: 6` shadow). Overlay a `Row` of `Expanded` `GestureDetector(behavior: HitTestBehavior.opaque)` items with centered `12px` single-line labels (`w700` `textPrimary` when selected, `w500` `textSecondary` when unselected).
