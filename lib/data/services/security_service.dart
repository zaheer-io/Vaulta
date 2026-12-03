import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:uuid/uuid.dart';

abstract class SecureKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class FlutterSecureKeyValueStore implements SecureKeyValueStore {
  FlutterSecureKeyValueStore() : _storage = const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Manages PIN and device biometric/screen-lock authentication stored in
/// Android Keystore-backed secure storage.
class SecurityService {
  SecurityService({
    SecureKeyValueStore? store,
    LocalAuthentication? localAuth,
  })  : _store = store ?? FlutterSecureKeyValueStore(),
        _localAuth = localAuth ?? LocalAuthentication();

  final SecureKeyValueStore _store;
  final LocalAuthentication _localAuth;
  static const _pinHashKey = 'vaulta_pin_hash';
  static const _pinSaltKey = 'vaulta_pin_salt';
  static const _biometricLockKey = 'vaulta_biometric_lock_enabled';
  static const _uuid = Uuid();

  /// Tracks whether the OS biometric/credential prompt is currently active so
  /// lifecycle observers do not re-lock the app when the prompt closes.
  bool isAuthenticating = false;

  Future<bool> isPinEnabled() async {
    final hash = await _store.read(_pinHashKey);
    return hash != null && hash.isNotEmpty;
  }

  Future<bool> isBiometricLockEnabled() async {
    final val = await _store.read(_biometricLockKey);
    return val == 'true';
  }

  Future<void> setBiometricLockEnabled(bool enabled) async {
    if (enabled) {
      await _store.write(_biometricLockKey, 'true');
    } else {
      await _store.delete(_biometricLockKey);
    }
  }

  Future<bool> isDeviceAuthSupported() async {
    try {
      return await _localAuth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Prompts the user with fingerprint, face unlock, or device PIN/pattern,
  /// matching Google Pay's unlock flow.
  Future<bool> authenticateWithDevice({
    String reason = 'Unlock Vaulta to access your finances',
  }) async {
    isAuthenticating = true;
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: false,
        persistAcrossBackgrounding: true,
      );
    } catch (_) {
      return false;
    } finally {
      isAuthenticating = false;
    }
  }

  Future<bool> shouldLockOnLaunch() async {
    final bio = await isBiometricLockEnabled();
    final pin = await isPinEnabled();
    return bio || pin;
  }

  Future<void> setPin(String pin) async {
    if (pin.length < 4) {
      throw ArgumentError('PIN must be at least 4 digits.');
    }
    final salt = _uuid.v4();
    final hash = _hashPin(pin, salt);
    await _store.write(_pinSaltKey, salt);
    await _store.write(_pinHashKey, hash);
  }

  Future<bool> verifyPin(String pin) async {
    final salt = await _store.read(_pinSaltKey);
    final storedHash = await _store.read(_pinHashKey);
    if (salt == null || storedHash == null) return false;
    return _hashPin(pin, salt) == storedHash;
  }

  Future<void> disablePin() async {
    await _store.delete(_pinHashKey);
    await _store.delete(_pinSaltKey);
  }

  static String _hashPin(String pin, String salt) {
    return sha256.convert(utf8.encode('$salt:$pin')).toString();
  }
}
