// ignore_for_file: deprecated_member_use, unused_field, use_build_context_synchronously
part of '../new_sale_view.dart';

class PosProduct implements CatalogSearchableItem {
  @override
  final String id;
  @override
  final String title;
  final String variantSubtitle;
  final String imageAsset;
  @override
  final int price;
  @override
  final int stockCount;
  final List<String> normalTags;
  final String highlightTag;
  final String? variantId;
  @override
  final String? sku;
  final int? costPrice;
  final String? taxCategory;
  final String? brandId;
  @override
  final String? brandName;
  final String? categoryId;
  @override
  final String? categoryName;
  final String? collectionId;
  @override
  final String? collectionName;
  @override
  final List<ProductVariant> variants;
  final int? priceMinor;
  final bool isCustom;

  const PosProduct({
    required this.id,
    required this.title,
    required this.variantSubtitle,
    required this.imageAsset,
    required this.price,
    required this.stockCount,
    required this.normalTags,
    required this.highlightTag,
    this.variantId,
    this.sku,
    this.costPrice,
    this.taxCategory,
    this.brandId,
    this.brandName,
    this.categoryId,
    this.categoryName,
    this.collectionId,
    this.collectionName,
    this.variants = const [],
    this.priceMinor,
    this.isCustom = false,
  });

  int get effectivePriceMinor => priceMinor ?? (price * 100);

  @override
  List<String> get tags => normalTags;

  @override
  bool get isActive => true;

  PosProduct copyWith({
    String? id,
    String? title,
    String? variantSubtitle,
    String? imageAsset,
    int? price,
    int? stockCount,
    List<String>? normalTags,
    String? highlightTag,
    String? variantId,
    String? sku,
    int? costPrice,
    String? taxCategory,
    String? brandId,
    String? brandName,
    String? categoryId,
    String? categoryName,
    String? collectionId,
    String? collectionName,
    List<ProductVariant>? variants,
    int? priceMinor,
    bool? isCustom,
  }) {
    return PosProduct(
      id: id ?? this.id,
      title: title ?? this.title,
      variantSubtitle: variantSubtitle ?? this.variantSubtitle,
      imageAsset: imageAsset ?? this.imageAsset,
      price: price ?? this.price,
      stockCount: stockCount ?? this.stockCount,
      normalTags: normalTags ?? this.normalTags,
      highlightTag: highlightTag ?? this.highlightTag,
      variantId: variantId ?? this.variantId,
      sku: sku ?? this.sku,
      costPrice: costPrice ?? this.costPrice,
      taxCategory: taxCategory ?? this.taxCategory,
      brandId: brandId ?? this.brandId,
      brandName: brandName ?? this.brandName,
      categoryId: categoryId ?? this.categoryId,
      categoryName: categoryName ?? this.categoryName,
      collectionId: collectionId ?? this.collectionId,
      collectionName: collectionName ?? this.collectionName,
      variants: variants ?? this.variants,
      priceMinor: priceMinor ?? this.priceMinor,
      isCustom: isCustom ?? this.isCustom,
    );
  }
}

enum SalesDiscountType { percentage, flat }

class SalesDiscountCalculator {
  /// Calculates the exact discount in integer minor currency units (paise/cents).
  static int calculateDiscountMinor({
    required int subtotalMinor,
    required SalesDiscountType type,
    required double inputValue,
  }) {
    if (inputValue <= 0 || subtotalMinor <= 0) return 0;
    if (type == SalesDiscountType.percentage) {
      final paise = ((subtotalMinor * inputValue) / 100).round();
      return paise > subtotalMinor ? subtotalMinor : paise;
    }
    final inputPaise = MoneyMinor.fromMajor(inputValue);
    return inputPaise > subtotalMinor ? subtotalMinor : inputPaise;
  }

  /// Calculates the discount in major currency units using exact integer minor math.
  static double calculateDiscountAmount({
    required double subtotal,
    required SalesDiscountType type,
    required double inputValue,
  }) {
    return MoneyMinor.toMajorDouble(
      calculateDiscountMinor(
        subtotalMinor: MoneyMinor.fromMajor(subtotal),
        type: type,
        inputValue: inputValue,
      ),
    );
  }

  /// Validates the input discount value. Returns null if valid, or an error message.
  static String? validateDiscount({
    required double subtotal,
    required SalesDiscountType type,
    required String text,
  }) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) {
      return 'Please enter a discount value';
    }
    final parsed = double.tryParse(trimmed);
    if (parsed == null) {
      return 'Enter a valid number';
    }
    if (parsed < 0) {
      return 'Discount cannot be negative';
    }
    if (parsed == 0) {
      return null;
    }
    if (subtotal <= 0) {
      return 'Discount cannot exceed the order subtotal.';
    }
    if (type == SalesDiscountType.percentage) {
      if (parsed > 100) {
        return 'Discount cannot exceed 100%';
      }
    } else {
      if (parsed > subtotal) {
        return 'Discount cannot exceed the order subtotal.';
      }
    }
    return null;
  }
}

class PosCartItem {
  final PosProduct product;
  int quantity;

  PosCartItem({required this.product, this.quantity = 1});

  int get totalItemPriceMinor => product.effectivePriceMinor * quantity;
  double get totalItemPrice => totalItemPriceMinor / 100.0;
}

enum SaleCatalogState {
  initializing,
  loading,
  readyWithData,
  readyEmpty,
  error,
}

enum SaleLocationState { loading, loaded, none }
