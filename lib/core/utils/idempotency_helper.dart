import 'dart:math';

/// Generates RFC 4122 compliant UUID v4 idempotency keys without external packages.
class IdempotencyHelper {
  static final Random _random = Random.secure();

  static String generateUuidV4() {
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 1

    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-'
        '${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }

  /// Keeps [currentKey] while [signature] is unchanged; rotates when the payload changes.
  static ({String key, String signature}) resolveForSignature({
    String? currentKey,
    String? currentSignature,
    required String signature,
  }) {
    if (currentKey != null &&
        currentKey.isNotEmpty &&
        currentSignature == signature) {
      return (key: currentKey, signature: signature);
    }
    return (key: generateUuidV4(), signature: signature);
  }
}
