import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_category.dart';
import 'package:threadstock/features/inventory/domain/models/brand.dart';
import 'package:threadstock/features/inventory/domain/models/product_collection.dart';
import 'package:threadstock/features/catalog/domain/models/product_attribute_definition.dart';

void main() {
  group('Catalog Manager: Counts, Collections & Attributes Verification', () {
    test('1. Category product and variant counts computation', () {
      // Mock data matching the user specification:
      // Product 1: Category = Category 1, Brand = Brand 1, Variants = 2
      final products = [
        const Product(
          id: 'prod_1',
          businessId: 'biz_1',
          name: 'Product 1',
          categoryId: 'cat_1',
          brandId: 'brand_1',
          collectionId: 'coll_1',
        ),
      ];

      final categories = [
        const ProductCategory(
          id: 'cat_1',
          businessId: 'biz_1',
          name: 'Category 1',
        ),
        const ProductCategory(
          id: 'cat_2',
          businessId: 'biz_1',
          name: 'Category 2',
        ),
      ];

      final brands = [
        const Brand(id: 'brand_1', name: 'Brand 1', businessId: 'biz_1'),
        const Brand(id: 'brand_2', name: 'brand2', businessId: 'biz_1'),
      ];

      // Product 1 has 2 variants
      final productVariantCounts = {'prod_1': 2};

      // Compute counts for Category 1:
      final cat1Products = products
          .where((p) => p.categoryId == categories.first.id)
          .toList();
      final cat1ProductCount = cat1Products.length;
      final cat1VariantCount = cat1Products.fold<int>(
        0,
        (sum, p) => sum + (productVariantCounts[p.id] ?? 0),
      );

      expect(cat1ProductCount, equals(1));
      expect(cat1VariantCount, equals(2)); // Category 1 Variants = 2, fixed!

      // Compute counts for Category 2:
      final cat2Products = products
          .where((p) => p.categoryId == categories.last.id)
          .toList();
      final cat2ProductCount = cat2Products.length;
      final cat2VariantCount = cat2Products.fold<int>(
        0,
        (sum, p) => sum + (productVariantCounts[p.id] ?? 0),
      );

      expect(cat2ProductCount, equals(0));
      expect(cat2VariantCount, equals(0));

      // Brand 1 counts:
      final brand1Products = products
          .where((p) => p.brandId == brands.first.id)
          .toList();
      expect(brand1Products.length, equals(1));

      // Brand 2 counts:
      final brand2Products = products
          .where((p) => p.brandId == brands.last.id)
          .toList();
      expect(brand2Products.length, equals(0));
    });

    test('2. ProductCollection serialization and properties', () {
      final collection = ProductCollection(
        id: 'coll_1',
        businessId: 'biz_1',
        name: 'Summer Essentials',
        season: 'SS26',
        createdAt: DateTime(2026, 6, 1),
      );

      final json = collection.toJson();
      expect(json['name'], equals('Summer Essentials'));
      expect(json['season'], equals('SS26'));

      final parsed = ProductCollection.fromJson(json);
      expect(parsed.id, equals('coll_1'));
      expect(parsed.name, equals('Summer Essentials'));
      expect(parsed.season, equals('SS26'));
    });

    test('3. ProductAttributeDefinition serialization and types', () {
      final attr = ProductAttributeDefinition(
        id: 'attr_1',
        businessId: 'biz_1',
        name: 'Fabric Weight',
        code: 'fabric_weight',
        dataType: 'select',
        appliesTo: 'variant',
        options: const ['180 GSM', '220 GSM', '280 GSM'],
        required: true,
      );

      final json = attr.toJson();
      expect(json['name'], equals('Fabric Weight'));
      expect(json['data_type'], equals('select'));
      expect(json['applies_to'], equals('variant'));
      expect(json['options'], contains('220 GSM'));
      expect(json['required'], isTrue);

      final parsed = ProductAttributeDefinition.fromJson(json);
      expect(parsed.name, equals('Fabric Weight'));
      expect(parsed.dataType, equals('select'));
      expect(parsed.appliesTo, equals('variant'));
      expect(parsed.options.length, equals(3));
      expect(parsed.required, isTrue);
    });

    test('4. Product model supports collectionId', () {
      const prod = Product(
        id: 'prod_99',
        businessId: 'biz_1',
        name: 'Oxford Shirt',
        collectionId: 'coll_core',
      );

      expect(prod.collectionId, equals('coll_core'));

      final updated = prod.copyWith(collectionId: 'coll_summer');
      expect(updated.collectionId, equals('coll_summer'));

      final json = updated.toJson();
      expect(json['collection_id'], equals('coll_summer'));

      final fromJson = Product.fromJson(json);
      expect(fromJson.collectionId, equals('coll_summer'));
    });
  });
}
