import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/auth/authorization_service.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/services/json_response_helper.dart';
import '../../onboarding/data/onboarding_repository.dart';
import '../domain/models/product_attribute_definition.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class ProductAttributeRepository {
  final SupabaseClient? client;
  ProductAttributeRepository({this.client});

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // In-memory local fallback store by businessId
  static final Map<String, List<ProductAttributeDefinition>>
  _localFallbackAttributesByBusiness = {};

  // Persistent disk cache file
  static File? _resolveCacheFile() {
    try {
      final configDir = Directory('config');
      if (!configDir.existsSync()) {
        configDir.createSync(recursive: true);
      }
      return File('config/attributes_cache.json');
    } catch (_) {
      return null;
    }
  }

  static void _saveToDiskCache(
    String businessId,
    List<ProductAttributeDefinition> attributes,
  ) {
    try {
      final file = _resolveCacheFile();
      if (file == null) return;

      Map<String, dynamic> data = {};
      if (file.existsSync()) {
        try {
          final content = file.readAsStringSync();
          final parsed =
              JsonResponseHelper.decodeOptionalJsonResponse<
                Map<String, dynamic>
              >(content, source: 'ProductAttributeRepository.saveToDiskCache');
          if (parsed != null) {
            data = parsed;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('ProductAttributeRepository', 'Handled exception in _saveToDiskCache', error, stackTrace);
        }
      }

      data[businessId] = attributes.map((a) => a.toJson()).toList();
      file.writeAsStringSync(jsonEncode(data), flush: true);
    } catch (e) {
      AppLogger.warn('ProductAttributeRepository', 'Error saving attributes cache: $e');
    }
  }

  static List<ProductAttributeDefinition>? _loadFromDiskCache(
    String businessId,
  ) {
    try {
      final file = _resolveCacheFile();
      if (file == null || !file.existsSync()) return null;

      final content = file.readAsStringSync();
      final data =
          JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
            content,
            source: 'ProductAttributeRepository.loadFromDiskCache',
          );
      if (data == null) return null;

      final listJson = data[businessId] as List<dynamic>?;
      if (listJson == null) return null;

      return listJson
          .map(
            (row) => ProductAttributeDefinition.fromJson(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
    } catch (e) {
      AppLogger.warn('ProductAttributeRepository', 'Error loading attributes cache: $e');
      return null;
    }
  }

  /// Resolves the active business ID for the current authenticated user.
  Future<String?> resolveCurrentBusinessId() async {
    final centralId = CurrentBusinessService.instance.currentBusinessId;
    if (centralId != null &&
        centralId.isNotEmpty &&
        !centralId.startsWith('biz_')) {
      return centralId;
    }

    final progressId = OnboardingRepository.instance.currentProgress.businessId;
    if (progressId != null &&
        progressId.isNotEmpty &&
        !progressId.startsWith('biz_')) {
      CurrentBusinessService.instance.setCurrentBusinessId(progressId);
      return progressId;
    }

    final resolved = await CurrentBusinessService.instance
        .resolveCurrentBusinessId();
    if (resolved != null && resolved.isNotEmpty) {
      return resolved;
    }

    final sb = _resolvedClient;
    if (sb == null) {
      return centralId ?? progressId ?? 'default_business';
    }

    return null;
  }

  /// Fetches all custom attributes for the specified business. Starts empty (no fake hardcoded items).
  Future<List<ProductAttributeDefinition>> getAttributes({
    String? businessId,
  }) async {
    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null || resolvedBusinessId.isEmpty) {
      return const [];
    }

    final sb = _resolvedClient;

    if (!_localFallbackAttributesByBusiness.containsKey(resolvedBusinessId)) {
      final diskList = _loadFromDiskCache(resolvedBusinessId);
      if (diskList != null) {
        _localFallbackAttributesByBusiness[resolvedBusinessId] = diskList;
      }
    }

    if (sb == null || resolvedBusinessId == 'default_business') {
      return List<ProductAttributeDefinition>.from(
        _localFallbackAttributesByBusiness[resolvedBusinessId] ?? const [],
      );
    }

    try {
      final response = await sb
          .from('product_attribute_definitions')
          .select()
          .eq('business_id', resolvedBusinessId)
          .order('name', ascending: true);

      final remoteList = (response as List)
          .map(
            (row) => ProductAttributeDefinition.fromJson(
              row as Map<String, dynamic>,
            ),
          )
          .toList();
      _localFallbackAttributesByBusiness[resolvedBusinessId] = remoteList;
      _saveToDiskCache(resolvedBusinessId, remoteList);
      return remoteList;
    } catch (e) {
      // Table may not exist yet if migration has not been deployed to remote database
      AppLogger.warn('ProductAttributeRepository.getAttributes', 'Table check/fallback: $e');
      return List<ProductAttributeDefinition>.from(
        _localFallbackAttributesByBusiness[resolvedBusinessId] ?? const [],
      );
    }
  }

  /// Creates a new custom attribute definition.
  Future<ProductAttributeDefinition> createAttribute({
    required String name,
    required String dataType,
    required String appliesTo,
    List<String> options = const [],
    bool required = false,
    String? businessId,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter an attribute name.');
    }

    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to create attributes.',
      );
    }

    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null || resolvedBusinessId.isEmpty) {
      throw StateError(
        'No active business found. Please complete business setup first.',
      );
    }

    final currentAttrs = await getAttributes(businessId: resolvedBusinessId);
    if (currentAttrs.any(
      (a) => a.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    )) {
      throw StateError('An attribute with this name already exists.');
    }

    final code = trimmedName
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9_]'), '_')
        .replaceAll(RegExp(r'_+'), '_');

    final sb = _resolvedClient;
    if (sb != null && resolvedBusinessId != 'default_business') {
      try {
        final payload = {
          'business_id': resolvedBusinessId,
          'name': trimmedName,
          'code': code,
          'data_type': dataType,
          'applies_to': appliesTo,
          'options': options,
          'required': required,
          'status': 'active',
        };

        final inserted = await sb
            .from('product_attribute_definitions')
            .insert(payload)
            .select()
            .single();

        final attr = ProductAttributeDefinition.fromJson(inserted);
        final list = _localFallbackAttributesByBusiness.putIfAbsent(
          resolvedBusinessId,
          () => [],
        );
        list.removeWhere((a) => a.id == attr.id);
        list.add(attr);
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        _saveToDiskCache(resolvedBusinessId, list);
        return attr;
      } catch (e) {
        AppLogger.warn('ProductAttributeRepository.createAttribute', 'Remote insert failed, persisting to cache: $e');
      }
    }

    // Fallback store when remote table not yet migrated or offline
    final newAttr = ProductAttributeDefinition(
      id: 'attr_${DateTime.now().millisecondsSinceEpoch}',
      businessId: resolvedBusinessId,
      name: trimmedName,
      code: code,
      dataType: dataType,
      appliesTo: appliesTo,
      options: options,
      required: required,
      status: 'active',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    final list = _localFallbackAttributesByBusiness.putIfAbsent(
      resolvedBusinessId,
      () => [],
    );
    list.add(newAttr);
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _saveToDiskCache(resolvedBusinessId, list);
    return newAttr;
  }

  @visibleForTesting
  static void clearLocalState() {
    _localFallbackAttributesByBusiness.clear();
    try {
      final file = _resolveCacheFile();
      if (file != null && file.existsSync()) {
        file.deleteSync();
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('ProductAttributeRepository', 'Handled exception in clearLocalState', error, stackTrace);
    }
  }
}
