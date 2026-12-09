import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../features/business/domain/models/business.dart';
import '../auth/auth_network_utils.dart';
import '../auth/auth_service.dart';
import '../auth/authorization_service.dart';
import '../config/app_preferences_service.dart';
import '../../features/onboarding/domain/onboarding_completion_evaluator.dart';
import '../../features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class BusinessResolutionNetworkException implements Exception {
  final Object originalError;
  const BusinessResolutionNetworkException(this.originalError);

  @override
  String toString() => 'BusinessResolutionNetworkException: $originalError';
}

class CurrentBusinessService extends ChangeNotifier {
  CurrentBusinessService({this.client});

  final SupabaseClient? client;

  static final CurrentBusinessService instance = CurrentBusinessService();

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  String? _currentBusinessId;
  Business? _currentBusiness;
  String? _currentLocationId;
  // Inventory scope is independent of POS/Sales location.
  // Defaults to 'all' so the Inventory view always shows aggregated stock
  // unless the user explicitly narrows the scope from within Inventory.
  String _currentInventoryLocationId = 'all';
  bool _isCreatingBusiness = false;
  Future<String?>? _inFlightResolution;

  int _locationGeneration = 0;

  String? get currentBusinessId => _currentBusinessId;
  Business? get currentBusiness => _currentBusiness;
  String? get currentLocationId => _currentLocationId;

  /// Generation token for current location changes. Increments monotonically on each location modification
  /// to protect against stale asynchronous responses.
  int get locationGeneration => _locationGeneration;

  /// The inventory-specific location scope. Always 'all', a UUID, or 'none'.
  /// Never null — defaults to 'all'.
  String get currentInventoryLocationId => _currentInventoryLocationId;
  bool get isAllLocations =>
      (_currentLocationId == null && _currentInventoryLocationId != 'none') ||
      _currentLocationId == 'all' ||
      _currentLocationId == 'All Locations';
  bool get isInventoryAllLocations =>
      _currentInventoryLocationId == 'all' ||
      _currentInventoryLocationId == 'All Locations';

  void setCurrentLocationId(String? id) {
    final nextId = (id == null || id.isEmpty || id == 'none') ? null : id;
    if (_currentLocationId != nextId) {
      _currentLocationId = nextId;
      _locationGeneration++;
      if (_currentBusinessId != null && _currentBusinessId!.isNotEmpty) {
        AppPreferencesService.instance.setCurrentLocationId(
          _currentBusinessId!,
          nextId,
        );
      }
      notifyListeners();
    }
  }

  /// Sets the inventory-specific location scope.
  /// Accepts a UUID, 'all', or null (treated as 'all').
  /// Does NOT affect the POS/Sales location.
  void setCurrentInventoryLocationId(String? id) {
    final nextId = (id == null || id.isEmpty || id == 'none') ? 'all' : id;
    if (_currentInventoryLocationId != nextId) {
      _currentInventoryLocationId = nextId;
      _locationGeneration++;
      if (_currentBusinessId != null && _currentBusinessId!.isNotEmpty) {
        AppPreferencesService.instance.setInventoryLocationId(
          _currentBusinessId!,
          nextId,
        );
      }
      notifyListeners();
    }
  }

  /// Atomically updates both POS location and inventory location scope,
  /// incrementing [locationGeneration] and firing [notifyListeners] exactly ONCE.
  void setSelectedLocation(String? id) {
    final nextId = (id == null || id.isEmpty || id == 'none') ? null : id;
    final nextInvId = (id == null || id.isEmpty || id == 'none') ? 'all' : id;
    if (_currentLocationId == nextId &&
        _currentInventoryLocationId == nextInvId) {
      return;
    }
    _currentLocationId = nextId;
    _currentInventoryLocationId = nextInvId;
    _locationGeneration++;
    if (_currentBusinessId != null && _currentBusinessId!.isNotEmpty) {
      AppPreferencesService.instance.setCurrentLocationId(
        _currentBusinessId!,
        nextId,
      );
      AppPreferencesService.instance.setInventoryLocationId(
        _currentBusinessId!,
        nextInvId,
      );
    }
    notifyListeners();
  }

  List<StockLocation> authorizedLocations(
    String businessId,
    List<StockLocation> locations,
  ) => locations
      .where(
        (location) =>
            location.businessId == businessId &&
            location.status == 'active' &&
            AuthorizationService.instance.hasLocationAccess(
              location.id,
              businessId: businessId,
            ),
      )
      .toList(growable: false);

  bool canSelectAllLocations(String businessId) {
    final authorization = AuthorizationService.instance;
    return (authorization.isOwner || authorization.locationScope == 'all') &&
        authorization.hasLocationAccess('all', businessId: businessId);
  }

  /// Resolves the top-level scope using fresh location metadata and verified grants.
  String? resolveOperationalLocation(
    String businessId,
    List<StockLocation> allowed,
  ) {
    if (allowed.isEmpty) return null;
    final preferences = AppPreferencesService.instance;
    for (final candidate in [
      _currentLocationId,
      preferences.getCurrentLocationId(businessId),
    ]) {
      if (candidate == 'all' && canSelectAllLocations(businessId))
        return candidate;
      if (allowed.any((location) => location.id == candidate)) return candidate;
    }
    return allowed.first.id;
  }

  /// Clears usable contexts while authorization or location discovery is unresolved.
  /// Keep the saved preference available to validate when this scope is loaded again.
  void clearOperationalLocation() {
    if (_currentLocationId == null && _currentInventoryLocationId == 'none')
      return;
    _currentLocationId = null;
    _currentInventoryLocationId = 'none';
    _locationGeneration++;
    notifyListeners();
  }

  void setCurrentBusinessId(String? id) {
    if (_currentBusinessId != id) {
      _currentBusinessId = id;
      _locationGeneration++;
      _currentLocationId = id != null
          ? AppPreferencesService.instance.getCurrentLocationId(id)
          : null;
      _currentInventoryLocationId = id != null
          ? AppPreferencesService.instance.getInventoryLocationId(id)
          : 'all';
      AppPreferencesService.instance.setCurrentBusinessId(id);
      AuthorizationService.instance
          .refreshAuthorization(businessId: id)
          .catchError((e) {
        AppLogger.warn('CurrentBusinessService', 'Warning refreshing authorization for $id: $e');
      });
      notifyListeners();
    }
  }

  void setCurrentBusiness(Business business) {
    _currentBusinessId = business.id;
    _currentBusiness = business;
    _locationGeneration++;
    _currentLocationId = AppPreferencesService.instance.getCurrentLocationId(
      business.id,
    );
    _currentInventoryLocationId = AppPreferencesService.instance
        .getInventoryLocationId(business.id);
    AppPreferencesService.instance.setCurrentBusinessId(business.id);
    AuthorizationService.instance
        .refreshAuthorization(businessId: business.id)
        .catchError((e) {
      AppLogger.warn('CurrentBusinessService', 'Warning refreshing authorization for ${business.id}: $e');
    });
    notifyListeners();
  }

  void updateConfirmedLegalName(String businessId, String legalName) {
    final business = _currentBusiness;
    if (_currentBusinessId != businessId ||
        business == null ||
        business.id != businessId ||
        business.legalName == legalName) {
      return;
    }
    _currentBusiness = business.copyWith(legalName: legalName);
    notifyListeners();
  }

  /// Synchronous reset method for logout or switching context.
  void reset() => clear();

  /// Purges in-memory business state and clears cached selection.
  void clear() {
    final hadBusiness =
        _currentBusinessId != null ||
        _currentBusiness != null ||
        _currentLocationId != null;
    _currentBusinessId = null;
    _currentBusiness = null;
    _currentLocationId = null;
    _currentInventoryLocationId = 'all';
    _isCreatingBusiness = false;
    _inFlightResolution = null;
    _locationGeneration++;
    if (hadBusiness) {
      notifyListeners();
    }
  }

  /// Normalizes location range strings to match database check constraint:
  /// check (location_range in ('1', '2-5', '6-20', '20+'))
  static String normalizeLocationRange(String? input) {
    if (input == null) return '1';
    final trimmed = input.replaceAll(' ', '').trim();
    if (trimmed == '1' ||
        trimmed == '2-5' ||
        trimmed == '6-20' ||
        trimmed == '20+') {
      return trimmed;
    }
    return '1';
  }

  /// Validates standard 8-4-4-4-12 UUID format.
  /// Used to verify persisted or user-provided business IDs before passing to Supabase/PostgREST.
  static bool isValidUuid(String? value) {
    if (value == null) return false;
    final trimmed = value.trim();
    if (trimmed.length != 36) return false;
    return RegExp(
      r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
    ).hasMatch(trimmed);
  }

  void _logDiagnostics({
    required String? persistedId,
    required bool isPersistedValid,
    required int accessibleCount,
  }) {
    AppLogger.debug('Bootstrap', 'businessResolution=success count=$accessibleCount');
    AppLogger.debug('CurrentBusinessService', '==========================================================\n'
      '[CurrentBusinessResolution Diagnostics]\n'
      '  persisted business ID: $persistedId\n'
      '  persisted ID valid UUID?: $isPersistedValid\n'
      '  accessible business count: $accessibleCount\n'
      '  selected current business ID: $_currentBusinessId\n'
      '  current location ID: $_currentLocationId\n'
      '==========================================================');
  }

  /// Resolves the current business ID from Supabase using strict server-authoritative precedence:
  /// 1. Persisted last_business_id — validated UUID and revalidated against Supabase.
  ///    Malformed or invalid UUIDs are discarded immediately without throwing.
  /// 2. Active memberships (where memberships.status == 'active').
  /// 3. Owned completed businesses.
  /// 4. Incomplete owned onboarding business.
  /// 5. Otherwise returns null (no business).
  ///
  /// CRITICAL: Startup must NEVER create a business automatically.
  Future<String?> resolveCurrentBusinessId({bool forceRefresh = false}) {
    if (_inFlightResolution != null) {
      AppLogger.debug('CurrentBusinessService', 'Reusing in-flight business resolution Future.');
      return _inFlightResolution!;
    }

    final future = _doResolveCurrentBusinessId(forceRefresh: forceRefresh)
        .whenComplete(() {
          _inFlightResolution = null;
        });

    _inFlightResolution = future;
    return future;
  }

  Future<String?> _doResolveCurrentBusinessId({
    bool forceRefresh = false,
  }) async {
    final generation = AuthService.authGeneration;
    final persistedId = AppPreferencesService.instance.currentBusinessId;
    final isPersistedValid = isValidUuid(persistedId);

    // If persisted ID is malformed (e.g. legacy demo/synthetic ID), clear it immediately
    if (persistedId != null && persistedId.isNotEmpty && !isPersistedValid) {
      AppLogger.debug('CurrentBusinessService', 'Discarding malformed cached business ID "$persistedId". Purging stale preference.');
      await AppPreferencesService.instance.setCurrentBusinessId(null);
    }

    if (!forceRefresh &&
        _currentBusinessId != null &&
        _currentBusinessId!.isNotEmpty &&
        isValidUuid(_currentBusinessId)) {
      return _currentBusinessId;
    }

    final sb = _resolvedClient;
    if (sb == null) return _currentBusinessId;

    AppLogger.debug('Bootstrap', 'businessResolution=starting');

    final user = sb.auth.currentUser;
    if (user == null || AuthService.instance.currentSession == null) {
      if (_currentBusinessId != null || _currentBusiness != null) {
        clear();
      }
      return null;
    }

    if (generation != AuthService.authGeneration) {
      return null;
    }

    final currentUserId = user.id;

    try {
      AppLogger.debug('CurrentBusinessService', 'Starting business resolution...\n'
        '  persisted business ID: $persistedId\n'
        '  persisted ID valid UUID?: $isPersistedValid');

      // 1. Revalidate persisted last_business_id if present and valid UUID
      if (persistedId != null && persistedId.isNotEmpty && isPersistedValid) {
        try {
          // Check if user is owner of persisted business
          final ownedRow = await sb
              .from('businesses')
              .select()
              .eq('id', persistedId)
              .eq('owner_user_id', currentUserId)
              .maybeSingle();

          if (ownedRow != null) {
            // Check onboarding status of persisted business
            final sessionRow = await sb
                .from('onboarding_sessions')
                .select('status')
                .eq('business_id', persistedId)
                .maybeSingle();
            final isPersistedComplete =
                sessionRow != null && sessionRow['status'] == 'complete';

            if (!isPersistedComplete) {
              // Persisted business is incomplete. Check if user has an owned COMPLETED business.
              // A completed business ALWAYS takes precedence over an abandoned/in-progress onboarding.
              final allOwned = await sb
                  .from('businesses')
                  .select()
                  .eq('owner_user_id', currentUserId)
                  .order('created_at', ascending: false)
                  .limit(100);

              if (allOwned.isNotEmpty) {
                final allBizIds = allOwned
                    .map((r) => r['id'] as String)
                    .where((id) => isValidUuid(id))
                    .toList();
                if (allBizIds.isNotEmpty) {
                  final completedSessions = await sb
                      .from('onboarding_sessions')
                      .select('business_id, status')
                      .inFilter('business_id', allBizIds)
                      .eq('status', 'complete')
                      .limit(200);

                  if (completedSessions.isNotEmpty) {
                    final completedIdSet = completedSessions
                        .map((s) => s['business_id'] as String)
                        .toSet();
                    // Prioritize: 1. LaunchGrid 2. First owned business that is completed
                    final completedRow = allOwned.firstWhere(
                      (r) =>
                          (r['legal_name'] as String?)?.toLowerCase() ==
                              'launchgrid' &&
                          completedIdSet.contains(r['id']),
                      orElse: () => allOwned.firstWhere(
                        (r) => completedIdSet.contains(r['id']),
                      ),
                    );
                    final completedBiz = Business.fromJson(
                      Map<String, dynamic>.from(completedRow),
                    );
                    _currentBusiness = completedBiz;
                    _currentBusinessId = completedBiz.id;
                    await AppPreferencesService.instance.setCurrentBusinessId(
                      completedBiz.id,
                    );
                    notifyListeners();
                    _logDiagnostics(
                      persistedId: persistedId,
                      isPersistedValid: isPersistedValid,
                      accessibleCount: allOwned.length,
                    );
                    return completedBiz.id;
                  }
                }
              }
            }

            final biz = Business.fromJson(Map<String, dynamic>.from(ownedRow));
            _currentBusiness = biz;
            _currentBusinessId = biz.id;
            notifyListeners();
            _logDiagnostics(
              persistedId: persistedId,
              isPersistedValid: isPersistedValid,
              accessibleCount: 1,
            );
            return biz.id;
          }

          // Check if user is an active member of persisted business
          final memberRow = await sb
              .from('memberships')
              .select('business_id, status, businesses(*)')
              .eq('business_id', persistedId)
              .eq('user_id', currentUserId)
              .eq('status', 'active')
              .maybeSingle();

          if (memberRow != null) {
            final bizData = memberRow['businesses'];
            if (bizData is Map) {
              final biz = Business.fromJson(Map<String, dynamic>.from(bizData));
              _currentBusiness = biz;
              _currentBusinessId = biz.id;
              notifyListeners();
              _logDiagnostics(
                persistedId: persistedId,
                isPersistedValid: isPersistedValid,
                accessibleCount: 1,
              );
              return biz.id;
            } else {
              final bRow = await sb
                  .from('businesses')
                  .select()
                  .eq('id', persistedId)
                  .maybeSingle();
              if (bRow != null) {
                final biz = Business.fromJson(Map<String, dynamic>.from(bRow));
                _currentBusiness = biz;
                _currentBusinessId = biz.id;
                notifyListeners();
                _logDiagnostics(
                  persistedId: persistedId,
                  isPersistedValid: isPersistedValid,
                  accessibleCount: 1,
                );
                return biz.id;
              }
            }
          }

          // Persisted business ID is not authorized or membership suspended/deleted
          AppLogger.debug('CurrentBusinessService', 'Persisted business $persistedId is no longer authorized. Purging.');
          await AppPreferencesService.instance.setCurrentBusinessId(null);
        } catch (persistedError) {
          if (AuthNetworkUtils.isNetworkError(persistedError) ||
              persistedError is BusinessResolutionNetworkException) {
            AppLogger.debug('Bootstrap', 'businessResolution=network_error');
            throw BusinessResolutionNetworkException(persistedError);
          }
          AppLogger.warn('CurrentBusinessService', 'Error validating persisted business $persistedId: $persistedError. Clearing and continuing discovery.');
          await AppPreferencesService.instance.setCurrentBusinessId(null);
        }
      }

      // 2. Query active memberships for this user
      final memberRows = await sb
          .from('memberships')
          .select('business_id, businesses(*)')
          .eq('user_id', currentUserId)
          .eq('status', 'active')
          .limit(100);

      if (memberRows.isNotEmpty) {
        for (final row in memberRows) {
          final bizData = row['businesses'];
          if (bizData is Map) {
            final biz = Business.fromJson(Map<String, dynamic>.from(bizData));
            _currentBusiness = biz;
            _currentBusinessId = biz.id;
            await AppPreferencesService.instance.setCurrentBusinessId(biz.id);
            notifyListeners();
            _logDiagnostics(
              persistedId: persistedId,
              isPersistedValid: isPersistedValid,
              accessibleCount: memberRows.length,
            );
            return biz.id;
          } else {
            final bId = row['business_id'] as String?;
            if (bId != null && isValidUuid(bId)) {
              final bRow = await sb
                  .from('businesses')
                  .select()
                  .eq('id', bId)
                  .maybeSingle();
              if (bRow != null) {
                final biz = Business.fromJson(Map<String, dynamic>.from(bRow));
                _currentBusiness = biz;
                _currentBusinessId = biz.id;
                await AppPreferencesService.instance.setCurrentBusinessId(
                  biz.id,
                );
                notifyListeners();
                _logDiagnostics(
                  persistedId: persistedId,
                  isPersistedValid: isPersistedValid,
                  accessibleCount: memberRows.length,
                );
                return biz.id;
              }
            }
          }
        }
      }

      // 3. Query businesses owned by this user
      final ownedRows = await sb
          .from('businesses')
          .select()
          .eq('owner_user_id', currentUserId)
          .order('created_at', ascending: false)
          .limit(100);

      if (ownedRows.isNotEmpty) {
        final bizIds = ownedRows
            .map((r) => r['id'] as String)
            .where((id) => isValidUuid(id))
            .toList();

        final completedBizIds = <String>{};
        if (bizIds.isNotEmpty) {
          // Check onboarding completion for owned businesses using canonical evaluator
          final evaluator = OnboardingCompletionEvaluator(client: sb);
          for (final bId in bizIds) {
            try {
              final eval = await evaluator.evaluateBusiness(bId);
              if (eval.canEnterDashboard) {
                completedBizIds.add(bId);
              }
            } catch (error, stackTrace) {
              AppLogger.swallowed('CurrentBusinessService', 'Handled exception in isValidUuid', error, stackTrace);
            }
          }
        }

        final totalAccessible = memberRows.length + ownedRows.length;

        // 3a. Prefer completed owned business (prefer LaunchGrid if present)
        final completedRows = ownedRows
            .where((r) => completedBizIds.contains(r['id']))
            .toList();
        if (completedRows.isNotEmpty) {
          final targetRow = completedRows.firstWhere(
            (r) => (r['legal_name'] as String?)?.toLowerCase() == 'launchgrid',
            orElse: () => completedRows.first,
          );
          final biz = Business.fromJson(Map<String, dynamic>.from(targetRow));
          _currentBusiness = biz;
          _currentBusinessId = biz.id;
          await AppPreferencesService.instance.setCurrentBusinessId(biz.id);
          notifyListeners();
          _logDiagnostics(
            persistedId: persistedId,
            isPersistedValid: isPersistedValid,
            accessibleCount: totalAccessible,
          );
          return biz.id;
        }

        // 4. Incomplete owned onboarding business
        final firstRow = ownedRows.first;
        final biz = Business.fromJson(Map<String, dynamic>.from(firstRow));
        _currentBusiness = biz;
        _currentBusinessId = biz.id;
        await AppPreferencesService.instance.setCurrentBusinessId(biz.id);
        notifyListeners();
        _logDiagnostics(
          persistedId: persistedId,
          isPersistedValid: isPersistedValid,
          accessibleCount: totalAccessible,
        );
        return biz.id;
      }

      // 5. User has no accessible businesses
      AppLogger.debug('CurrentBusinessService', 'No accessible businesses found for user: $currentUserId');
      _currentBusiness = null;
      _currentBusinessId = null;
      await AppPreferencesService.instance.setCurrentBusinessId(null);
      notifyListeners();
      _logDiagnostics(
        persistedId: persistedId,
        isPersistedValid: isPersistedValid,
        accessibleCount: 0,
      );
      return null;
    } catch (e) {
      if (AuthNetworkUtils.isNetworkError(e) ||
          e is BusinessResolutionNetworkException) {
        AppLogger.debug('Bootstrap', 'businessResolution=network_error');
        if (e is BusinessResolutionNetworkException) rethrow;
        throw BusinessResolutionNetworkException(e);
      }
      AppLogger.warn('CurrentBusinessService', 'Error resolving business ID: $e');
      return null;
    }
  }

  /// Creates or updates the business row in public.businesses for the authenticated owner,
  /// and establishes the owner membership in public.memberships.
  Future<Business> createOrUpdateBusinessForOwner({
    required String legalName,
    required String businessType,
    required String countryCode,
    required String currencyCode,
    required String locationRange,
    String? existingBusinessId,
  }) async {
    if (_isCreatingBusiness) {
      AppLogger.debug('CurrentBusinessService', 'Business creation already in progress. Waiting...');
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }

    _isCreatingBusiness = true;

    try {
      final sb = _resolvedClient;
      final normalizedLocation = normalizeLocationRange(locationRange);
      final normalizedCountry = countryCode.trim().toUpperCase();
      final normalizedCurrency = currencyCode.trim().toUpperCase();
      final cleanLegalName = legalName.trim();
      final cleanBusinessType = businessType.trim();

      if (cleanLegalName.isEmpty) {
        throw ArgumentError('Enter a business name.');
      }
      if (cleanBusinessType.isEmpty) {
        throw ArgumentError('Select a business type.');
      }
      if (!RegExp(r'^[A-Z]{2}$').hasMatch(normalizedCountry)) {
        throw ArgumentError('Invalid country code: $countryCode');
      }
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(normalizedCurrency)) {
        throw ArgumentError('Invalid currency code: $currencyCode');
      }

      final currentBizId = _currentBusinessId ?? _currentBusiness?.id;
      final onboardingBizId = existingBusinessId;

      // Fail closed if IDs conflict
      if (currentBizId != null &&
          onboardingBizId != null &&
          currentBizId.isNotEmpty &&
          onboardingBizId.isNotEmpty &&
          currentBizId != onboardingBizId) {
        AppLogger.warn('CurrentBusinessService', 'Business ID mismatch: '
          'currentBusinessId=$currentBizId vs onboardingBusinessId=$onboardingBizId. Failing closed.');
        throw StateError(
          'Business ID mismatch: current context ($currentBizId) does not match onboarding session ($onboardingBizId).',
        );
      }

      if (sb == null) {
        final targetBizId = (currentBizId != null && isValidUuid(currentBizId))
            ? currentBizId
            : (onboardingBizId != null && isValidUuid(onboardingBizId))
            ? onboardingBizId
            : '00000000-0000-0000-0000-000000000001';
        final fallbackBusiness = Business(
          id: targetBizId,
          ownerUserId: 'mock_owner',
          legalName: cleanLegalName,
          businessType: cleanBusinessType,
          countryCode: normalizedCountry,
          currencyCode: normalizedCurrency,
          locationRange: normalizedLocation,
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
        setCurrentBusiness(fallbackBusiness);
        return fallbackBusiness;
      }

      final user = sb.auth.currentUser;
      if (user == null) {
        throw StateError(
          'Cannot create business: Unauthenticated. Please sign in first.',
        );
      }

      final authUserId = user.id;

      // The save target business ID MUST be authoritative:
      // Prefer currentBusinessId from active context, fallback to onboardingBizId
      String? targetId = currentBizId ?? onboardingBizId;

      // If targetId is malformed, reject it
      if (targetId != null && !isValidUuid(targetId)) {
        AppLogger.warn('CurrentBusinessService', 'Discarding invalid target business ID "$targetId".');
        targetId = null;
      }

      // CRITICAL DUPLICATE BUSINESS PREVENTION:
      // If targetId is not specified, check if user ALREADY owns any businesses in database.
      // An existing user must NEVER insert a duplicate business simply because bootstrap failed.
      if (targetId == null || targetId.isEmpty) {
        try {
          final ownedExisting = await sb
              .from('businesses')
              .select('id')
              .eq('owner_user_id', authUserId)
              .order('created_at', ascending: false)
              .limit(1);

          if (ownedExisting.isNotEmpty) {
            final discoveredBizId = ownedExisting.first['id'] as String;
            AppLogger.debug('CurrentBusinessService', 'Discovered existing owned business $discoveredBizId for user $authUserId. '
              'Switching operation from insert_business to update_business to prevent duplicate creation.');
            targetId = discoveredBizId;
          }
        } catch (findErr) {
          AppLogger.debug('CurrentBusinessService', 'Notice checking existing owned business: $findErr');
        }
      }

      final isUpdate =
          targetId != null && targetId.isNotEmpty && isValidUuid(targetId);

      AppLogger.debug('CurrentBusinessService', '==========================================================\n'
        '[BusinessSaveTrace]\n'
        '  auth user id: $authUserId\n'
        '  current business id: $currentBizId\n'
        '  onboarding business id: $onboardingBizId\n'
        '  save target business id: $targetId\n'
        '  operation: ${isUpdate ? "update_business" : "insert_business"}\n'
        '==========================================================');

      Business? business;

      if (isUpdate) {
        // Existing business: strictly use UPDATE, NEVER insert a duplicate row
        final response = await sb
            .from('businesses')
            .update({
              'legal_name': cleanLegalName,
              'business_type': cleanBusinessType,
              'country_code': normalizedCountry,
              'currency_code': normalizedCurrency,
              'location_range': normalizedLocation,
            })
            .eq('id', targetId)
            .eq('owner_user_id', user.id)
            .select()
            .maybeSingle();

        if (response != null) {
          business = Business.fromJson(response);
        } else {
          AppLogger.warn('CurrentBusinessService', 'Business update failed\n'
            'operation: update_business\n'
            'business_id: $targetId\n'
            'postgres_code: NOT_FOUND_OR_UNAUTHORIZED\n'
            'message: Existing business record not found or not owned by current user.');
          throw PostgrestException(
            message:
                'Existing business update failed: record $targetId not found or not owned by current user.',
            code: 'UPDATE_FAILED',
          );
        }
      } else {
        // Brand new merchant without existing business row: strictly INSERT
        final response = await sb
            .from('businesses')
            .insert({
              'owner_user_id': user.id,
              'legal_name': cleanLegalName,
              'business_type': cleanBusinessType,
              'country_code': normalizedCountry,
              'currency_code': normalizedCurrency,
              'location_range': normalizedLocation,
            })
            .select()
            .single();

        business = Business.fromJson(response);
      }

      // Ensure onboarding_sessions row is linked without resetting completed sessions
      try {
        final existingSession = await sb
            .from('onboarding_sessions')
            .select('status, current_step')
            .eq('business_id', business.id)
            .maybeSingle();

        final isAlreadyComplete =
            existingSession != null &&
            (existingSession['status'] == 'complete' ||
                (existingSession['current_step'] as num?)?.toInt() == 6);

        if (existingSession == null) {
          await sb.from('onboarding_sessions').upsert({
            'business_id': business.id,
            'user_id': user.id,
            'current_step': 1,
            'status': 'in_progress',
          }, onConflict: 'business_id,user_id');
        } else if (!isAlreadyComplete) {
          await sb
              .from('onboarding_sessions')
              .update({
                'user_id': user.id,
                'current_step': 1,
                'status': 'in_progress',
              })
              .eq('business_id', business.id);
        } else {
          AppLogger.debug('CurrentBusinessService', 'Business ${business.id} onboarding is already complete. Preserving status=complete.');
        }
      } catch (oe) {
        AppLogger.debug('CurrentBusinessService', 'Notice syncing onboarding_session: $oe');
      }

      setCurrentBusiness(business);
      return business;
    } on PostgrestException catch (pe) {
      AppLogger.warn('CurrentBusinessService', 'Business save failed\n'
        'operation: update_business\n'
        'business_id: ${_currentBusinessId ?? existingBusinessId ?? "unknown"}\n'
        'postgres_code: ${pe.code ?? "UNKNOWN"}\n'
        'message: ${pe.message}\n'
        'details: ${pe.details ?? "none"}\n'
        'hint: ${pe.hint ?? "none"}');
      rethrow;
    } catch (e, st) {
      AppLogger.warn('CurrentBusinessService', 'Business save failed\n'
        'operation: update_business\n'
        'business_id: ${_currentBusinessId ?? existingBusinessId ?? "unknown"}\n'
        'message: $e\n'
        'stackTrace: $st');
      rethrow;
    } finally {
      _isCreatingBusiness = false;
    }
  }

  @visibleForTesting
  static Future<List<AccessibleBusiness>> Function()?
      accessibleBusinessesOverride;

  /// Fetches all distinct businesses accessible by the current authenticated user
  /// via active memberships in `public.memberships` and ownership in `public.businesses`.
  ///
  /// Distinguishes loading, failure, and genuine single/multiple business results.
  Future<List<AccessibleBusiness>> getAccessibleBusinesses({
    bool forceRefresh = false,
  }) async {
    if (accessibleBusinessesOverride != null) {
      return await accessibleBusinessesOverride!();
    }

    final sb = _resolvedClient;
    if (sb == null) {
      return [];
    }

    final user = sb.auth.currentUser;
    if (user == null) {
      return [];
    }
    final currentUserId = user.id;

    // 1. Fetch active memberships for this user
    final memberRows = await sb
        .from('memberships')
        .select('business_id, businesses(*)')
        .eq('user_id', currentUserId)
        .eq('status', 'active')
        .limit(100);

    // 2. Fetch businesses owned by this user
    final ownedRows = await sb
        .from('businesses')
        .select()
        .eq('owner_user_id', currentUserId)
        .order('created_at', ascending: false)
        .limit(100);

    // Merge and deduplicate by business ID
    final Map<String, Business> businessesById = {};
    final Map<String, String?> rolesById = {};

    for (final row in (memberRows as List)) {
      final bizData = row['businesses'];
      Business? b;
      if (bizData is Map) {
        b = Business.fromJson(Map<String, dynamic>.from(bizData));
      } else {
        final bId = row['business_id'] as String?;
        if (bId != null && isValidUuid(bId)) {
          final bRow = await sb
              .from('businesses')
              .select()
              .eq('id', bId)
              .maybeSingle();
          if (bRow != null) {
            b = Business.fromJson(Map<String, dynamic>.from(bRow));
          }
        }
      }
      if (b != null) {
        businessesById[b.id] = b;
        if (b.ownerUserId == currentUserId) {
          rolesById[b.id] = 'Owner';
        }
      }
    }

    for (final row in (ownedRows as List)) {
      final b = Business.fromJson(Map<String, dynamic>.from(row as Map));
      businessesById[b.id] = b;
      rolesById[b.id] = 'Owner';
    }

    // Absolutely NO fallback to _currentBusiness if discovery is empty
    if (businessesById.isEmpty) {
      return [];
    }

    // Authoritative role lookup for non-owner members from team_members
    final nonOwnerBizIds = businessesById.entries
        .where(
          (e) =>
              e.value.ownerUserId != currentUserId &&
              rolesById[e.key] == null,
        )
        .map((e) => e.key)
        .where((id) => isValidUuid(id))
        .toList();

    if (nonOwnerBizIds.isNotEmpty) {
      try {
        final tmRows = await sb
            .from('team_members')
            .select('business_id, status, roles(name)')
            .eq('user_id', currentUserId)
            .inFilter('business_id', nonOwnerBizIds)
            .limit(100);

        for (final tm in (tmRows as List)) {
          final bId = tm['business_id'] as String?;
          final status = tm['status'] as String?;
          final rData = tm['roles'];
          if (bId != null && (status == null || status == 'active')) {
            if (rData is Map && rData['name'] is String) {
              final rName = (rData['name'] as String).trim();
              if (rName.isNotEmpty) {
                rolesById[bId] = rName;
              }
            }
          }
        }
      } catch (e) {
        AppLogger.warn('CurrentBusinessService', 'Warning fetching team member roles: $e');
      }
    }

    // Evaluate onboarding completion using canonical onboarding completion rules
    final bizIds = businessesById.keys.where((id) => isValidUuid(id)).toList();
    final onboardingStates = <String, BusinessOnboardingState>{};
    final evaluator = OnboardingCompletionEvaluator(client: sb);

    for (final bizId in bizIds) {
      try {
        final eval = await evaluator.evaluateBusiness(bizId);
        if (eval.canEnterDashboard) {
          onboardingStates[bizId] = BusinessOnboardingState.complete;
        } else {
          onboardingStates[bizId] = BusinessOnboardingState.incomplete;
        }
      } catch (e) {
        AppLogger.warn('CurrentBusinessService', 'Warning evaluating onboarding for $bizId: $e');
        onboardingStates[bizId] = BusinessOnboardingState.unknown;
      }
    }

    final result = <AccessibleBusiness>[];
    for (final entry in businessesById.entries) {
      final biz = entry.value;
      final role = rolesById[biz.id]; // Null if non-owner and no authoritative role
      final state = onboardingStates[biz.id] ?? BusinessOnboardingState.unknown;
      final locText = biz.locationRange.isNotEmpty
          ? '${biz.locationRange} location(s)'
          : '1 location';

      result.add(
        AccessibleBusiness(
          business: biz,
          role: role,
          onboardingState: state,
          locationCountText: locText,
        ),
      );
    }

    // Sort: active first, then completed, then alphabetically by name
    final currentBizId = _currentBusinessId ?? _currentBusiness?.id;
    result.sort((a, b) {
      if (a.id == currentBizId) return -1;
      if (b.id == currentBizId) return 1;
      if (a.isOnboardingComplete && !b.isOnboardingComplete) return -1;
      if (!a.isOnboardingComplete && b.isOnboardingComplete) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });

    return result;
  }

  @visibleForTesting
  void resetForTesting() {
    clear();
    accessibleBusinessesOverride = null;
  }
}

enum BusinessOnboardingState {
  complete,
  incomplete,
  unknown,
}

enum AccessibleBusinessesState {
  initial,
  loading,
  success,
  failure,
}

class AccessibleBusiness {
  final Business business;
  final String? role;
  final BusinessOnboardingState onboardingState;
  final String locationCountText;

  const AccessibleBusiness({
    required this.business,
    this.role,
    required this.onboardingState,
    required this.locationCountText,
  });

  String get id => business.id;
  String get name => business.legalName.isNotEmpty
      ? business.legalName
      : 'ThreadStock Workspace';

  bool get isOnboardingComplete =>
      onboardingState == BusinessOnboardingState.complete;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AccessibleBusiness &&
          runtimeType == other.runtimeType &&
          id == other.id;

  @override
  int get hashCode => id.hashCode;
}
