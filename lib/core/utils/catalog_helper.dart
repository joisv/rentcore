import 'package:dio/dio.dart';

import '../config/app_config.dart';
import '../network/api_client.dart';

class CatalogSlugCheckResult {
  final bool available;
  final String slug;
  final String? reason;
  final String? suggestion;
  final String? previewUrl;

  const CatalogSlugCheckResult({
    required this.available,
    required this.slug,
    this.reason,
    this.suggestion,
    this.previewUrl,
  });

  factory CatalogSlugCheckResult.fromJson(Map<String, dynamic> json) {
    final nested = json['data'];
    final source = nested is Map
        ? Map<String, dynamic>.from(nested)
        : json;
    final rawSlug = (source['slug'] ?? json['slug'] ?? '').toString().trim();
    final rawReason = source['reason'] ?? json['reason'];
    final rawSuggestion = source['suggestion'] ?? json['suggestion'];
    final rawPreview = source['preview_url'] ?? json['preview_url'];

    return CatalogSlugCheckResult(
      available: source['available'] == true || json['available'] == true,
      slug: rawSlug,
      reason: rawReason?.toString().trim().isNotEmpty == true
          ? rawReason.toString().trim()
          : null,
      suggestion: rawSuggestion?.toString().trim().isNotEmpty == true
          ? rawSuggestion.toString().trim()
          : null,
      previewUrl: rawPreview?.toString().trim().isNotEmpty == true
          ? rawPreview.toString().trim()
          : null,
    );
  }
}

/// Shared formatting, validation, and URL helpers for SewaKasir Public Web Catalog.
class CatalogHelper {
  const CatalogHelper._();

  static const String productionBaseUrl = 'https://sewakasir.online/katalog';
  static const String localBaseUrl = 'http://192.168.1.101:8000/katalog';

  static String get defaultBaseUrl =>
      AppConfig.isProduction ? productionBaseUrl : localBaseUrl;

  static String get displayBasePrefix =>
      '${displayUrlWithoutScheme(defaultBaseUrl)}/';

  static final RegExp _validSlugRegex = RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$');
  static final RegExp _hasLettersRegex = RegExp(r'[A-Za-z]');

  /// Formats arbitrary input into a backend-compatible slug:
  /// lowercase `a-z`, `0-9`, `-`, collapsed hyphens, trimmed edges, max 40 chars.
  static String formatSlug(String raw) {
    var cleaned = raw
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s-]'), '')
        .trim()
        .replaceAll(RegExp(r'[\s-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (cleaned.length > 40) {
      cleaned = cleaned.substring(0, 40).replaceAll(RegExp(r'-+$'), '');
    }
    return cleaned;
  }

  static bool isValidSlugFormat(String raw) {
    final slug = raw.trim().toLowerCase();
    if (slug.length < 3 || slug.length > 40) return false;
    return _validSlugRegex.hasMatch(slug);
  }

  static String buildFallbackUrl(String slug) {
    final cleanSlug = slug.trim().replaceFirst(RegExp(r'^/+'), '');
    return '$defaultBaseUrl/$cleanSlug';
  }

  static String? resolveCatalogUrl(String? rawUrl, {String? slug}) {
    final trimmedUrl = rawUrl?.trim();
    if (trimmedUrl != null && trimmedUrl.isNotEmpty) {
      final uri = Uri.tryParse(trimmedUrl);
      if (uri != null && uri.hasScheme && uri.host.isNotEmpty) {
        final hostLower = uri.host.toLowerCase();
        final isLocalLoopback = hostLower == 'localhost' ||
            hostLower == '127.0.0.1' ||
            hostLower == '10.0.2.2' ||
            hostLower.endsWith('.test') ||
            hostLower.endsWith('.local');
        if (isLocalLoopback) {
          final target = Uri.parse(defaultBaseUrl);
          return Uri(
            scheme: target.scheme,
            host: target.host,
            port: target.hasPort ? target.port : null,
            path: uri.path,
            query: uri.hasQuery ? uri.query : null,
            fragment: uri.hasFragment ? uri.fragment : null,
          ).toString();
        }
      }
      return trimmedUrl;
    }
    final trimmedSlug = slug?.trim();
    if (trimmedSlug != null && trimmedSlug.isNotEmpty) {
      return buildFallbackUrl(trimmedSlug);
    }
    return null;
  }

  static String displayUrlWithoutScheme(String url) {
    return url.trim().replaceFirst(RegExp(r'^https?://', caseSensitive: false), '');
  }

  /// Normalizes Indonesian/international WhatsApp numbers to digits-only `628...`
  /// matching `CatalogValidationService::normalizeWhatsAppOrFail`.
  /// Returns `null` when empty or invalid.
  static String? normalizeWhatsApp(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (_hasLettersRegex.hasMatch(trimmed)) return null;

    var digits = trimmed.replaceAll(RegExp(r'\D+'), '');
    if (digits.startsWith('08')) {
      digits = '62${digits.substring(1)}';
    } else if (digits.startsWith('8')) {
      digits = '62$digits';
    }

    if (digits.length < 10 || digits.length > 15) return null;
    return digits;
  }

  /// Validates Indonesian WhatsApp input (`08...`, `8...`, `+628...`, `628...`).
  /// Returns an Indonesian validation message, or `null` if valid.
  static String? validateWhatsApp(String? raw, {bool required = false}) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty) {
      return required ? 'Nomor WhatsApp toko wajib diisi.' : null;
    }
    if (_hasLettersRegex.hasMatch(trimmed)) {
      return 'Nomor WhatsApp tidak valid. Hanya boleh berisi angka dan pemisah nomor.';
    }
    final normalized = normalizeWhatsApp(trimmed);
    if (normalized == null) {
      return 'Nomor WhatsApp harus terdiri dari 10–15 digit (contoh: 0812-3456-7890).';
    }
    return null;
  }

  /// Extracts the full `errors` map from an [ApiException] or [DioException] 422 payload.
  static Map<String, dynamic>? extractValidationErrors(Object error) {
    if (error is ApiException) {
      return error.validationErrors;
    }
    if (error is DioException) {
      if (error.error is ApiException) {
        return (error.error as ApiException).validationErrors;
      }
      final data = error.response?.data;
      if (data is Map && data['errors'] is Map) {
        return Map<String, dynamic>.from(data['errors'] as Map);
      }
    }
    return null;
  }

  /// Extracts a field-level validation error message from an [ApiException]
  /// or [DioException] 422 response payload.
  static String? extractFieldError(Object error, String field) {
    return extractFieldErrorFromMap(extractValidationErrors(error), field);
  }

  static String? extractFieldErrorFromMap(
    Map<String, dynamic>? errors,
    String field,
  ) {
    if (errors == null) return null;
    final raw = errors[field];
    if (raw is List && raw.isNotEmpty) {
      final first = raw.first?.toString().trim();
      if (first != null && first.isNotEmpty) return first;
    } else if (raw != null) {
      final msg = raw.toString().trim();
      if (msg.isNotEmpty) return msg;
    }
    return null;
  }
}
