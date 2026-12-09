import '../../data/product_media_repository.dart';
import '../models/product_image_item.dart';
import '../models/product_variant.dart';

/// Authoritative shared resolver for color-aware product imagery across ThreadStock.
///
/// Hierarchy:
/// 1. Color-specific images matching the variant's color identity
///    (ordered with isColorPrimary first, then sortOrder, then createdAt)
/// 2. General product images (colorOptionValueId == null)
///    (ordered with isPrimary first, then sortOrder, then createdAt)
/// 3. Product placeholder / fallback
class ProductImageResolver {
  const ProductImageResolver._();

  /// Resolves all gallery images applicable to a specific variant or color.
  static List<ProductImageItem> resolveVariantImages({
    required List<ProductImageItem> images,
    String? colorOptionValueId,
    String? colorName,
    Map<String, String>? colorNameToOptionIdMap,
  }) {
    if (images.isEmpty) return const [];

    final targetColorOptionId = _resolveColorOptionId(
      colorOptionValueId: colorOptionValueId,
      colorName: colorName,
      colorNameToOptionIdMap: colorNameToOptionIdMap,
    );

    // 1. Color-specific images
    if (targetColorOptionId != null && targetColorOptionId.isNotEmpty) {
      final colorImages = images
          .where((img) => img.colorOptionValueId == targetColorOptionId)
          .toList();

      if (colorImages.isNotEmpty) {
        colorImages.sort((a, b) {
          if (a.isColorPrimary != b.isColorPrimary) {
            return a.isColorPrimary ? -1 : 1;
          }
          if (a.sortOrder != b.sortOrder) {
            return a.sortOrder.compareTo(b.sortOrder);
          }
          return a.createdAt.compareTo(b.createdAt);
        });
        return colorImages;
      }
    }

    // 2. Fallback: General product images (colorOptionValueId == null)
    final generalImages = images
        .where((img) => img.colorOptionValueId == null)
        .toList();

    if (generalImages.isNotEmpty) {
      generalImages.sort((a, b) {
        if (a.isPrimary != b.isPrimary) {
          return a.isPrimary ? -1 : 1;
        }
        if (a.sortOrder != b.sortOrder) {
          return a.sortOrder.compareTo(b.sortOrder);
        }
        return a.createdAt.compareTo(b.createdAt);
      });
      return generalImages;
    }

    // 3. Overall product images fallback
    final allSorted = List<ProductImageItem>.from(images);
    allSorted.sort((a, b) {
      if (a.isPrimary != b.isPrimary) {
        return a.isPrimary ? -1 : 1;
      }
      return a.sortOrder.compareTo(b.sortOrder);
    });
    return allSorted;
  }

  /// Resolves the single primary/representative image item for a variant or color.
  static ProductImageItem? resolveVariantPrimaryImage({
    required List<ProductImageItem> images,
    String? colorOptionValueId,
    String? colorName,
    Map<String, String>? colorNameToOptionIdMap,
  }) {
    if (images.isEmpty) return null;

    final targetColorOptionId = _resolveColorOptionId(
      colorOptionValueId: colorOptionValueId,
      colorName: colorName,
      colorNameToOptionIdMap: colorNameToOptionIdMap,
    );

    // If no color is selected (e.g. Product Card before color selection - Requirement 9):
    if (targetColorOptionId == null || targetColorOptionId.isEmpty) {
      // 1. Overall product primary image
      final overallPrimary = images.where((img) => img.isPrimary).firstOrNull;
      if (overallPrimary != null) return overallPrimary;

      // 2. If no overall primary exists: use the first valid color primary
      final firstColorPrimary = images
          .where((img) => img.isColorPrimary)
          .firstOrNull;
      if (firstColorPrimary != null) return firstColorPrimary;

      // 3. General images fallback
      final generalImages = images
          .where((img) => img.colorOptionValueId == null)
          .toList();
      if (generalImages.isNotEmpty) {
        generalImages.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        return generalImages.first;
      }

      return images.first;
    }

    // When a color is selected:
    // 1. Check color-specific primary or first color image
    final colorImages = images
        .where((img) => img.colorOptionValueId == targetColorOptionId)
        .toList();

    if (colorImages.isNotEmpty) {
      final colorPrimary = colorImages
          .where((img) => img.isColorPrimary)
          .firstOrNull;
      if (colorPrimary != null) return colorPrimary;

      colorImages.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      return colorImages.first;
    }

    // 2. Fallback to general product primary image
    final generalImages = images
        .where((img) => img.colorOptionValueId == null)
        .toList();

    if (generalImages.isNotEmpty) {
      final productPrimary = generalImages
          .where((img) => img.isPrimary)
          .firstOrNull;
      if (productPrimary != null) return productPrimary;

      generalImages.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      return generalImages.first;
    }

    // 3. Fallback to overall product primary or first image
    final anyPrimary = images.where((img) => img.isPrimary).firstOrNull;
    if (anyPrimary != null) return anyPrimary;

    return images.first;
  }

  /// Resolves the image URL or path for a variant or color.
  static String? resolveVariantImageUrl({
    required List<ProductImageItem> images,
    String? colorOptionValueId,
    String? colorName,
    Map<String, String>? colorNameToOptionIdMap,
  }) {
    final item = resolveVariantPrimaryImage(
      images: images,
      colorOptionValueId: colorOptionValueId,
      colorName: colorName,
      colorNameToOptionIdMap: colorNameToOptionIdMap,
    );
    return item?.remoteUrl ?? item?.path ?? item?.storagePath;
  }

  /// Convenience resolver directly for a ProductVariant.
  static ProductImageItem? resolveForVariant({
    required List<ProductImageItem> images,
    required ProductVariant variant,
    Map<String, String>? colorNameToOptionIdMap,
  }) {
    return resolveVariantPrimaryImage(
      images: images,
      colorOptionValueId: variant.colorOptionValueId,
      colorName: variant.color,
      colorNameToOptionIdMap: colorNameToOptionIdMap,
    );
  }

  static String? _resolveColorOptionId({
    String? colorOptionValueId,
    String? colorName,
    Map<String, String>? colorNameToOptionIdMap,
  }) {
    if (colorOptionValueId != null && colorOptionValueId.isNotEmpty) {
      return colorOptionValueId;
    }
    if (colorName != null &&
        colorNameToOptionIdMap != null &&
        colorName.isNotEmpty) {
      final norm = colorName.trim().toLowerCase();
      for (final entry in colorNameToOptionIdMap.entries) {
        if (entry.key.trim().toLowerCase() == norm) {
          return entry.value;
        }
      }
    }
    return null;
  }
}

/// Canonical shared media resolver for inventory products and variant galleries.
class ProductMediaResolver {
  const ProductMediaResolver._();

  /// Loads real media gallery items for a product from repository/cache.
  static Future<List<ProductImageItem>> loadProductGallery(
    String productId, {
    String? businessId,
  }
  ) async {
    final cached = ProductMediaRepository.instance.getMediaForProduct(
      productId,
      businessId: businessId,
    );
    if (cached.isNotEmpty) return cached;
    return await ProductMediaRepository.instance.loadProductMedia(
      productId: productId,
      businessId: businessId,
    );
  }

  /// Resolves the default/primary hero image for a product.
  /// Order (Requirement 9):
  /// 1. Product Primary
  /// 2. First Color Primary
  /// 3. First valid product media
  /// 4. null (fallback to placeholder)
  static Future<ProductImageItem?> resolveProductPrimary(
    String productId, {
    String? businessId,
  }) async {
    final images = await loadProductGallery(
      productId,
      businessId: businessId,
    );
    return resolveProductPrimaryFromImages(images);
  }

  static ProductImageItem? resolveProductPrimaryFromImages(
    List<ProductImageItem> images,
  ) {
    if (images.isEmpty) return null;
    // 1. Product Primary
    final productPrimary = images.where((img) => img.isPrimary).firstOrNull;
    if (productPrimary != null) return productPrimary;

    // 2. First Color Primary
    final colorPrimary = images.where((img) => img.isColorPrimary).firstOrNull;
    if (colorPrimary != null) return colorPrimary;

    // 3. First valid product media
    return images.first;
  }

  /// Resolves image for a specific color option value id using stable IDs.
  static Future<ProductImageItem?> resolveColorImage(
    String productId,
    String? colorOptionValueId,
  ) async {
    final images = await loadProductGallery(productId);
    return resolveColorImageFromImages(images, colorOptionValueId);
  }

  static ProductImageItem? resolveColorImageFromImages(
    List<ProductImageItem> images,
    String? colorOptionValueId,
  ) {
    if (images.isEmpty) return null;
    if (colorOptionValueId != null && colorOptionValueId.isNotEmpty) {
      final colorImages = images
          .where((img) => img.colorOptionValueId == colorOptionValueId)
          .toList();
      if (colorImages.isNotEmpty) {
        final colorPrimary = colorImages
            .where((img) => img.isColorPrimary)
            .firstOrNull;
        if (colorPrimary != null) return colorPrimary;
        colorImages.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
        return colorImages.first;
      }
    }

    // Fallback: General product primary, or first general image
    final generalImages = images
        .where((img) => img.colorOptionValueId == null)
        .toList();
    if (generalImages.isNotEmpty) {
      final generalPrimary = generalImages
          .where((img) => img.isPrimary)
          .firstOrNull;
      if (generalPrimary != null) return generalPrimary;
      generalImages.sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
      return generalImages.first;
    }

    return resolveProductPrimaryFromImages(images);
  }

  /// Resolves image for a specific variant using stable IDs.
  static Future<ProductImageItem?> resolveVariantImage(
    String productId,
    String variantId, {
    List<ProductVariant>? variants,
  }) async {
    final images = await loadProductGallery(productId);
    ProductVariant? targetVariant;
    if (variants != null) {
      targetVariant = variants.where((v) => v.id == variantId).firstOrNull;
    }
    if (targetVariant != null) {
      return resolveVariantImageFromImages(images, targetVariant);
    }
    return resolveProductPrimaryFromImages(images);
  }

  static ProductImageItem? resolveVariantImageFromImages(
    List<ProductImageItem> images,
    ProductVariant variant,
  ) {
    if (images.isEmpty) return null;
    if (variant.colorOptionValueId != null &&
        variant.colorOptionValueId!.isNotEmpty) {
      return resolveColorImageFromImages(images, variant.colorOptionValueId);
    }
    if (variant.color != null && variant.color!.isNotEmpty) {
      return ProductImageResolver.resolveVariantPrimaryImage(
        images: images,
        colorName: variant.color,
      );
    }
    return resolveProductPrimaryFromImages(images);
  }
}
