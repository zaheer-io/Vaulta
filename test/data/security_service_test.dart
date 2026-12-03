import 'package:flutter_test/flutter_test.dart';
import 'package:vaulta/data/services/security_service.dart';

class _InMemoryStore implements SecureKeyValueStore {
  final Map<String, String> _data = {};

  @override
  Future<void> delete(String key) async => _data.remove(key);

  @override
  Future<String?> read(String key) async => _data[key];

  @override
  Future<void> write(String key, String value) async => _data[key] = value;
}

void main() {
  test('SecurityService sets, verifies, and disables salted PIN', () async {
    final service = SecurityService(store: _InMemoryStore());

    expect(await service.isPinEnabled(), isFalse);
    await expectLater(() => service.setPin('123'), throwsArgumentError);

    await service.setPin('4829');
    expect(await service.isPinEnabled(), isTrue);
    expect(await service.verifyPin('4829'), isTrue);
    expect(await service.verifyPin('0000'), isFalse);

    await service.disablePin();
    expect(await service.isPinEnabled(), isFalse);
    expect(await service.verifyPin('4829'), isFalse);
  });
}

