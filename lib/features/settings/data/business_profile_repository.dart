import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/business/current_business_service.dart';
import '../../../core/config/app_preferences_service.dart';
import '../../../core/storage/signed_media_url_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class BusinessProfileRepository {
  BusinessProfileRepository({this.client});

  final SupabaseClient? client;

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// In-memory cache for test/offline environments
  static final Map<(String, String?), Map<String, dynamic>> _inMemoryProfiles =
      {};

  static String _formatCountryOption(String? countryCode) {
    if (countryCode == null || countryCode.isEmpty) return 'India (IN)';
    final code = countryCode.trim().toUpperCase();
    switch (code) {
      case 'IN':
        return 'India (IN)';
      case 'US':
        return 'United States (US)';
      case 'GB':
      case 'UK':
        return 'United Kingdom (UK)';
      case 'AE':
        return 'United Arab Emirates (AE)';
      case 'SG':
        return 'Singapore (SG)';
      default:
        return 'India (IN)';
    }
  }

  static String _formatCurrencyOption(String? currencyCode) {
    if (currencyCode == null || currencyCode.isEmpty) {
      return 'INR (₹) - Indian Rupee';
    }
    final code = currencyCode.trim().toUpperCase();
    switch (code) {
      case 'INR':
        return 'INR (₹) - Indian Rupee';
      case 'USD':
        return 'USD (\$) - US Dollar';
      case 'GBP':
        return 'GBP (£) - British Pound';
      case 'EUR':
        return 'EUR (€) - Euro';
      case 'AED':
        return 'AED (د.إ) - UAE Dirham';
      case 'SGD':
        return 'SGD (\$) - Singapore Dollar';
      default:
        return '$code - $code';
    }
  }

  /// Loads business profile from `businesses`, `business_profile_settings`, and preferences/storage.
  /// Falls back authoritatively to `businesses` table and `CurrentBusinessService`.
  Future<Map<String, dynamic>> loadProfile({required String businessId}) async {
    final sb = _resolvedClient;

    // Resolve active business context as authoritative fallback
    final activeBiz =
        (CurrentBusinessService.instance.currentBusinessId == businessId ||
            CurrentBusinessService.instance.currentBusiness?.id == businessId)
        ? CurrentBusinessService.instance.currentBusiness
        : null;

    Map<String, dynamic>? bizRow;
    Map<String, dynamic>? profileRow;
    Map<String, dynamic>? commerceRow;
    final cacheKey = (businessId, sb?.auth.currentUser?.id);
    var profileRead = false;
    var commerceRead = false;
    var logoRead = false;
    final preferences = AppPreferencesService.instance;
    final cachedLogoUrl = preferences.getCompanyLogoUrl(businessId);
    String? logoUrl = cachedLogoUrl;
    if (logoUrl?.startsWith('mock_logo_') == true) logoUrl = null;
    var cached = <String, dynamic>{};

    if (sb != null && sb.auth.currentUser != null) {
      try {
        // 1. Fetch from businesses
        bizRow = await sb
            .from('businesses')
            .select(
              'id, legal_name, business_type, country_code, currency_code, location_range',
            )
            .eq('id', businessId)
            .maybeSingle();

        if (bizRow == null) {
          return {
            'business_id': businessId,
            'profile_read_status': 'unavailable',
          };
        }
        cached = Map.of(_inMemoryProfiles[cacheKey] ?? {});

        // 2. Fetch profile settings independently of the commerce profile.
        try {
          profileRow = await sb
              .from('business_profile_settings')
              .select()
              .eq('business_id', businessId)
              .maybeSingle();
          profileRead = true;
        } on PostgrestException catch (error) {
          if (const {'42501', '401', '403'}.contains(error.code)) rethrow;
        } on Exception {
          // A same-user cached profile may still be shown with its source marked.
        }

        // 3. Fetch from business_commerce_profiles
        try {
          commerceRow = await sb
              .from('business_commerce_profiles')
              .select('gst_registered, gstin, tax_system')
              .eq('business_id', businessId)
              .maybeSingle();
          commerceRead = true;
          for (final key in ['gst_registered', 'gstin', 'tax_system']) {
            cached.remove(key);
            if (commerceRow?[key] != null) cached[key] = commerceRow![key];
          }
        } catch (e) {
          if (e is PostgrestException &&
              const {'42501', '401', '403'}.contains(e.code)) {
            for (final key in ['gst_registered', 'gstin', 'tax_system']) {
              cached.remove(key);
            }
          }
          AppLogger.warn(
            'BusinessProfileRepository',
            'commerce profile load error: $e',
          );
        }

        // 4. Refresh the logo on each load, keeping the cache if Storage fails.
        final logo = await refreshCompanyLogo(
          businessId: businessId,
          isCurrent: () => sb.auth.currentUser?.id == cacheKey.$2,
        );
        logoRead = logo.confirmed;
        logoUrl = logo.url;
      } catch (e) {
        if (e is PostgrestException &&
            const {'42501', '401', '403'}.contains(e.code)) {
          return {
            'business_id': businessId,
            'profile_read_status': 'unavailable',
          };
        }
        AppLogger.warn('BusinessProfileRepository', 'loadProfile error: $e');
      }
    }

    if (sb != null && bizRow == null) {
      return {'business_id': businessId, 'profile_read_status': 'unavailable'};
    }
    if (sb == null) cached = Map.of(_inMemoryProfiles[cacheKey] ?? {});
    final profileCache = profileRead ? const <String, dynamic>{} : cached;
    const profileFields = {
      'display_name',
      'business_type',
      'registered_country',
      'primary_currency',
      'default_language',
      'timezone',
      'email',
      'phone',
      'website',
      'street_address',
      'city',
      'postal_code',
    };
    const commerceFields = {'gst_registered', 'gstin', 'tax_system'};
    final cachedFields = [
      if (!profileRead)
        for (final key in profileFields)
          if (cached[key] != null) key,
      if (!commerceRead)
        for (final key in commerceFields)
          if (cached[key] != null) key,
    ];
    final usesFormDefaults =
        profileRow?['default_language'] == null ||
        profileRow?['timezone'] == null ||
        commerceRow?['tax_system'] == null;
    final status = cachedFields.isNotEmpty
        ? 'cached'
        : (profileRead && commerceRead && !usesFormDefaults
              ? 'current'
              : 'partial');

    // Authoritative fallback values from businesses / CurrentBusiness
    final fallbackLegalName =
        bizRow?['legal_name'] as String? ?? activeBiz?.legalName ?? '';
    final fallbackBusinessType =
        bizRow?['business_type'] as String? ??
        activeBiz?.businessType ??
        'Apparel & Accessories Retail';
    final rawCountry =
        bizRow?['country_code'] as String? ?? activeBiz?.countryCode ?? 'IN';
    final rawCurrency =
        bizRow?['currency_code'] as String? ?? activeBiz?.currencyCode ?? 'INR';

    final result = <String, dynamic>{
      'business_id': businessId,
      'profile_read_status': status,
      'profile_read_confirmed': profileRead && commerceRead,
      'logo_read_confirmed': logoRead,
      'cached_profile_fields': cachedFields,
      'verified_tax_settings': <String, dynamic>{
        'currency': profileRow?['primary_currency'] ?? bizRow?['currency_code'],
        'country': profileRow?['registered_country'] ?? bizRow?['country_code'],
        if (commerceRead && commerceRow != null) ...commerceRow,
      },
      'display_name':
          profileRow?['display_name'] ??
          profileCache['display_name'] ??
          (fallbackLegalName.isNotEmpty ? fallbackLegalName : ''),
      'legal_entity_name':
          bizRow?['legal_name'] ??
          profileRow?['legal_entity_name'] ??
          profileCache['legal_entity_name'] ??
          (fallbackLegalName.isNotEmpty ? fallbackLegalName : ''),
      'business_type':
          profileRow?['business_type'] ??
          profileCache['business_type'] ??
          fallbackBusinessType,
      'registered_country':
          profileRow?['registered_country'] ??
          profileCache['registered_country'] ??
          _formatCountryOption(rawCountry),
      'primary_currency':
          profileRow?['primary_currency'] ??
          profileCache['primary_currency'] ??
          _formatCurrencyOption(rawCurrency),
      'default_language':
          profileRow?['default_language'] ??
          profileCache['default_language'] ??
          'English (United States)',
      'timezone':
          profileRow?['timezone'] ??
          profileCache['timezone'] ??
          'India Standard Time (GMT+5:30)',
      'email': profileRow?['email'] ?? profileCache['email'] ?? '',
      'phone': profileRow?['phone'] ?? profileCache['phone'] ?? '',
      'website': profileRow?['website'] ?? profileCache['website'] ?? '',
      'street_address':
          profileRow?['street_address'] ?? profileCache['street_address'] ?? '',
      'city': profileRow?['city'] ?? profileCache['city'] ?? '',
      'postal_code':
          profileRow?['postal_code'] ?? profileCache['postal_code'] ?? '',
      'gst_registered': cached['gst_registered'] ?? false,
      'gstin': cached['gstin'] ?? '',
      'tax_system': cached['tax_system'] ?? 'GST — India',
      if (logoUrl != null && logoUrl.isNotEmpty) 'logo_url': logoUrl,
    };

    if (bizRow != null) {
      _inMemoryProfiles[cacheKey] = {
        if (!profileRead) ...cached else ...?profileRow,
        for (final key in ['gst_registered', 'gstin', 'tax_system'])
          if (cached.containsKey(key)) key: cached[key],
      };
    }
    return result;
  }

  static final _logoImageName = RegExp(
    r'^[^/\\]+\.(png|jpe?g|webp|svg)$',
    caseSensitive: false,
  );

  /// Reads workspace branding without requiring Business Profile access.
  Future<({String? url, bool confirmed})> refreshCompanyLogo({
    required String businessId,
    required bool Function() isCurrent,
  }) async {
    final sb = _resolvedClient;
    final actorId = sb?.auth.currentUser?.id;
    final preferences = AppPreferencesService.instance;
    final cachedUrl = preferences.getCompanyLogoUrl(businessId);
    if (sb == null ||
        actorId == null ||
        !CurrentBusinessService.isValidUuid(businessId) ||
        !isCurrent()) {
      return (url: null, confirmed: false);
    }

    try {
      final latestUrl = await _loadLatestLogoUrl(sb, businessId);
      if (sb.auth.currentUser?.id != actorId || !isCurrent()) {
        return (url: null, confirmed: false);
      }
      final currentUrl = preferences.getCompanyLogoUrl(businessId);
      // An upload or another read may have confirmed a logo while this ran.
      if (currentUrl != cachedUrl) return (url: currentUrl, confirmed: true);
      if (latestUrl != currentUrl) {
        await preferences.setCompanyLogoUrl(businessId, latestUrl);
      }
      return (url: latestUrl, confirmed: true);
    } catch (_) {
      if (sb.auth.currentUser?.id != actorId || !isCurrent()) {
        return (url: null, confirmed: false);
      }
      final currentUrl = preferences.getCompanyLogoUrl(businessId);
      if (currentUrl == null || currentUrl.startsWith('mock_logo_')) {
        return (url: null, confirmed: false);
      }
      if (SignedMediaUrlService.needsResigning(currentUrl)) {
        final storagePath = SignedMediaUrlService.extractStoragePath(
          currentUrl,
        );
        if (storagePath != null) {
          final resolved = await SignedMediaUrlService.instance.resolveUrl(
            client: sb,
            storagePath: storagePath,
          );
          if (sb.auth.currentUser?.id != actorId || !isCurrent()) {
            return (url: null, confirmed: false);
          }
          return (
            url: resolved.isEmpty ? currentUrl : resolved,
            confirmed: false,
          );
        }
      }
      return (url: currentUrl, confirmed: false);
    }
  }

  Future<String?> _loadLatestLogoUrl(
    SupabaseClient client,
    String businessId,
  ) async {
    final storage = client.storage.from('product-media');
    final folder = '$businessId/company';
    const pageSize = 100;
    for (var offset = 0; ; offset += pageSize) {
      final files = await storage.list(
        path: folder,
        searchOptions: SearchOptions(
          limit: pageSize,
          offset: offset,
          sortBy: const SortBy(column: 'created_at', order: 'desc'),
        ),
      );
      for (final file in files) {
        if (file.id != null && _logoImageName.hasMatch(file.name)) {
          return SignedMediaUrlService.instance.resolveUrl(
            client: client,
            storagePath: '$folder/${file.name}',
          );
        }
      }
      if (files.length < pageSize) return null;
    }
  }

  /// Saves the submitted fields in one transaction and checks the persisted result.
  Future<void> saveProfile({
    required String businessId,
    required String displayName,
    String? legalEntityName,
    required String businessType,
    required String registeredCountry,
    required String primaryCurrency,
    required String defaultLanguage,
    required String timezone,
    required String email,
    required String phone,
    required String website,
    required String streetAddress,
    required String city,
    required String postalCode,
    bool? gstRegistered,
    String? gstin,
    String? taxSystem,
  }) async {
    final sb = _resolvedClient;
    final actorId = sb?.auth.currentUser?.id;
    if (sb == null || actorId == null) {
      throw StateError('A signed-in session is required to save the profile.');
    }

    final profileData = {
      'display_name': displayName.trim(),
      'business_type': businessType.trim(),
      'registered_country': registeredCountry.trim(),
      'primary_currency': primaryCurrency.trim(),
      'default_language': defaultLanguage.trim(),
      'timezone': timezone.trim(),
      'email': email.trim(),
      'phone': phone.trim(),
      'website': website.trim(),
      'street_address': streetAddress.trim(),
      'city': city.trim(),
      'postal_code': postalCode.trim(),
    };
    final legalName = legalEntityName?.trim();
    final commerceData = gstRegistered == null
        ? null
        : {
            'gst_registered': gstRegistered,
            'gstin': gstRegistered ? gstin?.trim() : null,
            'tax_system': taxSystem?.trim(),
          };
    final response = await sb.rpc<Object?>(
      'save_business_profile',
      params: {
        'p_business_id': businessId,
        'p_profile': profileData,
        'p_legal_name': ?legalName,
        'p_commerce': ?commerceData,
      },
    );

    bool confirms(Object? actual, Map<String, Object?> submitted) {
      return actual is Map &&
          submitted.entries.every(
            (entry) =>
                actual.containsKey(entry.key) &&
                actual[entry.key] == entry.value,
          );
    }

    if (response is! Map ||
        response['success'] != true ||
        response['business_id'] != businessId ||
        !confirms(response['profile'], {
          'business_id': businessId,
          ...profileData,
          'legal_entity_name': ?legalName,
        }) ||
        (legalName != null && response['legal_name'] != legalName) ||
        (commerceData != null &&
            !confirms(response['commerce'], commerceData)) ||
        sb.auth.currentUser?.id != actorId) {
      throw StateError(
        'The server did not confirm all business profile changes.',
      );
    }

    final cacheKey = (businessId, actorId);
    _inMemoryProfiles[cacheKey] = {
      ...?_inMemoryProfiles[cacheKey],
      ...profileData,
      'legal_entity_name': ?legalName,
      ...?commerceData,
    };
  }

  /// Uploads a new logo and caches its URL after Storage confirms the object.
  Future<String> uploadLogo({
    required String businessId,
    required List<int> bytes,
    required String fileName,
  }) async {
    final sb = _resolvedClient;
    final actorId = sb?.auth.currentUser?.id;
    if (sb == null || actorId == null) {
      throw const StorageException('Sign-in required.', statusCode: '401');
    }
    if (!CurrentBusinessService.isValidUuid(businessId)) {
      throw ArgumentError.value(businessId, 'businessId');
    }
    const maxLogoFileSizeBytes =
        10 * 1024 * 1024; // Matches Migration 088 bucket limit
    if (bytes.isEmpty || bytes.length > maxLogoFileSizeBytes) {
      throw ArgumentError('Logo image must be between 1 byte and 10 MB.');
    }

    final contentType = switch (fileName.split('.').last.toLowerCase()) {
      'png' => 'image/png',
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      _ => throw ArgumentError('Unsupported logo image type.'),
    };
    final storagePath = SignedMediaUrlService.buildCompanyLogoPath(
      businessId: businessId,
      fileName: fileName,
    );
    const bucket = 'product-media';
    final storage = sb.storage.from(bucket);
    final confirmedKey = await storage.uploadBinary(
      storagePath,
      Uint8List.fromList(bytes),
      fileOptions: FileOptions(contentType: contentType),
      retryAttempts: 0,
    );

    if (confirmedKey != '$bucket/$storagePath' ||
        sb.auth.currentUser?.id != actorId) {
      throw StateError('Storage did not confirm the requested logo.');
    }

    final signedUrl = await SignedMediaUrlService.instance.resolveUrl(
      client: sb,
      storagePath: storagePath,
    );
    try {
      await AppPreferencesService.instance.setCompanyLogoUrl(
        businessId,
        signedUrl,
      );
    } catch (_) {
      // Storage has confirmed the object even if local preferences cannot save.
      AppLogger.warn(
        'BusinessProfileRepository',
        'Could not cache the confirmed company logo.',
      );
    }
    return signedUrl;
  }
}
