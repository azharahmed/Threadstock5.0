import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/storage/signed_media_url_service.dart';
import '../domain/models/product_image_item.dart';
import 'package:threadstock/core/logging/app_logger.dart';

abstract interface class ProductMediaUploadOperations {
  Future<void> uploadObject({
    required String storagePath,
    required Uint8List bytes,
    required String contentType,
  });

  String getPublicUrl(String storagePath);

  Future<void> demoteProductPrimary({
    required String businessId,
    required String productId,
  });

  Future<void> demoteColorPrimary({
    required String businessId,
    required String productId,
    required String colorOptionValueId,
  });

  Future<Map<String, dynamic>?> insertMetadata(
    Map<String, dynamic> payload,
  );

  Future<void> removeObject(String storagePath);
}

class ProductMediaUploadException implements Exception {
  const ProductMediaUploadException({
    required this.itemId,
    required this.businessId,
    required this.productId,
    required this.storagePath,
    required this.operation,
    required this.originalError,
    required this.cleanupAttempted,
    this.cleanupError,
  });

  final String itemId;
  final String businessId;
  final String productId;
  final String storagePath;
  final String operation;
  final Object originalError;
  final bool cleanupAttempted;
  final Object? cleanupError;

  bool get storageObjectMayRemain => cleanupError != null;

  String get displayMessage => cleanupError == null
      ? 'Image $operation failed. The uploaded object was removed.'
      : 'Image $operation failed. Storage cleanup also failed; the object may remain at $storagePath.';

  @override
  String toString() =>
      'ProductMediaUploadException(item=$itemId, business=$businessId, product=$productId, path=$storagePath, operation=$operation, cleanupFailed=${cleanupError != null})';
}

class _SupabaseProductMediaUploadOperations
    implements ProductMediaUploadOperations {
  const _SupabaseProductMediaUploadOperations(this.client);

  final SupabaseClient client;

  @override
  Future<void> uploadObject({
    required String storagePath,
    required Uint8List bytes,
    required String contentType,
  }) async {
    await client.storage.from('product-media').uploadBinary(
      storagePath,
      bytes,
      fileOptions: FileOptions(contentType: contentType, upsert: true),
    );
  }

  @override
  String getPublicUrl(String storagePath) =>
      client.storage.from('product-media').getPublicUrl(storagePath);

  @override
  Future<void> demoteProductPrimary({
    required String businessId,
    required String productId,
  }) async {
    await client
        .from('product_media')
        .update({'is_primary': false})
        .eq('business_id', businessId)
        .eq('product_id', productId);
  }

  @override
  Future<void> demoteColorPrimary({
    required String businessId,
    required String productId,
    required String colorOptionValueId,
  }) async {
    await client
        .from('product_media')
        .update({'is_color_primary': false})
        .eq('business_id', businessId)
        .eq('product_id', productId)
        .eq('color_option_value_id', colorOptionValueId);
  }

  @override
  Future<Map<String, dynamic>?> insertMetadata(
    Map<String, dynamic> payload,
  ) async {
    final row = await client
        .from('product_media')
        .insert(payload)
        .select()
        .maybeSingle();
    return row;
  }

  @override
  Future<void> removeObject(String storagePath) async {
    await client.storage.from('product-media').remove([storagePath]);
  }
}

class ProductMediaRepository {
  final SupabaseClient? client;
  final ProductMediaUploadOperations? uploadOperations;

  ProductMediaRepository({this.client, this.uploadOperations});

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static final ProductMediaRepository instance = ProductMediaRepository();

  static const int maxFileSizeBytes = 10 * 1024 * 1024; // 10MB
  static const List<String> allowedExtensions = ['png', 'jpg', 'jpeg', 'webp'];

  /// In-memory fallback for testing / offline preview
  static final Map<String, List<ProductImageItem>> _fallbackMediaByProduct = {};

  String _cacheKey(String productId, String? businessId) {
    final scopeBusinessId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    return '${scopeBusinessId ?? ''}::$productId';
  }

  List<ProductImageItem> getMediaForProduct(
    String productId, {
    String? businessId,
  }) {
    final scopeBusinessId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    return _fallbackMediaByProduct[_cacheKey(productId, scopeBusinessId)] ?? [];
  }

  /// Picks one or more image files using the native file picker
  Future<List<ProductImageItem>> pickImages({bool allowMultiple = true}) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
      allowMultiple: allowMultiple,
      withData: true,
    );

    if (result == null || result.files.isEmpty) {
      return [];
    }

    final items = <ProductImageItem>[];
    for (final file in result.files) {
      if (file.size > maxFileSizeBytes) {
        throw ArgumentError(
          'Image "${file.name}" exceeds the 10MB limit (${(file.size / (1024 * 1024)).toStringAsFixed(1)}MB).',
        );
      }

      final ext = file.extension?.toLowerCase() ?? '';
      if (!allowedExtensions.contains(ext)) {
        throw ArgumentError(
          'File "${file.name}" is not a supported format. Please upload PNG, JPG, or WEBP.',
        );
      }

      items.add(
        ProductImageItem(
          id: 'img_${DateTime.now().millisecondsSinceEpoch}_${items.length}',
          name: file.name,
          size: file.size,
          bytes: file.bytes,
          path: file.path,
          createdAt: DateTime.now(),
        ),
      );
    }

    return items;
  }

  /// Uploads an image to Supabase Storage bucket 'product-media'
  Future<ProductImageItem> uploadImage({
    required ProductImageItem item,
    required String businessId,
    required String productId,
    bool isPrimary = false,
    String? colorOptionValueId,
    bool isColorPrimary = false,
    int sortOrder = 0,
  }) async {
    return uploadProductMedia(
      item: item,
      businessId: businessId,
      productId: productId,
      isPrimary: isPrimary,
      colorOptionValueId: colorOptionValueId,
      isColorPrimary: isColorPrimary,
      sortOrder: sortOrder,
    );
  }

  /// Uploads product media with color association and primary state.
  Future<ProductImageItem> uploadProductMedia({
    required ProductImageItem item,
    required String businessId,
    required String productId,
    bool isPrimary = false,
    String? colorOptionValueId,
    bool isColorPrimary = false,
    int sortOrder = 0,
  }) async {
    final sb = _resolvedClient;
    final operations = uploadOperations ??
      (sb != null && sb.auth.currentUser != null
        ? _SupabaseProductMediaUploadOperations(sb)
        : null);
    final storagePath = SignedMediaUrlService.buildProductMediaPath(
      businessId: businessId,
      productId: productId,
      fileName: item.name,
    );

    final resolvedColorOptionId = colorOptionValueId ?? item.colorOptionValueId;
    final effectiveIsPrimary = isPrimary || item.isPrimary;
    final effectiveIsColorPrimary = isColorPrimary || item.isColorPrimary;

    if (operations != null) {
      if (item.bytes == null) {
        throw ArgumentError('Image bytes are required for upload.');
      }
      var operation = 'storage upload';
      try {
        await operations.uploadObject(
          storagePath: storagePath,
          bytes: item.bytes!,
          contentType: _getMimeType(item.name),
        );
        final accessUrl = (uploadOperations == null && sb != null)
            ? await SignedMediaUrlService.instance.resolveUrl(
                client: sb,
                storagePath: storagePath,
              )
            : operations.getPublicUrl(storagePath);

        // Demote existing primaries if needed
        if (effectiveIsPrimary) {
          operation = 'primary image update';
          await operations.demoteProductPrimary(
            businessId: businessId,
            productId: productId,
          );
        }
        if (effectiveIsColorPrimary && resolvedColorOptionId != null) {
          operation = 'color primary image update';
          await operations.demoteColorPrimary(
            businessId: businessId,
            productId: productId,
            colorOptionValueId: resolvedColorOptionId,
          );
        }

        // Record in product_media table
        final insertPayload = <String, dynamic>{
          'business_id': businessId,
          'product_id': productId,
          'storage_path': storagePath,
          'media_type': 'image',
          'is_primary': effectiveIsPrimary,
          'color_option_value_id': resolvedColorOptionId,
          'is_color_primary': effectiveIsColorPrimary,
          'sort_order': sortOrder != 0 ? sortOrder : item.sortOrder,
          'alt_text': item.name,
        };

        operation = 'metadata save';
        final inserted = await operations.insertMetadata(insertPayload);

        return item.copyWith(
          id: inserted != null && inserted['id'] != null
              ? inserted['id'].toString()
              : item.id,
          storagePath: storagePath,
          remoteUrl: accessUrl,
          isPrimary: effectiveIsPrimary,
          colorOptionValueId: resolvedColorOptionId,
          isColorPrimary: effectiveIsColorPrimary,
          sortOrder: sortOrder != 0 ? sortOrder : item.sortOrder,
        );
      } catch (e) {
        Object? cleanupError;
        try {
          await operations.removeObject(storagePath);
        } catch (error) {
          cleanupError = error;
        }
        AppLogger.debug('ProductMediaRepository', 'uploadFailure business=$businessId product=$productId path=$storagePath operation=$operation cleanupFailed=${cleanupError != null}');
        throw ProductMediaUploadException(
          itemId: item.id,
          businessId: businessId,
          productId: productId,
          storagePath: storagePath,
          operation: operation,
          originalError: e,
          cleanupAttempted: true,
          cleanupError: cleanupError,
        );
      }
    }

    if (sb != null && sb.auth.currentUser == null) {
      throw StateError('Sign in before uploading product images.');
    }

    // Local fallback
    final list = _fallbackMediaByProduct.putIfAbsent(
      _cacheKey(productId, businessId),
      () => [],
    );
    if (effectiveIsPrimary) {
      for (int i = 0; i < list.length; i++) {
        list[i] = list[i].copyWith(isPrimary: false);
      }
    }
    if (effectiveIsColorPrimary && resolvedColorOptionId != null) {
      for (int i = 0; i < list.length; i++) {
        if (list[i].colorOptionValueId == resolvedColorOptionId) {
          list[i] = list[i].copyWith(isColorPrimary: false);
        }
      }
    }

    final uploaded = item.copyWith(
      isPrimary: effectiveIsPrimary,
      colorOptionValueId: resolvedColorOptionId,
      isColorPrimary: effectiveIsColorPrimary,
      sortOrder: sortOrder != 0 ? sortOrder : item.sortOrder,
    );
    list.add(uploaded);
    return uploaded;
  }

  /// Assigns or unassigns media to a color option.
  Future<void> assignMediaToColor({
    required String mediaId,
    required String productId,
    String? colorOptionValueId,
    String? businessId,
  }) async {
    final sb = _resolvedClient;
    final resolvedBiz =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var updateQuery = sb
            .from('product_media')
            .update({
              'color_option_value_id': colorOptionValueId,
              'is_color_primary': false,
            })
            .eq('id', mediaId)
            .eq('product_id', productId);
        if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
          updateQuery = updateQuery.eq('business_id', resolvedBiz);
        }
        final updated = await updateQuery.select();
        if ((updated as List).isEmpty) {
          throw StateError('Media not found or not authorized to assign color.');
        }
      } catch (e) {
        AppLogger.warn('ProductMediaRepository', 'assignMediaToColor remote error: $e');
        rethrow;
      }
    }

    final list = _fallbackMediaByProduct[_cacheKey(productId, resolvedBiz)];
    if (list != null) {
      final idx = list.indexWhere((m) => m.id == mediaId);
      if (idx >= 0) {
        list[idx] = list[idx].copyWith(
          colorOptionValueId: colorOptionValueId,
          clearColor: colorOptionValueId == null,
          isColorPrimary: false,
        );
      }
    }
  }

  /// Sets the product-level overall primary image, demoting any other.
  Future<void> setProductPrimary({
    required String mediaId,
    required String productId,
    String? businessId,
  }) async {
    final sb = _resolvedClient;
    final resolvedBiz =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var checkQuery = sb
            .from('product_media')
            .select()
            .eq('id', mediaId)
            .eq('product_id', productId);
        if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
          checkQuery = checkQuery.eq('business_id', resolvedBiz);
        }
        final mediaRows = await checkQuery.limit(1);
        if ((mediaRows as List).isEmpty) {
          throw StateError('Media not found or not authorized to set as primary.');
        }
        final target = mediaRows.first;

        bool rpcSucceeded = false;
        try {
          await sb.rpc('save_product_media', params: {
            'payload': {
              'product_id': productId,
              'business_id': resolvedBiz,
              'items': [
                {
                  'id': target['id'],
                  'storage_path': target['storage_path'],
                  'name': target['alt_text'] ?? 'Product Image',
                  'is_primary': true,
                  'color_option_value_id': target['color_option_value_id'],
                  'is_color_primary': target['is_color_primary'] ?? false,
                  'sort_order': target['sort_order'] ?? 0,
                }
              ]
            }
          });
          rpcSucceeded = true;
        } on PostgrestException catch (pe) {
          final isMissingRpc =
              pe.code == 'PGRST202' ||
              pe.code == '42883' ||
              pe.message.toLowerCase().contains('could not find the function');
          if (!isMissingRpc) {
            rethrow;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('ProductMediaRepository', 'Handled exception in operation', error, stackTrace);
        }

        if (!rpcSucceeded) {
          var demoteQuery = sb
              .from('product_media')
              .update({'is_primary': false})
              .eq('product_id', productId);
          if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
            demoteQuery = demoteQuery.eq('business_id', resolvedBiz);
          }
          await demoteQuery;

          var promoteQuery = sb
              .from('product_media')
              .update({'is_primary': true})
              .eq('id', mediaId)
              .eq('product_id', productId);
          if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
            promoteQuery = promoteQuery.eq('business_id', resolvedBiz);
          }
          final promoted = await promoteQuery.select();
          if ((promoted as List).isEmpty) {
            throw StateError('Media not found or not authorized to set as primary.');
          }
        }
      } catch (e) {
        AppLogger.warn('ProductMediaRepository', 'setProductPrimary error: $e');
        rethrow;
      }
    }

    final list = _fallbackMediaByProduct[_cacheKey(productId, resolvedBiz)];
    if (list != null) {
      for (int i = 0; i < list.length; i++) {
        list[i] = list[i].copyWith(isPrimary: list[i].id == mediaId);
      }
    }
  }

  /// Sets the primary image for a specific color option value, demoting others for that color.
  Future<void> setColorPrimary({
    required String mediaId,
    required String productId,
    required String colorOptionValueId,
    String? businessId,
  }) async {
    final sb = _resolvedClient;
    final resolvedBiz =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var checkQuery = sb
            .from('product_media')
            .select()
            .eq('id', mediaId)
            .eq('product_id', productId);
        if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
          checkQuery = checkQuery.eq('business_id', resolvedBiz);
        }
        final mediaRows = await checkQuery.limit(1);
        if ((mediaRows as List).isEmpty) {
          throw StateError('Media not found or not authorized to set as color primary.');
        }
        final target = mediaRows.first;

        bool rpcSucceeded = false;
        try {
          await sb.rpc('save_product_media', params: {
            'payload': {
              'product_id': productId,
              'business_id': resolvedBiz,
              'items': [
                {
                  'id': target['id'],
                  'storage_path': target['storage_path'],
                  'name': target['alt_text'] ?? 'Product Image',
                  'is_primary': target['is_primary'] ?? false,
                  'color_option_value_id': colorOptionValueId,
                  'is_color_primary': true,
                  'sort_order': target['sort_order'] ?? 0,
                }
              ]
            }
          });
          rpcSucceeded = true;
        } on PostgrestException catch (pe) {
          final isMissingRpc =
              pe.code == 'PGRST202' ||
              pe.code == '42883' ||
              pe.message.toLowerCase().contains('could not find the function');
          if (!isMissingRpc) {
            rethrow;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('ProductMediaRepository', 'Handled exception in operation', error, stackTrace);
        }

        if (!rpcSucceeded) {
          var demoteQuery = sb
              .from('product_media')
              .update({'is_color_primary': false})
              .eq('product_id', productId)
              .eq('color_option_value_id', colorOptionValueId);
          if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
            demoteQuery = demoteQuery.eq('business_id', resolvedBiz);
          }
          await demoteQuery;

          var promoteQuery = sb
              .from('product_media')
              .update({'is_color_primary': true})
              .eq('id', mediaId)
              .eq('product_id', productId);
          if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
            promoteQuery = promoteQuery.eq('business_id', resolvedBiz);
          }
          final promoted = await promoteQuery.select();
          if ((promoted as List).isEmpty) {
            throw StateError('Media not found or not authorized to set as color primary.');
          }
        }
      } catch (e) {
        AppLogger.warn('ProductMediaRepository', 'setColorPrimary error: $e');
        rethrow;
      }
    }

    final list = _fallbackMediaByProduct[_cacheKey(productId, resolvedBiz)];
    if (list != null) {
      for (int i = 0; i < list.length; i++) {
        if (list[i].colorOptionValueId == colorOptionValueId) {
          list[i] = list[i].copyWith(isColorPrimary: list[i].id == mediaId);
        }
      }
    }
  }

  /// Updates media sort order.
  Future<void> reorderMedia({
    required String productId,
    required List<String> orderedMediaIds,
    String? businessId,
  }) async {
    final sb = _resolvedClient;
    final resolvedBiz =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        for (int i = 0; i < orderedMediaIds.length; i++) {
          var updateQuery = sb
              .from('product_media')
              .update({'sort_order': i})
              .eq('id', orderedMediaIds[i])
              .eq('product_id', productId);
          if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
            updateQuery = updateQuery.eq('business_id', resolvedBiz);
          }
          await updateQuery;
        }
      } catch (e) {
        AppLogger.warn('ProductMediaRepository', 'reorderMedia error: $e');
        rethrow;
      }
    }

    final list = _fallbackMediaByProduct[_cacheKey(productId, resolvedBiz)];
    if (list != null) {
      for (int i = 0; i < orderedMediaIds.length; i++) {
        final id = orderedMediaIds[i];
        final idx = list.indexWhere((m) => m.id == id);
        if (idx >= 0) {
          list[idx] = list[idx].copyWith(sortOrder: i);
        }
      }
    }
  }

  /// Removes media record and underlying storage object.
  Future<void> removeMedia({
    required String mediaId,
    required String productId,
    String? storagePath,
    String? businessId,
  }) async {
    final sb = _resolvedClient;
    final resolvedBiz =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (sb != null && sb.auth.currentUser != null) {
      if (storagePath != null && storagePath.isNotEmpty) {
        if (resolvedBiz != null &&
            resolvedBiz.isNotEmpty &&
            !storagePath.startsWith('$resolvedBiz/$productId/')) {
          throw StateError(
            'Security violation: storagePath does not match business and product boundaries.',
          );
        }
      }
      try {
        var deleteQuery = sb
            .from('product_media')
            .delete()
            .eq('id', mediaId)
            .eq('product_id', productId);
        if (resolvedBiz != null && resolvedBiz.isNotEmpty) {
          deleteQuery = deleteQuery.eq('business_id', resolvedBiz);
        }
        final deleted = await deleteQuery.select();
        final wasDeleted = (deleted as List).isNotEmpty;

        if (storagePath != null && storagePath.isNotEmpty) {
          SignedMediaUrlService.instance.evict(storagePath);
          try {
            await sb.storage.from('product-media').remove([storagePath]);
          } catch (storageErr) {
            AppLogger.warn('ProductMediaRepository', 'removeMedia storage removal error: $storageErr');
          }
        } else if (!wasDeleted) {
          throw StateError('Media not found or not authorized for deletion.');
        }
      } catch (e) {
        AppLogger.warn('ProductMediaRepository', 'removeMedia error: $e');
        rethrow;
      }
    }

    final list = _fallbackMediaByProduct[_cacheKey(productId, resolvedBiz)];
    if (list != null) {
      list.removeWhere((m) => m.id == mediaId);
    }
  }

  /// Loads all product media items for a product.
  Future<List<ProductImageItem>> loadProductMedia({
    required String productId,
    String? businessId,
  }) async {
    final scopeBusinessId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var mediaQuery = sb
            .from('product_media')
            .select()
          .eq('product_id', productId);
        if (scopeBusinessId != null && scopeBusinessId.isNotEmpty) {
          mediaQuery = mediaQuery.eq('business_id', scopeBusinessId);
        }
        final rows = await mediaQuery
          .order('sort_order', ascending: true)
          .order('created_at', ascending: true)
          .limit(100);

        final rowList = (rows as List).cast<Map<String, dynamic>>();
        final pathsToResolve = <String>[];
        for (final r in rowList) {
          final sp = r['storage_path'] as String?;
          if (sp != null && sp.isNotEmpty) {
            pathsToResolve.add(sp);
          }
        }
        final signedUrls = pathsToResolve.isEmpty
            ? const <String, String>{}
            : await SignedMediaUrlService.instance.resolveUrls(
                client: sb,
                storagePaths: pathsToResolve,
              );

        final items = rowList.map((r) {
          final item = ProductImageItem.fromStorageJson(r);
          final sp = r['storage_path'] as String?;
          if (sp != null &&
              sp.isNotEmpty &&
              (item.remoteUrl == null || item.remoteUrl!.isEmpty)) {
            final resolvedUrl = signedUrls[sp];
            if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
              return item.copyWith(remoteUrl: resolvedUrl);
            }
          }
          return item;
        }).toList();

        if (items.isNotEmpty) {
            _fallbackMediaByProduct[_cacheKey(productId, scopeBusinessId)] =
              items;
          return items;
        }
      } catch (e) {
        AppLogger.warn('ProductMediaRepository', 'loadProductMedia error: $e');
      }
    }

    return _fallbackMediaByProduct[_cacheKey(productId, scopeBusinessId)] ??
      [];
  }

  String _getMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  @visibleForTesting
  static void clearLocalState() {
    _fallbackMediaByProduct.clear();
  }
}
