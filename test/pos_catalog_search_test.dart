import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/catalog/data/catalog_search_repository.dart';
import 'package:threadstock/features/catalog/domain/models/catalog_search_query.dart';
import 'package:threadstock/features/catalog/domain/models/catalog_search_result.dart';
import 'package:threadstock/features/inventory/domain/models/product_variant.dart';

class TestSearchProduct implements CatalogSearchableItem {
  @override
  final String id;
  @override
  final String title;
  @override
  final String? sku;
  @override
  final List<String> tags;
  @override
  final String? brandName;
  @override
  final String? categoryName;
  @override
  final String? collectionName;
  @override
  final List<ProductVariant> variants;
  @override
  final int stockCount;
  @override
  final int price;
  @override
  final bool isActive;

  TestSearchProduct({
    required this.id,
    required this.title,
    this.sku,
    this.tags = const [],
    this.brandName,
    this.categoryName,
    this.collectionName,
    this.variants = const [],
    this.stockCount = 10,
    this.price = 100,
    this.isActive = true,
  });
}

void main() {
  late CatalogSearchRepository repo;
  late List<TestSearchProduct> catalog;

  setUp(() {
    repo = CatalogSearchRepository();

    final v1 = ProductVariant(
      id: 'var_linen_black_m',
      productId: 'prod_shirt',
      sku: 'SHIRT-BLK-M',
      barcode: '8901234567890',
      color: 'Black',
      size: 'M',
      costPriceCents: 5000,
      retailPriceCents: 15000,
    );

    final v2 = ProductVariant(
      id: 'var_linen_white_l',
      productId: 'prod_shirt',
      sku: 'SHIRT-WHT-L',
      barcode: '8901234567891',
      color: 'White',
      size: 'L',
      costPriceCents: 5000,
      retailPriceCents: 15000,
    );

    final v3 = ProductVariant(
      id: 'var_trouser_navy_32',
      productId: 'prod_trouser',
      sku: 'TRS-NVY-32',
      barcode: '8909999999999',
      color: 'Navy',
      size: '32',
      costPriceCents: 8000,
      retailPriceCents: 24000,
    );

    catalog = [
      TestSearchProduct(
        id: 'prod_shirt',
        title: 'Classic Linen Shirt',
        sku: 'SHIRT-ROOT',
        tags: ['Formal', 'Linen', 'Summer Essentials'],
        brandName: 'Threadstock Originals',
        categoryName: 'Shirts',
        collectionName: 'Summer 2026',
        variants: [v1, v2],
        stockCount: 25,
        price: 150,
      ),
      TestSearchProduct(
        id: 'prod_trouser',
        title: 'Tailored Wool Trousers',
        sku: 'TRS-ROOT',
        tags: ['Formal', 'Wool', 'Winter'],
        brandName: 'Threadstock Tailored',
        categoryName: 'Trousers',
        collectionName: 'Winter 2026',
        variants: [v3],
        stockCount: 8,
        price: 240,
      ),
      TestSearchProduct(
        id: 'prod_jacket',
        title: 'Casual Denim Jacket',
        sku: 'JKT-DNM-01',
        tags: ['Denim', 'Casual', 'Outerwear'],
        brandName: 'Threadstock Denim',
        categoryName: 'Jackets',
        collectionName: 'All Season',
        variants: [],
        stockCount: 0,
        price: 320,
      ),
    ];
  });

  group('CatalogSearchRepository - In-Memory Search Engine', () {
    test(
      'Exact Barcode Match has highest priority and identifies matched variant',
      () {
        final result = repo.searchInMemory<TestSearchProduct>(
          catalog: catalog,
          query: const CatalogSearchQuery(query: '8901234567890'),
        );

        expect(result.items.length, 1);
        final match = result.items.first;
        expect(match.item.id, 'prod_shirt');
        expect(match.matchReason, CatalogMatchReason.exactBarcode);
        expect(match.matchScore, 1000);
        expect(match.matchedVariant?.id, 'var_linen_black_m');
        expect(match.matchedVariant?.sku, 'SHIRT-BLK-M');
      },
    );

    test('Exact SKU Match on Variant resolves to variant', () {
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(query: 'SHIRT-WHT-L'),
      );

      expect(result.items.isNotEmpty, true);
      final match = result.items.first;
      expect(match.item.id, 'prod_shirt');
      expect(match.matchReason, CatalogMatchReason.exactSku);
      expect(match.matchedVariant?.id, 'var_linen_white_l');
    });

    test('Partial SKU / Prefix SKU matches correctly', () {
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(query: 'TRS-'),
      );

      expect(result.items.length, 1);
      expect(result.items.first.item.id, 'prod_trouser');
      expect(result.items.first.matchScore, greaterThan(150));
    });

    test('Title prefix and full word match finds product', () {
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(query: 'Classic Linen'),
      );

      expect(result.items.isNotEmpty, true);
      expect(result.items.first.item.id, 'prod_shirt');
    });

    test('Multi-token queries across title and variant attributes', () {
      // "shirt white" matches shirt product with White variant
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(query: 'shirt white'),
      );

      expect(result.items.isNotEmpty, true);
      final match = result.items.first;
      expect(match.item.id, 'prod_shirt');
      expect(match.matchedVariant?.color, 'White');
    });

    test('Tag matches work for exact and partial tags', () {
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(query: 'Summer Essentials'),
      );

      expect(result.items.isNotEmpty, true);
      expect(result.items.first.item.id, 'prod_shirt');
      expect(result.items.first.matchReason, CatalogMatchReason.tagExact);
    });

    test('Filter by category and color works together', () {
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(category: 'Shirts', color: 'Black'),
      );

      expect(result.items.length, 1);
      expect(result.items.first.item.id, 'prod_shirt');
      expect(result.items.first.matchedVariant?.color, 'Black');
    });

    test('Out of stock filtering via query', () {
      final inStockResult = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(sortBy: 'In Stock First'),
      );

      // Shirts (stock 25) and Trousers (stock 8) should be before Jacket (stock 0)
      expect(inStockResult.items.first.item.stockCount, greaterThan(0));
      expect(inStockResult.items.last.item.id, 'prod_jacket');
    });

    test('Sorting by Price: Low to High and High to Low', () {
      final lowToHigh = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(sortBy: 'Price: Low to High'),
      );
      expect(lowToHigh.items.map((i) => i.item.price).toList(), [
        150,
        240,
        320,
      ]);

      final highToLow = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(sortBy: 'Price: High to Low'),
      );
      expect(highToLow.items.map((i) => i.item.price).toList(), [
        320,
        240,
        150,
      ]);
    });

    test('Sorting Alphabetical (Name: A to Z)', () {
      final alpha = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(sortBy: 'Name: A to Z'),
      );
      expect(alpha.items.map((i) => i.item.title).toList(), [
        'Casual Denim Jacket',
        'Classic Linen Shirt',
        'Tailored Wool Trousers',
      ]);
    });

    test('Non-matching query returns empty result list', () {
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(query: 'NonExistentProductQueryXYZ'),
      );
      expect(result.items.isEmpty, true);
      expect(result.totalCount, 0);
    });

    test('SKU contains / substring matching works', () {
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(query: 'BLK-M'),
      );
      expect(result.items.length, 1);
      expect(result.items.first.item.id, 'prod_shirt');
      expect(result.items.first.matchedVariant?.sku, 'SHIRT-BLK-M');
    });

    test('Barcode scan produces single match with exactBarcode reason', () {
      final result = repo.searchInMemory<TestSearchProduct>(
        catalog: catalog,
        query: const CatalogSearchQuery(query: '8909999999999'),
      );
      expect(result.items.length, 1);
      expect(result.items.first.matchReason, CatalogMatchReason.exactBarcode);
      expect(result.items.first.item.id, 'prod_trouser');
      expect(result.items.first.matchedVariant?.sku, 'TRS-NVY-32');
    });
  });
}
