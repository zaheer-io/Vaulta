class CategoryEntity {
  const CategoryEntity({
    required this.id,
    required this.name,
    required this.type,
    this.parentId,
    required this.icon,
    required this.color,
    this.sortOrder = 0,
    this.isDefault = false,
    this.isArchived = false,
  });

  final String id;
  final String name;
  final String type; // 'income' or 'expense'
  final String? parentId;
  final String icon;
  final int color;
  final int sortOrder;
  final bool isDefault;
  final bool isArchived;
}

