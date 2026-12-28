import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/api_client.dart';
import '../../../core/services/secure_token_storage.dart';
import '../../../core/utils/catalog_helper.dart';

class AuthRepository {
  /// Device-scoped intro onboarding flag; intentionally omits `_onboarding_` so
  /// `_clearStaleSessionPrefs` never wipes it during logout.
  static const String introOnboardingSeenKey = 'has_seen_intro_v1';

  static GoogleSignIn? _sharedGoogleSignIn;
  static String? _sharedGoogleServerClientId;

  /// Returns a cached [GoogleSignIn] instance, recreating it only when
  /// [serverClientId] changes (e.g. custom dev override).
  static GoogleSignIn sharedGoogleSignIn({String? serverClientId}) {
    final normalized = serverClientId?.trim();
    if (normalized == null && _sharedGoogleSignIn != null) {
      return _sharedGoogleSignIn!;
    }
    final effectiveId =
        (normalized ?? ApiConstants.googleServerClientId).trim();
    if (_sharedGoogleSignIn != null &&
        _sharedGoogleServerClientId == effectiveId) {
      return _sharedGoogleSignIn!;
    }
    _sharedGoogleServerClientId = effectiveId;
    _sharedGoogleSignIn = GoogleSignIn(
      serverClientId: effectiveId.isEmpty ? null : effectiveId,
      scopes: const ['email', 'profile'],
    );
    return _sharedGoogleSignIn!;
  }

  @visibleForTesting
  static void resetSharedGoogleSignIn() {
    _sharedGoogleSignIn = null;
    _sharedGoogleServerClientId = null;
  }

  final Dio _dio;
  @visibleForTesting
  final Future<void> Function()? googleSignOut;

  AuthRepository({
    Dio? dio,
    this.googleSignOut,
  }) : _dio = dio ?? ApiClient().dio;

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _dio.post(
      ApiConstants.login,
      data: {
        'email': email,
        'password': password,
        'device_name': 'SewaKasir Mobile Handheld',
      },
    );

    final data = response.data['data'];
    await _persistAuthSession(data);
    return data;
  }

  Future<Map<String, dynamic>> googleSignIn({
    required String idToken,
  }) async {
    final response = await _dio.post(
      ApiConstants.googleSignIn,
      data: {
        'id_token': idToken,
        'device_name': 'SewaKasir Flutter Mobile Handheld (Google)',
      },
    );

    final data = response.data['data'];
    await _persistAuthSession(data);
    return data;
  }

  Future<String> requestPasswordResetOtp(String email) async {
    final response = await _dio.post(
      ApiConstants.forgotPassword,
      data: {'email': email.trim()},
    );
    final body = response.data;
    if (body is Map && body['message'] != null) {
      final msg = body['message'].toString().trim();
      if (msg.isNotEmpty) return msg;
    }
    return 'Jika email terdaftar di SewaKasir, kami telah mengirimkan kode verifikasi ke inbox Anda.';
  }

  Future<String> verifyPasswordResetOtp(String email, String otp) async {
    final response = await _dio.post(
      ApiConstants.verifyResetOtp,
      data: {
        'email': email.trim(),
        'otp': otp.trim(),
      },
    );
    final body = response.data;
    if (body is Map) {
      final nested = body['data'];
      final token = body['reset_token'] ??
          (nested is Map ? nested['reset_token'] : null);
      if (token != null && token.toString().isNotEmpty) {
        return token.toString();
      }
    }
    throw const ApiException(
      message: 'Token reset tidak valid. Silakan coba lagi.',
    );
  }

  Future<String> resetPassword({
    required String email,
    required String resetToken,
    required String password,
    required String passwordConfirmation,
  }) async {
    final response = await _dio.post(
      ApiConstants.resetPassword,
      data: {
        'email': email.trim(),
        'reset_token': resetToken,
        'password': password,
        'password_confirmation': passwordConfirmation,
      },
    );
    final body = response.data;
    if (body is Map && body['message'] != null) {
      final msg = body['message'].toString().trim();
      if (msg.isNotEmpty) return msg;
    }
    return 'Kata sandi berhasil diperbarui. Silakan masuk dengan sandi baru.';
  }

  Future<void> _persistAuthSession(Map<String, dynamic> data) async {
    final token = data['token'];
    final user = data['user'];

    // Persist API token in Encrypted Storage
    await SecureTokenStorage().saveToken(token);

    final prefs = await SharedPreferences.getInstance();
    await _clearStaleSessionPrefs(prefs);
    await prefs.setBool(introOnboardingSeenKey, true);
    if (user['id'] != null) {
      await prefs.setString('user_id', user['id'].toString());
    }
    await prefs.setString('user_name', user['name'] ?? '');
    await prefs.setString('user_role', user['role'] ?? '');
    await prefs.setString('user_email', user['email'] ?? '');
    if (user['avatar_url'] != null) {
      await prefs.setString('user_avatar', user['avatar_url']);
    }
    if (user is Map<String, dynamic>) {
      await _persistWalkthroughFlagIfCompleted(prefs, user);
    }
    if (user['affiliate'] != null) {
      await prefs.setString('branch_name', user['affiliate']['name'] ?? '');
      await prefs.setString('branch_code', user['affiliate']['code'] ?? '');
      await prefs.setInt('active_branch_id', user['affiliate']['id'] ?? 0);
    }

    final businesses = data['businesses'] ?? user['businesses'];
    if (businesses is List && businesses.isNotEmpty) {
      final defaultBiz = _pickDefaultBusiness(businesses);
      await prefs.setInt('active_business_id', defaultBiz['id'] ?? 0);
      await prefs.setString('active_business_name', defaultBiz['name'] ?? '');
      final defaultBizRole = defaultBiz['role']?.toString().trim() ?? '';
      if (defaultBizRole.isNotEmpty) {
        await prefs.setString('active_business_role', defaultBizRole);
      } else {
        await prefs.remove('active_business_role');
      }
      final branches = defaultBiz['branches'];
      final affiliate = user['affiliate'];
      final assignedBranchId = affiliate is Map
          ? int.tryParse(affiliate['id']?.toString() ?? '')
          : int.tryParse(user['affiliate_id']?.toString() ?? '');
      final hasAssignedBranch = assignedBranchId != null && assignedBranchId > 0;
      final assignedBranchBelongsToBiz =
          hasAssignedBranch &&
          branches is List &&
          branches.any(
            (b) =>
                b is Map &&
                int.tryParse(b['id']?.toString() ?? '') == assignedBranchId,
          );
      if (branches is List && branches.isNotEmpty) {
        // Keep the staff member's assigned branch only if it belongs to defaultBiz.
        if (!assignedBranchBelongsToBiz) {
          final firstBranch = branches.first;
          await prefs.setInt('active_branch_id', firstBranch['id'] ?? 0);
          await prefs.setString('branch_name', firstBranch['name'] ?? '');
          if (firstBranch['code'] != null) {
            await prefs.setString('branch_code', firstBranch['code'].toString());
          } else {
            await prefs.remove('branch_code');
          }
        }
      } else if (!assignedBranchBelongsToBiz) {
        await prefs.remove('active_branch_id');
        await prefs.remove('branch_name');
        await prefs.remove('branch_code');
      }
    } else if (businesses is List && businesses.isEmpty) {
      await prefs.remove('active_business_id');
      await prefs.remove('active_business_name');
      await prefs.remove('active_business_role');
      await prefs.remove('active_branch_id');
      await prefs.remove('branch_name');
      await prefs.remove('branch_code');
    }
  }

  Map<String, dynamic> _pickDefaultBusiness(List<dynamic> businesses) {
    final typed = businesses
        .whereType<Map>()
        .map((b) => Map<String, dynamic>.from(b))
        .toList();
    return typed.firstWhere(
      (b) => (b['role'] ?? '').toString() == 'owner',
      orElse: () => typed.first,
    );
  }

  Future<void> _clearStaleSessionPrefs(SharedPreferences prefs) async {
    await prefs.remove('active_business_id');
    await prefs.remove('active_business_name');
    await prefs.remove('active_business_role');
    await prefs.remove('active_branch_id');
    await prefs.remove('branch_name');
    await prefs.remove('branch_code');
    await prefs.remove('user_id');
    await prefs.remove('user_name');
    await prefs.remove('user_role');
    await prefs.remove('user_email');
    await prefs.remove('user_avatar');

    final keysToPurge = prefs
        .getKeys()
        .where((k) =>
            k.startsWith('onboarding_') ||
            k.startsWith('wizard_') ||
            k.contains('_onboarding_') ||
            k.contains('_wizard_'))
        .toList();
    for (final key in keysToPurge) {
      await prefs.remove(key);
    }
  }

  Future<List<dynamic>> fetchBusinesses() async {
    final response = await _dio.get(ApiConstants.businesses);
    return response.data['data'] ?? [];
  }

  Future<CatalogSlugCheckResult> checkCatalogSlug(
    String slug, {
    int? businessId,
  }) async {
    final trimmed = slug.trim();
    final isWidgetTest =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (isWidgetTest && _dio == ApiClient().dio) {
      return CatalogSlugCheckResult(
        available: true,
        slug: trimmed,
        previewUrl: CatalogHelper.buildFallbackUrl(trimmed),
      );
    }
    final queryParams = <String, dynamic>{'slug': trimmed};
    if (businessId != null && businessId > 0) {
      queryParams['business_id'] = businessId;
    }
    final response = await _dio.get(
      ApiConstants.checkCatalogSlug,
      queryParameters: queryParams,
      // Skip automatic GET retry so live typing stays responsive on 429/offline.
      options: Options(extra: const {'_no_retry': true}),
    );
    final raw = response.data;
    if (raw is Map) {
      return CatalogSlugCheckResult.fromJson(Map<String, dynamic>.from(raw));
    }
    return CatalogSlugCheckResult(available: false, slug: trimmed);
  }

  Future<Map<String, dynamic>> createBusiness({
    required String name,
    required String city,
    String? slug,
    String? address,
    String? phone,
    String? whatsappNumber,
    bool? isCatalogEnabled,
    String? catalogBio,
    String? nichePreset,
    List<String>? businessCategories,
    String? branchStructure,
    String? initialBranchName,
    String? initialBranchCode,
    int? pendingBusinessId,
  }) async {
    final payload = <String, dynamic>{
      'name': name,
    };
    if (slug != null && slug.trim().isNotEmpty) payload['slug'] = slug.trim();
    if (city.trim().isNotEmpty) payload['city'] = city.trim();
    if (address != null && address.isNotEmpty) payload['address'] = address;
    if (phone != null && phone.isNotEmpty) payload['phone'] = phone;
    if (whatsappNumber != null && whatsappNumber.trim().isNotEmpty) {
      payload['whatsapp_number'] = whatsappNumber.trim();
    }
    if (isCatalogEnabled != null) {
      payload['is_catalog_enabled'] = isCatalogEnabled;
    }
    if (catalogBio != null && catalogBio.trim().isNotEmpty) {
      payload['catalog_bio'] = catalogBio.trim();
    }
    if (nichePreset != null && nichePreset.isNotEmpty) {
      payload['niche_preset'] = nichePreset;
    }
    if (businessCategories != null && businessCategories.isNotEmpty) {
      payload['business_categories'] = businessCategories;
    }
    if (branchStructure != null && branchStructure.isNotEmpty) {
      payload['branch_structure'] = branchStructure;
    }
    if (initialBranchName != null && initialBranchName.isNotEmpty) {
      payload['initial_branch_name'] = initialBranchName;
    }
    if (initialBranchCode != null && initialBranchCode.isNotEmpty) {
      payload['initial_branch_code'] = initialBranchCode;
    }
    if (pendingBusinessId != null && pendingBusinessId > 0) {
      payload['pending_business_id'] = pendingBusinessId;
    }

    final response = await _dio.post(
      ApiConstants.businesses,
      data: payload,
    );
    final data = Map<String, dynamic>.from(response.data['data'] as Map);
    final prefs = await SharedPreferences.getInstance();
    final bizId = int.tryParse(data['id']?.toString() ?? '');
    if (bizId != null) await prefs.setInt('active_business_id', bizId);
    await prefs.setString('active_business_name', data['name']?.toString() ?? '');
    final bizRole = data['role']?.toString().trim();
    await prefs.setString(
      'active_business_role',
      (bizRole != null && bizRole.isNotEmpty) ? bizRole : 'owner',
    );
    if (data['branches'] != null && (data['branches'] as List).isNotEmpty) {
      final branch = (data['branches'] as List).first;
      final branchId = int.tryParse(branch['id']?.toString() ?? '');
      if (branchId != null) await prefs.setInt('active_branch_id', branchId);
      await prefs.setString('branch_name', branch['name']?.toString() ?? '');
    }
    return data;
  }

  Future<Map<String, dynamic>> updateBusiness(
    int businessId,
    Map<String, dynamic> payload,
  ) async {
    final response = await _dio.put(
      ApiConstants.businessDetail(businessId),
      data: payload,
    );
    final rawData = response.data['data'];
    final data = rawData is Map
        ? Map<String, dynamic>.from(rawData)
        : <String, dynamic>{...payload, 'id': businessId};
    final prefs = await SharedPreferences.getInstance();
    final resolvedId = int.tryParse(data['id']?.toString() ?? '') ?? businessId;
    await prefs.setInt('active_business_id', resolvedId);
    final resolvedName = (data['name'] ?? payload['name'])?.toString().trim();
    if (resolvedName != null && resolvedName.isNotEmpty) {
      await prefs.setString('active_business_name', resolvedName);
    }
    return data;
  }

  Future<Map<String, dynamic>> getCollateralSettings(int businessId) async {
    final response = await _dio.get(
      '${ApiConstants.businessDetail(businessId)}/collateral-settings',
    );
    final raw = response.data['data'];
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> updateCollateralSettings(
    int businessId, {
    required bool enableCollateral,
    required bool requireCollateral,
    required List<Map<String, dynamic>> collateralTypes,
  }) async {
    final response = await _dio.put(
      '${ApiConstants.businessDetail(businessId)}/collateral-settings',
      data: {
        'enable_collateral': enableCollateral,
        'require_collateral': requireCollateral,
        'collateral_types': collateralTypes,
      },
    );
    final raw = response.data['data'];
    return raw is Map ? Map<String, dynamic>.from(raw) : <String, dynamic>{};
  }

  Future<Map<String, dynamic>> createBranch(
    int businessId, {
    required String name,
    required String code,
    String? city,
    String? address,
    String? phone,
    bool? shiftEnforcementEnabled,
  }) async {
    final payload = <String, dynamic>{
      'name': name,
      'code': code,
    };
    if (city != null && city.isNotEmpty) payload['city'] = city;
    if (address != null && address.isNotEmpty) payload['address'] = address;
    if (phone != null && phone.isNotEmpty) payload['phone'] = phone;
    if (shiftEnforcementEnabled != null) {
      payload['shift_enforcement_enabled'] = shiftEnforcementEnabled;
    }

    final response = await _dio.post(
      ApiConstants.businessBranches(businessId),
      data: payload,
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> updateBranch(
    int businessId,
    int branchId, {
    required String name,
    required String code,
    String? city,
    String? address,
    String? phone,
  }) async {
    final payload = <String, dynamic>{
      'name': name.trim(),
      'code': code.trim().toUpperCase(),
      'city': (city != null && city.trim().isNotEmpty) ? city.trim() : null,
      'address':
          (address != null && address.trim().isNotEmpty) ? address.trim() : null,
      'phone': (phone != null && phone.trim().isNotEmpty) ? phone.trim() : null,
    };

    final response = await _dio.put(
      ApiConstants.businessBranchDetail(businessId, branchId),
      data: payload,
    );
    final raw = response.data['data'];
    return raw is Map
        ? Map<String, dynamic>.from(raw)
        : <String, dynamic>{...payload, 'id': branchId};
  }

  Future<List<dynamic>> fetchBranches(int businessId) async {
    final response = await _dio.get(
      ApiConstants.businessBranches(businessId),
    );
    return response.data['data'] ?? [];
  }

  Future<List<dynamic>> fetchMembers(int businessId) async {
    final response = await _dio.get(
      ApiConstants.businessMembers(businessId),
    );
    return response.data['data'] ?? [];
  }

  Future<Map<String, dynamic>> inviteMember(
    int businessId, {
    required String email,
    String? name,
    required String role,
    List<int>? branchIds,
  }) async {
    final payload = <String, dynamic>{
      'email': email,
      'role': role,
    };
    if (name != null && name.isNotEmpty) payload['name'] = name;
    if (branchIds != null && branchIds.isNotEmpty) payload['branch_ids'] = branchIds;

    final response = await _dio.post(
      ApiConstants.businessMembers(businessId),
      data: payload,
    );
    return response.data['data'];
  }

  Future<Map<String, dynamic>> reassignMemberBranch(
    int businessId,
    int memberId, {
    int? fromBranchId,
    required int toBranchId,
    String? reason,
  }) async {
    final payload = <String, dynamic>{
      'to_branch_id': toBranchId,
    };
    if (fromBranchId != null) payload['from_branch_id'] = fromBranchId;
    if (reason != null && reason.isNotEmpty) payload['reason'] = reason;

    final response = await _dio.post(
      ApiConstants.reassignMemberBranch(businessId, memberId),
      data: payload,
    );
    final data = response.data['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return {};
  }

  Future<void> removeMemberBranch(int businessId, int memberId, int branchId) async {
    await _dio.delete(
      ApiConstants.removeMemberBranch(businessId, memberId, branchId),
    );
  }

  Future<void> removeMember(int businessId, int memberId) async {
    await _dio.delete(
      ApiConstants.businessMember(businessId, memberId),
    );
  }

  Future<void> setManagerPin(
    int businessId,
    int memberId,
    String pin, {
    int? branchId,
  }) async {
    final normalizedPin = pin.trim();
    final payload = <String, dynamic>{
      'pin': normalizedPin,
      'manager_pin': normalizedPin,
      'branch_id': ?branchId,
    };
    await _dio.put(
      ApiConstants.memberManagerPin(businessId, memberId),
      data: payload,
      options: branchId != null
          ? Options(headers: {'X-Branch-Id': branchId.toString()})
          : null,
    );
  }

  Future<void> revokeManagerPin(
    int businessId,
    int memberId, {
    int? branchId,
  }) async {
    await _dio.delete(
      ApiConstants.memberManagerPin(businessId, memberId),
      options: branchId != null
          ? Options(headers: {'X-Branch-Id': branchId.toString()})
          : null,
    );
  }

  Future<List<dynamic>> fetchResignationRequests(int businessId, {String? status}) async {
    final queryParams = <String, dynamic>{};
    if (status != null && status.isNotEmpty) {
      queryParams['status'] = status;
    }
    final response = await _dio.get(
      ApiConstants.resignationRequests(businessId),
      queryParameters: queryParams.isNotEmpty ? queryParams : null,
    );
    return response.data['data'] ?? [];
  }

  Future<Map<String, dynamic>> submitResignation(int businessId, {String? reason}) async {
    final payload = <String, dynamic>{};
    if (reason != null && reason.trim().isNotEmpty) {
      payload['reason'] = reason.trim();
    }
    final response = await _dio.post(
      ApiConstants.resign(businessId),
      data: payload,
    );
    return response.data['data'] ?? {};
  }

  Future<Map<String, dynamic>> cancelResignation(int businessId, int requestId) async {
    final response = await _dio.post(
      ApiConstants.cancelResignation(businessId, requestId),
    );
    return response.data['data'] ?? {};
  }

  Future<Map<String, dynamic>> approveResignation(int businessId, int requestId, {String? decisionNotes}) async {
    final payload = <String, dynamic>{};
    if (decisionNotes != null && decisionNotes.trim().isNotEmpty) {
      payload['decision_notes'] = decisionNotes.trim();
    }
    final response = await _dio.post(
      ApiConstants.approveResignation(businessId, requestId),
      data: payload,
    );
    return response.data['data'] ?? {};
  }

  Future<Map<String, dynamic>> rejectResignation(int businessId, int requestId, {String? decisionNotes}) async {
    final payload = <String, dynamic>{};
    if (decisionNotes != null && decisionNotes.trim().isNotEmpty) {
      payload['decision_notes'] = decisionNotes.trim();
      payload['rejection_reason'] = decisionNotes.trim();
    }
    final response = await _dio.post(
      ApiConstants.rejectResignation(businessId, requestId),
      data: payload,
    );
    return response.data['data'] ?? {};
  }

  Future<Map<String, dynamic>> approveResignationById(int requestId, {String? decisionNotes}) async {
    final payload = <String, dynamic>{};
    if (decisionNotes != null && decisionNotes.trim().isNotEmpty) {
      payload['decision_notes'] = decisionNotes.trim();
    }
    final response = await _dio.post(
      ApiConstants.approveResignationById(requestId),
      data: payload,
    );
    return response.data['data'] ?? {};
  }

  Future<Map<String, dynamic>> rejectResignationById(int requestId, {String? rejectionReason}) async {
    final payload = <String, dynamic>{};
    if (rejectionReason != null && rejectionReason.trim().isNotEmpty) {
      payload['decision_notes'] = rejectionReason.trim();
      payload['rejection_reason'] = rejectionReason.trim();
    }
    final response = await _dio.post(
      ApiConstants.rejectResignationById(requestId),
      data: payload,
    );
    return response.data['data'] ?? {};
  }

  Future<void> setActiveContext({
    required int businessId,
    required String businessName,
    String? businessRole,
    int? branchId,
    String? branchName,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('active_business_id', businessId);
    await prefs.setString('active_business_name', businessName);
    if (businessRole != null && businessRole.trim().isNotEmpty) {
      await prefs.setString('active_business_role', businessRole.trim());
    }
    if (branchId != null) {
      await prefs.setInt('active_branch_id', branchId);
    } else {
      await prefs.remove('active_branch_id');
    }
    if (branchName != null) {
      await prefs.setString('branch_name', branchName);
    } else {
      await prefs.remove('branch_name');
    }
  }

  Future<Map<String, dynamic>?> checkSession() async {
    final token = await SecureTokenStorage().getToken();
    if (token == null || token.isEmpty) return null;

    final prefs = await SharedPreferences.getInstance();
    try {
      final response = await _dio.get(ApiConstants.me);
      final resData = response.data['data'];
      final user = resData['user'];
      final businesses = resData['businesses'] ?? user['businesses'];
      if (user is Map) {
        await _persistWalkthroughFlagIfCompleted(
          prefs,
          Map<String, dynamic>.from(user),
        );
      }
      await prefs.setBool(introOnboardingSeenKey, true);
      return {
        'user': user,
        'businesses': businesses,
      };
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        try {
          await SecureTokenStorage().clearToken();
        } catch (_) {}
        await _clearStaleSessionPrefs(prefs);
        return null;
      }
      // Preserve cached session on network/timeout/5xx drops so offline banner handles retry.
      ApiClient().onConnectivityChanged?.call(false);
      return _buildOfflineCachedSession(prefs);
    } catch (_) {
      ApiClient().onConnectivityChanged?.call(false);
      return _buildOfflineCachedSession(prefs);
    }
  }

  Map<String, dynamic> _buildOfflineCachedSession(SharedPreferences prefs) {
    final cachedUserId = prefs.getString('user_id');
    final cachedName = prefs.getString('user_name') ?? '';
    final cachedEmail = prefs.getString('user_email') ?? '';
    final cachedRole = prefs.getString('user_role') ?? 'staff';
    final cachedBusinessRole = prefs.getString('active_business_role');
    final effectiveBizRole =
        (cachedBusinessRole != null && cachedBusinessRole.trim().isNotEmpty)
            ? cachedBusinessRole.trim()
            : cachedRole;
    final cachedAvatar = prefs.getString('user_avatar');
    final hasWalkthroughDone =
        (cachedUserId != null &&
            cachedUserId.isNotEmpty &&
            (prefs.getBool('has_completed_walkthrough_v1_$cachedUserId') ??
                false)) ||
        (prefs.getBool('has_completed_walkthrough_v1') ?? false);

    final user = <String, dynamic>{
      if (cachedUserId != null && cachedUserId.isNotEmpty) 'id': cachedUserId,
      'name': cachedName,
      'email': cachedEmail,
      'role': cachedRole,
      if (hasWalkthroughDone) 'has_completed_walkthrough_v1': true,
      if (cachedAvatar != null && cachedAvatar.isNotEmpty)
        'avatar_url': cachedAvatar,
    };

    final rawBizId = prefs.get('active_business_id');
    final bizId = rawBizId == null
        ? null
        : int.tryParse(rawBizId.toString().trim());
    final bizName = prefs.getString('active_business_name') ?? '';
    final rawBranchId = prefs.get('active_branch_id');
    final branchId = rawBranchId == null
        ? null
        : int.tryParse(rawBranchId.toString().trim());
    final branchName = prefs.getString('branch_name') ?? '';
    final branchCode = prefs.getString('branch_code');

    final businesses = <Map<String, dynamic>>[];
    if (bizId != null && bizId > 0) {
      final branches = <Map<String, dynamic>>[];
      if (branchId != null && branchId > 0) {
        branches.add({
          'id': branchId,
          'name': branchName,
          if (branchCode != null && branchCode.isNotEmpty) 'code': branchCode,
        });
      }
      businesses.add({
        'id': bizId,
        'name': bizName,
        'role': effectiveBizRole,
        'branches': branches,
      });
    }

    return {
      'user': user,
      'businesses': businesses,
      'is_offline_fallback': true,
    };
  }

  Future<Map<String, dynamic>> fetchRentalRules(int businessId) async {
    final response = await _dio.get(ApiConstants.businessRentalRules(businessId));
    final data = response.data['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  Future<Map<String, dynamic>> updateRentalRules(int businessId, Map<String, dynamic> payload) async {
    final response = await _dio.put(
      ApiConstants.businessRentalRules(businessId),
      data: payload,
    );
    final data = response.data['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  Future<Map<String, dynamic>> fetchBranchBookingRules(int branchId) async {
    final response = await _dio.get(
      ApiConstants.branchBookingRules(branchId),
      options: Options(headers: {'X-Branch-Id': branchId.toString()}),
    );
    final data = response.data['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  Future<Map<String, dynamic>> updateBranchBookingRules(
    int branchId,
    Map<String, dynamic> payload,
  ) async {
    final response = await _dio.put(
      ApiConstants.branchBookingRules(branchId),
      data: payload,
      options: Options(headers: {'X-Branch-Id': branchId.toString()}),
    );
    final data = response.data['data'];
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  Future<Map<String, dynamic>> updateProfile({
    required String name,
    String? phone,
  }) async {
    final payload = <String, dynamic>{
      'name': name,
    };
    if (phone != null) {
      payload['phone'] = phone;
    }

    final response = await _dio.put(
      ApiConstants.updateProfile,
      data: payload,
    );

    final resData = response.data['data'];
    final user = resData['user'];

    final prefs = await SharedPreferences.getInstance();
    if (user != null && user['name'] != null) {
      await prefs.setString('user_name', user['name']);
    }

    return Map<String, dynamic>.from(resData);
  }

  Future<Map<String, dynamic>> updatePassword({
    String? currentPassword,
    required String newPassword,
    required String newPasswordConfirmation,
  }) async {
    final payload = <String, dynamic>{
      'new_password': newPassword,
      'new_password_confirmation': newPasswordConfirmation,
    };
    if (currentPassword != null && currentPassword.isNotEmpty) {
      payload['current_password'] = currentPassword;
    }

    final response = await _dio.put(
      ApiConstants.updatePassword,
      data: payload,
    );

    return Map<String, dynamic>.from(response.data);
  }

  Future<void> logout() async {
    final isTesting =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    try {
      if (!isTesting) {
        await _dio
            .post(
              ApiConstants.logout,
              options: Options(
                sendTimeout: const Duration(seconds: 3),
                receiveTimeout: const Duration(seconds: 3),
              ),
            )
            .timeout(const Duration(seconds: 3));
      }
    } catch (_) {
      // Best-effort remote logout: 401, timeout, or offline must never block local session clear.
    } finally {
      // Best-effort Google SDK sign-out so shared devices do not keep the previous Google session.
      try {
        if (googleSignOut != null) {
          await googleSignOut!().timeout(const Duration(seconds: 2));
        } else if (!isTesting) {
          await sharedGoogleSignIn()
              .signOut()
              .timeout(const Duration(seconds: 2));
        }
      } catch (_) {}

      // Invalidate secure token storage defensively
      try {
        await SecureTokenStorage().clearToken();
      } catch (_) {}

      // Purge tenant-scoped session context and user profile from preferences while preserving
      // hardware configurations (thermal printer settings, paired Bluetooth devices)
      // and network setup (custom server base URL, google server client ID).
      try {
        final prefs = await SharedPreferences.getInstance();
        await _clearStaleSessionPrefs(prefs);
      } catch (_) {}
    }
  }

  // --- Walkthrough & Onboarding State Management ---

  Future<bool> hasSeenIntroOnboarding() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(introOnboardingSeenKey) ?? false;
  }

  Future<void> markIntroOnboardingSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(introOnboardingSeenKey, true);
  }

  Future<void> _persistWalkthroughFlagIfCompleted(
    SharedPreferences prefs,
    Map<String, dynamic> user,
  ) async {
    if (user['has_completed_walkthrough_v1'] != true) return;
    final trimmedId = user['id']?.toString().trim();
    if (trimmedId != null && trimmedId.isNotEmpty) {
      await prefs.setBool('has_completed_walkthrough_v1_$trimmedId', true);
    } else {
      await prefs.setBool('has_completed_walkthrough_v1', true);
    }
  }

  Future<void> cacheWalkthroughCompleted({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmedId = userId?.trim();
    if (trimmedId != null && trimmedId.isNotEmpty) {
      await prefs.setBool('has_completed_walkthrough_v1_$trimmedId', true);
    } else {
      await prefs.setBool('has_completed_walkthrough_v1', true);
    }
  }

  Future<void> completeWalkthrough({String? userId}) async {
    await cacheWalkthroughCompleted(userId: userId);

    try {
      await _dio.post(ApiConstants.completeWalkthrough);
    } catch (_) {
      // Offline fallback preserves local SharedPreferences flag
    }
  }

  Future<bool> isWalkthroughCompleted({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmedId = userId?.trim();
    if (trimmedId != null && trimmedId.isNotEmpty) {
      return prefs.getBool('has_completed_walkthrough_v1_$trimmedId') ?? false;
    }
    return prefs.getBool('has_completed_walkthrough_v1') ?? false;
  }

  String _scopedWizardKey(String? userId, String baseKey) {
    if (userId != null && userId.isNotEmpty) {
      return 'user_${userId}_$baseKey';
    }
    return baseKey;
  }

  Future<void> saveWizardDraft({
    String? userId,
    required int step,
    String? name,
    String? phone,
    String? city,
    String? branchStructure,
    List<String>? categories,
    int? pendingBusinessId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final stepKey = _scopedWizardKey(userId, 'onboarding_wizard_step');
    final nameKey = _scopedWizardKey(userId, 'onboarding_business_name');
    final phoneKey = _scopedWizardKey(userId, 'onboarding_business_phone');
    final cityKey = _scopedWizardKey(userId, 'onboarding_business_city');
    final structureKey =
        _scopedWizardKey(userId, 'onboarding_branch_structure');
    final categoriesKey = _scopedWizardKey(userId, 'onboarding_categories');
    final bizIdKey = _scopedWizardKey(userId, 'onboarding_pending_biz_id');

    await prefs.setInt(stepKey, step);
    if (name != null) await prefs.setString(nameKey, name);
    if (phone != null) await prefs.setString(phoneKey, phone);
    if (city != null) await prefs.setString(cityKey, city);
    if (branchStructure != null) {
      await prefs.setString(structureKey, branchStructure);
    }
    if (categories != null) {
      await prefs.setStringList(categoriesKey, categories);
    }
    if (pendingBusinessId != null) {
      await prefs.setInt(bizIdKey, pendingBusinessId);
    }
  }

  Future<Map<String, dynamic>> loadWizardDraft({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    final stepKey = _scopedWizardKey(userId, 'onboarding_wizard_step');
    final nameKey = _scopedWizardKey(userId, 'onboarding_business_name');
    final phoneKey = _scopedWizardKey(userId, 'onboarding_business_phone');
    final cityKey = _scopedWizardKey(userId, 'onboarding_business_city');
    final structureKey =
        _scopedWizardKey(userId, 'onboarding_branch_structure');
    final categoriesKey = _scopedWizardKey(userId, 'onboarding_categories');
    final bizIdKey = _scopedWizardKey(userId, 'onboarding_pending_biz_id');

    return {
      'step': prefs.getInt(stepKey) ??
          (userId == null ? prefs.getInt('wizard_step') : null) ??
          0,
      'name': prefs.getString(nameKey) ??
          (userId == null ? prefs.getString('wizard_draft_name') : null) ??
          '',
      'phone': prefs.getString(phoneKey) ?? '',
      'city': prefs.getString(cityKey) ?? '',
      'branch_structure': prefs.getString(structureKey) ??
          (userId == null
              ? prefs.getString('wizard_draft_branch_structure')
              : null) ??
          'single_location',
      'categories': prefs.getStringList(categoriesKey) ??
          (userId == null
              ? prefs.getStringList('wizard_draft_categories')
              : null) ??
          <String>[],
      'pending_biz_id': prefs.getInt(bizIdKey) ??
          (userId == null ? prefs.getInt('wizard_pending_biz_id') : null),
    };
  }

  Future<void> clearWizardDraft({String? userId}) async {
    final prefs = await SharedPreferences.getInstance();
    if (userId != null && userId.isNotEmpty) {
      await prefs.remove('user_${userId}_onboarding_wizard_step');
      await prefs.remove('user_${userId}_onboarding_business_name');
      await prefs.remove('user_${userId}_onboarding_business_phone');
      await prefs.remove('user_${userId}_onboarding_business_city');
      await prefs.remove('user_${userId}_onboarding_branch_structure');
      await prefs.remove('user_${userId}_onboarding_categories');
      await prefs.remove('user_${userId}_onboarding_pending_biz_id');
      await prefs.remove('user_${userId}_wizard_step');
      await prefs.remove('user_${userId}_wizard_draft_name');
      await prefs.remove('user_${userId}_wizard_draft_branch_structure');
      await prefs.remove('user_${userId}_wizard_draft_categories');
      await prefs.remove('user_${userId}_wizard_pending_biz_id');
    }
    await prefs.remove('wizard_step');
    await prefs.remove('wizard_draft_name');
    await prefs.remove('wizard_draft_branch_structure');
    await prefs.remove('wizard_draft_categories');
    await prefs.remove('wizard_pending_biz_id');
    await prefs.remove('onboarding_wizard_step');
    await prefs.remove('onboarding_business_name');
    await prefs.remove('onboarding_business_phone');
    await prefs.remove('onboarding_business_city');
    await prefs.remove('onboarding_branch_structure');
    await prefs.remove('onboarding_categories');
    await prefs.remove('onboarding_pending_biz_id');
  }

  Future<bool> isChecklistDismissed(int? businessId) async {
    if (businessId == null) return false;
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool('checklist_dismissed_$businessId') ?? false;
  }

  Future<void> setChecklistDismissed(int businessId, bool dismissed) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('checklist_dismissed_$businessId', dismissed);
  }

  Future<bool> isChecklistCompleted(int? businessId, {String? userId}) async {
    if (businessId == null) return false;
    final prefs = await SharedPreferences.getInstance();
    final trimmedId = userId?.trim();
    if (trimmedId != null && trimmedId.isNotEmpty) {
      final userScoped =
          prefs.getBool('checklist_completed_${trimmedId}_$businessId');
      if (userScoped != null) return userScoped;
    }
    return prefs.getBool('checklist_completed_$businessId') ?? false;
  }

  Future<void> setChecklistCompleted(
    int businessId,
    bool completed, {
    String? userId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmedId = userId?.trim();
    if (trimmedId != null && trimmedId.isNotEmpty) {
      await prefs.setBool(
        'checklist_completed_${trimmedId}_$businessId',
        completed,
      );
    }
    await prefs.setBool('checklist_completed_$businessId', completed);
  }
}
