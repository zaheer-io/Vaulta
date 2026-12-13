import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/constants/category_icons.dart';
import '../../core/providers/app_providers.dart';
import '../../core/theme/vaulta_theme.dart';
import '../../core/theme/vaulta_tokens.dart';
import '../../domain/entities/category.dart';
import '../../domain/entities/saved_location.dart';
import '../../domain/entities/tag.dart';
import '../widgets/glass_card.dart';
import '../widgets/segmented_pill_track.dart';
import '../widgets/vaulta_toast.dart';
import '../widgets/wheel_time_picker.dart';

class ManageCategoriesTagsScreen extends ConsumerStatefulWidget {
  const ManageCategoriesTagsScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  ConsumerState<ManageCategoriesTagsScreen> createState() =>
      _ManageCategoriesTagsScreenState();
}

class _ManageCategoriesTagsScreenState
    extends ConsumerState<ManageCategoriesTagsScreen> {
  late int _tabIndex; // 0 = Categories, 1 = Labels, 2 = Locations
  String _catFilter = 'all'; // 'all', 'expense', 'income'
  List<CategoryEntity>? _optimisticCats;
  List<TagEntity>? _optimisticTags;
  List<SavedLocation>? _optimisticLocations;

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.vaultaColors;
    ref.listen(categoriesStreamProvider, (_, _) {
      if (_optimisticCats != null && mounted) {
        setState(() => _optimisticCats = null);
      }
    });
    ref.listen(tagsStreamProvider, (_, _) {
      if (_optimisticTags != null && mounted) {
        setState(() => _optimisticTags = null);
      }
    });
    ref.listen(savedLocationsStreamProvider, (_, _) {
      if (_optimisticLocations != null && mounted) {
        setState(() => _optimisticLocations = null);
      }
    });

    final categories = _optimisticCats ??
        (ref.watch(categoriesStreamProvider).value ?? const <CategoryEntity>[]);
    final tags = _optimisticTags ??
        (ref.watch(tagsStreamProvider).value ?? const <TagEntity>[]);
    final locations = _optimisticLocations ??
        (ref.watch(savedLocationsStreamProvider).value ??
            const <SavedLocation>[]);

    final filteredCats = _catFilter == 'all'
        ? categories
        : categories.where((c) => c.type == _catFilter).toList();

    return VaultaBackdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('Categories, Labels & Locations'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.primaryAccent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                ),
                onPressed: _tabIndex == 0
                    ? () => _openCategoryDialog()
                    : (_tabIndex == 1
                        ? () => _openTagDialog()
                        : () => _openLocationDialog()),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: Text(
                  _tabIndex == 0
                      ? 'Category'
                      : (_tabIndex == 1 ? 'Label' : 'Location'),
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 12),
                child: SegmentedPillTrack<int>(
                  values: const [0, 1, 2],
                  selected: _tabIndex,
                  labelOf: (i) {
                    switch (i) {
                      case 0:
                        return 'Categories (${categories.length})';
                      case 1:
                        return 'Labels (${tags.length})';
                      default:
                        return 'Locations (${locations.length})';
                    }
                  },
                  onChanged: (i) => setState(() => _tabIndex = i),
                ),
              ),
              if (_tabIndex == 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Row(
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: Builder(
                            builder: (context) {
                              final expCount = categories
                                  .where((c) => c.type == 'expense')
                                  .length;
                              final incCount = categories
                                  .where((c) => c.type == 'income')
                                  .length;
                              final options = [
                                ('all', 'All (${categories.length})'),
                                ('expense', 'Expense ($expCount)'),
                                ('income', 'Income ($incCount)'),
                              ];
                              final (val, label) = options[i];
                              final selected = _catFilter == val;
                              const royalBlue = Color(0xFF2563EB);
                              return GestureDetector(
                                onTap: () => setState(() => _catFilter = val),
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                    horizontal: 6,
                                  ),
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? royalBlue.withValues(alpha: 0.14)
                                        : colors.surface,
                                    borderRadius: BorderRadius.circular(
                                      VaultaRadii.pill,
                                    ),
                                    border: Border.all(
                                      color: selected
                                          ? royalBlue
                                          : colors.glassBorder,
                                      width: selected ? 1.4 : 1.0,
                                    ),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      label,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: selected
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                        color: selected
                                            ? royalBlue
                                            : colors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              Expanded(
                child: _tabIndex == 0
                    ? _buildCategoriesList(context, colors, filteredCats)
                    : (_tabIndex == 1
                        ? _buildTagsList(context, colors, tags)
                        : _buildLocationsList(context, colors, locations)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCategoriesList(
    BuildContext context,
    VaultaColors colors,
    List<CategoryEntity> cats,
  ) {
    if (cats.isEmpty) {
      return Center(
        child: Text(
          'No categories found.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      buildDefaultDragHandles: false,
      proxyDecorator: _smoothProxyDecorator,
      itemCount: cats.length,
      onReorderItem: (oldIndex, newIndex) async {
        final list = List<CategoryEntity>.from(cats);
        final item = list.removeAt(oldIndex);
        list.insert(newIndex, item);
        setState(() => _optimisticCats = list);
        await ref
            .read(walletRepositoryProvider)
            .reorderCategories(list.map((e) => e.id).toList());
      },
      itemBuilder: (context, index) {
        final c = cats[index];
        final catColor = Color(c.color);
        return Padding(
          key: ValueKey('cat_${c.id}'),
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassCard(
            level: GlassSurfaceLevel.standard,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                CircleAvatar(
                  radius: 20,
                  backgroundColor: catColor.withValues(alpha: 0.16),
                  child: Icon(
                    categoryIconFor(c.icon),
                    color: catColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${c.type == 'income' ? 'Income' : 'Expense'} • ${c.isDefault ? 'Default' : 'Custom'}',
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit Category',
                  onPressed: () => _openCategoryDialog(existing: c),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
                IconButton(
                  tooltip: 'Remove Category',
                  onPressed: () async {
                    await ref
                        .read(walletRepositoryProvider)
                        .setCategoryArchived(c.id, true);
                    if (context.mounted) {
                      VaultaToast.info(context, 'Category removed');
                    }
                  },
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: colors.danger,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTagsList(
    BuildContext context,
    VaultaColors colors,
    List<TagEntity> tags,
  ) {
    if (tags.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.sell_outlined,
                size: 40,
                color: colors.primaryAccent,
              ),
              const SizedBox(height: 10),
              Text(
                'No labels or tags yet',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Create labels like #OfficeLunch, #Vacation, or #TaxDeductible to organize transactions and budgets.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _openTagDialog(),
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Label'),
              ),
            ],
          ),
        ),
      );
    }

    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      buildDefaultDragHandles: false,
      proxyDecorator: _smoothProxyDecorator,
      itemCount: tags.length,
      onReorderItem: (oldIndex, newIndex) async {
        final list = List<TagEntity>.from(tags);
        final item = list.removeAt(oldIndex);
        list.insert(newIndex, item);
        setState(() => _optimisticTags = list);
        await ref
            .read(walletRepositoryProvider)
            .reorderTags(list.map((e) => e.id).toList());
      },
      itemBuilder: (context, index) {
        final t = tags[index];
        final tagColor = Color(t.color);
        return Padding(
          key: ValueKey('tag_${t.id}'),
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassCard(
            level: GlassSurfaceLevel.standard,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                CircleAvatar(
                  radius: 20,
                  backgroundColor: tagColor.withValues(alpha: 0.16),
                  child: Icon(Icons.tag_rounded, color: tagColor, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '#${t.name}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Edit Label',
                  onPressed: () => _openTagDialog(existing: t),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
                IconButton(
                  tooltip: 'Delete Label',
                  onPressed: () async {
                    await ref
                        .read(walletRepositoryProvider)
                        .deleteTagSafely(t.id);
                    if (context.mounted) {
                      VaultaToast.info(context, 'Label deleted');
                    }
                  },
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: colors.danger,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildLocationsList(
    BuildContext context,
    VaultaColors colors,
    List<SavedLocation> locations,
  ) {
    if (locations.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.location_on_outlined,
                size: 40,
                color: colors.primaryAccent,
              ),
              const SizedBox(height: 10),
              Text(
                'No saved locations yet',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                'Save frequent places like Home, Office, or Favorite Cafe for one-tap selection on transactions.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: () => _openLocationDialog(),
                icon: const Icon(Icons.add_location_alt_outlined),
                label: const Text('Add Location'),
              ),
            ],
          ),
        ),
      );
    }

    return ReorderableListView.builder(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      buildDefaultDragHandles: false,
      proxyDecorator: _smoothProxyDecorator,
      itemCount: locations.length,
      onReorderItem: (oldIndex, newIndex) async {
        final list = List<SavedLocation>.from(locations);
        final item = list.removeAt(oldIndex);
        list.insert(newIndex, item);
        setState(() => _optimisticLocations = list);
        await ref
            .read(walletRepositoryProvider)
            .reorderSavedLocations(list.map((e) => e.id).toList());
      },
      itemBuilder: (context, index) {
        final loc = locations[index];
        final locColor = Color(loc.color);
        return Padding(
          key: ValueKey('loc_${loc.id}'),
          padding: const EdgeInsets.only(bottom: 10),
          child: GlassCard(
            level: GlassSurfaceLevel.standard,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      size: 20,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
                CircleAvatar(
                  radius: 20,
                  backgroundColor: locColor.withValues(alpha: 0.16),
                  child: Icon(
                    Icons.location_on_rounded,
                    color: locColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        loc.name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (loc.address != null && loc.address!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          loc.address!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium,
                        ),
                      ],
                      if (loc.formattedTimeWindow() != null) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.schedule_rounded,
                              size: 13,
                              color: locColor,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                'Suggested ${loc.formattedTimeWindow()}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: locColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Edit Location',
                  onPressed: () => _openLocationDialog(existing: loc),
                  icon: const Icon(Icons.edit_outlined, size: 20),
                ),
                IconButton(
                  tooltip: 'Delete Location',
                  onPressed: () async {
                    await ref
                        .read(walletRepositoryProvider)
                        .deleteSavedLocation(loc.id);
                    if (context.mounted) {
                      VaultaToast.info(context, 'Location removed');
                    }
                  },
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    size: 20,
                    color: colors.danger,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _smoothProxyDecorator(
    Widget child,
    int index,
    Animation<double> animation,
  ) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = Curves.easeOutCubic.transform(animation.value);
        final scale = 1.0 + 0.025 * t;
        return Transform.scale(
          scale: scale,
          child: Material(
            color: Colors.transparent,
            elevation: 8 * t,
            borderRadius: BorderRadius.circular(VaultaRadii.card),
            child: child,
          ),
        );
      },
    );
  }

  Future<void> _openCategoryDialog({CategoryEntity? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => _CategoryEditorDialog(existing: existing),
    );
  }

  Future<void> _openTagDialog({TagEntity? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => _TagEditorDialog(existing: existing),
    );
  }

  Future<void> _openLocationDialog({SavedLocation? existing}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black54,
      builder: (_) => _LocationEditorDialog(existing: existing),
    );
  }
}

class _CategoryEditorDialog extends ConsumerStatefulWidget {
  const _CategoryEditorDialog({this.existing});

  final CategoryEntity? existing;

  @override
  ConsumerState<_CategoryEditorDialog> createState() =>
      _CategoryEditorDialogState();
}

class _CategoryEditorDialogState extends ConsumerState<_CategoryEditorDialog> {
  late final TextEditingController _nameCtrl;
  late String _type;
  late int _color;
  late String _icon;
  bool _saving = false;

  static const _swatches = [
    0xFF2878F0,
    0xFF21C997,
    0xFFF04475,
    0xFF7957F5,
    0xFFF6B94A,
    0xFF0EA5E9,
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _type = widget.existing?.type ?? 'expense';
    _color = widget.existing?.color ?? _swatches.first;
    _icon = widget.existing?.icon ?? kCategoryIconOptions.first.key;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final repo = ref.read(walletRepositoryProvider);
      if (widget.existing == null) {
        await repo.createCategory(
          name: name,
          type: _type,
          icon: _icon,
          color: _color,
        );
      } else {
        await repo.updateCategory(
          id: widget.existing!.id,
          name: name,
          color: _color,
          icon: _icon,
        );
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final colors = context.vaultaColors;
    final activeColor = Color(_color);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          0,
          14,
          MediaQuery.of(context).viewInsets.bottom + 14,
        ),
        child: GlassCard(
          elevated: true,
          borderRadius: VaultaRadii.sheet,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                      color: colors.textSecondary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: activeColor.withValues(alpha: 0.16),
                      child: Icon(
                        categoryIconFor(_icon),
                        color: activeColor,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEdit ? 'Edit Category' : 'New Category',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            _type == 'income' ? 'Income Category' : 'Expense Category',
                            style: Theme.of(context).textTheme.labelMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (!isEdit) ...[
                  SegmentedPillTrack<String>(
                    values: const ['expense', 'income'],
                    selected: _type,
                    labelOf: (v) => v == 'income' ? 'Income' : 'Expense',
                    onChanged: (v) => setState(() => _type = v),
                  ),
                  const SizedBox(height: 14),
                ],
                TextField(
                  controller: _nameCtrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    hintText: 'Category name (e.g. Dining, Bus)',
                    prefixIcon: Icon(
                      categoryIconFor(_icon),
                      color: activeColor,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Color',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    for (final c in _swatches)
                      _ColorDot(
                        color: Color(c),
                        selected: _color == c,
                        onTap: () => setState(() => _color = c),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  'Icon',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 196,
                  child: GridView.builder(
                    shrinkWrap: true,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 6,
                      mainAxisSpacing: 8,
                      crossAxisSpacing: 8,
                    ),
                    itemCount: kCategoryIconOptions.length,
                    itemBuilder: (_, idx) {
                      final opt = kCategoryIconOptions[idx];
                      final selected = _icon == opt.key;
                      return Tooltip(
                        message: opt.label,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(() => _icon = opt.key),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              color: selected
                                  ? activeColor
                                  : colors.textSecondary
                                      .withValues(alpha: 0.10),
                            ),
                            child: Icon(
                              opt.icon,
                              size: 20,
                              color: selected
                                  ? Colors.white
                                  : colors.textSecondary,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                          ),
                        ),
                        onPressed:
                            _saving ? null : () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                          ),
                        ),
                        onPressed: _saving ? null : _save,
                        child: Text(isEdit ? 'Save' : 'Create'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TagEditorDialog extends ConsumerStatefulWidget {
  const _TagEditorDialog({this.existing});

  final TagEntity? existing;

  @override
  ConsumerState<_TagEditorDialog> createState() => _TagEditorDialogState();
}

class _TagEditorDialogState extends ConsumerState<_TagEditorDialog> {
  late final TextEditingController _nameCtrl;
  late int _color;
  bool _saving = false;

  static const _swatches = [
    0xFF3B82F6,
    0xFF10B981,
    0xFFF59E0B,
    0xFF8B5CF6,
    0xFFEC4899,
    0xFF06B6D4,
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _color = widget.existing?.color ?? _swatches.first;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim().replaceFirst(RegExp(r'^#+'), '');
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final repo = ref.read(walletRepositoryProvider);
      if (widget.existing == null) {
        await repo.createTag(name: name, color: _color);
      } else {
        await repo.updateTag(
          id: widget.existing!.id,
          name: name,
          color: _color,
        );
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final colors = context.vaultaColors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          0,
          14,
          MediaQuery.of(context).viewInsets.bottom + 14,
        ),
        child: GlassCard(
          elevated: true,
          borderRadius: VaultaRadii.sheet,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                    color: colors.textSecondary.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: Color(_color).withValues(alpha: 0.14),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Color(_color).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Icon(
                      Icons.tag_rounded,
                      color: Color(_color),
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEdit ? 'Edit Label' : 'New Label',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _nameCtrl,
                          builder: (context, value, _) {
                            final label = value.text.trim().isEmpty
                                ? 'label'
                                : value.text.trim();
                            return Text(
                              '#$label',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: Color(_color),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  hintText: 'Label name (e.g. OfficeLunch, Trip)',
                  prefixIcon: Padding(
                    padding: const EdgeInsets.only(left: 16, right: 6),
                    child: Text(
                      '#',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: Color(_color),
                      ),
                    ),
                  ),
                  prefixIconConstraints: const BoxConstraints(minWidth: 34),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Color',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final c in _swatches)
                    _ColorDot(
                      color: Color(c),
                      selected: _color == c,
                      onTap: () => setState(() => _color = c),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(isEdit ? 'Save' : 'Create'),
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

class _LocationEditorDialog extends ConsumerStatefulWidget {
  const _LocationEditorDialog({this.existing});

  final SavedLocation? existing;

  @override
  ConsumerState<_LocationEditorDialog> createState() =>
      _LocationEditorDialogState();
}

class _LocationEditorDialogState extends ConsumerState<_LocationEditorDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _addressCtrl;
  late int _color;
  late bool _useTimeWindow;
  late TimeOfDay _startTime;
  late TimeOfDay _endTime;
  bool _saving = false;

  static const _swatches = [
    0xFF2878F0,
    0xFF10B981,
    0xFFF59E0B,
    0xFF8B5CF6,
    0xFFF43F5E,
    0xFF06B6D4,
  ];

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.existing?.name ?? '');
    _addressCtrl =
        TextEditingController(text: widget.existing?.address ?? '');
    _color = widget.existing?.color ?? _swatches.first;
    _useTimeWindow = widget.existing?.hasTimeWindow ?? false;
    final startMin = widget.existing?.startMinutes ?? 20 * 60; // 8:00 PM
    final endMin = widget.existing?.endMinutes ?? 0; // 12:00 AM
    _startTime = TimeOfDay(hour: startMin ~/ 60, minute: startMin % 60);
    _endTime = TimeOfDay(hour: endMin ~/ 60, minute: endMin % 60);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _addressCtrl.dispose();
    super.dispose();
  }

  int _toMinutes(TimeOfDay t) => t.hour * 60 + t.minute;

  Future<void> _pickTime({required bool isStart}) async {
    final picked = await showWheelTimePicker(
      context: context,
      initialTime: isStart ? _startTime : _endTime,
      title: isStart ? 'Start Time' : 'End Time',
    );
    if (picked == null) return;
    setState(() {
      if (isStart) {
        _startTime = picked;
      } else {
        _endTime = picked;
      }
    });
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _saving) return;
    setState(() => _saving = true);
    try {
      final repo = ref.read(walletRepositoryProvider);
      final startMin = _useTimeWindow ? _toMinutes(_startTime) : null;
      final endMin = _useTimeWindow ? _toMinutes(_endTime) : null;
      if (widget.existing == null) {
        await repo.createSavedLocation(
          name: name,
          address: _addressCtrl.text,
          color: _color,
          startMinutes: startMin,
          endMinutes: endMin,
        );
      } else {
        await repo.updateSavedLocation(
          id: widget.existing!.id,
          name: name,
          address: _addressCtrl.text,
          color: _color,
          startMinutes: startMin,
          endMinutes: endMin,
          clearTimeWindow: !_useTimeWindow,
        );
      }
      if (mounted) Navigator.pop(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.existing != null;
    final colors = context.vaultaColors;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          14,
          0,
          14,
          MediaQuery.of(context).viewInsets.bottom + 14,
        ),
        child: GlassCard(
          elevated: true,
          borderRadius: VaultaRadii.sheet,
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
                      color: colors.textSecondary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Color(_color).withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Color(_color).withValues(alpha: 0.35),
                        ),
                      ),
                      child: Icon(
                        Icons.location_on_rounded,
                        color: Color(_color),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEdit ? 'Edit Location' : 'New Location',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 2),
                          ValueListenableBuilder<TextEditingValue>(
                            valueListenable: _nameCtrl,
                            builder: (context, value, _) {
                              final place = value.text.trim().isEmpty
                                  ? 'Saved place'
                                  : value.text.trim();
                              return Text(
                                place,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(_color),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _nameCtrl,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    hintText: 'Location / Shop name (e.g. Night Cafe)',
                    prefixIcon: Icon(
                      Icons.location_on_rounded,
                      color: Color(_color),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _addressCtrl,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    hintText: 'Area / Address (optional)',
                    prefixIcon: const Icon(Icons.map_outlined),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(14),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colors.textSecondary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Suggest at specific time',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 14,
                              ),
                            ),
                            Text(
                              'Prioritize first during this time window',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: _useTimeWindow,
                        onChanged: (v) => setState(() => _useTimeWindow = v),
                      ),
                    ],
                  ),
                ),
                if (_useTimeWindow) ...[
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.textPrimary,
                            backgroundColor: const Color(0xFF2563EB)
                                .withValues(alpha: 0.08),
                            side: BorderSide(
                              color: const Color(0xFF2563EB)
                                  .withValues(alpha: 0.35),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                          ),
                          onPressed: () => _pickTime(isStart: true),
                          icon: const Icon(
                            Icons.schedule_rounded,
                            size: 16,
                            color: Color(0xFF2563EB),
                          ),
                          label: Text(
                            _startTime.format(context),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Text(
                          'to',
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: colors.textPrimary,
                            backgroundColor: const Color(0xFF2563EB)
                                .withValues(alpha: 0.08),
                            side: BorderSide(
                              color: const Color(0xFF2563EB)
                                  .withValues(alpha: 0.35),
                            ),
                            padding: const EdgeInsets.symmetric(vertical: 11),
                            shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(VaultaRadii.pill),
                            ),
                          ),
                          onPressed: () => _pickTime(isStart: false),
                          icon: const Icon(
                            Icons.schedule_rounded,
                            size: 16,
                            color: Color(0xFF2563EB),
                          ),
                          label: Text(
                            _endTime.format(context),
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 16),
                Text(
                  'Color',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    for (final c in _swatches)
                      _ColorDot(
                        color: Color(c),
                        selected: _color == c,
                        onTap: () => setState(() => _color = c),
                      ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                          ),
                        ),
                        onPressed:
                            _saving ? null : () => Navigator.pop(context),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF2563EB),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(VaultaRadii.pill),
                          ),
                        ),
                        onPressed: _saving ? null : _save,
                        child: Text(isEdit ? 'Save' : 'Create'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        width: 38,
        height: 38,
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
        ),
        child: selected
            ? Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.white, width: 2.2),
                ),
                child: const Icon(
                  Icons.check_rounded,
                  color: Colors.white,
                  size: 16,
                ),
              )
            : null,
      ),
    );
  }
}
