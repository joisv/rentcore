import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class SecureTokenStorage {
  static const _keyToken = 'auth_token';
  static final SecureTokenStorage _instance = SecureTokenStorage._internal();
  factory SecureTokenStorage() => _instance;

  final FlutterSecureStorage _storage;
  String? _cachedToken;
  bool _hasLoaded = false;

  SecureTokenStorage._internal({FlutterSecureStorage? storage})
      : _storage = storage ??
            const FlutterSecureStorage(
              aOptions: AndroidOptions(
                resetOnError: true,
              ),
            );

  @visibleForTesting
  SecureTokenStorage.forTesting(FlutterSecureStorage storage)
      : _storage = storage;

  /// Persist Sanctum bearer token in encrypted storage and update memory cache.
  Future<void> saveToken(String token) async {
    await _storage.write(key: _keyToken, value: token);
    _cachedToken = token;
    _hasLoaded = true;
  }

  /// Retrieve active token from memory cache, reading encrypted storage once.
  Future<String?> getToken() async {
    if (_hasLoaded) {
      return _cachedToken;
    }
    final token = await _storage.read(key: _keyToken);
    _cachedToken = token;
    _hasLoaded = true;
    return token;
  }

  /// Invalidate and remove active token from encrypted storage and memory cache.
  Future<void> clearToken() async {
    try {
      await _storage.delete(key: _keyToken);
    } finally {
      _cachedToken = null;
      _hasLoaded = true;
    }
  }

  @visibleForTesting
  void resetCache() {
    _cachedToken = null;
    _hasLoaded = false;
  }
}
