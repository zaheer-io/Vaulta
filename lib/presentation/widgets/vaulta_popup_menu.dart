import 'package:material_ui/material_ui.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';

class VaultaMenuItem<T> {
  const VaultaMenuItem({
    required this.value,
    required this.label,
    required this.icon,
    this.isDestructive = false,
  });

  final T value;
  final String label;
  final IconData icon;
  final bool isDestructive;
}

/// Styled 3-dot popup menu with rounded corners, crisp border, and icon rows.
class VaultaPopupMenu<T> extends StatelessWidget {
  const VaultaPopupMenu({
    super.key,
    required this.items,
    required this.onSelected,
    this.tooltip = 'More options',
  });

  final List<VaultaMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    return PopupMenuButton<T>(
      tooltip: tooltip,
      icon: Icon(Icons.more_vert_rounded, color: colors.textSecondary),
      elevation: 10,
      offset: const Offset(0, 8),
      color: colors.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(VaultaRadii.pill),
        side: BorderSide(color: colors.glassBorder, width: 1.1),
      ),
      onSelected: onSelected,
      itemBuilder: (ctx) => [
        for (final item in items)
          PopupMenuItem<T>(
            value: item.value,
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 19,
                  color: item.isDestructive
                      ? colors.expense
                      : colors.textPrimary,
                ),
                const SizedBox(width: 12),
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: item.isDestructive
                        ? colors.expense
                        : colors.textPrimary,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

