import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/services/gemini_advisor_service.dart';

void main() {
  test('parseReceiptExtraction extracts merchant, items, category, amount, date, and time', () {
    const raw = '''
    ```json
    {
      "merchant": "A2B Adyar Ananda Bhavan",
      "items": ["Masala Dosa", "Filter Coffee"],
      "category": "Food & Dining",
      "amount": 245.50,
      "date": "2026-12-05",
      "time": "02:35 PM"
    }
    ```
    ''';

    final res = GeminiAdvisorService.parseReceiptExtraction(raw);
    expect(res, isNotNull);
    expect(res!.merchant, 'A2B Adyar Ananda Bhavan');
    expect(res.items, 'Masala Dosa, Filter Coffee');
    expect(res.category, 'Food & Dining');
    expect(res.amount, closeTo(245.50, 0.001));
    expect(res.date, DateTime(2026, 12, 5));
    expect(res.timeHour, 14);
    expect(res.timeMinute, 35);
  });
}
