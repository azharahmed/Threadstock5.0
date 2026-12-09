import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/models/onboarding_progress.dart';
import '../domain/onboarding_completion_evaluator.dart';
import '../../../core/auth/auth_service.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/config/app_preferences_service.dart';
import '../../../core/config/app_runtime_storage.dart';
import '../../../core/services/json_response_helper.dart';
import '../../business/domain/models/business.dart';
import '../../inventory/data/location_repository.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class OnboardingRepository {
  final SupabaseClient? client;
  final DateTime Function()? now;

  OnboardingRepository({this.client, this.now}) {
    // Start with a blank, safe state. Do NOT load stale disk cache here.
    // The authoritative state is always fetched from Supabase via
    // loadProgressForBusiness(). The disk cache is only a hint — and only
    // valid when its businessId matches the currently active business.
    _progress = const OnboardingProgress();
  }

  static final OnboardingRepository instance = OnboardingRepository();

  /// Optional override for testing timestamp generation across repository instances.
  @visibleForTesting
  static DateTime Function()? nowOverrideForTesting;

  DateTime _nowUtc() {
    final fn = now ?? nowOverrideForTesting ?? DateTime.now;
    return fn().toUtc();
  }

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  late OnboardingProgress _progress;

  OnboardingProgress get currentProgress => _progress;

  static File? _resolveCacheFile([String? businessId]) {
    final bizId =
        businessId ??
        CurrentBusinessService.instance.currentBusinessId ??
        AppPreferencesService.instance.currentBusinessId;
    if (bizId != null && bizId.isNotEmpty) {
      final safeBizId = AppRuntimeStorage.sanitizeFilenameSegment(bizId);
      return AppRuntimeStorage.resolveFile(
        'onboarding_progress_$safeBizId.json',
      );
    }
    return AppRuntimeStorage.resolveFile('onboarding_progress.json');
  }

  @visibleForTesting
  static File? resolveCacheFileForTesting([String? businessId]) =>
      _resolveCacheFile(businessId);

  /// Loads progress from disk cache ONLY if it belongs to the currently
  /// active business (matched by businessId). If the cached businessId
  /// does not match the persisted current business, the cache is discarded
  /// to prevent cross-business state contamination.
  ///
  /// This is a fast synchronous path used as a warm-up hint. The authoritative
  /// state must always be confirmed via [loadProgressForBusiness].
  OnboardingProgress loadProgressSync() {
    try {
      final targetBizId =
          CurrentBusinessService.instance.currentBusinessId ??
          AppPreferencesService.instance.currentBusinessId;

      final file = _resolveCacheFile(targetBizId);
      if (file == null || !file.existsSync()) {
        // Fallback: check legacy un-scoped cache only if its businessId matches targetBizId
        final legacyFile = AppRuntimeStorage.resolveFile(
          'onboarding_progress.json',
        );
        if (legacyFile != null && legacyFile.existsSync()) {
          final content = legacyFile.readAsStringSync();
          final json =
              JsonResponseHelper.decodeOptionalJsonResponse<
                Map<String, dynamic>
              >(content, source: 'OnboardingRepository.loadLegacyCache');
          if (json != null) {
            final cached = OnboardingProgress.fromJson(json);
            if (targetBizId == null ||
                targetBizId.isEmpty ||
                cached.businessId == targetBizId) {
              _progress = cached;
              return _progress;
            }
          }
        }
        _progress = const OnboardingProgress();
        return _progress;
      }

      final content = file.readAsStringSync();
      final json =
          JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
            content,
            source: 'OnboardingRepository.loadDiskCache (${file.path})',
          );
      if (json == null) {
        _progress = const OnboardingProgress();
        return _progress;
      }
      final cached = OnboardingProgress.fromJson(json);

      // If the cache does not belong to the currently active business,
      // discard it entirely. This prevents Business B's incomplete
      // onboarding from contaminating Business A's (completed) state.
      if (targetBizId != null &&
          targetBizId.isNotEmpty &&
          cached.businessId != null &&
          cached.businessId!.isNotEmpty &&
          cached.businessId != targetBizId) {
        AppLogger.debug(
          'OnboardingRepository',
          'Disk cache businessId=${cached.businessId} '
          'does not match active business=$targetBizId. Discarding stale cache.',
        );
        _progress = const OnboardingProgress();
        return _progress;
      }

      _progress = cached;
      return _progress;
    } catch (e) {
      AppLogger.warn(
        'OnboardingRepository',
        'Error loading onboarding progress cache: $e',
      );
      _progress = const OnboardingProgress();
      return _progress;
    }
  }

  /// Sets a pending business name captured during signup to prefill
  /// into Step 1 of onboarding without creating an early business record.
  void setPendingBusinessName(String name) {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) {
      _progress = _progress.copyWith(businessName: trimmed);
    }
  }

  /// Clears in-memory progress and disk cache on sign out or account switch.
  void clearCache() {
    _progress = const OnboardingProgress();
    try {
      final file = _resolveCacheFile();
      if (file != null && file.existsSync()) {
        file.deleteSync();
      }
      final legacy = AppRuntimeStorage.resolveFile('onboarding_progress.json');
      if (legacy != null && legacy.existsSync()) {
        legacy.deleteSync();
      }
    } catch (e) {
      AppLogger.warn(
        'OnboardingRepository',
        'Error clearing onboarding cache: $e',
      );
    }
  }

  /// Clears the cache for the specified business. Used when switching
  /// businesses to ensure the old business's progress does not leak into
  /// the newly selected business's context.
  void clearCacheForBusiness(String businessId) {
    if (_progress.businessId == businessId) {
      _progress = const OnboardingProgress();
    }
    try {
      final file = _resolveCacheFile(businessId);
      if (file != null && file.existsSync()) {
        file.deleteSync();
      }
      final legacy = AppRuntimeStorage.resolveFile('onboarding_progress.json');
      if (legacy != null && legacy.existsSync()) {
        try {
          final content = legacy.readAsStringSync();
          final json =
              JsonResponseHelper.decodeOptionalJsonResponse<
                Map<String, dynamic>
              >(content, source: 'OnboardingRepository.clearCache.legacy');
          if (json != null && json['businessId'] == businessId) {
            legacy.deleteSync();
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed(
            'OnboardingRepository',
            'Handled exception in OnboardingProgress',
            error,
            stackTrace,
          );
        }
      }
    } catch (e) {
      AppLogger.warn(
        'OnboardingRepository',
        'Error clearing cache for business $businessId: $e',
      );
    }
  }

  /// Authoritative server evaluation of the 6 onboarding milestones for a business.
  Future<OnboardingEvaluation> evaluateOnboardingState(
    String businessId,
  ) async {
    return OnboardingCompletionEvaluator(
      client: _resolvedClient,
    ).evaluateOnboardingState(businessId);
  }

  static final Map<String, Future<OnboardingProgress>> _inFlightLoads = {};

  @visibleForTesting
  static Future<OnboardingProgress> Function(String businessId)?
  loadProgressForBusinessOverride;

  /// Loads onboarding progress for an explicitly resolved business.
  ///
  /// This is the AUTHORITATIVE read-only path. It queries Supabase and the
  /// result overwrites locally-cached state without performing side-effect writes.
  Future<OnboardingProgress> loadProgressForBusiness(String businessId) {
    if (loadProgressForBusinessOverride != null) {
      return loadProgressForBusinessOverride!(businessId);
    }

    if (_inFlightLoads.containsKey(businessId)) {
      AppLogger.debug(
        'OnboardingRepository',
        'Reusing in-flight progress load for $businessId',
      );
      return _inFlightLoads[businessId]!;
    }

    final future = _loadProgressForBusinessInternal(businessId).whenComplete(
      () {
        _inFlightLoads.remove(businessId);
      },
    );
    _inFlightLoads[businessId] = future;
    return future;
  }

  /// Confirms setup for a newly accepted workspace before selecting it.
  Future<OnboardingProgress> loadAcceptedWorkspace(String businessId) =>
      _loadProgressForBusinessInternal(businessId, requireFresh: true);

  Future<OnboardingProgress> _loadProgressForBusinessInternal(
    String businessId, {
    bool requireFresh = false,
  }) async {
    // Eagerly reset in-memory progress to blank for this business before
    // any async work. This prevents the caller from reading stale progress
    // from a different business if they access currentProgress before this
    // method completes.
    if (!requireFresh && _progress.businessId != businessId) {
      _progress = const OnboardingProgress();
    }

    final supabase = _resolvedClient;
    if (supabase == null) {
      if (requireFresh) throw StateError('Workspace service unavailable');
      if (_progress.businessId == businessId) return _progress;
      _progress = _progress.copyWith(businessId: businessId);
      _saveToDiskCache(_progress);
      return _progress;
    }

    try {
      final user = supabase.auth.currentUser;
      if (user == null) {
        if (requireFresh) throw StateError('Workspace session unavailable');
        return _progress;
      }
      final generation = AuthService.authGeneration;
      final context = CurrentBusinessService.instance;
      final startingBusiness = context.currentBusinessId;

      // 1. Fetch business metadata
      final bizRow = await supabase
          .from('businesses')
          .select()
          .eq('id', businessId)
          .maybeSingle();

      Business? business;
      if (bizRow != null) {
        business = Business.fromJson(Map<String, dynamic>.from(bizRow));
        if (!requireFresh) context.setCurrentBusiness(business);
      } else if (!requireFresh) {
        context.setCurrentBusinessId(businessId);
      }
      if (requireFresh && business?.id != businessId) {
        throw StateError('Workspace could not be verified');
      }

      // 2. Authoritative evaluation of all 6 milestones (READ-ONLY)
      final evaluation = requireFresh
          ? await OnboardingCompletionEvaluator(
              client: supabase,
            ).evaluateBusiness(businessId, requireFresh: true)
          : await evaluateOnboardingState(businessId);

      // Several members can have setup records. Prefer the latest completed session.
      final sessionRow = await supabase
          .from('onboarding_sessions')
          .select()
          .eq('business_id', businessId)
          .order('completed_at', ascending: false, nullsFirst: false)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();

      final sessionStatus = sessionRow?['status'] as String?;
      final completedAt = sessionRow?['completed_at'];
      final bool isDatabaseCompleted =
          sessionStatus == 'complete' && completedAt != null;
      final inventoryMethod = sessionRow?['inventory_start_method'] as String?;
      final teamStatus = sessionRow?['team_setup_status'] as String?;

      final bool isOverallComplete =
          evaluation.canEnterDashboard ||
          (isDatabaseCompleted &&
              evaluation.isBusinessSaved &&
              evaluation.isLocationSaved &&
              evaluation.isCommerceSaved);

      final previous = requireFresh ? const OnboardingProgress() : _progress;
      final next = previous.copyWith(
        businessId: businessId,
        businessName: business?.legalName ?? previous.businessName,
        businessType: business?.businessType ?? previous.businessType,
        countryCode: business?.countryCode ?? previous.countryCode,
        currencyCode: business?.currencyCode ?? previous.currencyCode,
        locationRange: business?.locationRange ?? previous.locationRange,
        isBusinessCompleted: evaluation.isBusinessSaved,
        isLocationCompleted: evaluation.isLocationSaved,
        isCommerceCompleted: evaluation.isCommerceSaved,
        isInventoryCompleted: isOverallComplete
            ? true
            : evaluation.isInventoryResolved,
        isTeamCompleted: isOverallComplete ? true : evaluation.isTeamResolved,
        isOnboardingCompleted: isOverallComplete,
        teamSetupStatus: isOverallComplete
            ? (teamStatus ?? 'completed')
            : (teamStatus ?? previous.teamSetupStatus),
        inventoryStartMethod: inventoryMethod ?? previous.inventoryStartMethod,
      );
      if (requireFresh) {
        if (generation != AuthService.authGeneration ||
            supabase.auth.currentUser?.id != user.id ||
            context.currentBusinessId != startingBusiness) {
          throw StateError('Workspace context changed');
        }
        if (!isOverallComplete) return next;
        context.setCurrentBusiness(business!);
      }
      _progress = next;
      _saveToDiskCache(_progress);
    } catch (e) {
      if (requireFresh) rethrow;
      AppLogger.warn(
        'OnboardingRepository',
        'Error loading progress for business $businessId: $e',
      );
    }

    return _progress;
  }

  Future<OnboardingProgress> loadProgress() async {
    // Warm up from disk cache only if it matches the active business.
    loadProgressSync();

    final supabase = _resolvedClient;
    if (supabase == null) return _progress;

    try {
      final user = supabase.auth.currentUser;
      if (user == null) return _progress;

      final resolvedBizId = await CurrentBusinessService.instance
          .resolveCurrentBusinessId();
      if (resolvedBizId != null && resolvedBizId.isNotEmpty) {
        return await loadProgressForBusiness(resolvedBizId);
      } else {
        // True new user with 0 businesses.
        _progress = const OnboardingProgress();
        _saveToDiskCache(_progress);
        return _progress;
      }
    } catch (e) {
      AppLogger.warn(
        'OnboardingRepository',
        'Error fetching onboarding session from Supabase: $e',
      );
    }

    return _progress;
  }

  void _saveToDiskCache(OnboardingProgress progress) {
    try {
      final file = _resolveCacheFile(progress.businessId);
      if (file == null) return;
      file.writeAsStringSync(jsonEncode(progress.toJson()), flush: true);
    } catch (e) {
      AppLogger.warn(
        'OnboardingRepository',
        'Error saving onboarding progress cache: $e',
      );
    }
  }

  Future<void> saveProgress(OnboardingProgress progress) async {
    _progress = progress;
    _saveToDiskCache(progress);

    final supabase = _resolvedClient;
    if (supabase == null) return;

    try {
      final user = supabase.auth.currentUser;
      if (user == null) return;

      final bizId =
          progress.businessId ??
          CurrentBusinessService.instance.currentBusinessId;

      if (bizId != null && bizId.isNotEmpty) {
        int currentStep = 2;
        if (progress.isOnboardingCompleted) {
          currentStep = 6;
        } else if (progress.isTeamCompleted) {
          currentStep = 6;
        } else if (progress.isInventoryCompleted) {
          currentStep = 6; // Inventory done -> Team step active
        } else if (progress.isCommerceCompleted) {
          currentStep = 5;
        } else if (progress.isLocationCompleted) {
          currentStep = 4;
        } else if (progress.isBusinessCompleted) {
          currentStep = 3;
        } else {
          currentStep = 2;
        }

        final status = progress.isOnboardingCompleted
            ? 'complete'
            : 'in_progress';

        final payload = <String, dynamic>{
          'business_id': bizId,
          'user_id': user.id,
          'current_step': currentStep,
          'status': status,
          if (progress.isOnboardingCompleted)
            'completed_at': _nowUtc().toIso8601String(),
          if (!progress.isOnboardingCompleted) 'completed_at': null,
          if (progress.inventoryStartMethod != null)
            'inventory_start_method': progress.inventoryStartMethod,
          if (progress.teamSetupStatus != null)
            'team_setup_status': progress.teamSetupStatus,
          if (progress.teamSetupStatus == 'completed' ||
              progress.teamSetupStatus == 'skipped')
            'team_setup_completed_at': _nowUtc().toIso8601String(),
        };

        try {
          await supabase
              .from('onboarding_sessions')
              .upsert(payload, onConflict: 'business_id,user_id');
        } on PostgrestException catch (pe) {
          // If migration 025 is not yet deployed, fallback gracefully without team_setup columns
          if (pe.message.contains('team_setup_status') ||
              pe.message.contains('column') ||
              pe.code == '42703') {
            payload.remove('team_setup_status');
            payload.remove('team_setup_completed_at');
            await supabase
                .from('onboarding_sessions')
                .upsert(payload, onConflict: 'business_id,user_id');
          } else {
            rethrow;
          }
        }
      }
    } on PostgrestException catch (pe) {
      AppLogger.warn(
        'OnboardingRepository',
        'Onboarding session update failed\n'
        'operation: update_onboarding_session\n'
        'postgres_code: ${pe.code ?? "UNKNOWN"}\n'
        'message: ${pe.message}\n'
        'details: ${pe.details ?? "none"}\n'
        'hint: ${pe.hint ?? "none"}',
      );
      rethrow;
    } catch (e) {
      AppLogger.warn(
        'OnboardingRepository',
        'Error syncing onboarding session to Supabase: $e',
      );
      rethrow;
    }
  }

  Future<OnboardingProgress> markStepComplete(
    int step, {
    Map<String, dynamic>? data,
  }) async {
    final supabase = _resolvedClient;
    OnboardingProgress updated = _progress;

    switch (step) {
      case 1:
        final name =
            (data?['businessName'] as String?)?.trim() ??
            updated.businessName?.trim() ??
            '';
        final type =
            (data?['businessType'] as String?)?.trim() ??
            updated.businessType?.trim() ??
            '';
        final country =
            (data?['countryCode'] as String?)?.trim() ??
            updated.countryCode?.trim() ??
            '';
        final currency =
            (data?['currencyCode'] as String?)?.trim() ??
            updated.currencyCode?.trim() ??
            '';
        final locRange = CurrentBusinessService.normalizeLocationRange(
          (data?['locationRange'] as String?)?.trim() ??
              updated.locationRange?.trim() ??
              '1',
        );

        final currentBizId =
            CurrentBusinessService.instance.currentBusinessId ??
            CurrentBusinessService.instance.currentBusiness?.id;
        final targetBizId = currentBizId ?? updated.businessId;

        String? createdBizId = targetBizId;
        if (name.isNotEmpty &&
            type.isNotEmpty &&
            country.isNotEmpty &&
            currency.isNotEmpty) {
          try {
            final business = await CurrentBusinessService.instance
                .createOrUpdateBusinessForOwner(
                  legalName: name,
                  businessType: type,
                  countryCode: country,
                  currencyCode: currency,
                  locationRange: locRange,
                  existingBusinessId: targetBizId,
                );
            createdBizId = business.id;
          } catch (e) {
            AppLogger.warn(
              'OnboardingRepository',
              'Error persisting Step 1 business: $e',
            );
            rethrow;
          }
        }

        updated = updated.copyWith(
          isBusinessCompleted: true,
          businessId: createdBizId ?? updated.businessId,
          businessName: name,
          businessType: type,
          countryCode: country,
          currencyCode: currency,
          locationRange: locRange,
        );
        break;
      case 2:
        if (!updated.isBusinessCompleted) {
          AppLogger.warn(
            'OnboardingRepository',
            'Cannot mark Step 2 complete: Step 1 is incomplete.',
          );
          return _progress;
        }
        final locs = data?['configuredLocations'] as List<dynamic>?;
        updated = updated.copyWith(
          isLocationCompleted: true,
          configuredLocations: locs != null
              ? locs.map((e) => Map<String, dynamic>.from(e as Map)).toList()
              : updated.configuredLocations,
        );
        break;
      case 3:
        if (!updated.isLocationCompleted) {
          AppLogger.warn(
            'OnboardingRepository',
            'Cannot mark Step 3 complete: Step 2 is incomplete.',
          );
          return _progress;
        }
        final channels = data?['selectedSalesChannels'] as Iterable?;
        final paymentTerms =
            (data?['paymentTerms'] as String?)?.trim() ??
            updated.paymentTerms ??
            'Net 30';
        final taxSystem =
            (data?['taxSystem'] as String?)?.trim() ?? 'GST — India';

        final currentBizId =
            CurrentBusinessService.instance.currentBusinessId ??
            CurrentBusinessService.instance.currentBusiness?.id;
        final targetBizId = currentBizId ?? updated.businessId;

        if (supabase != null && targetBizId != null) {
          try {
            final channelStrings =
                channels?.map((c) {
                  if (c == 0) return 'In-Store Retail';
                  if (c == 1) return 'Wholesale';
                  if (c == 2) return 'Online Store';
                  if (c == 3) return 'Social Commerce';
                  return c.toString();
                }).toList() ??
                ['In-Store Retail'];

            String normalizedTaxSystem = 'Country tax system';
            if (taxSystem.isNotEmpty) {
              final lower = taxSystem.toLowerCase();
              if (lower.contains('gst') || lower.contains('india')) {
                normalizedTaxSystem = 'GST — India';
              } else if (lower.contains('vat')) {
                normalizedTaxSystem = 'VAT';
              } else if (lower.contains('sales tax')) {
                normalizedTaxSystem = 'Sales Tax';
              }
            }

            await supabase.from('business_commerce_profiles').upsert({
              'business_id': targetBizId,
              'sales_channels': channelStrings.isNotEmpty
                  ? channelStrings
                  : ['In-Store Retail'],
              'preferred_payment_terms': paymentTerms.isNotEmpty
                  ? paymentTerms
                  : 'Net 30',
              'tax_system': normalizedTaxSystem,
            }, onConflict: 'business_id');
          } catch (e) {
            AppLogger.warn(
              'OnboardingRepository',
              'Error persisting commerce profile: $e',
            );
            rethrow;
          }
        }

        updated = updated.copyWith(
          isCommerceCompleted: true,
          selectedSalesChannels: channels != null
              ? channels
                    .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
                    .toSet()
              : updated.selectedSalesChannels,
          paymentTerms: paymentTerms,
        );
        break;
      case 4:
        if (!updated.isCommerceCompleted) {
          AppLogger.warn(
            'OnboardingRepository',
            'Cannot mark Step 4 complete: Step 3 is incomplete.',
          );
          return _progress;
        }
        final status = data?['inventorySetupStatus'] as String? ?? 'completed';
        final isCompleted = status == 'completed' || status == 'skipped';
        final method = data != null && data.containsKey('inventoryStartMethod')
            ? data['inventoryStartMethod'] as String?
            : updated.inventoryStartMethod;
        updated = updated.copyWith(
          isInventoryCompleted: isCompleted,
          inventoryStartMethod: method,
          inventorySetupStatus: status,
        );
        break;
      case 5:
        if (!updated.isInventoryCompleted) {
          AppLogger.warn(
            'OnboardingRepository',
            'Cannot mark Step 5 complete: Step 4 is incomplete.',
          );
          return _progress;
        }
        final invites = data?['savedTeamInvites'] as List<dynamic>?;
        final teamStatus = data?['teamSetupStatus'] as String? ?? 'completed';
        final isCompleted =
            teamStatus == 'completed' || teamStatus == 'skipped';
        updated = updated.copyWith(
          isTeamCompleted: isCompleted,
          teamSetupStatus: teamStatus,
          savedTeamInvites: invites != null
              ? invites.map((e) => Map<String, dynamic>.from(e as Map)).toList()
              : updated.savedTeamInvites,
        );
        break;
      case 6:
        final teamStatus =
            data?['teamSetupStatus'] as String? ??
            updated.teamSetupStatus ??
            'completed';
        updated = updated.copyWith(
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          isTeamCompleted: true,
          teamSetupStatus: teamStatus,
          isOnboardingCompleted: true,
          inventoryStartMethod:
              data?['inventoryStartMethod'] as String? ??
              updated.inventoryStartMethod,
        );
        break;
    }

    await saveProgress(updated);

    final resolvedBizId =
        updated.businessId ??
        CurrentBusinessService.instance.currentBusinessId ??
        CurrentBusinessService.instance.currentBusiness?.id;
    if (resolvedBizId != null &&
        resolvedBizId.isNotEmpty &&
        _resolvedClient != null) {
      try {
        final freshProgress = await loadProgressForBusiness(resolvedBizId);
        return freshProgress;
      } catch (e) {
        AppLogger.warn(
          'OnboardingRepository',
          'Error refreshing progress for business $resolvedBizId: $e',
        );
      }
    }

    return updated;
  }

  Future<OnboardingProgress> invalidateFrom(int step) async {
    // If onboarding is already completed, never invalidate or reset!
    if (_progress.isOnboardingCompleted) {
      AppLogger.debug(
        'OnboardingRepository',
        'Refusing to invalidate steps: onboarding is already COMPLETE.',
      );
      return _progress;
    }

    OnboardingProgress updated = _progress;

    if (step <= 1) {
      updated = updated.copyWith(
        isBusinessCompleted: false,
        isLocationCompleted: false,
        isCommerceCompleted: false,
        isInventoryCompleted: false,
        isTeamCompleted: false,
        isOnboardingCompleted: false,
      );
    } else if (step <= 2) {
      updated = updated.copyWith(
        isLocationCompleted: false,
        isCommerceCompleted: false,
        isInventoryCompleted: false,
        isTeamCompleted: false,
        isOnboardingCompleted: false,
      );
    } else if (step <= 3) {
      updated = updated.copyWith(
        isCommerceCompleted: false,
        isInventoryCompleted: false,
        isTeamCompleted: false,
        isOnboardingCompleted: false,
      );
    } else if (step <= 4) {
      updated = updated.copyWith(
        isInventoryCompleted: false,
        inventorySetupStatus: 'not_started',
        isTeamCompleted: false,
        isOnboardingCompleted: false,
      );
    } else if (step <= 5) {
      updated = updated.copyWith(
        isTeamCompleted: false,
        isOnboardingCompleted: false,
      );
    } else if (step <= 6) {
      updated = updated.copyWith(isOnboardingCompleted: false);
    }

    await saveProgress(updated);
    return updated;
  }

  /// Checks whether onboarding for the given business is complete.
  /// Checks in-memory progress first, then verifies disk cache.
  /// Location and Commerce are MANDATORY.
  bool isBusinessComplete(String businessId) {
    if (businessId.isEmpty) return false;
    if (_progress.businessId == businessId &&
        _progress.isOnboardingCompleted &&
        _progress.isLocationCompleted &&
        _progress.isCommerceCompleted) {
      return true;
    }
    try {
      final file = _resolveCacheFile(businessId);
      if (file != null && file.existsSync()) {
        final content = file.readAsStringSync();
        final json =
            JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
              content,
              source: 'OnboardingRepository.isCompletedLocally',
            );
        if (json != null &&
            json['businessId'] == businessId &&
            json['isOnboardingCompleted'] == true &&
            json['isLocationCompleted'] == true &&
            json['isCommerceCompleted'] == true) {
          return true;
        }
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'OnboardingRepository',
        'Handled exception in isBusinessComplete',
        error,
        stackTrace,
      );
    }
    return false;
  }

  /// Authoritative skip & go to dashboard method (Requirement 5).
  /// Location is MANDATORY: skip cannot bypass mandatory steps.
  Future<OnboardingProgress> skipToDashboard({
    String? businessId,
    String? inventoryStartMethod,
  }) async {
    final targetBizId =
        businessId ??
        CurrentBusinessService.instance.currentBusinessId ??
        _progress.businessId;

    // Verify location is saved before allowing skip!
    int locCount = 0;
    final supabase = _resolvedClient;
    if (supabase != null && targetBizId != null && targetBizId.isNotEmpty) {
      try {
        final locRows = await supabase
            .from('locations')
            .select('id')
            .eq('business_id', targetBizId)
            .eq('status', 'active')
            .limit(100);
        locCount = (locRows as List).length;
      } catch (error, stackTrace) {
        AppLogger.swallowed(
          'OnboardingRepository',
          'Handled exception in skipToDashboard',
          error,
          stackTrace,
        );
      }
    }
    if (locCount == 0 && targetBizId != null) {
      final locs = await LocationRepository(
        client: supabase,
      ).getLocations(businessId: targetBizId);
      locCount = locs.length;
    }
    if (locCount == 0 && _progress.isLocationCompleted) {
      locCount = 1;
    }
    if (locCount == 0) {
      throw StateError(
        'Cannot skip to dashboard: at least one location must be configured.',
      );
    }

    final updated = _progress.copyWith(
      isBusinessCompleted: true,
      isLocationCompleted: true,
      isCommerceCompleted: true,
      isInventoryCompleted: true,
      isTeamCompleted: true,
      isOnboardingCompleted: true,
      inventorySetupStatus: 'skipped',
      inventoryStartMethod:
          inventoryStartMethod ?? _progress.inventoryStartMethod,
      businessId: targetBizId,
    );
    _progress = updated;
    _saveToDiskCache(updated);

    if (supabase != null && targetBizId != null && targetBizId.isNotEmpty) {
      final user = supabase.auth.currentUser;
      if (user != null) {
        await supabase.from('onboarding_sessions').upsert({
          'business_id': targetBizId,
          'user_id': user.id,
          'current_step': 6,
          'status': 'complete',
          'completed_at': _nowUtc().toIso8601String(),
          if (updated.inventoryStartMethod != null)
            'inventory_start_method': updated.inventoryStartMethod,
        }, onConflict: 'business_id,user_id');
      }
    }

    return updated;
  }

  Future<void> reset() async {
    _progress = const OnboardingProgress();
    _saveToDiskCache(_progress);
  }
}
