import 'package:material_ui/material_ui.dart';

class CategoryIconOption {
  const CategoryIconOption(this.key, this.icon, this.label);

  final String key;
  final IconData icon;
  final String label;
}

const List<CategoryIconOption> kCategoryIconOptions = [
  CategoryIconOption('restaurant', Icons.restaurant_rounded, 'Dining'),
  CategoryIconOption('fastfood', Icons.fastfood_rounded, 'Fast Food'),
  CategoryIconOption('local_cafe', Icons.local_cafe_rounded, 'Cafe'),
  CategoryIconOption('shopping_cart', Icons.shopping_cart_rounded, 'Grocery'),
  CategoryIconOption('shopping_bag', Icons.shopping_bag_rounded, 'Shopping'),
  CategoryIconOption('directions_bus', Icons.directions_bus_rounded, 'Bus'),
  CategoryIconOption('directions_car', Icons.directions_car_rounded, 'Car'),
  CategoryIconOption('local_gas_station', Icons.local_gas_station_rounded, 'Fuel'),
  CategoryIconOption('train', Icons.train_rounded, 'Train'),
  CategoryIconOption('flight', Icons.flight_rounded, 'Flight'),
  CategoryIconOption('confirmation_number', Icons.confirmation_number_rounded, 'Tickets'),
  CategoryIconOption('local_taxi', Icons.local_taxi_rounded, 'Taxi'),
  CategoryIconOption('home', Icons.home_rounded, 'Home'),
  CategoryIconOption('bolt', Icons.bolt_rounded, 'Electricity'),
  CategoryIconOption('water_drop', Icons.water_drop_rounded, 'Water'),
  CategoryIconOption('wifi', Icons.wifi_rounded, 'Internet'),
  CategoryIconOption('phone_android', Icons.phone_android_rounded, 'Mobile'),
  CategoryIconOption('receipt_long', Icons.receipt_long_rounded, 'Bills'),
  CategoryIconOption('medical_services', Icons.medical_services_rounded, 'Health'),
  CategoryIconOption('fitness_center', Icons.fitness_center_rounded, 'Fitness'),
  CategoryIconOption('school', Icons.school_rounded, 'Education'),
  CategoryIconOption('movie', Icons.movie_rounded, 'Movies'),
  CategoryIconOption('music_note', Icons.music_note_rounded, 'Music'),
  CategoryIconOption('sports_esports', Icons.sports_esports_rounded, 'Gaming'),
  CategoryIconOption('pets', Icons.pets_rounded, 'Pets'),
  CategoryIconOption('checkroom', Icons.checkroom_rounded, 'Clothing'),
  CategoryIconOption('card_giftcard', Icons.card_giftcard_rounded, 'Gifts'),
  CategoryIconOption('hotel', Icons.hotel_rounded, 'Travel'),
  CategoryIconOption('build', Icons.build_rounded, 'Repair'),
  CategoryIconOption('local_laundry_service', Icons.local_laundry_service_rounded, 'Laundry'),
  CategoryIconOption('child_care', Icons.child_care_rounded, 'Family'),
  CategoryIconOption('payments', Icons.payments_rounded, 'Salary'),
  CategoryIconOption('work', Icons.work_rounded, 'Work'),
  CategoryIconOption('savings', Icons.savings_rounded, 'Savings'),
  CategoryIconOption('trending_up', Icons.trending_up_rounded, 'Invest'),
  CategoryIconOption('account_balance', Icons.account_balance_rounded, 'Bank'),
  CategoryIconOption('credit_card', Icons.credit_card_rounded, 'Card'),
  CategoryIconOption('storefront', Icons.storefront_rounded, 'Business'),
  CategoryIconOption('redeem', Icons.redeem_rounded, 'Rewards'),
  CategoryIconOption('shopping_basket', Icons.shopping_basket_rounded, 'Basket'),
  CategoryIconOption('subscriptions', Icons.subscriptions_rounded, 'Subs'),
  CategoryIconOption('theaters', Icons.theaters_rounded, 'Cinema'),
  CategoryIconOption('two_wheeler', Icons.two_wheeler_rounded, 'Bike'),
  CategoryIconOption('electric_car', Icons.electric_car_rounded, 'EV'),
  CategoryIconOption('local_pharmacy', Icons.local_pharmacy_rounded, 'Pharmacy'),
  CategoryIconOption('spa', Icons.spa_rounded, 'Wellness'),
  CategoryIconOption('menu_book', Icons.menu_book_rounded, 'Books'),
  CategoryIconOption('celebration', Icons.celebration_rounded, 'Events'),
  CategoryIconOption('volunteer_activism', Icons.volunteer_activism_rounded, 'Charity'),
  CategoryIconOption('currency_exchange', Icons.currency_exchange_rounded, 'Forex'),
  CategoryIconOption('real_estate_agent', Icons.real_estate_agent_rounded, 'Property'),
  CategoryIconOption('sell', Icons.sell_rounded, 'Sales'),
  CategoryIconOption('add_circle', Icons.add_circle_rounded, 'Bonus'),
  CategoryIconOption('label', Icons.label_rounded, 'Other'),
];

IconData categoryIconFor(String? key) {
  if (key == null || key.isEmpty) return Icons.label_rounded;
  for (final opt in kCategoryIconOptions) {
    if (opt.key == key) return opt.icon;
  }
  return Icons.label_rounded;
}

