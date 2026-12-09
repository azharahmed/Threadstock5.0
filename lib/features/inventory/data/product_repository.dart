import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/auth/authorization_service.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/network/postgrest_filter_sanitizer.dart';
import '../domain/models/product.dart';
import '../domain/models/product_image_item.dart';
import '../domain/models/product_variant.dart';
import '../domain/inventory_change_notifier.dart';
import 'product_media_repository.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';
import 'package:threadstock/core/storage/signed_media_url_service.dart';

class OptimisticLockException implements Exception {
  final String message;
  final Product? latestProduct;
  final ProductVariant? latestVariant;

  const OptimisticLockException(
    this.message, {
    this.latestProduct,
    this.latestVariant,
  });

  @override
  String toString() => message;
}

typedef ProductImageUploadStartedCallback = void Function(
  ProductImageItem image,
);
typedef ProductImageUploadCompletedCallback = void Function(
  ProductImageItem stagedImage,
  ProductImageItem savedImage,
);

class ProductRepository {
  final SupabaseClient? _client;
  final ProductMediaRepository _mediaRepository;

  ProductRepository({
    SupabaseClient? client,
    ProductMediaRepository? mediaRepository,
  }) : _client = client,
       _mediaRepository =
           mediaRepository ?? ProductMediaRepository(client: client);

  SupabaseClient? get client {
    if (_client != null) return _client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // In-memory local fallback stores for testing / offline preview
  static final Map<String, Product> _localFallbackProducts = {};
  static final Map<String, List<ProductVariant>> _localFallbackVariants = {};
  static int _variantCounter = 0;
  static int _productCounter = 0;

  Future<String?> resolveCurrentBusinessId() async {
    final centralId = CurrentBusinessService.instance.currentBusinessId;
    if (centralId != null &&
        centralId.isNotEmpty &&
        !centralId.startsWith('biz_')) {
      return centralId;
    }

    final sb = client;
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

      final business = await sb
          .from('businesses')
          .select('id')
          .eq('owner_user_id', user.id)
          .limit(1)
          .maybeSingle();

      return business?['id'] as String? ?? 'default_business';
    } catch (e) {
      AppLogger.warn('ProductRepository', 'Error resolving business_id: $e');
      return 'default_business';
    }
  }

  /// Saves or updates a draft product. Requires at least Product Name.
  Future<Product> saveDraft({
    String? productId,
    String? businessId,
    required String name,
    String? description,
    String? brandId,
    String? categoryId,
    String? collectionId,
    String? supplierId,
    String? taxCategory,
    List<String> tags = const [],
    int costPriceCents = 0,
    int retailPriceCents = 0,
    String? sku,
    String? barcode,
    bool trackStockLevels = false,
    String? locationId,
    int? lowStockThreshold,
    List<ProductImageItem> images = const [],
    ProductImageUploadStartedCallback? onImageUploadStarted,
    ProductImageUploadCompletedCallback? onImageUploadCompleted,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter a product name to save draft.');
    }
    if (costPriceCents < 0) {
      throw ArgumentError('Unit cost cannot be negative.');
    }
    if (retailPriceCents < 0) {
      throw ArgumentError('Selling price cannot be negative.');
    }
    if (barcode != null && barcode.trim().isNotEmpty) {
      final cleanBarcode = barcode.trim();
      if (cleanBarcode.length > 50 ||
          RegExp(r'[^a-zA-Z0-9-]').hasMatch(cleanBarcode)) {
        throw ArgumentError('Barcode contains invalid characters.');
      }
    }

    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = client;
    final normalizedTags = normalizeTags(tags);

    if (sb != null && sb.auth.currentUser != null) {
      try {
        final payload = {
          'business_id': resolvedBusinessId,
          'id': productId,
          'product_id': productId,
          'intent': 'save_draft',
          'name': trimmedName,
          'description': description,
          'brand_id': brandId,
          'category_id': categoryId,
          'collection_id': collectionId,
          'supplier_id': supplierId,
          'tax_category': taxCategory,
          'tags': normalizedTags,
          'status': 'draft',
          'track_stock_levels': trackStockLevels,
          'location_id': locationId,
          'low_stock_threshold': lowStockThreshold,
          'sku': sku?.trim(),
          'barcode': barcode?.trim(),
          'cost_price_cents': costPriceCents,
          'retail_price_cents': retailPriceCents,
        };

        // Try atomic RPC
        try {
          final rpcRes = await sb.rpc(
            'save_or_publish_product',
            params: {'payload': payload},
          );
          if (rpcRes != null && rpcRes is Map && rpcRes['product'] != null) {
            var savedProduct = Product.fromJson(
              Map<String, dynamic>.from(rpcRes['product'] as Map),
            );

            // Explicitly persist tags and collection_id
            try {
              final updateData = <String, dynamic>{'tags': normalizedTags};
              if (collectionId != null) {
                updateData['collection_id'] = collectionId;
              }
              final postRows = await sb
                  .from('products')
                  .update(updateData)
                  .eq('id', savedProduct.id)
                  .select();
              if ((postRows as List).isNotEmpty) {
                savedProduct = Product.fromJson(postRows.first);
              }
            } catch (error, stackTrace) {
              AppLogger.swallowed('ProductRepository', 'Handled exception in resolveCurrentBusinessId', error, stackTrace);
            }

            // Upload images
            for (int i = 0; i < images.length; i++) {
              final img = images[i];
              if (img.storagePath == null && img.bytes != null) {
                onImageUploadStarted?.call(img);
                final uploaded = await _mediaRepository.uploadImage(
                  item: img,
                  businessId: resolvedBusinessId,
                  productId: savedProduct.id,
                  isPrimary:
                      img.isPrimary ||
                      (i == 0 && !images.any((x) => x.isPrimary)),
                  colorOptionValueId: img.colorOptionValueId,
                  isColorPrimary: img.isColorPrimary,
                  sortOrder: img.sortOrder != 0 ? img.sortOrder : i,
                );
                images[i] = uploaded;
                onImageUploadCompleted?.call(img, uploaded);
              }
            }

            final finalProduct = savedProduct.copyWith(
              tags: normalizedTags,
              collectionId: collectionId,
            );
            _localFallbackProducts[finalProduct.id] = finalProduct;
            return finalProduct;
          }
        } on PostgrestException catch (rpcErr) {
          final isMissingRpc =
              rpcErr.code == 'PGRST202' ||
              rpcErr.code == '42883' ||
              rpcErr.message.toLowerCase().contains(
                'could not find the function',
              );
          if (!isMissingRpc) {
            rethrow;
          }
          AppLogger.debug('ProductRepository', 'save_or_publish_product RPC not available, falling back to direct table queries: $rpcErr');
        } catch (rpcErr) {
          AppLogger.warn('ProductRepository', 'save_or_publish_product RPC error, falling back to direct table queries: $rpcErr');
        }

        // Direct table upsert fallback
        Map<String, dynamic> productRow;
        if (productId != null) {
          productRow = await sb
              .from('products')
              .update({
                'name': trimmedName,
                'description': description,
                'brand_id': brandId,
                'category_id': categoryId,
                'collection_id': collectionId,
                'supplier_id': supplierId,
                'tax_category': taxCategory,
                'tags': normalizedTags,
                'status': 'draft',
                'track_stock_levels': trackStockLevels,
                'low_stock_threshold': lowStockThreshold,
                'updated_at': DateTime.now().toIso8601String(),
              })
              .eq('id', productId)
              .eq('business_id', resolvedBusinessId)
              .select()
              .single();
        } else {
          productRow = await sb
              .from('products')
              .insert({
                'business_id': resolvedBusinessId,
                'name': trimmedName,
                'description': description,
                'brand_id': brandId,
                'category_id': categoryId,
                'collection_id': collectionId,
                'supplier_id': supplierId,
                'tax_category': taxCategory,
                'tags': normalizedTags,
                'status': 'draft',
                'track_stock_levels': trackStockLevels,
                'low_stock_threshold': lowStockThreshold,
              })
              .select()
              .single();
        }

        final savedProduct = Product.fromJson(productRow);
        _localFallbackProducts[savedProduct.id] = savedProduct;

        // Upload images if any
        for (int i = 0; i < images.length; i++) {
          final img = images[i];
          if (img.storagePath == null && img.bytes != null) {
            onImageUploadStarted?.call(img);
            final uploaded = await _mediaRepository.uploadImage(
              item: img,
              businessId: resolvedBusinessId,
              productId: savedProduct.id,
              isPrimary:
                  img.isPrimary || (i == 0 && !images.any((x) => x.isPrimary)),
              colorOptionValueId: img.colorOptionValueId,
              isColorPrimary: img.isColorPrimary,
              sortOrder: img.sortOrder != 0 ? img.sortOrder : i,
            );
            images[i] = uploaded;
            onImageUploadCompleted?.call(img, uploaded);
          }
        }

        return savedProduct;
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase saveDraft error: $e');
        rethrow;
      }
    }

    // In-memory fallback
    final targetId =
        productId ??
        'prod_${DateTime.now().microsecondsSinceEpoch}_${++_productCounter}';

    // Enforce business unique constraint on product name
    final duplicate = _localFallbackProducts.values.any(
      (p) =>
          p.id != targetId &&
          p.businessId == resolvedBusinessId &&
          p.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    );
    if (duplicate) {
      throw PostgrestException(
        code: '23505',
        message:
            'duplicate key value violates unique constraint "products_business_id_name_key"',
        details:
            'Key (business_id, name)=($resolvedBusinessId, $trimmedName) already exists',
      );
    }

    final existing = _localFallbackProducts[targetId];

    final updated = Product(
      id: targetId,
      businessId: resolvedBusinessId,
      name: trimmedName,
      description: description,
      brandId: brandId,
      categoryId: categoryId,
      collectionId: collectionId,
      supplierId: supplierId,
      taxCategory: taxCategory,
      tags: normalizedTags,
      status: 'draft',
      trackStockLevels: trackStockLevels,
      lowStockThreshold: lowStockThreshold,
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
      publishedAt: null,
    );

    _localFallbackProducts[targetId] = updated;

    for (int i = 0; i < images.length; i++) {
      final image = images[i];
      if (image.storagePath == null && image.bytes != null) {
        onImageUploadStarted?.call(image);
        final uploaded = await _mediaRepository.uploadImage(
          item: image,
          businessId: resolvedBusinessId,
          productId: targetId,
          isPrimary:
              image.isPrimary || (i == 0 && !images.any((entry) => entry.isPrimary)),
          colorOptionValueId: image.colorOptionValueId,
          isColorPrimary: image.isColorPrimary,
          sortOrder: image.sortOrder != 0 ? image.sortOrder : i,
        );
        images[i] = uploaded;
        onImageUploadCompleted?.call(image, uploaded);
      }
    }

    if (sku != null && sku.trim().isNotEmpty) {
      final variants = _localFallbackVariants.putIfAbsent(targetId, () => []);
      final variant = ProductVariant(
        id: variants.isNotEmpty
            ? variants.first.id
            : 'var_${DateTime.now().millisecondsSinceEpoch}',
        productId: targetId,
        sku: sku.trim(),
        barcode: barcode?.trim(),
        costPriceCents: costPriceCents,
        retailPriceCents: retailPriceCents,
        status: 'draft',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      if (variants.isEmpty) {
        variants.add(variant);
      } else {
        variants[0] = variant;
      }
    }

    return updated;
  }

  /// Strictly validates and publishes a product to active catalog.
  Future<Product> publishProduct({
    String? productId,
    String? businessId,
    required String name,
    String? description,
    required String? brandId,
    required String? categoryId,
    String? collectionId,
    required String? supplierId,
    required String? taxCategory,
    List<String> tags = const [],
    required int costPriceCents,
    required int retailPriceCents,
    required String sku,
    String? barcode,
    bool trackStockLevels = false,
    String? locationId,
    String? locationName,
    int openingStock = 0,
    int? lowStockThreshold,
    List<ProductImageItem> images = const [],
    ProductImageUploadStartedCallback? onImageUploadStarted,
    ProductImageUploadCompletedCallback? onImageUploadCompleted,
  }) async {
    // 1. Strict Contract Validation
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter a product name.');
    }
    if (brandId == null || brandId.trim().isEmpty) {
      throw ArgumentError('Select a brand.');
    }
    if (categoryId == null || categoryId.trim().isEmpty) {
      throw ArgumentError('Select a category.');
    }
    if (supplierId == null || supplierId.trim().isEmpty) {
      throw ArgumentError('Select a supplier.');
    }
    if (taxCategory == null || taxCategory.trim().isEmpty) {
      throw ArgumentError('Select a tax category.');
    }
    if (costPriceCents < 0) {
      throw ArgumentError('Unit cost cannot be negative.');
    }
    if (retailPriceCents <= 0) {
      throw ArgumentError('Enter a selling price greater than 0.');
    }
    final trimmedSku = sku.trim();
    if (trimmedSku.isEmpty) {
      throw ArgumentError('Enter a System SKU or click Auto-generate.');
    }
    if (trackStockLevels && openingStock < 0) {
      throw ArgumentError('Opening stock cannot be negative.');
    }

    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = client;
    final normalizedTags = normalizeTags(tags);

    if (sb != null && sb.auth.currentUser != null) {
      try {
        final payload = {
          'business_id': resolvedBusinessId,
          'id': productId,
          'product_id': productId,
          'intent': 'publish',
          'name': trimmedName,
          'description': description,
          'brand_id': brandId,
          'category_id': categoryId,
          'collection_id': collectionId,
          'supplier_id': supplierId,
          'tax_category': taxCategory,
          'tags': normalizedTags,
          'status': 'active',
          'track_stock_levels': trackStockLevels,
          'low_stock_threshold': lowStockThreshold,
          'sku': trimmedSku,
          'barcode': barcode?.trim(),
          'cost_price_cents': costPriceCents,
          'retail_price_cents': retailPriceCents,
          'location_id': locationId,
          'opening_stock': trackStockLevels ? openingStock : 0,
        };

        // Try atomic RPC
        try {
          final rpcRes = await sb.rpc(
            'save_or_publish_product',
            params: {'payload': payload},
          );
          if (rpcRes != null && rpcRes is Map && rpcRes['product'] != null) {
            var publishedProduct = Product.fromJson(
              Map<String, dynamic>.from(rpcRes['product'] as Map),
            );

            // Explicitly persist tags and collection_id
            try {
              final updateData = <String, dynamic>{'tags': normalizedTags};
              if (collectionId != null) {
                updateData['collection_id'] = collectionId;
              }
              final postRows = await sb
                  .from('products')
                  .update(updateData)
                  .eq('id', publishedProduct.id)
                  .select();
              if ((postRows as List).isNotEmpty) {
                publishedProduct = Product.fromJson(postRows.first);
              }
            } catch (error, stackTrace) {
              AppLogger.swallowed('ProductRepository', 'Handled exception in resolveCurrentBusinessId', error, stackTrace);
            }

            // Upload images (only if not already uploaded)
            for (int i = 0; i < images.length; i++) {
              final img = images[i];
              if (img.storagePath == null && img.bytes != null) {
                onImageUploadStarted?.call(img);
                final uploaded = await _mediaRepository.uploadImage(
                  item: img,
                  businessId: resolvedBusinessId,
                  productId: publishedProduct.id,
                  isPrimary:
                      img.isPrimary ||
                      (i == 0 && !images.any((x) => x.isPrimary)),
                  colorOptionValueId: img.colorOptionValueId,
                  isColorPrimary: img.isColorPrimary,
                  sortOrder: img.sortOrder != 0 ? img.sortOrder : i,
                );
                images[i] = uploaded;
                onImageUploadCompleted?.call(img, uploaded);
              }
            }

            final finalProduct = publishedProduct.copyWith(
              tags: normalizedTags,
              collectionId: collectionId,
            );
            _localFallbackProducts[finalProduct.id] = finalProduct;
            return finalProduct;
          }
        } on PostgrestException catch (rpcErr) {
          final isMissingRpc =
              rpcErr.code == 'PGRST202' ||
              rpcErr.code == '42883' ||
              rpcErr.message.toLowerCase().contains(
                'could not find the function',
              );
          if (!isMissingRpc) {
            rethrow;
          }
          AppLogger.debug('ProductRepository', 'save_or_publish_product RPC not available, falling back to direct table queries: $rpcErr');
        } catch (rpcErr) {
          AppLogger.warn('ProductRepository', 'save_or_publish_product RPC fallback: $rpcErr');
        }

        // Direct table upsert fallback
        Map<String, dynamic> productRow;
        final nowIso = DateTime.now().toIso8601String();
        if (productId != null) {
          productRow = await sb
              .from('products')
              .update({
                'name': trimmedName,
                'description': description,
                'brand_id': brandId,
                'category_id': categoryId,
                'collection_id': collectionId,
                'supplier_id': supplierId,
                'tax_category': taxCategory,
                'tags': normalizedTags,
                'status': 'active',
                'track_stock_levels': trackStockLevels,
                'low_stock_threshold': lowStockThreshold,
                'published_at': nowIso,
                'updated_at': nowIso,
              })
              .eq('id', productId)
              .eq('business_id', resolvedBusinessId)
              .select()
              .single();
        } else {
          productRow = await sb
              .from('products')
              .insert({
                'business_id': resolvedBusinessId,
                'name': trimmedName,
                'description': description,
                'brand_id': brandId,
                'category_id': categoryId,
                'collection_id': collectionId,
                'supplier_id': supplierId,
                'tax_category': taxCategory,
                'tags': normalizedTags,
                'status': 'active',
                'track_stock_levels': trackStockLevels,
                'low_stock_threshold': lowStockThreshold,
                'published_at': nowIso,
              })
              .select()
              .single();
        }

        final publishedProduct = Product.fromJson(productRow);
        _localFallbackProducts[publishedProduct.id] = publishedProduct;

        // Upload images
        for (int i = 0; i < images.length; i++) {
          final img = images[i];
          if (img.storagePath == null && img.bytes != null) {
            onImageUploadStarted?.call(img);
            final uploaded = await _mediaRepository.uploadImage(
              item: img,
              businessId: resolvedBusinessId,
              productId: publishedProduct.id,
              isPrimary:
                  img.isPrimary || (i == 0 && !images.any((x) => x.isPrimary)),
              colorOptionValueId: img.colorOptionValueId,
              isColorPrimary: img.isColorPrimary,
              sortOrder: img.sortOrder != 0 ? img.sortOrder : i,
            );
            images[i] = uploaded;
            onImageUploadCompleted?.call(img, uploaded);
          }
        }

        // Upsert variant
        final existingVariants = await sb
            .from('product_variants')
            .select()
            .eq('product_id', publishedProduct.id)
            .order('id')
            .limit(1);

        String variantId;
        if (existingVariants.isNotEmpty) {
          final first = existingVariants.first;
          variantId = first['id'] as String;
          await sb
              .from('product_variants')
              .update({
                'sku': trimmedSku,
                'barcode': barcode?.trim(),
                'cost_price_cents': costPriceCents,
                'retail_price_cents': retailPriceCents,
                'status': 'active',
              })
              .eq('id', variantId);
        } else {
          final insertedVariant = await sb
              .from('product_variants')
              .insert({
                'product_id': publishedProduct.id,
                'sku': trimmedSku,
                'barcode': barcode?.trim(),
                'cost_price_cents': costPriceCents,
                'retail_price_cents': retailPriceCents,
                'status': 'active',
              })
              .select()
              .single();
          variantId = insertedVariant['id'] as String;
        }

        InventoryChangeNotifier.instance.notifyInventoryChanged();
        return publishedProduct;
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase publishProduct error: $e');
        rethrow;
      }
    }

    // In-memory fallback
    final targetId =
        productId ??
        'prod_${DateTime.now().microsecondsSinceEpoch}_${++_productCounter}';

    // Enforce business unique constraint on product name
    final duplicate = _localFallbackProducts.values.any(
      (p) =>
          p.id != targetId &&
          p.businessId == resolvedBusinessId &&
          p.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    );
    if (duplicate) {
      throw PostgrestException(
        code: '23505',
        message:
            'duplicate key value violates unique constraint "products_business_id_name_key"',
        details:
            'Key (business_id, name)=($resolvedBusinessId, $trimmedName) already exists',
      );
    }

    final existing = _localFallbackProducts[targetId];

    final published = Product(
      id: targetId,
      businessId: resolvedBusinessId,
      name: trimmedName,
      description: description,
      brandId: brandId,
      categoryId: categoryId,
      collectionId: collectionId,
      supplierId: supplierId,
      taxCategory: taxCategory,
      tags: normalizedTags,
      status: 'active',
      trackStockLevels: trackStockLevels,
      lowStockThreshold: lowStockThreshold,
      createdAt: existing?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
      publishedAt: existing?.publishedAt ?? DateTime.now(),
    );

    _localFallbackProducts[targetId] = published;
    final variants = _localFallbackVariants.putIfAbsent(targetId, () => []);
    final variant = ProductVariant(
      id: variants.isNotEmpty
          ? variants.first.id
          : 'var_${DateTime.now().microsecondsSinceEpoch}_${++_variantCounter}_$targetId',
      productId: targetId,
      sku: trimmedSku,
      barcode: barcode?.trim(),
      costPriceCents: costPriceCents,
      retailPriceCents: retailPriceCents,
      status: 'active',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    if (variants.isEmpty) {
      variants.add(variant);
    } else {
      variants[0] = variant;
    }

    if (locationId != null && trackStockLevels && openingStock > 0) {
      _testFallbackInventory.putIfAbsent(
        '${targetId}_$locationId',
        () => openingStock,
      );
      _testFallbackInventory.putIfAbsent(
        '${variant.id}_$locationId',
        () => openingStock,
      );
    }
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return published;
  }

  Future<List<Product>> getProducts({String? businessId}) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = client;
    if (sb != null) {
      if (sb.auth.currentUser == null) return [];
      try {
        final rows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('products')
              .select()
              .eq('business_id', resolvedBusinessId)
              .order('created_at', ascending: false)
              .order('id')
              .range(from, to),
          tag: 'ProductRepository',
          entity: 'products',
        );
        return rows.map(Product.fromJson).toList();
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase getProducts error: $e');
      }
    }
    final localList = _localFallbackProducts.values
        .where((p) => p.businessId == resolvedBusinessId)
        .toList();
    localList.sort((a, b) {
      final aDate = a.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bDate = b.createdAt ?? DateTime.fromMillisecondsSinceEpoch(0);
      return bDate.compareTo(aDate);
    });
    return localList;
  }

  Future<Map<String, dynamic>?> getProductDetails(
    String productId, {
    String? businessId,
    String? locationId,
  }) async {
    final prod = await getProduct(productId, businessId: businessId);
    if (prod == null) return null;

    final sb = client;
    List<ProductVariant> variants = [];
    int totalStock = 0;
    List<ProductImageItem> media = [];

    if (sb != null && sb.auth.currentUser != null) {
      try {
        final vRows = await sb
            .from('product_variants')
            .select()
            .eq('product_id', productId)
            .order('id')
            .limit(500);
        variants = (vRows as List)
            .map((r) => ProductVariant.fromJson(r as Map<String, dynamic>))
            .toList();

        final variantIds = variants.map((v) => v.id).toList();
        List<Map<String, dynamic>> locationBalances = [];
        final Map<String, int> variantBalances = {
          for (final v in variants) v.id: 0,
        };
        if (variantIds.isNotEmpty) {
          try {
            var balanceQuery = sb
                .from('inventory_balances')
                .select(
                  'variant_id, location_id, available_qty, committed_qty, damaged_qty, last_counted_at, locations(name)',
                )
                .inFilter('variant_id', variantIds);
            if (businessId != null && businessId.isNotEmpty) {
              balanceQuery = balanceQuery.eq('business_id', businessId);
            }
            if (locationId != null &&
                locationId.isNotEmpty &&
                locationId != 'all' &&
                locationId != 'All Locations') {
              balanceQuery = balanceQuery.eq('location_id', locationId);
            }
            final bRows = await balanceQuery.order('id').limit(1000);
            for (final b in bRows as List) {
              final vid = b['variant_id'] as String?;
              final qty = (b['available_qty'] as num?)?.toInt() ?? 0;
              final committed = (b['committed_qty'] as num?)?.toInt() ?? 0;
              final damaged = (b['damaged_qty'] as num?)?.toInt() ?? 0;
              final lastCounted = b['last_counted_at'] as String?;
              totalStock += qty;
              if (vid != null) {
                variantBalances[vid] = (variantBalances[vid] ?? 0) + qty;
              }
              final locData = b['locations'];
              final locName = (locData is Map)
                  ? locData['name'] as String?
                  : null;
              locationBalances.add({
                'variantId': vid,
                'locationId': b['location_id'] as String?,
                'locationName': locName ?? 'Stock Location',
                'availableQty': qty,
                'committedQty': committed,
                'damagedQty': damaged,
                'lastCountedAt': lastCounted,
              });
            }
          } catch (_) {
            var fallbackBalanceQuery = sb
                .from('inventory_balances')
                .select(
                  'variant_id, available_qty, committed_qty, damaged_qty, last_counted_at',
                )
                .inFilter('variant_id', variantIds);
            if (businessId != null && businessId.isNotEmpty) {
              fallbackBalanceQuery = fallbackBalanceQuery.eq(
                'business_id',
                businessId,
              );
            }
            if (locationId != null &&
                locationId.isNotEmpty &&
                locationId != 'all' &&
                locationId != 'All Locations') {
              fallbackBalanceQuery = fallbackBalanceQuery.eq(
                'location_id',
                locationId,
              );
            }
            final fallbackRows = await fallbackBalanceQuery.order('id').limit(1000);
            for (final b in fallbackRows as List) {
              final vid = b['variant_id'] as String?;
              final qty = (b['available_qty'] as num?)?.toInt() ?? 0;
              totalStock += qty;
              if (vid != null) {
                variantBalances[vid] = (variantBalances[vid] ?? 0) + qty;
              }
            }
          }
        }

        var mediaQuery = sb
            .from('product_media')
            .select()
            .eq('product_id', productId);
        if (businessId != null && businessId.isNotEmpty) {
          mediaQuery = mediaQuery.eq('business_id', businessId);
        }
        final mRows = await mediaQuery
            .order('is_primary', ascending: false)
            .limit(100);
        final mediaRowsList = (mRows as List).cast<Map<String, dynamic>>();
        final mediaPaths = <String>[];
        for (final r in mediaRowsList) {
          final sp = r['storage_path'] as String?;
          if (sp != null && sp.isNotEmpty) {
            mediaPaths.add(sp);
          }
        }
        final signedMediaUrls = mediaPaths.isEmpty
            ? const <String, String>{}
            : await SignedMediaUrlService.instance.resolveUrls(
                client: sb,
                storagePaths: mediaPaths,
              );
        media = mediaRowsList.map((r) {
          final item = ProductImageItem.fromStorageJson(r);
          final sp = r['storage_path'] as String?;
          if (sp != null &&
              sp.isNotEmpty &&
              (item.remoteUrl == null || item.remoteUrl!.isEmpty)) {
            final resolvedUrl = signedMediaUrls[sp];
            if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
              return item.copyWith(remoteUrl: resolvedUrl);
            }
          }
          return item;
        }).toList();

        if (media.isEmpty) {
          media = ProductMediaRepository.instance.getMediaForProduct(
            productId,
            businessId: businessId,
          );
        }

        String? categoryName;
        String? brandName;
        String? collectionName;
        String? supplierName;

        if (prod.categoryId != null) {
          try {
            final cRow = await sb
                .from('categories')
                .select('name')
                .eq('id', prod.categoryId!)
                .maybeSingle();
            categoryName = cRow?['name'] as String?;
          } catch (error, stackTrace) {
            AppLogger.swallowed('ProductRepository', 'Handled exception in operation', error, stackTrace);
          }
        }
        if (prod.brandId != null) {
          try {
            final bRow = await sb
                .from('brands')
                .select('name')
                .eq('id', prod.brandId!)
                .maybeSingle();
            brandName = bRow?['name'] as String?;
          } catch (error, stackTrace) {
            AppLogger.swallowed('ProductRepository', 'Handled exception in operation', error, stackTrace);
          }
        }
        if (prod.collectionId != null) {
          try {
            final colRow = await sb
                .from('collections')
                .select('name')
                .eq('id', prod.collectionId!)
                .maybeSingle();
            collectionName = colRow?['name'] as String?;
          } catch (error, stackTrace) {
            AppLogger.swallowed('ProductRepository', 'Handled exception in operation', error, stackTrace);
          }
        }
        if (prod.supplierId != null) {
          try {
            final sRow = await sb
                .from('suppliers')
                .select('name')
                .eq('id', prod.supplierId!)
                .maybeSingle();
            supplierName = sRow?['name'] as String?;
          } catch (error, stackTrace) {
            AppLogger.swallowed('ProductRepository', 'Handled exception in operation', error, stackTrace);
          }
        }

        return {
          'product': prod,
          'variants': variants,
          'totalStock': totalStock,
          'variantBalances': variantBalances,
          'locationBalances': locationBalances,
          'media': media,
          'categoryName': categoryName,
          'brandName': brandName,
          'collectionName': collectionName,
          'supplierName': supplierName,
        };
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase getProductDetails error: $e');
        rethrow;
      }
    } else {
      variants = _localFallbackVariants[productId] ?? [];
      final Map<String, int> variantBalances = {
        for (final v in variants) v.id: 0,
      };
      final List<Map<String, dynamic>> locationBalances = [];
      int sumStock = 0;
      for (final v in variants) {
        int vStock = 0;
        for (final entry in _testFallbackInventory.entries) {
          if (entry.key.startsWith('${v.id}_')) {
            vStock += entry.value;
          }
        }
        variantBalances[v.id] = vStock;
        sumStock += vStock;
        if (vStock > 0) {
          locationBalances.add(<String, dynamic>{
            'variantId': v.id,
            'locationId': locationId ?? 'loc_main',
            'locationName': 'Main Boutique',
            'availableQty': vStock,
            'committedQty': 0,
            'damagedQty': 0,
            'lastCountedAt': DateTime.now().toIso8601String(),
          });
        }
      }
      if (sumStock == 0) {
        for (final entry in _testFallbackInventory.entries) {
          if (entry.key.startsWith('${productId}_')) {
            sumStock += entry.value;
            locationBalances.add(<String, dynamic>{
              'variantId': null,
              'locationId': locationId ?? 'loc_main',
              'locationName': 'Main Boutique',
              'availableQty': entry.value,
              'committedQty': 0,
              'damagedQty': 0,
              'lastCountedAt': DateTime.now().toIso8601String(),
            });
          }
        }
      }
      totalStock = sumStock;
      media = ProductMediaRepository.instance.getMediaForProduct(
        productId,
        businessId: businessId,
      );
      return {
        'product': prod,
        'variants': variants,
        'totalStock': totalStock,
        'variantBalances': variantBalances,
        'locationBalances': locationBalances,
        'media': media,
        'categoryName': null,
        'brandName': null,
        'supplierName': null,
      };
    }

  }

  Future<List<ProductVariant>> getProductVariants(String productId) async {
    final sb = client;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final rows = await sb
            .from('product_variants')
            .select()
            .eq('product_id', productId)
            .order('created_at', ascending: true)
            .limit(500);
        return (rows as List)
            .map((r) => ProductVariant.fromJson(r as Map<String, dynamic>))
            .toList();
      } catch (error, stackTrace) {
        AppLogger.swallowed('ProductRepository', 'Handled exception in getProductVariants', error, stackTrace);
      }
    }
    return _localFallbackVariants[productId] ?? [];
  }

  Future<Product?> getProduct(String id, {String? businessId}) async {
    final sb = client;
    if (sb != null) {
      if (sb.auth.currentUser == null) return null;
      try {
        var query = sb
            .from('products')
            .select()
            .eq('id', id);
        if (businessId != null && businessId.isNotEmpty) {
          query = query.eq('business_id', businessId);
        }
        final row = await query.maybeSingle();
        return row == null ? null : Product.fromJson(row);
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase getProduct error: $e');
        rethrow;
      }
    }
    final localProduct = _localFallbackProducts[id];
    if (businessId != null && localProduct?.businessId != businessId) {
      return null;
    }
    return localProduct;
  }

  Future<Product?> findProductByName(String name, {String? businessId}) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = client;
    if (sb != null) {
      if (sb.auth.currentUser == null) return null;
      try {
        final row = await sb
            .from('products')
            .select()
            .eq('business_id', resolvedBusinessId)
            .eq('name', name.trim())
            .maybeSingle();
        return row == null ? null : Product.fromJson(row);
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase findProductByName error: $e');
        return null;
      }
    }
    return _localFallbackProducts.values.firstWhereOrNull(
      (p) => p.businessId == resolvedBusinessId && p.name == name.trim(),
    );
  }

  Future<Product> updateProduct(Product product) async {
    final normalizedTags = normalizeTags(product.tags);
    final sb = client;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb.from('products').update({
          'track_stock_levels': product.trackStockLevels,
          'low_stock_threshold': product.lowStockThreshold,
          'name': product.name,
          'description': product.description,
          'brand_id': product.brandId,
          'category_id': product.categoryId,
          'collection_id': product.collectionId,
          'tags': normalizedTags,
          'updated_at': DateTime.now().toIso8601String(),
        }).eq('id', product.id);

        if (product.businessId.isNotEmpty) {
          query = query.eq('business_id', product.businessId);
        }

        if (product.updatedAt != null) {
          query = query.eq(
            'updated_at',
            product.updatedAt!.toUtc().toIso8601String(),
          );
        }

        final rows = await query.select();
        if ((rows as List).isEmpty) {
          final existing = await getProduct(
            product.id,
            businessId: product.businessId,
          );
          if (existing == null) {
            throw StateError('Product not found or not authorized to update.');
          }
          throw OptimisticLockException(
            'This product was updated by someone else. Refresh to review the latest changes.',
            latestProduct: existing,
          );
        }

        final updated = Product.fromJson(rows.first);
        _localFallbackProducts[product.id] = updated;
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        return updated;
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase updateProduct error: $e');
        rethrow;
      }
    }

    final existing = _localFallbackProducts[product.id];
    if (existing != null && product.updatedAt != null && existing.updatedAt != null) {
      if (existing.updatedAt!.isAfter(product.updatedAt!)) {
        throw OptimisticLockException(
          'This product was updated by someone else. Refresh to review the latest changes.',
          latestProduct: existing,
        );
      }
    }

    final updated = product.copyWith(tags: normalizedTags, updatedAt: DateTime.now());
    _localFallbackProducts[product.id] = updated;
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return updated;
  }

  /// Normalizes a list of product tags:
  /// trims spaces, rejects blank tags, deduplicates case-insensitively,
  /// preserves clean display casing, and caps at [maxTags] (default 15).
  static List<String> normalizeTags(List<String> rawTags, {int maxTags = 15}) {
    final List<String> result = [];
    final Set<String> seenLower = {};
    for (final raw in rawTags) {
      final trimmed = raw.trim();
      if (trimmed.isEmpty) continue;
      final lower = trimmed.toLowerCase();
      if (!seenLower.contains(lower)) {
        seenLower.add(lower);
        result.add(trimmed);
        if (result.length >= maxTags) break;
      }
    }
    return result;
  }

  /// Retrieves the most used product tags for the current business,
  /// aggregated across products in this business only.
  Future<List<String>> getMostUsedTags({
    String? businessId,
    int limit = 8,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = client;

    if (sb != null && sb.auth.currentUser != null) {
      // 1. Try server-side aggregation RPC if available
      try {
        final rpcRes = await sb.rpc(
          'get_most_used_product_tags',
          params: {'p_business_id': resolvedBusinessId, 'p_limit': limit},
        );
        if (rpcRes is List && rpcRes.isNotEmpty) {
          final tags = <String>[];
          for (final item in rpcRes) {
            if (item is Map) {
              final display =
                  item['display_tag'] ?? item['tag'] ?? item['normalized_tag'];
              if (display != null && display.toString().trim().isNotEmpty) {
                tags.add(display.toString().trim());
              }
            } else if (item is String && item.trim().isNotEmpty) {
              tags.add(item.trim());
            }
          }
          if (tags.isNotEmpty) {
            return tags;
          }
        }
      } catch (error, stackTrace) {
        // RPC not deployed yet, proceed to lightweight query aggregation
        AppLogger.swallowed('ProductRepository', 'Handled exception in operation', error, stackTrace);
      }

      // 2. Query only tags column for this business (paged to avoid truncation)
      try {
        final rows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('products')
              .select('id, tags')
              .eq('business_id', resolvedBusinessId)
              .not('tags', 'is', null)
              .order('id')
              .range(from, to),
          tag: 'ProductRepository',
          entity: 'products_tags',
        );

        final List<List<String>> allProductTags = [];
        for (final row in rows) {
          if (row['tags'] != null) {
            final raw = row['tags'];
            if (raw is List) {
              allProductTags.add(raw.map((t) => t.toString()).toList());
            } else if (raw is String) {
              final s = raw.trim();
              if (s.startsWith('{') && s.endsWith('}')) {
                final inner = s.substring(1, s.length - 1).trim();
                if (inner.isNotEmpty) {
                  allProductTags.add(
                    inner
                        .split(',')
                        .map((t) => t.replaceAll('"', '').trim())
                        .where((t) => t.isNotEmpty)
                        .toList(),
                  );
                }
              }
            }
          }
        }
        return _calculateMostUsedTags(allProductTags, limit: limit);
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase getMostUsedTags query error: $e');
      }
    }

    // 3. In-memory local fallback store
    final localProducts = _localFallbackProducts.values.where(
      (p) => p.businessId == resolvedBusinessId,
    );
    return _calculateMostUsedTags(
      localProducts.map((p) => p.tags).toList(),
      limit: limit,
    );
  }

  static List<String> _calculateMostUsedTags(
    List<List<String>> productTagLists, {
    int limit = 8,
  }) {
    final Map<String, int> usageCount = {};
    final Map<String, String> displayNames = {};

    for (final tagList in productTagLists) {
      final seenInProduct = <String>{};
      for (final raw in tagList) {
        final trimmed = raw.trim();
        if (trimmed.isEmpty) continue;
        final lower = trimmed.toLowerCase();
        if (seenInProduct.add(lower)) {
          usageCount[lower] = (usageCount[lower] ?? 0) + 1;
          displayNames.putIfAbsent(lower, () => trimmed);
        }
      }
    }

    if (usageCount.isEmpty) return const [];

    final sortedKeys = usageCount.keys.toList()
      ..sort((a, b) {
        final countCmp = usageCount[b]!.compareTo(usageCount[a]!);
        if (countCmp != 0) return countCmp;
        final displayA = displayNames[a] ?? a;
        final displayB = displayNames[b] ?? b;
        return displayA.toLowerCase().compareTo(displayB.toLowerCase());
      });

    return sortedKeys.take(limit).map((k) => displayNames[k] ?? k).toList();
  }

  /// Returns count of variants grouped by product_id
  Future<Map<String, int>> getVariantCountsByProductId(
    List<String> productIds,
  ) async {
    final Map<String, int> counts = {for (final id in productIds) id: 0};
    if (productIds.isEmpty) return counts;

    final sb = client;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        const chunkSize = 50;
        for (var i = 0; i < productIds.length; i += chunkSize) {
          final chunk = productIds.sublist(
            i,
            i + chunkSize > productIds.length ? productIds.length : i + chunkSize,
          );
          final rows = await SupabasePagination.fetchAllPaged(
            (from, to) => sb
                .from('product_variants')
                .select('id, product_id')
                .inFilter('product_id', chunk)
                .order('id')
                .range(from, to),
            tag: 'ProductRepository',
            entity: 'product_variants_counts',
          );
          for (final r in rows) {
            final pid = r['product_id'] as String?;
            if (pid != null) {
              counts[pid] = (counts[pid] ?? 0) + 1;
            }
          }
        }
        return counts;
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase getVariantCountsByProductId error: $e');
      }
    }

    for (final id in productIds) {
      counts[id] = _localFallbackVariants[id]?.length ?? 0;
    }
    return counts;
  }

  Future<ProductVariant?> findVariantBySkuOrBarcode(
    String query, {
    String? businessId,
  }) async {
    final normalized = PostgrestFilterSanitizer.normalizeInput(query);
    if (normalized.isEmpty) return null;
    final sb = client;
    if (sb != null) {
      final resolvedBusinessId =
          (businessId?.trim().isNotEmpty ?? false)
              ? businessId!.trim()
              : CurrentBusinessService.instance.currentBusinessId?.trim();
      // Defense-in-depth (SEC-8): never query product_variants unscoped for
      // an authenticated multi-business session.
      if ((resolvedBusinessId == null || resolvedBusinessId.isEmpty) &&
          sb.auth.currentUser != null) {
        AppLogger.warn(
          'ProductRepository',
          'findVariantBySkuOrBarcode blocked: missing active businessId for authenticated user',
        );
        return null;
      }
      try {
        final filter = PostgrestFilterSanitizer.buildSkuOrBarcodeFilter(
          normalized,
        );
        var req = sb.from('product_variants').select();
        if (resolvedBusinessId != null && resolvedBusinessId.isNotEmpty) {
          req = req.eq('business_id', resolvedBusinessId);
        }
        final row = await req.or(filter).limit(1).maybeSingle();
        if (row != null) {
          return ProductVariant.fromJson(row);
        }
      } catch (e) {
        AppLogger.warn('ProductRepository', 'findVariantBySkuOrBarcode error: $e');
      }
    }
    return null;
  }

  static final Map<String, int> _testFallbackInventory = {};

  static Map<String, int> get localFallbackInventory =>
      Map.unmodifiable(_testFallbackInventory);

  @visibleForTesting
  static void setFallbackInventory(String key, int qty) {
    _testFallbackInventory[key] = qty;
  }

  @visibleForTesting
  static void addFallbackProduct(Product product) {
    _localFallbackProducts[product.id] = product;
  }

  @visibleForTesting
  static void addFallbackVariant(String productId, ProductVariant variant) {
    final list = _localFallbackVariants.putIfAbsent(productId, () => []);
    list.add(variant);
  }

  @visibleForTesting
  static void clearLocalState() {
    _localFallbackProducts.clear();
    _localFallbackVariants.clear();
    _testFallbackInventory.clear();
    _variantCounter = 0;
    _productCounter = 0;
  }

  static Map<String, Product> get localFallbackProducts =>
      Map.unmodifiable(_localFallbackProducts);

  static Map<String, List<ProductVariant>> get localFallbackVariants =>
      Map.unmodifiable(_localFallbackVariants);

  Future<ProductVariant> createVariant({
    required String productId,
    String? businessId,
    required String sku,
    String? barcode,
    String? color,
    String? colorOptionValueId,
    String? size,
    String? material,
    required int costPriceCents,
    required int retailPriceCents,
    String status = 'active',
    String? locationId,
    int initialStock = 0,
  }) async {
    final trimmedSku = sku.trim();
    if (trimmedSku.isEmpty) {
      throw ArgumentError('SKU cannot be empty.');
    }
    if (costPriceCents < 0) {
      throw ArgumentError('Cost price cannot be negative.');
    }
    if (retailPriceCents < 0) {
      throw ArgumentError('Selling price cannot be negative.');
    }

    final product = await getProduct(productId);
    if (product == null) {
      throw StateError('Parent product not found: $productId');
    }

    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? product.businessId;

    if (product.businessId != resolvedBusinessId) {
      throw StateError(
        'Cross-business violation: Cannot add variant to a product belonging to another business.',
      );
    }

    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to create product variants.',
      );
    }

    final sb = client;
    if (sb != null && sb.auth.currentUser != null) {
      final existingWithSku = await sb
          .from('product_variants')
          .select('id')
          .eq('product_id', productId)
          .eq('sku', trimmedSku)
          .maybeSingle();

      if (existingWithSku != null) {
        throw ArgumentError(
          'SKU "$trimmedSku" already exists for this product.',
        );
      }

      final insertData = {
        'product_id': productId,
        'sku': trimmedSku,
        'barcode': barcode?.trim().isEmpty == true ? null : barcode?.trim(),
        'color': color?.trim().isEmpty == true ? null : color?.trim(),
        'color_option_value_id': colorOptionValueId,
        'size': size?.trim().isEmpty == true ? null : size?.trim(),
        'material': material?.trim().isEmpty == true ? null : material?.trim(),
        'cost_price_cents': costPriceCents,
        'retail_price_cents': retailPriceCents,
        'status': status,
      };

      final row = await sb
          .from('product_variants')
          .insert(insertData)
          .select()
          .single();

      final created = ProductVariant.fromJson(row);

      if (initialStock > 0 && locationId != null && locationId.isNotEmpty) {
        try {
          await sb.rpc(
            'adjust_stock',
            params: {
              'payload': {
                'business_id': resolvedBusinessId,
                'location_id': locationId,
                'variant_id': created.id,
                'quantity_delta': initialStock,
                'reason': 'Opening Stock',
                'notes': 'Initial variant stock',
              },
            },
          );
        } catch (e) {
          AppLogger.warn('ProductRepository', 'Opening stock RPC error: $e');
        }
      }

      InventoryChangeNotifier.instance.notifyInventoryChanged();
      return created;
    }

    // In-memory fallback
    final variants = _localFallbackVariants.putIfAbsent(productId, () => []);
    if (variants.any((v) => v.sku.toLowerCase() == trimmedSku.toLowerCase())) {
      throw ArgumentError('SKU "$trimmedSku" already exists for this product.');
    }

    final variant = ProductVariant(
      id: 'var_${DateTime.now().microsecondsSinceEpoch}_${++_variantCounter}_$productId',
      productId: productId,
      sku: trimmedSku,
      barcode: barcode?.trim().isEmpty == true ? null : barcode?.trim(),
      color: color?.trim().isEmpty == true ? null : color?.trim(),
      colorOptionValueId: colorOptionValueId,
      size: size?.trim().isEmpty == true ? null : size?.trim(),
      material: material?.trim().isEmpty == true ? null : material?.trim(),
      costPriceCents: costPriceCents,
      retailPriceCents: retailPriceCents,
      status: status,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );

    variants.add(variant);

    if (initialStock > 0 && locationId != null && locationId.isNotEmpty) {
      _testFallbackInventory['${variant.id}_$locationId'] = initialStock;
      _testFallbackInventory['${productId}_$locationId'] =
          (_testFallbackInventory['${productId}_$locationId'] ?? 0) +
          initialStock;
    }

    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return variant;
  }

  Future<bool> checkSkuAvailable({
    required String sku,
    required String productId,
    String? excludeVariantId,
  }) async {
    final trimmedSku = PostgrestFilterSanitizer.normalizeInput(sku);
    if (trimmedSku.isEmpty) return false;

    final sb = client;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final skuPattern = PostgrestFilterSanitizer.buildExactRegexPattern(
          trimmedSku,
        );
        if (skuPattern == null) return false;
        var query = sb
            .from('product_variants')
            .select('id')
            .eq('product_id', productId)
            .imatchRegex('sku', skuPattern);
        if (excludeVariantId != null) {
          query = query.neq('id', excludeVariantId);
        }
        final res = await query.limit(1);
        return (res as List).isEmpty;
      } catch (_) {
        return true;
      }
    }

    final variants = _localFallbackVariants[productId] ?? [];
    return !variants.any(
      (v) =>
          v.id != excludeVariantId &&
          v.sku.toLowerCase() == trimmedSku.toLowerCase(),
    );
  }

  Future<ProductVariant> updateVariant({
    required String variantId,
    required String productId,
    String? businessId,
    String? sku,
    String? barcode,
    String? color,
    String? colorOptionValueId,
    String? size,
    String? material,
    int? costPriceCents,
    int? retailPriceCents,
    String? status,
    DateTime? expectedUpdatedAt,
  }) async {
    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to update product variants.',
      );
    }

    final trimmedSku = sku?.trim();
    if (trimmedSku != null && trimmedSku.isEmpty) {
      throw ArgumentError('SKU cannot be empty.');
    }
    if (costPriceCents != null && costPriceCents < 0) {
      throw ArgumentError('Cost price cannot be negative.');
    }
    if (retailPriceCents != null && retailPriceCents < 0) {
      throw ArgumentError('Selling price cannot be negative.');
    }

    if (trimmedSku != null) {
      final isAvail = await checkSkuAvailable(
        sku: trimmedSku,
        productId: productId,
        excludeVariantId: variantId,
      );
      if (!isAvail) {
        throw ArgumentError(
          'SKU "$trimmedSku" is already used by another variant of this product.',
        );
      }
    }

    final sb = client;
    if (sb != null && sb.auth.currentUser != null) {
      final updateData = <String, dynamic>{
        'updated_at': DateTime.now().toIso8601String(),
      };
      if (trimmedSku != null) updateData['sku'] = trimmedSku;
      if (barcode != null) {
        updateData['barcode'] = barcode.trim().isEmpty ? null : barcode.trim();
      }
      if (color != null) {
        updateData['color'] = color.trim().isEmpty ? null : color.trim();
      }
      if (colorOptionValueId != null) {
        updateData['color_option_value_id'] = colorOptionValueId;
      }
      if (size != null) {
        updateData['size'] = size.trim().isEmpty ? null : size.trim();
      }
      if (material != null) {
        updateData['material'] = material.trim().isEmpty
            ? null
            : material.trim();
      }
      if (costPriceCents != null)
        updateData['cost_price_cents'] = costPriceCents;
      if (retailPriceCents != null)
        updateData['retail_price_cents'] = retailPriceCents;
      if (status != null) updateData['status'] = status;

      var query = sb
          .from('product_variants')
          .update(updateData)
          .eq('id', variantId)
          .eq('product_id', productId);

      if (expectedUpdatedAt != null) {
        query = query.eq(
          'updated_at',
          expectedUpdatedAt.toUtc().toIso8601String(),
        );
      }

      final rows = await query.select();
      if ((rows as List).isEmpty) {
        final variants = await getProductVariants(productId);
        final existing = variants.firstWhereOrNull((v) => v.id == variantId);
        if (existing == null) {
          throw StateError('Variant not found: $variantId');
        }
        throw OptimisticLockException(
          'This variant was updated by someone else. Refresh to review the latest changes.',
          latestVariant: existing,
        );
      }

      final row = rows.first;
      InventoryChangeNotifier.instance.notifyInventoryChanged();
      return ProductVariant.fromJson(row);
    }

    // In-memory fallback
    final variants = _localFallbackVariants[productId] ?? [];
    final idx = variants.indexWhere((v) => v.id == variantId);
    if (idx < 0) {
      throw StateError('Variant not found: $variantId');
    }

    final old = variants[idx];
    if (expectedUpdatedAt != null && old.updatedAt != null) {
      if (old.updatedAt!.isAfter(expectedUpdatedAt)) {
        throw OptimisticLockException(
          'This variant was updated by someone else. Refresh to review the latest changes.',
          latestVariant: old,
        );
      }
    }

    final updated = old.copyWith(
      sku: trimmedSku ?? old.sku,
      barcode: barcode ?? old.barcode,
      color: color ?? old.color,
      colorOptionValueId: colorOptionValueId ?? old.colorOptionValueId,
      size: size ?? old.size,
      material: material ?? old.material,
      costPriceCents: costPriceCents ?? old.costPriceCents,
      retailPriceCents: retailPriceCents ?? old.retailPriceCents,
      status: status ?? old.status,
      updatedAt: DateTime.now(),
    );

    variants[idx] = updated;
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return updated;
  }

  Future<ProductVariant> disableVariant(
    String variantId, {
    String? productId,
    String? businessId,
    bool disable = true,
  }) async {
    String resolvedProductId = productId ?? '';
    if (resolvedProductId.isEmpty) {
      for (final entry in _localFallbackVariants.entries) {
        if (entry.value.any((v) => v.id == variantId)) {
          resolvedProductId = entry.key;
          break;
        }
      }
    }
    return updateVariant(
      variantId: variantId,
      productId: resolvedProductId,
      businessId: businessId,
      status: disable ? 'inactive' : 'active',
    );
  }

  Future<Product?> archiveProduct(
    String productId, {
    String? businessId,
  }) async {
    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to archive products.',
      );
    }
    final prod = await getProduct(productId, businessId: businessId);
    if (prod == null) {
      throw StateError('Product not found or not authorized for archiving.');
    }
    final sb = client;
    final resolvedBiz = businessId ?? prod.businessId;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb
            .from('products')
            .update({
              'status': 'archived',
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', productId);
        if (resolvedBiz.isNotEmpty) {
          query = query.eq('business_id', resolvedBiz);
        }
        final row = await query.select().single();
        final archived = Product.fromJson(row);
        _localFallbackProducts[productId] = archived;
        return archived;
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase archiveProduct error: $e');
        rethrow;
      }
    }
    final archived = prod.copyWith(status: 'archived');
    _localFallbackProducts[productId] = archived;
    return archived;
  }

  Future<Product?> updateProductStatus(
    String productId,
    String status, {
    String? businessId,
  }) async {
    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to update product status.',
      );
    }
    final prod = await getProduct(productId, businessId: businessId);
    if (prod == null) {
      throw StateError('Product not found or not authorized for status update.');
    }
    final sb = client;
    final resolvedBiz = businessId ?? prod.businessId;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb
            .from('products')
            .update({
              'status': status,
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', productId);
        if (resolvedBiz.isNotEmpty) {
          query = query.eq('business_id', resolvedBiz);
        }
        final row = await query.select().single();
        final updated = Product.fromJson(row);
        _localFallbackProducts[productId] = updated;
        return updated;
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase updateProductStatus error: $e');
        rethrow;
      }
    }
    final updated = prod.copyWith(status: status);
    _localFallbackProducts[productId] = updated;
    return updated;
  }

  Future<Product?> toggleTracking(
    String productId, {
    required bool trackStockLevels,
    String? businessId,
  }) async {
    if (!AuthorizationService.instance.can('inventory.manage')) {
      throw StateError(
        'Permission denied: inventory.manage required to manage product tracking.',
      );
    }
    final prod = await getProduct(productId, businessId: businessId);
    if (prod == null) {
      throw StateError('Product not found or not authorized for tracking change.');
    }
    final sb = client;
    final resolvedBiz = businessId ?? prod.businessId;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb
            .from('products')
            .update({
              'track_stock_levels': trackStockLevels,
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', productId);
        if (resolvedBiz.isNotEmpty) {
          query = query.eq('business_id', resolvedBiz);
        }
        final row = await query.select().single();
        final updated = Product.fromJson(row);
        _localFallbackProducts[productId] = updated;
        return updated;
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase toggleTracking error: $e');
        rethrow;
      }
    }
    final updated = prod.copyWith(trackStockLevels: trackStockLevels);
    _localFallbackProducts[productId] = updated;
    return updated;
  }

  Future<bool> deleteProduct(String productId, {String? businessId}) async {
    final sb = client;
    final resolvedBiz = businessId ?? await resolveCurrentBusinessId();
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb.from('products').delete().eq('id', productId);
        if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
          query = query.eq('business_id', resolvedBiz);
        }
        final deleted = await query.select();
        if ((deleted as List).isEmpty) {
          throw StateError('Product not found or not authorized for deletion.');
        }
        await sb.from('product_variants').delete().eq('product_id', productId);
      } catch (e) {
        AppLogger.warn('ProductRepository', 'Supabase deleteProduct error: $e');
        rethrow;
      }
    }
    _localFallbackProducts.remove(productId);
    _localFallbackVariants.remove(productId);
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return true;
  }

  Future<void> saveLowStockThresholds({
    required String productId,
    required int defaultThreshold,
    required String mode,
    List<Map<String, dynamic>> overrides = const [],
    String? businessId,
  }) async {
    final resolvedBizId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = client;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        await sb.rpc(
          'save_low_stock_thresholds',
          params: {
            'payload': {
              'business_id': resolvedBizId,
              'product_id': productId,
              'default_threshold': defaultThreshold,
              'mode': mode,
              'overrides': overrides,
            },
          },
        );
      } catch (e) {
        AppLogger.warn('ProductRepository', 'save_low_stock_thresholds RPC error: $e. Falling back to direct update.');
        try {
          await sb
              .from('products')
              .update({
                'low_stock_threshold': defaultThreshold,
                'updated_at': DateTime.now().toIso8601String(),
              })
              .eq('id', productId);

          if (mode == 'all') {
            await sb
                .from('product_variants')
                .update({'low_stock_threshold': null})
                .eq('product_id', productId);
          } else {
            for (final o in overrides) {
              final vId = o['variant_id'] as String?;
              final vVal = o['threshold'] as int?;
              if (vId != null) {
                await sb
                    .from('product_variants')
                    .update({'low_stock_threshold': vVal})
                    .eq('id', vId);
              }
            }
          }
        } catch (inner) {
          AppLogger.warn('ProductRepository', 'fallback direct update error: $inner');
        }
      }
    }

    if (_localFallbackProducts.containsKey(productId)) {
      _localFallbackProducts[productId] = _localFallbackProducts[productId]!
          .copyWith(lowStockThreshold: defaultThreshold);
    }
    if (_localFallbackVariants.containsKey(productId)) {
      final variants = _localFallbackVariants[productId]!;
      _localFallbackVariants[productId] = variants.map((v) {
        if (mode == 'all') {
          return v.copyWith(clearLowStockThreshold: true);
        } else {
          final overrideMatch = overrides.firstWhere(
            (o) => o['variant_id'] == v.id,
            orElse: () => <String, dynamic>{},
          );
          if (overrideMatch.isNotEmpty &&
              overrideMatch.containsKey('threshold')) {
            final t = overrideMatch['threshold'] as int?;
            if (t == null) {
              return v.copyWith(clearLowStockThreshold: true);
            }
            return v.copyWith(lowStockThreshold: t);
          }
          return v;
        }
      }).toList();
    }
    InventoryChangeNotifier.instance.notifyInventoryChanged();
  }

  static List<ProductVariant> getFallbackVariants(String productId) {
    return List.unmodifiable(_localFallbackVariants[productId] ?? []);
  }
}
