import 'package:material_ui/material_ui.dart';

import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import 'glass_card.dart';

/// Shows a wheel-spinner time picker built with [ListWheelScrollView]
/// allowing the user to scroll Hour (1–12), Minute (00–59), and AM/PM.
Future<TimeOfDay?> showWheelTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  String title = 'Select Time',
}) {
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => _WheelTimePickerSheet(
      initialTime: initialTime,
      title: title,
    ),
  );
}

class _WheelTimePickerSheet extends StatefulWidget {
  const _WheelTimePickerSheet({
    required this.initialTime,
    required this.title,
  });

  final TimeOfDay initialTime;
  final String title;

  @override
  State<_WheelTimePickerSheet> createState() => _WheelTimePickerSheetState();
}

class _WheelTimePickerSheetState extends State<_WheelTimePickerSheet> {
  late int _hour12; // 1..12
  late int _minute; // 0..59
  late bool _isPm;

  late final FixedExtentScrollController _hourCtrl;
  late final FixedExtentScrollController _minCtrl;
  late final FixedExtentScrollController _periodCtrl;

  @override
  void initState() {
    super.initState();
    _isPm = widget.initialTime.hour >= 12;
    final h12 = widget.initialTime.hour % 12;
    _hour12 = h12 == 0 ? 12 : h12;
    _minute = widget.initialTime.minute;

    _hourCtrl = FixedExtentScrollController(initialItem: _hour12 - 1);
    _minCtrl = FixedExtentScrollController(initialItem: _minute);
    _periodCtrl = FixedExtentScrollController(initialItem: _isPm ? 1 : 0);
  }

  @override
  void dispose() {
    _hourCtrl.dispose();
    _minCtrl.dispose();
    _periodCtrl.dispose();
    super.dispose();
  }

  TimeOfDay _buildResult() {
    var hour24 = _hour12 % 12;
    if (_isPm) hour24 += 12;
    return TimeOfDay(hour: hour24, minute: _minute);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    final formattedPreview =
        '${_hour12.toString().padLeft(2, '0')}:${_minute.toString().padLeft(2, '0')} ${_isPm ? 'PM' : 'AM'}';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
        child: GlassCard(
          elevated: true,
          borderRadius: VaultaRadii.sheet,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: colors.textSecondary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.title,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: colors.primaryAccent.withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(VaultaRadii.pill),
                    ),
                    child: Text(
                      formattedPreview,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colors.primaryAccent,
                        fontSize: 13.5,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 196,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    // Highlight band for active row
                    Container(
                      height: 46,
                      decoration: BoxDecoration(
                        color: colors.primaryAccent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: colors.primaryAccent.withValues(alpha: 0.32),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        // Hour wheel (1..12)
                        Expanded(
                          child: ListWheelScrollView.useDelegate(
                            controller: _hourCtrl,
                            itemExtent: 44,
                            diameterRatio: 1.5,
                            perspective: 0.004,
                            physics: const FixedExtentScrollPhysics(),
                            onSelectedItemChanged: (idx) {
                              setState(() => _hour12 = idx + 1);
                            },
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: 12,
                              builder: (context, idx) {
                                final val = idx + 1;
                                final selected = val == _hour12;
                                return Center(
                                  child: Text(
                                    val.toString().padLeft(2, '0'),
                                    style: TextStyle(
                                      fontSize: selected ? 22 : 17,
                                      fontWeight: selected
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: selected
                                          ? colors.primaryAccent
                                          : colors.textSecondary,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        Text(
                          ':',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: colors.textPrimary,
                          ),
                        ),
                        // Minute wheel (00..59)
                        Expanded(
                          child: ListWheelScrollView.useDelegate(
                            controller: _minCtrl,
                            itemExtent: 44,
                            diameterRatio: 1.5,
                            perspective: 0.004,
                            physics: const FixedExtentScrollPhysics(),
                            onSelectedItemChanged: (idx) {
                              setState(() => _minute = idx);
                            },
                            childDelegate: ListWheelChildBuilderDelegate(
                              childCount: 60,
                              builder: (context, idx) {
                                final selected = idx == _minute;
                                return Center(
                                  child: Text(
                                    idx.toString().padLeft(2, '0'),
                                    style: TextStyle(
                                      fontSize: selected ? 22 : 17,
                                      fontWeight: selected
                                          ? FontWeight.w800
                                          : FontWeight.w500,
                                      color: selected
                                          ? colors.primaryAccent
                                          : colors.textSecondary,
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ),
                        // AM / PM wheel
                        Expanded(
                          child: ListWheelScrollView(
                            controller: _periodCtrl,
                            itemExtent: 44,
                            diameterRatio: 1.5,
                            perspective: 0.004,
                            physics: const FixedExtentScrollPhysics(),
                            onSelectedItemChanged: (idx) {
                              setState(() => _isPm = idx == 1);
                            },
                            children: [
                              Center(
                                child: Text(
                                  'AM',
                                  style: TextStyle(
                                    fontSize: !_isPm ? 19 : 15,
                                    fontWeight: !_isPm
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: !_isPm
                                        ? colors.primaryAccent
                                        : colors.textSecondary,
                                  ),
                                ),
                              ),
                              Center(
                                child: Text(
                                  'PM',
                                  style: TextStyle(
                                    fontSize: _isPm ? 19 : 15,
                                    fontWeight: _isPm
                                        ? FontWeight.w800
                                        : FontWeight.w500,
                                    color: _isPm
                                        ? colors.primaryAccent
                                        : colors.textSecondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(context, _buildResult()),
                      child: const Text('Set Time'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
