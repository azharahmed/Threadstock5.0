import 'dart:math' as math;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';
import '../../../core/business/current_business_service.dart';
import '../domain/models/product.dart';
import '../domain/models/product_inventory_summary.dart';
import '../domain/models/product_variant.dart';
import '../domain/inventory_change_notifier.dart';
import '../../sales/data/sales_repository.dart';
import 'product_repository.dart';

class InventoryRepository {
  final SupabaseClient? client;

  InventoryRepository({this.client});

  static String _generateUuid() {
    final random = math.Random();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  /// Generates a standard UUID v4 suitable for operation identity / idempotencyKey.
  static String generateOperationId() => _generateUuid();

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<String?> resolveCurrentBusinessId() async {
    final centralId = CurrentBusinessService.instance.currentBusinessId;
    if (centralId != null && centralId.isNotEmpty) {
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

      final business = await sb
          .from('businesses')
          .select('id')
          .eq('owner_user_id', user.id)
          .limit(1)
          .maybeSingle();

      return business?['id'] as String? ?? 'default_business';
    } catch (e) {
      AppLogger.warn('InventoryRepository', 'Error resolving business_id: $e');
      return 'default_business';
    }
  }

  /// Fetches inventory summaries for all products scoped by business_id and optional location_id.
  /// If [locationId] is null or 'all', aggregates across all locations for the business.
  Future<Map<String, ProductInventorySummary>> getProductInventorySummaries({
    String? businessId,
    String? locationId,
    List<Product>? preloadedProducts,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;

    List<Product> products = preloadedProducts ?? [];

    if (sb != null && sb.auth.currentUser != null) {
      // 1. Fetch products if not supplied (paged to avoid PostgREST max-rows truncation)
      if (products.isEmpty) {
        final prodRows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('products')
              .select()
              .eq('business_id', resolvedBusinessId)
              .order('created_at', ascending: false)
              .order('id')
              .range(from, to),
          tag: 'InventoryRepository',
          entity: 'products',
        );
        products = prodRows.map(Product.fromJson).toList();
      }

      if (products.isEmpty) {
        return {};
      }

      final productIds = products.map((p) => p.id).toList();

      // 2. Fetch product variants for these products (chunked to prevent HTTP 414 Request-URI Too Large)
      final List<ProductVariant> variantsList = [];
      const chunkSize = 50;
      for (var i = 0; i < productIds.length; i += chunkSize) {
        final chunk = productIds.sublist(
          i,
          i + chunkSize > productIds.length ? productIds.length : i + chunkSize,
        );
        final varRows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('product_variants')
              .select()
              .inFilter('product_id', chunk)
              .order('id')
              .range(from, to),
          tag: 'InventoryRepository',
          entity: 'product_variants',
        );
        variantsList.addAll(
          varRows.map((r) => ProductVariant.fromJson(r)),
        );
      }

      // Group variants by productId
      final Map<String, List<ProductVariant>> variantsByProduct = {};
      for (final v in variantsList) {
        variantsByProduct.putIfAbsent(v.productId, () => []).add(v);
      }

      // 3. Fetch inventory balances with deterministic range pagination
      final isSpecificLocation =
          locationId != null &&
          locationId.isNotEmpty &&
          locationId != 'all' &&
          locationId != 'All Locations';

      final balanceRows = await SupabasePagination.fetchAllPaged(
        (from, to) {
          var balanceQuery = sb
              .from('inventory_balances')
              .select(
                'id, location_id, variant_id, available_qty, committed_qty, damaged_qty',
              )
              .eq('business_id', resolvedBusinessId);
          if (isSpecificLocation) {
            balanceQuery = balanceQuery.eq('location_id', locationId);
          }
          return balanceQuery.order('id').range(from, to);
        },
        tag: 'InventoryRepository',
        entity: 'inventory_balances',
      );
      final Map<String, List<Map<String, dynamic>>> balancesByVariant = {};
      for (final map in balanceRows) {
        final varId = map['variant_id'] as String?;
        if (varId != null) {
          balancesByVariant.putIfAbsent(varId, () => []).add(map);
        }
      }

      // 4. Fetch 30-day sales quantities across all products in scope (single query/RPC, avoids N+1)
      final variantToProductMap = {
        for (final v in variantsList) v.id: v.productId,
      };
      final sales30dMap = await getProductSales30d(
        businessId: resolvedBusinessId,
        locationId: isSpecificLocation ? locationId : null,
        variantToProductMap: variantToProductMap,
      );

      // 5. Build summaries
      final Map<String, ProductInventorySummary> summaries = {};
      for (final p in products) {
        final pVariants = variantsByProduct[p.id] ?? [];
        int availableQty = 0;
        int committedQty = 0;
        int damagedQty = 0;

        for (final v in pVariants) {
          final bList = balancesByVariant[v.id] ?? [];
          for (final b in bList) {
            availableQty += (b['available_qty'] as num?)?.toInt() ?? 0;
            committedQty += (b['committed_qty'] as num?)?.toInt() ?? 0;
            damagedQty += (b['damaged_qty'] as num?)?.toInt() ?? 0;
          }
        }

        final effectiveThreshold = pVariants.length == 1
            ? ProductInventorySummary.resolveEffectiveThreshold(
                variantThreshold: pVariants.first.lowStockThreshold,
                productThreshold: p.lowStockThreshold,
              )
            : p.lowStockThreshold;

        final stockStatus = ProductInventorySummary.resolveStockStatus(
          availableQty: availableQty,
          effectiveThreshold: effectiveThreshold,
          trackStockLevels: p.trackStockLevels,
        );

        final sales30d = sales30dMap[p.id] ?? 0;

        summaries[p.id] = ProductInventorySummary(
          productId: p.id,
          variantCount: pVariants.length,
          availableQty: availableQty,
          committedQty: committedQty,
          damagedQty: damagedQty,
          lowStockThreshold: effectiveThreshold,
          trackStockLevels: p.trackStockLevels,
          stockStatus: stockStatus,
          variants: pVariants,
          sales30d: sales30d,
        );
      }

      return summaries;
    }

    // In-memory test environment fallback when running unit/widget tests
    if (ProductRepository.localFallbackProducts.isNotEmpty) {
      final prods = ProductRepository.localFallbackProducts.values
          .where((p) => p.businessId == resolvedBusinessId)
          .toList();
      final isSpecificLoc =
          locationId != null &&
          locationId.isNotEmpty &&
          locationId != 'all' &&
          locationId != 'All Locations';

      final Map<String, String> testVarToProd = {};
      for (final p in prods) {
        final variants = ProductRepository.getFallbackVariants(p.id);
        for (final v in variants) {
          testVarToProd[v.id] = p.id;
        }
      }
      final sales30dMap = await getProductSales30d(
        businessId: resolvedBusinessId,
        locationId: isSpecificLoc ? locationId : null,
        variantToProductMap: testVarToProd,
      );

      final Map<String, ProductInventorySummary> testSummaries = {};
      for (final p in prods) {
        final variants = ProductRepository.getFallbackVariants(p.id);
        final Map<String, int> locQuantities = {};
        if (variants.isNotEmpty) {
          for (final v in variants) {
            for (final entry
                in ProductRepository.localFallbackInventory.entries) {
              if (entry.key.startsWith('${v.id}_')) {
                final loc = entry.key.substring('${v.id}_'.length);
                locQuantities[loc] = (locQuantities[loc] ?? 0) + entry.value;
              }
            }
          }
        }
        for (final entry in ProductRepository.localFallbackInventory.entries) {
          if (entry.key.startsWith('${p.id}_')) {
            final loc = entry.key.substring('${p.id}_'.length);
            if (!locQuantities.containsKey(loc)) {
              locQuantities[loc] = (locQuantities[loc] ?? 0) + entry.value;
            }
          }
        }

        int availableQty = 0;
        if (isSpecificLoc) {
          availableQty = locQuantities[locationId] ?? 0;
        } else {
          availableQty = locQuantities.values.fold(0, (sum, val) => sum + val);
        }
        final effectiveThreshold = variants.length == 1
            ? ProductInventorySummary.resolveEffectiveThreshold(
                variantThreshold: variants.first.lowStockThreshold,
                productThreshold: p.lowStockThreshold,
              )
            : p.lowStockThreshold;
        final status = ProductInventorySummary.resolveStockStatus(
          availableQty: availableQty,
          effectiveThreshold: effectiveThreshold,
          trackStockLevels: p.trackStockLevels,
        );
        final sales30d = sales30dMap[p.id] ?? 0;
        testSummaries[p.id] = ProductInventorySummary(
          productId: p.id,
          variantCount: variants.length,
          availableQty: availableQty,
          committedQty: 0,
          damagedQty: 0,
          lowStockThreshold: effectiveThreshold,
          trackStockLevels: p.trackStockLevels,
          stockStatus: status,
          variants: variants,
          sales30d: sales30d,
        );
      }
      return testSummaries;
    }

    // Offline / unauthenticated honest empty state
    return {};
  }

  /// Fetches 30-day completed sales quantities grouped by product_id for the given business and optional location.
  /// If [locationId] is null or 'all', aggregates across all locations for the business.
  /// Uses a single query or RPC to avoid N+1 queries.
  Future<Map<String, int>> getProductSales30d({
    required String businessId,
    String? locationId,
    Map<String, String>? variantToProductMap,
  }) async {
    if (locationId == 'none') return {};
    final isSpecificLoc =
        locationId != null &&
        locationId.isNotEmpty &&
        locationId != 'all' &&
        locationId != 'All Locations' &&
        locationId != 'none';

    final sb = _resolvedClient;
    final Map<String, int> salesByProduct = {};

    if (sb != null) {
      if (sb.auth.currentUser == null) throw StateError('Sign in to view product sales.');
      final rows = await sb.rpc<List<dynamic>>('get_product_sales_30d', params: {
        'p_business_id': businessId,
        if (isSpecificLoc) 'p_location_id': locationId,
      });
      return {
        for (final row in rows)
          row['product_id'] as String: (row['units_sold'] as num).toInt(),
      };
    }

    // 3. In-memory fallback for local test environment or demo mode
    if (SalesRepository.inMemorySales.isNotEmpty) {
      final thirtyDaysAgo = DateTime.now().subtract(const Duration(days: 30));
      for (final sale in SalesRepository.inMemorySales) {
        if (sale.businessId != businessId) continue;
        if (sale.status.toLowerCase() != 'completed') continue;
        if (isSpecificLoc && sale.locationId != locationId) continue;

        final saleDate = sale.completedAt ?? sale.createdAt;
        if (saleDate != null && saleDate.isBefore(thirtyDaysAgo)) continue;

        for (final item in sale.items) {
          var pid = item.productId;
          if (pid == null && item.variantId != null) {
            if (variantToProductMap != null &&
                variantToProductMap.containsKey(item.variantId)) {
              pid = variantToProductMap[item.variantId];
            } else {
              for (final prod
                  in ProductRepository.localFallbackProducts.values) {
                final vars = ProductRepository.getFallbackVariants(prod.id);
                if (vars.any((v) => v.id == item.variantId)) {
                  pid = prod.id;
                  break;
                }
              }
            }
          }
          final qty = item.quantity;
          if (pid != null && qty > 0) {
            salesByProduct[pid] = (salesByProduct[pid] ?? 0) + qty;
          }
        }
      }
    }

    return salesByProduct;
  }

  /// Fetches inventory summary for a single product.
  Future<ProductInventorySummary?> getProductInventorySummary(
    String productId, {
    String? businessId,
    String? locationId,
  }) async {
    final summaries = await getProductInventorySummaries(
      businessId: businessId,
      locationId: locationId,
    );
    return summaries[productId];
  }

  /// Fetches available stock breakdown across all locations for given products or a specific product.
  /// Returns a Map of productId -> `Map<locationId, availableQty>`.
  Future<Map<String, Map<String, int>>> getCrossLocationStock({
    String? businessId,
    List<Product>? preloadedProducts,
    String? productId,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;

    if (sb != null && sb.auth.currentUser != null) {
      try {
        final List<Map<String, dynamic>> varRows = [];
        if (productId != null) {
          final rows = await SupabasePagination.fetchAllPaged(
            (from, to) => sb
                .from('product_variants')
                .select('id, product_id')
                .eq('product_id', productId)
                .order('id')
                .range(from, to),
            tag: 'InventoryRepository',
            entity: 'product_variants',
          );
          varRows.addAll(rows);
        } else if (preloadedProducts != null && preloadedProducts.isNotEmpty) {
          final pIds = preloadedProducts.map((p) => p.id).toList();
          const chunkSize = 50;
          for (var i = 0; i < pIds.length; i += chunkSize) {
            final chunk = pIds.sublist(
              i,
              i + chunkSize > pIds.length ? pIds.length : i + chunkSize,
            );
            final rows = await SupabasePagination.fetchAllPaged(
              (from, to) => sb
                  .from('product_variants')
                  .select('id, product_id')
                  .inFilter('product_id', chunk)
                  .order('id')
                  .range(from, to),
              tag: 'InventoryRepository',
              entity: 'product_variants',
            );
            varRows.addAll(rows);
          }
        } else {
          final rows = await SupabasePagination.fetchAllPaged(
            (from, to) => sb
                .from('product_variants')
                .select('id, product_id, products!inner(business_id)')
                .eq('products.business_id', resolvedBusinessId)
                .order('id')
                .range(from, to),
            tag: 'InventoryRepository',
            entity: 'product_variants',
          );
          varRows.addAll(rows);
        }
        final Map<String, String> variantToProduct = {};
        for (final r in varRows) {
          final vid = r['id'] as String?;
          final pid = r['product_id'] as String?;
          if (vid != null && pid != null) {
            variantToProduct[vid] = pid;
          }
        }

        if (variantToProduct.isEmpty) return {};

        final List<Map<String, dynamic>> balRows = [];
        final vIds = variantToProduct.keys.toList();
        const chunkSize = 50;
        for (var i = 0; i < vIds.length; i += chunkSize) {
          final chunk = vIds.sublist(
            i,
            i + chunkSize > vIds.length ? vIds.length : i + chunkSize,
          );
          final rows = await SupabasePagination.fetchAllPaged(
            (from, to) => sb
                .from('inventory_balances')
                .select('id, location_id, variant_id, available_qty')
                .eq('business_id', resolvedBusinessId)
                .inFilter('variant_id', chunk)
                .order('id')
                .range(from, to),
            tag: 'InventoryRepository',
            entity: 'inventory_balances',
          );
          balRows.addAll(rows);
        }

        final Map<String, Map<String, int>> result = {};
        for (final b in balRows) {
          final locId = b['location_id'] as String?;
          final vid = b['variant_id'] as String?;
          final qty = (b['available_qty'] as num?)?.toInt() ?? 0;
          if (locId != null && vid != null && qty > 0) {
            final pid = variantToProduct[vid];
            if (pid != null) {
              result.putIfAbsent(pid, () => {});
              result[pid]![locId] = (result[pid]![locId] ?? 0) + qty;
            }
          }
        }
        return result;
      } catch (e) {
        AppLogger.warn('InventoryRepository', 'Error fetching cross-location stock: $e');
      }
    }

    // In-memory test environment fallback
    final Map<String, Map<String, int>> testResult = {};
    for (final entry in ProductRepository.localFallbackInventory.entries) {
      final lastUnder = entry.key.lastIndexOf('_');
      if (lastUnder > 0) {
        final prefix = entry.key.substring(0, lastUnder);
        final locId = entry.key.substring(lastUnder + 1);
        final qty = entry.value;
        if (qty > 0) {
          String? matchedPid;
          if (ProductRepository.localFallbackProducts.containsKey(prefix)) {
            matchedPid = prefix;
          } else {
            for (final p in ProductRepository.localFallbackProducts.values) {
              final variants = ProductRepository.getFallbackVariants(p.id);
              if (variants.any((v) => v.id == prefix)) {
                matchedPid = p.id;
                break;
              }
            }
          }
          if (matchedPid != null &&
              (productId == null || matchedPid == productId)) {
            testResult.putIfAbsent(matchedPid, () => {});
            testResult[matchedPid]![locId] =
                (testResult[matchedPid]![locId] ?? 0) + qty;
          }
        }
      }
    }
    return testResult;
  }

  /// Authoritative server-side stock adjustment via adjust_stock RPC.
  /// Requires a stable client-generated operation UUID [idempotencyKey]
  /// to ensure safe replay and exactly-once execution across retries.
  Future<Map<String, dynamic>> adjustStock({
    String? businessId,
    required String locationId,
    required String variantId,
    required int quantityDelta,
    required String reason,
    String? notes,
    String? referenceType,
    String? referenceId,
    int? expectedCurrentQty,
    required String idempotencyKey,
  }) async {
    final trimmedKey = idempotencyKey.trim();
    if (trimmedKey.isEmpty) {
      throw ArgumentError.value(
        idempotencyKey,
        'idempotencyKey',
        'A stable, non-empty operation UUID (idempotencyKey) is required for stock adjustments to guarantee exactly-once execution on retry.',
      );
    }

    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      if (ProductRepository.localFallbackInventory.isNotEmpty) {
        final key = '${variantId}_$locationId';
        final current = ProductRepository.localFallbackInventory[key] ?? 0;
        final newBalance = current + quantityDelta;
        if (newBalance < 0) {
          throw StateError(
            'Cannot reduce stock below zero. Current available: $current, requested delta: $quantityDelta',
          );
        }
        // ignore: invalid_use_of_visible_for_testing_member
        ProductRepository.setFallbackInventory(key, newBalance);
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        return {
          'success': true,
          'variant_id': variantId,
          'location_id': locationId,
          'quantity_delta': quantityDelta,
          'balance_before': current,
          'balance_after': newBalance,
          'idempotency_key': trimmedKey,
        };
      }
      throw StateError('Supabase client not initialized');
    }

    final payload = {
      'business_id': resolvedBusinessId,
      'location_id': locationId,
      'variant_id': variantId,
      'quantity_delta': quantityDelta,
      'reason': reason.trim(),
      if (notes != null && notes.isNotEmpty) 'notes': notes.trim(),
      if (referenceType != null && referenceType.isNotEmpty)
        'reference_type': referenceType.trim(),
      if (referenceId != null && referenceId.isNotEmpty)
        'reference_id': referenceId,
      'expected_current_qty': ?expectedCurrentQty,
      'idempotency_key': trimmedKey,
    };

    final res = await sb.rpc('adjust_stock', params: {'payload': payload});
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return Map<String, dynamic>.from(res as Map);
  }

  /// Authoritative server-side damaged stock lifecycle via record_damaged_stock RPC.
  Future<Map<String, dynamic>> recordDamagedStock({
    String? businessId,
    required String locationId,
    required String variantId,
    required String action, // 'mark_damaged' | 'restore_sellable' | 'write_off'
    required int quantity,
    required String reason,
    String? notes,
    String? referenceType,
    String? referenceId,
    required String idempotencyKey,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;
    if (sb == null) {
      throw StateError('Supabase client not initialized');
    }

    final trimmedKey = idempotencyKey.trim();
    if (trimmedKey.isEmpty) {
      throw ArgumentError.value(
        idempotencyKey,
        'idempotencyKey',
        'idempotencyKey must be a non-empty UUID string',
      );
    }

    final payload = {
      'business_id': resolvedBusinessId,
      'location_id': locationId,
      'variant_id': variantId,
      'action': action,
      'quantity': quantity,
      'reason': reason.trim(),
      if (notes != null && notes.isNotEmpty) 'notes': notes.trim(),
      if (referenceType != null && referenceType.isNotEmpty)
        'reference_type': referenceType.trim(),
      if (referenceId != null && referenceId.isNotEmpty)
        'reference_id': referenceId,
      'idempotency_key': trimmedKey,
    };

    final res = await sb.rpc(
      'record_damaged_stock',
      params: {'payload': payload},
    );
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return Map<String, dynamic>.from(res as Map);
  }

  /// Reads the recorded balance for one variant at one location. A recorded
  /// zero is distinct from an absent or unreadable balance.
  Future<int?> getRecordedAvailableQuantity({
    required String businessId,
    required String variantId,
    required String locationId,
  }) async {
    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) return null;

    final row = await sb
        .from('inventory_balances')
        .select('available_qty')
        .eq('business_id', businessId)
        .eq('variant_id', variantId)
        .eq('location_id', locationId)
        .maybeSingle();
    final quantity = row?['available_qty'];
    return quantity is int ? quantity : null;
  }

  /// Fetches balances for a specific variant at a location (or aggregated).
  Future<Map<String, int>> getVariantBalances({
    required String variantId,
    String? locationId,
    String? businessId,
    bool throwOnError = false,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;
    final isSpecificLoc =
        locationId != null &&
        locationId.isNotEmpty &&
        locationId != 'all' &&
        locationId != 'All Locations' &&
        locationId != 'none';

    if (sb == null || sb.auth.currentUser == null) {
      if (ProductRepository.localFallbackInventory.isNotEmpty) {
        int avail = 0;
        if (isSpecificLoc) {
          avail =
              ProductRepository
                  .localFallbackInventory['${variantId}_$locationId'] ??
              0;
        } else {
          for (final entry
              in ProductRepository.localFallbackInventory.entries) {
            if (entry.key.startsWith('${variantId}_')) {
              avail += entry.value;
            }
          }
        }
        return {'available': avail, 'committed': 0, 'damaged': 0};
      }
      return {'available': 0, 'damaged': 0, 'committed': 0};
    }

    try {
      var query = sb
          .from('inventory_balances')
          .select('available_qty, committed_qty, damaged_qty')
          .eq('business_id', resolvedBusinessId)
          .eq('variant_id', variantId);

      if (isSpecificLoc) {
        query = query.eq('location_id', locationId);
      }

      final rows = await query.order('id').limit(500);
      int available = 0;
      int committed = 0;
      int damaged = 0;

      for (final r in (rows as List<dynamic>)) {
        available += (r['available_qty'] as num?)?.toInt() ?? 0;
        committed += (r['committed_qty'] as num?)?.toInt() ?? 0;
        damaged += (r['damaged_qty'] as num?)?.toInt() ?? 0;
      }

      return {
        'available': available,
        'committed': committed,
        'damaged': damaged,
      };
    } catch (e) {
      AppLogger.warn('InventoryRepository', 'getVariantBalances error: $e');
      if (throwOnError) {
        rethrow;
      }
      return {'available': 0, 'damaged': 0, 'committed': 0};
    }
  }

  /// Fetches all inventory balance records where damaged_qty > 0 for a business and optional location.
  Future<List<Map<String, dynamic>>> getDamagedBalances({
    String? businessId,
    String? locationId,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;
    final isSpecificLoc =
        locationId != null &&
        locationId.isNotEmpty &&
        locationId != 'all' &&
        locationId != 'All Locations' &&
        locationId != 'none';

    if (sb == null || sb.auth.currentUser == null) {
      return [];
    }

    try {
      final rows = await SupabasePagination.fetchAllPaged(
        (from, to) {
          var query = sb
              .from('inventory_balances')
              .select(
                'id, business_id, location_id, variant_id, available_qty, committed_qty, damaged_qty, updated_at',
              )
              .eq('business_id', resolvedBusinessId)
              .gt('damaged_qty', 0);

          if (isSpecificLoc) {
            query = query.eq('location_id', locationId);
          }

          return query.order('id').range(from, to);
        },
        tag: 'InventoryRepository',
        entity: 'inventory_balances_damaged',
      );
      return rows;
    } catch (e) {
      AppLogger.warn('InventoryRepository', 'getDamagedBalances error: $e');
      rethrow;
    }
  }

  /// Server-side aggregated product stock totals via `get_inventory_product_aggregates` RPC.
  Future<Map<String, Map<String, int>>> getProductInventoryAggregates({
    required String businessId,
    String? locationId,
  }) async {
    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) return const {};
    final isSpecificLoc =
        locationId != null &&
        locationId.isNotEmpty &&
        locationId != 'all' &&
        locationId != 'All Locations';
    try {
      final rows = await sb.rpc(
        'get_inventory_product_aggregates',
        params: {
          'p_business_id': businessId,
          'p_location_id': isSpecificLoc ? locationId : null,
        },
      );
      final map = <String, Map<String, int>>{};
      if (rows is List) {
        for (final r in rows) {
          if (r is! Map) continue;
          final pid = r['product_id'] as String?;
          if (pid == null) continue;
          map[pid] = {
            'variant_count': (r['variant_count'] as num?)?.toInt() ?? 0,
            'available_qty': (r['available_qty'] as num?)?.toInt() ?? 0,
            'committed_qty': (r['committed_qty'] as num?)?.toInt() ?? 0,
            'damaged_qty': (r['damaged_qty'] as num?)?.toInt() ?? 0,
          };
        }
      }
      return map;
    } catch (error, stackTrace) {
      AppLogger.warn(
        'InventoryRepository',
        'get_inventory_product_aggregates RPC error',
        error: error,
        stackTrace: stackTrace,
      );
      rethrow;
    }
  }
}
