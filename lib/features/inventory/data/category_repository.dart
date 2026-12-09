import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../domain/models/product_category.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class CategoryRepository {
  final SupabaseClient? client;

  CategoryRepository({this.client});

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // In-memory local fallback store by businessId (for offline / unauthenticated preview / tests)
  static final Map<String, List<ProductCategory>>
  _localFallbackCategoriesByBusiness = {};
  static int _categoryCounter = 0;

  /// Resolves the active business ID for the current authenticated user or returns fallback.
  Future<String?> resolveCurrentBusinessId() async {
    final centralId = CurrentBusinessService.instance.currentBusinessId;
    if (centralId != null &&
        centralId.isNotEmpty &&
        !centralId.startsWith('biz_')) {
      return centralId;
    }

    final sb = _resolvedClient;
    if (sb == null) return 'default_business';
    final user = sb.auth.currentUser;
    if (user == null) return 'default_business';

    try {
      final membership = await sb
          .from('memberships')
          .select('business_id')
          .eq('user_id', user.id)
          .eq('status', 'active')
          .limit(1)
          .maybeSingle();

      final businessId = membership?['business_id'] as String?;
      if (businessId != null && businessId.isNotEmpty) {
        return businessId;
      }

      // Check owned business
      final business = await sb
          .from('businesses')
          .select('id')
          .eq('owner_user_id', user.id)
          .limit(1)
          .maybeSingle();

      return business?['id'] as String? ?? 'default_business';
    } catch (e) {
      AppLogger.warn('CategoryRepository', 'Error resolving business_id: $e');
      return 'default_business';
    }
  }

  /// Fetches all categories for the current or given business. Starts with 0 categories.
  Future<List<ProductCategory>> getCategories({String? businessId}) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;

    if (sb == null || sb.auth.currentUser == null) {
      return List<ProductCategory>.from(
        _localFallbackCategoriesByBusiness[resolvedBusinessId] ?? const [],
      );
    }

    try {
      final response = await sb
          .from('categories')
          .select()
          .eq('business_id', resolvedBusinessId)
          .order('name', ascending: true)
          .limit(500);

      final remoteList = (response as List)
          .map((row) => ProductCategory.fromJson(row as Map<String, dynamic>))
          .toList();
      _localFallbackCategoriesByBusiness[resolvedBusinessId] = remoteList;
      return remoteList;
    } catch (e) {
      AppLogger.warn('CategoryRepository', 'Error fetching categories from Supabase: $e');
      return List<ProductCategory>.from(
        _localFallbackCategoriesByBusiness[resolvedBusinessId] ?? const [],
      );
    }
  }

  /// Creates a new category for the business in Supabase.
  Future<ProductCategory> createCategory({
    required String name,
    String? businessId,
    String? parentCategoryId,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter a category name.');
    }

    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';

    // Verify duplicate within same business
    final currentCategories = await getCategories(
      businessId: resolvedBusinessId,
    );
    if (currentCategories.any(
      (c) => c.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    )) {
      throw StateError('A category with this name already exists.');
    }

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final payload = <String, dynamic>{
          'business_id': resolvedBusinessId,
          'name': trimmedName,
        };
        if (parentCategoryId != null) {
          payload['parent_category_id'] = parentCategoryId;
        }
        final inserted = await sb
            .from('categories')
            .insert(payload)
            .select()
            .single();

        final cat = ProductCategory.fromJson(inserted);
        final list = _localFallbackCategoriesByBusiness.putIfAbsent(
          resolvedBusinessId,
          () => [],
        );
        list.removeWhere((c) => c.id == cat.id);
        list.add(cat);
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return cat;
      } catch (e) {
        AppLogger.warn('CategoryRepository', 'Supabase insert category error: $e');
        rethrow;
      }
    }

    // Fallback when Supabase is not logged in / testing
    final newCategory = ProductCategory(
      id: 'cat_${DateTime.now().microsecondsSinceEpoch}_${++_categoryCounter}',
      businessId: resolvedBusinessId,
      name: trimmedName,
      parentCategoryId: parentCategoryId,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final list = _localFallbackCategoriesByBusiness.putIfAbsent(
      resolvedBusinessId,
      () => [],
    );
    list.add(newCategory);
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return newCategory;
  }

  /// Updates an existing category name.
  Future<ProductCategory> updateCategory({
    required String id,
    required String name,
    String? businessId,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter a category name.');
    }

    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';

    // Verify duplicate within same business
    final currentCategories = await getCategories(
      businessId: resolvedBusinessId,
    );
    if (currentCategories.any(
      (c) =>
          c.id != id &&
          c.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    )) {
      throw StateError('A category with this name already exists.');
    }

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final updated = await sb
            .from('categories')
            .update({
              'name': trimmedName,
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', id)
            .select()
            .single();

        final cat = ProductCategory.fromJson(updated);
        final list = _localFallbackCategoriesByBusiness.putIfAbsent(
          resolvedBusinessId,
          () => [],
        );
        list.removeWhere((c) => c.id == cat.id);
        list.add(cat);
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return cat;
      } catch (e) {
        AppLogger.warn('CategoryRepository', 'Supabase update category error: $e');
        rethrow;
      }
    }

    // Fallback when Supabase is not logged in / testing
    final list = _localFallbackCategoriesByBusiness.putIfAbsent(
      resolvedBusinessId,
      () => [],
    );
    final idx = list.indexWhere((c) => c.id == id);
    final oldCat = idx >= 0 ? list[idx] : null;
    final updatedCat = ProductCategory(
      id: id,
      businessId: resolvedBusinessId,
      name: trimmedName,
      parentCategoryId: oldCat?.parentCategoryId,
      createdAt: oldCat?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );
    if (idx >= 0) {
      list[idx] = updatedCat;
    } else {
      list.add(updatedCat);
    }
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return updatedCat;
  }

  /// Deletes a category by id.
  Future<void> deleteCategory({
    required String id,
    String? businessId,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        await sb.from('categories').delete().eq('id', id);
      } catch (e) {
        AppLogger.warn('CategoryRepository', 'Supabase delete category error: $e');
        rethrow;
      }
    }

    final list = _localFallbackCategoriesByBusiness[resolvedBusinessId];
    if (list != null) {
      list.removeWhere((c) => c.id == id);
    }
  }

  @visibleForTesting
  static void clearLocalState() {
    _localFallbackCategoriesByBusiness.clear();
    _categoryCounter = 0;
  }
}
