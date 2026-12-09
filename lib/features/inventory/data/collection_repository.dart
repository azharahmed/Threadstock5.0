import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/auth/authorization_service.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/services/json_response_helper.dart';
import '../../onboarding/data/onboarding_repository.dart';
import '../domain/models/product_collection.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class CollectionRepository {
  final SupabaseClient? client;
  CollectionRepository({this.client});

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // In-memory local fallback store by businessId
  static final Map<String, List<ProductCollection>>
  _localFallbackCollectionsByBusiness = {};

  // Persistent disk cache file for surviving restarts in offline / local development mode
  static File? _resolveCacheFile() {
    try {
      final configDir = Directory('config');
      if (!configDir.existsSync()) {
        configDir.createSync(recursive: true);
      }
      return File('config/collections_cache.json');
    } catch (_) {
      return null;
    }
  }

  static void _saveToDiskCache(
    String businessId,
    List<ProductCollection> collections,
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
              >(content, source: 'CollectionRepository.saveToDiskCache');
          if (parsed != null) {
            data = parsed;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('CollectionRepository', 'Handled exception in _saveToDiskCache', error, stackTrace);
        }
      }

      data[businessId] = collections.map((c) => c.toJson()).toList();
      file.writeAsStringSync(jsonEncode(data), flush: true);
    } catch (e) {
      AppLogger.warn('CollectionRepository', 'Error saving collections cache: $e');
    }
  }

  static List<ProductCollection>? _loadFromDiskCache(String businessId) {
    try {
      final file = _resolveCacheFile();
      if (file == null || !file.existsSync()) return null;

      final content = file.readAsStringSync();
      final data =
          JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
            content,
            source: 'CollectionRepository.loadFromDiskCache',
          );
      if (data == null) return null;

      final listJson = data[businessId] as List<dynamic>?;
      if (listJson == null) return null;

      return listJson
          .map(
            (row) => ProductCollection.fromJson(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
    } catch (e) {
      AppLogger.warn('CollectionRepository', 'Error loading collections cache: $e');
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

  /// Fetches all collections for the specified business.
  Future<List<ProductCollection>> getCollections({String? businessId}) async {
    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null || resolvedBusinessId.isEmpty) {
      return const [];
    }

    final sb = _resolvedClient;

    if (!_localFallbackCollectionsByBusiness.containsKey(resolvedBusinessId)) {
      final diskList = _loadFromDiskCache(resolvedBusinessId);
      if (diskList != null) {
        _localFallbackCollectionsByBusiness[resolvedBusinessId] = diskList;
      }
    }

    if (sb == null || resolvedBusinessId == 'default_business') {
      return List<ProductCollection>.from(
        _localFallbackCollectionsByBusiness[resolvedBusinessId] ?? const [],
      );
    }

    try {
      final response = await sb
          .from('collections')
          .select()
          .eq('business_id', resolvedBusinessId)
          .order('name', ascending: true);

      final remoteList = (response as List)
          .map((row) => ProductCollection.fromJson(row as Map<String, dynamic>))
          .toList();
      _localFallbackCollectionsByBusiness[resolvedBusinessId] = remoteList;
      _saveToDiskCache(resolvedBusinessId, remoteList);
      return remoteList;
    } catch (e) {
      AppLogger.warn('CollectionRepository.getCollections', 'Error: $e');
      return List<ProductCollection>.from(
        _localFallbackCollectionsByBusiness[resolvedBusinessId] ?? const [],
      );
    }
  }

  /// Creates a new collection for the business in Supabase.
  Future<ProductCollection> createCollection({
    required String name,
    String? season,
    String? businessId,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter a collection name.');
    }

    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to create collections.',
      );
    }

    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null || resolvedBusinessId.isEmpty) {
      throw StateError(
        'No active business found. Please complete business setup first.',
      );
    }

    final currentCollections = await getCollections(
      businessId: resolvedBusinessId,
    );
    if (currentCollections.any(
      (c) => c.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    )) {
      throw StateError('A collection named "$trimmedName" already exists.');
    }

    final trimmedSeason = season?.trim().isEmpty == true
        ? null
        : season?.trim();
    final sb = _resolvedClient;
    if (sb != null && resolvedBusinessId != 'default_business') {
      try {
        final payload = {
          'business_id': resolvedBusinessId,
          'name': trimmedName,
          'season': ?trimmedSeason,
        };

        final inserted = await sb
            .from('collections')
            .insert(payload)
            .select()
            .single();

        final collection = ProductCollection.fromJson(inserted);
        final list = _localFallbackCollectionsByBusiness.putIfAbsent(
          resolvedBusinessId,
          () => [],
        );
        list.removeWhere((c) => c.id == collection.id);
        list.add(collection);
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        _saveToDiskCache(resolvedBusinessId, list);
        return collection;
      } on PostgrestException catch (pe) {
        if (pe.code == '23505' || pe.message.toLowerCase().contains('unique')) {
          throw StateError('A collection named "$trimmedName" already exists.');
        }
        throw Exception("We couldn't save this collection. Please try again.");
      } catch (e) {
        if (e is StateError || e is ArgumentError) rethrow;
        throw Exception("We couldn't save this collection. Please try again.");
      }
    }

    // Fallback
    final newCollection = ProductCollection(
      id: 'col_${DateTime.now().millisecondsSinceEpoch}',
      businessId: resolvedBusinessId,
      name: trimmedName,
      season: trimmedSeason,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final list = _localFallbackCollectionsByBusiness.putIfAbsent(
      resolvedBusinessId,
      () => [],
    );
    list.add(newCollection);
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _saveToDiskCache(resolvedBusinessId, list);
    return newCollection;
  }

  /// Updates an existing collection.
  Future<ProductCollection> updateCollection({
    required String id,
    required String name,
    String? season,
    String? businessId,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter a collection name.');
    }

    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to edit collections.',
      );
    }

    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null || resolvedBusinessId.isEmpty) {
      throw StateError('No active business found.');
    }

    final trimmedSeason = season?.trim().isEmpty == true
        ? null
        : season?.trim();
    final sb = _resolvedClient;
    if (sb != null && resolvedBusinessId != 'default_business') {
      try {
        final payload = {
          'name': trimmedName,
          'season': trimmedSeason,
          'updated_at': DateTime.now().toIso8601String(),
        };

        final updated = await sb
            .from('collections')
            .update(payload)
            .eq('id', id)
            .eq('business_id', resolvedBusinessId)
            .select()
            .single();

        final collection = ProductCollection.fromJson(updated);
        final list = _localFallbackCollectionsByBusiness.putIfAbsent(
          resolvedBusinessId,
          () => [],
        );
        list.removeWhere((c) => c.id == collection.id);
        list.add(collection);
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        _saveToDiskCache(resolvedBusinessId, list);
        return collection;
      } catch (e) {
        if (e is StateError || e is ArgumentError) rethrow;
        throw Exception(
          "We couldn't update this collection. Please try again.",
        );
      }
    }

    final list = _localFallbackCollectionsByBusiness.putIfAbsent(
      resolvedBusinessId,
      () => [],
    );
    final idx = list.indexWhere((c) => c.id == id);
    final updated = ProductCollection(
      id: id,
      businessId: resolvedBusinessId,
      name: trimmedName,
      season: trimmedSeason,
      createdAt: idx >= 0 ? list[idx].createdAt : DateTime.now(),
      updatedAt: DateTime.now(),
    );
    if (idx >= 0) {
      list[idx] = updated;
    } else {
      list.add(updated);
    }
    _saveToDiskCache(resolvedBusinessId, list);
    return updated;
  }

  /// Deletes a collection from Supabase.
  Future<void> deleteCollection({
    required String id,
    String? businessId,
  }) async {
    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to delete collections.',
      );
    }

    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null || resolvedBusinessId.isEmpty) {
      throw StateError('No active business found.');
    }

    final sb = _resolvedClient;
    if (sb != null && resolvedBusinessId != 'default_business') {
      try {
        await sb
            .from('collections')
            .delete()
            .eq('id', id)
            .eq('business_id', resolvedBusinessId);
      } catch (e) {
        AppLogger.warn('CollectionRepository.deleteCollection', 'Error: $e');
        rethrow;
      }
    }

    final list = _localFallbackCollectionsByBusiness[resolvedBusinessId];
    if (list != null) {
      list.removeWhere((c) => c.id == id);
      _saveToDiskCache(resolvedBusinessId, list);
    }
  }

  @visibleForTesting
  static void clearLocalState() {
    _localFallbackCollectionsByBusiness.clear();
    try {
      final file = _resolveCacheFile();
      if (file != null && file.existsSync()) {
        file.deleteSync();
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('CollectionRepository', 'Handled exception in clearLocalState', error, stackTrace);
    }
  }
}
