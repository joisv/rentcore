import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/constants/api_constants.dart';
import '../../core/services/secure_token_storage.dart';

/// Displays a network image, attaching Sanctum Bearer and tenant headers when
/// fetching protected API endpoints on the configured API host such as
/// `/api/v1/payment-settings/qris-image`.
class AuthenticatedNetworkImage extends StatefulWidget {
  final String url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? branchId;
  final bool omitBranchHeader;
  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;

  const AuthenticatedNetworkImage({
    super.key,
    required this.url,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.branchId,
    this.omitBranchHeader = false,
    this.loadingBuilder,
    this.errorBuilder,
  });

  /// Returns true only when [url] targets a protected API endpoint on the
  /// same scheme, host, and port as the configured API server.
  @visibleForTesting
  static bool shouldAttachAuthHeaders(String url, {String? apiBaseUrl}) {
    final imageUri = Uri.tryParse(url.trim());
    if (imageUri == null || !imageUri.hasScheme || imageUri.host.isEmpty) {
      return false;
    }
    if (!imageUri.path.contains('/payment-settings/qris-image')) {
      return false;
    }
    final apiOrigin = ApiConstants.resolveServerOrigin(
      baseUrlOverride: apiBaseUrl,
    );
    final apiUri = Uri.tryParse(apiOrigin);
    if (apiUri == null || !apiUri.hasScheme || apiUri.host.isEmpty) {
      return false;
    }
    return imageUri.scheme.toLowerCase() == apiUri.scheme.toLowerCase() &&
        imageUri.host.toLowerCase() == apiUri.host.toLowerCase() &&
        imageUri.port == apiUri.port;
  }

  @override
  State<AuthenticatedNetworkImage> createState() =>
      _AuthenticatedNetworkImageState();
}

class _AuthenticatedNetworkImageState extends State<AuthenticatedNetworkImage> {
  Future<Map<String, String>>? _headersFuture;

  bool get _needsAuthHeaders =>
      AuthenticatedNetworkImage.shouldAttachAuthHeaders(widget.url);

  @override
  void initState() {
    super.initState();
    if (_needsAuthHeaders) {
      _headersFuture = _loadHeaders();
    }
  }

  @override
  void didUpdateWidget(covariant AuthenticatedNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url ||
        oldWidget.branchId != widget.branchId ||
        oldWidget.omitBranchHeader != widget.omitBranchHeader) {
      _headersFuture = _needsAuthHeaders ? _loadHeaders() : null;
    }
  }

  Future<Map<String, String>> _loadHeaders() async {
    final headers = <String, String>{};
    final token = await SecureTokenStorage().getToken();
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    final prefs = await SharedPreferences.getInstance();
    final businessId = prefs.getInt('active_business_id');
    final effectiveBranchId = widget.omitBranchHeader
        ? null
        : (widget.branchId ?? prefs.getInt('active_branch_id'));
    if (businessId != null && businessId > 0) {
      headers['X-Business-Id'] = '$businessId';
    }
    if (effectiveBranchId != null && effectiveBranchId > 0) {
      headers['X-Branch-Id'] = '$effectiveBranchId';
    }
    return headers;
  }

  @override
  Widget build(BuildContext context) {
    if (!_needsAuthHeaders) {
      return Image.network(
        widget.url,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        loadingBuilder: widget.loadingBuilder,
        errorBuilder: widget.errorBuilder,
      );
    }

    return FutureBuilder<Map<String, String>>(
      future: _headersFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return SizedBox(
            width: widget.width,
            height: widget.height,
            child: const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        return Image.network(
          widget.url,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          headers: snapshot.data,
          loadingBuilder: widget.loadingBuilder,
          errorBuilder: widget.errorBuilder,
        );
      },
    );
  }
}
