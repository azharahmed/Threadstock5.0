import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/services/json_response_helper.dart';
import '../domain/models/variant_option_value.dart';
import '../domain/services/sku_generator_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class VariantOptionRepository {
  VariantOptionRepository({this.client});

  final SupabaseClient? client;

  static final VariantOptionRepository instance = VariantOptionRepository();

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // Built-in canonical system defaults
  static const List<String> defaultColors = [
    'Black',
    'White',
    'Navy',
    'Grey',
    'Beige',
    'Red',
    'Blue',
  ];

  static const List<String> defaultSizes = ['XS', 'S', 'M', 'L', 'XL', 'XXL'];

  // In-memory cache by businessId -> optionType -> list of VariantOptionValue
  static final Map<String, Map<String, List<VariantOptionValue>>>
  _inMemoryCache = {};

  static File? _resolveCacheFile() {
    try {
      final configDir = Directory('config');
      if (!configDir.existsSync()) {
        configDir.createSync(recursive: true);
      }
      return File('config/variant_options_cache.json');
    } catch (_) {
      return null;
    }
  }

  static void _saveToDiskCache(
    String businessId,
    String optionType,
    List<VariantOptionValue> values,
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
              >(content, source: 'VariantOptionRepository.saveToDiskCache');
          if (parsed != null) data = parsed;
        } catch (error, stackTrace) {
          AppLogger.swallowed('VariantOptionRepository', 'Handled exception in _saveToDiskCache', error, stackTrace);
        }
      }

      final bizData =
          (data[businessId] as Map<String, dynamic>?) ?? <String, dynamic>{};
      bizData[optionType] = values.map((v) => v.toJson()).toList();
      data[businessId] = bizData;

      file.writeAsStringSync(jsonEncode(data), flush: true);
    } catch (e) {
      debugPrint('[VariantOptionRepository] Error saving disk cache: $e');
    }
  }

  static List<VariantOptionValue>? _loadFromDiskCache(
    String businessId,
    String optionType,
  ) {
    try {
      final file = _resolveCacheFile();
      if (file == null || !file.existsSync()) return null;

      final content = file.readAsStringSync();
      final data =
          JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
            content,
            source: 'VariantOptionRepository.loadFromDiskCache',
          );
      if (data == null) return null;

      final bizData = data[businessId] as Map<String, dynamic>?;
      if (bizData == null) return null;

      final listJson = bizData[optionType] as List<dynamic>?;
      if (listJson == null) return null;

      return listJson
          .map(
            (row) => VariantOptionValue.fromJson(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
    } catch (e) {
      debugPrint('[VariantOptionRepository] Error loading disk cache: $e');
      return null;
    }
  }

  /// Builds system default items for the given business and option type.
  List<VariantOptionValue> _buildSystemDefaults({
    required String businessId,
    required String optionType,
  }) {
    final rawDefaults = optionType == 'color' ? defaultColors : defaultSizes;
    return rawDefaults.asMap().entries.map((entry) {
      final idx = entry.key;
      final val = entry.value;
      return VariantOptionValue(
        id: 'sys_${optionType}_$idx',
        businessId: businessId,
        optionType: optionType,
        value: val,
        normalizedValue: VariantOptionValue.normalize(val),
        skuCode: SkuGeneratorService.formatOptionCode(val, optionType),
        isSystem: true,
        isActive: true,
        sortOrder: idx,
      );
    }).toList();
  }

  /// Fetches available option values for the business, merging system defaults with business custom options.
  Future<List<VariantOptionValue>> getOptionValues({
    required String businessId,
    required String optionType,
    bool forceRefresh = false,
  }) async {
    if (businessId.isEmpty) return const [];

    final systemDefaults = _buildSystemDefaults(
      businessId: businessId,
      optionType: optionType,
    );

    // Check memory cache
    if (!forceRefresh) {
      final bizMem = _inMemoryCache[businessId];
      if (bizMem != null && bizMem.containsKey(optionType)) {
        return List<VariantOptionValue>.from(bizMem[optionType]!);
      }

      // Check disk cache
      final diskList = _loadFromDiskCache(businessId, optionType);
      if (diskList != null && diskList.isNotEmpty) {
        _inMemoryCache.putIfAbsent(businessId, () => {})[optionType] = diskList;
        return List<VariantOptionValue>.from(diskList);
      }
    }

    final sb = _resolvedClient;
    final isMockBusiness =
        businessId.startsWith('biz_') || businessId.startsWith('biz-');

    List<VariantOptionValue> customOptions = [];

    if (sb != null && !isMockBusiness) {
      try {
        final rows = await sb
            .from('variant_option_values')
            .select()
            .eq('business_id', businessId)
            .eq('option_type', optionType)
            .eq('is_active', true)
            .order('sort_order', ascending: true)
            .order('created_at', ascending: true);

        customOptions = (rows as List)
            .map(
              (r) => VariantOptionValue.fromJson(
                Map<String, dynamic>.from(r as Map),
              ),
            )
            .toList();
      } catch (e) {
        debugPrint(
          '[VariantOptionRepository] Remote fetch fallback for $optionType: $e',
        );
      }
    }

    // Merge system defaults with custom options
    final merged = <VariantOptionValue>[...systemDefaults];
    for (final custom in customOptions) {
      final existingIndex = merged.indexWhere(
        (m) => m.normalizedValue == custom.normalizedValue,
      );
      if (existingIndex >= 0) {
        // Custom overrides or matches default
        merged[existingIndex] = custom;
      } else {
        merged.add(custom);
      }
    }

    _inMemoryCache.putIfAbsent(businessId, () => {})[optionType] = merged;
    _saveToDiskCache(businessId, optionType, merged);

    return List<VariantOptionValue>.from(merged);
  }

  /// Saves a custom option value to the business library immediately.
  /// Normalizes casing and prevents duplicate rows.
  Future<VariantOptionValue> saveOptionValue({
    required String businessId,
    required String optionType,
    required String rawValue,
  }) async {
    final displayValue = VariantOptionValue.formatDisplay(rawValue);
    final normalized = VariantOptionValue.normalize(displayValue);

    if (normalized.isEmpty) {
      throw ArgumentError('Option value cannot be empty.');
    }

    // Fetch existing options
    final existingList = await getOptionValues(
      businessId: businessId,
      optionType: optionType,
    );

    // If an active option with the same normalized value already exists, return it!
    final existing = existingList
        .where((opt) => opt.normalizedValue == normalized && opt.isActive)
        .firstOrNull;
    if (existing != null) {
      return existing;
    }

    final sb = _resolvedClient;
    final isMockBusiness =
        businessId.startsWith('biz_') || businessId.startsWith('biz-');

    VariantOptionValue savedOption;

    final skuCode = SkuGeneratorService.formatOptionCode(
      displayValue,
      optionType,
    );

    if (sb != null && !isMockBusiness) {
      try {
        final payload = {
          'business_id': businessId,
          'option_type': optionType,
          'value': displayValue,
          'normalized_value': normalized,
          'sku_code': skuCode,
          'is_system': false,
          'is_active': true,
          'sort_order': existingList.length,
        };

        final response = await sb
            .from('variant_option_values')
            .upsert(
              payload,
              onConflict: 'business_id,option_type,normalized_value',
            )
            .select()
            .single();

        savedOption = VariantOptionValue.fromJson(
          Map<String, dynamic>.from(response),
        );
      } catch (e) {
        debugPrint('[VariantOptionRepository] Remote upsert error: $e');
        // Fallback to local persistence
        savedOption = VariantOptionValue(
          id: 'local_${DateTime.now().millisecondsSinceEpoch}',
          businessId: businessId,
          optionType: optionType,
          value: displayValue,
          normalizedValue: normalized,
          skuCode: skuCode,
          isSystem: false,
          isActive: true,
          sortOrder: existingList.length,
          createdAt: DateTime.now(),
        );
      }
    } else {
      // Local/mock persistence
      savedOption = VariantOptionValue(
        id: 'local_${DateTime.now().millisecondsSinceEpoch}',
        businessId: businessId,
        optionType: optionType,
        value: displayValue,
        normalizedValue: normalized,
        skuCode: skuCode,
        isSystem: false,
        isActive: true,
        sortOrder: existingList.length,
        createdAt: DateTime.now(),
      );
    }

    // Update in-memory & disk cache
    final updatedList = List<VariantOptionValue>.from(existingList);
    final idx = updatedList.indexWhere(
      (o) => o.normalizedValue == savedOption.normalizedValue,
    );
    if (idx >= 0) {
      updatedList[idx] = savedOption;
    } else {
      updatedList.add(savedOption);
    }

    _inMemoryCache.putIfAbsent(businessId, () => {})[optionType] = updatedList;
    _saveToDiskCache(businessId, optionType, updatedList);

    return savedOption;
  }

  /// Archives a custom option value from the business library.
  Future<void> archiveOptionValue({
    required String businessId,
    required String id,
    required String optionType,
  }) async {
    final sb = _resolvedClient;
    final isMockBusiness =
        businessId.startsWith('biz_') || businessId.startsWith('biz-');

    if (sb != null && !isMockBusiness) {
      try {
        await sb
            .from('variant_option_values')
            .update({'is_active': false})
            .eq('id', id)
            .eq('business_id', businessId);
      } catch (e) {
        debugPrint('[VariantOptionRepository] Remote archive error: $e');
      }
    }

    // Update cache
    final current = await getOptionValues(
      businessId: businessId,
      optionType: optionType,
    );
    final updated = current.where((o) => o.id != id).toList();
    _inMemoryCache.putIfAbsent(businessId, () => {})[optionType] = updated;
    _saveToDiskCache(businessId, optionType, updated);
  }

  /// Clears in-memory and disk cache (used in unit/widget tests).
  static void clearCacheForTesting() {
    _inMemoryCache.clear();
    try {
      final file = _resolveCacheFile();
      if (file != null && file.existsSync()) {
        file.deleteSync();
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('VariantOptionRepository', 'Handled exception in clearCacheForTesting', error, stackTrace);
    }
  }
}
