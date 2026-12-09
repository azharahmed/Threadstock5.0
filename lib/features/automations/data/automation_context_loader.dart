import '../../inventory/data/location_repository.dart';
import '../../inventory/data/product_repository.dart';
import '../../inventory/data/supplier_repository.dart';
import '../domain/services/automation_ai_parser.dart';

typedef AutomationParserContextLoader =
    Future<AutomationParserContext> Function(String businessId);

Future<AutomationParserContext> loadAutomationParserContext(
  String businessId, {
  bool forExecution = false,
}) async {
  final products = ProductRepository();
  final locations = await LocationRepository().getLocations(
    businessId: businessId,
    requireFresh: forExecution,
  );
  final suppliers = await SupplierRepository().getSuppliers(
    businessId: businessId,
  );
  final catalog = await products.getProducts(businessId: businessId);
  final variantEntities = <AutomationTenantEntity>[];
  for (final product in catalog) {
    if (product.businessId != businessId ||
        (forExecution && !product.isActive)) {
      continue;
    }
    final variants = await products.getProductVariants(product.id);
    for (final variant in variants) {
      if (forExecution && variant.status != 'active') continue;
      final color = variant.color?.trim() ?? '';
      final size = variant.size?.trim() ?? '';
      final sku = variant.sku.trim();
      variantEntities.add(
        AutomationTenantEntity(
          id: variant.id,
          businessId: product.businessId,
          name: [
            product.name,
            if (color.isNotEmpty) color,
            if (size.isNotEmpty) '/ $size',
          ].join(' ').trim(),
          productId: product.id,
          sku: sku,
          aliases: [if (sku.isNotEmpty) sku],
        ),
      );
    }
  }

  return AutomationParserContext(
    businessId: businessId,
    locations: [
      for (final location in locations)
        if (location.businessId == businessId)
          AutomationTenantEntity(
            id: location.id,
            businessId: location.businessId,
            name: location.name,
          ),
    ],
    suppliers: [
      for (final supplier in suppliers)
        if (supplier.businessId == businessId)
          AutomationTenantEntity(
            id: supplier.id,
            businessId: supplier.businessId,
            name: supplier.name,
          ),
    ],
    variants: variantEntities,
  );
}
