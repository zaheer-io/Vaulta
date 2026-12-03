class DefaultCategorySeed {
  const DefaultCategorySeed({
    required this.id,
    required this.name,
    required this.type,
    required this.icon,
    required this.color,
  });

  final String id;
  final String name;
  final String type; // 'income' or 'expense'
  final String icon;
  final int color;
}

const defaultCategories = <DefaultCategorySeed>[
  // Income categories (Spec Section 7.4)
  DefaultCategorySeed(
    id: 'cat_inc_salary',
    name: 'Salary',
    type: 'income',
    icon: 'payments',
    color: 0xFF10B981,
  ),
  DefaultCategorySeed(
    id: 'cat_inc_freelance',
    name: 'Freelance',
    type: 'income',
    icon: 'work',
    color: 0xFF34D399,
  ),
  DefaultCategorySeed(
    id: 'cat_inc_business',
    name: 'Business income',
    type: 'income',
    icon: 'storefront',
    color: 0xFF059669,
  ),
  DefaultCategorySeed(
    id: 'cat_inc_interest',
    name: 'Interest',
    type: 'income',
    icon: 'savings',
    color: 0xFF2DD4BF,
  ),
  DefaultCategorySeed(
    id: 'cat_inc_cashback',
    name: 'Cashback',
    type: 'income',
    icon: 'redeem',
    color: 0xFF0EA5E9,
  ),
  DefaultCategorySeed(
    id: 'cat_inc_gifts',
    name: 'Gifts',
    type: 'income',
    icon: 'card_giftcard',
    color: 0xFFA855F7,
  ),
  DefaultCategorySeed(
    id: 'cat_inc_other',
    name: 'Other income',
    type: 'income',
    icon: 'add_circle',
    color: 0xFF64748B,
  ),

  // Expense categories
  DefaultCategorySeed(
    id: 'cat_exp_food',
    name: 'Food & Dining',
    type: 'expense',
    icon: 'restaurant',
    color: 0xFFF43F5E,
  ),
  DefaultCategorySeed(
    id: 'cat_exp_groceries',
    name: 'Groceries',
    type: 'expense',
    icon: 'shopping_basket',
    color: 0xFFFB7185,
  ),
  DefaultCategorySeed(
    id: 'cat_exp_transport',
    name: 'Transport',
    type: 'expense',
    icon: 'directions_car',
    color: 0xFF3B82F6,
  ),
  DefaultCategorySeed(
    id: 'cat_exp_bills',
    name: 'Bills & Utilities',
    type: 'expense',
    icon: 'receipt_long',
    color: 0xFFF59E0B,
  ),
  DefaultCategorySeed(
    id: 'cat_exp_rent',
    name: 'Rent & Housing',
    type: 'expense',
    icon: 'home',
    color: 0xFF8B5CF6,
  ),
  DefaultCategorySeed(
    id: 'cat_exp_shopping',
    name: 'Shopping',
    type: 'expense',
    icon: 'shopping_bag',
    color: 0xFFEC4899,
  ),
  DefaultCategorySeed(
    id: 'cat_exp_health',
    name: 'Health',
    type: 'expense',
    icon: 'medical_services',
    color: 0xFFEF4444,
  ),
  DefaultCategorySeed(
    id: 'cat_exp_subscriptions',
    name: 'Subscriptions',
    type: 'expense',
    icon: 'subscriptions',
    color: 0xFF6366F1,
  ),
  DefaultCategorySeed(
    id: 'cat_exp_other',
    name: 'Other expense',
    type: 'expense',
    icon: 'category',
    color: 0xFF64748B,
  ),
];

