import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../inventory/domain/models/product_image_item.dart';
import '../../inventory/domain/services/product_image_resolver.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/events/reporting_refresh_coordinator.dart';
import '../../inventory/domain/inventory_change_notifier.dart';
import '../domain/exceptions/purchasing_exceptions.dart';
import '../domain/models/purchase_order_detail.dart';
import '../domain/models/purchase_order_line_detail.dart';
import '../domain/models/purchase_order_receipt.dart';
import '../domain/models/purchase_order_receipt_result.dart';
import '../domain/models/receive_purchase_order_line_input.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';
import 'package:threadstock/core/storage/signed_media_url_service.dart';

export '../domain/exceptions/purchasing_exceptions.dart';
export '../domain/models/purchase_order_action_policy.dart';
export '../domain/models/purchase_order_detail.dart';
export '../domain/models/purchase_order_line_detail.dart';
export '../domain/models/purchase_order_receipt.dart';
export '../domain/models/purchase_order_receipt_result.dart';
export '../domain/models/receive_purchase_order_line_input.dart';

class PurchasableVariant {
  final String variantId;
  final String productId;
  final String productName;
  final String sku;
  final String? barcode;
  final String? color;
  final String? colorOptionValueId;
  final String? size;
  final String? material;
  final int costPrice;
  final int retailPrice;
  final String? supplierId;
  final String? supplierName;
  final String? imageUrl;
  final int availableStock;
  final String productStatus;
  final String variantStatus;

  const PurchasableVariant({
    required this.variantId,
    required this.productId,
    required this.productName,
    required this.sku,
    this.barcode,
    this.color,
    this.colorOptionValueId,
    this.size,
    this.material,
    required this.costPrice,
    this.retailPrice = 0,
    this.supplierId,
    this.supplierName,
    this.imageUrl,
    this.availableStock = 0,
    this.productStatus = 'active',
    this.variantStatus = 'active',
  });

  String get variantDisplay {
    final parts = <String>[];
    if (color != null && color!.trim().isNotEmpty) parts.add(color!.trim());
    if (size != null && size!.trim().isNotEmpty) parts.add(size!.trim());
    if (material != null && material!.trim().isNotEmpty) {
      parts.add(material!.trim());
    }
    if (parts.isEmpty) {
      return sku.isNotEmpty ? sku : 'Standard';
    }
    return parts.join(' / ');
  }
}

class PurchasingRepository {
  PurchasingRepository({this.client});

  final SupabaseClient? client;

  static final PurchasingRepository instance = PurchasingRepository();

  @visibleForTesting
  static List<PurchasableVariant>? testingPurchasableVariants;

  @visibleForTesting
  static Object? testingError;

  @visibleForTesting
  static PurchaseOrderDetail Function(String)?
  testingPurchaseOrderDetailHandler;

  @visibleForTesting
  static List<PurchaseOrderReceipt> Function(String)?
  testingReceiptHistoryHandler;

  @visibleForTesting
  static PurchaseOrderReceiptResult Function({
    required String purchaseOrderId,
    required String idempotencyKey,
    required List<ReceivePurchaseOrderLineInput> items,
  })?
  testingReceiveLinesHandler;

  static List<Map<String, dynamic>> Function(String businessId)?
  testingPurchaseOrdersHandler;

  @visibleForTesting
  static Future<void> Function(String purchaseOrderId, String newStatus)?
  testingStatusUpdateHandler;

  @visibleForTesting
  static void setTestingPurchasableVariants(List<PurchasableVariant> variants) {
    testingPurchasableVariants = variants;
  }

  @visibleForTesting
  static void setTestingError(Object error) {
    testingError = error;
  }

  @visibleForTesting
  static void clearTestingPurchasableVariants() {
    testingPurchasableVariants = null;
    testingError = null;
    testingPurchaseOrderDetailHandler = null;
    testingReceiptHistoryHandler = null;
    testingReceiveLinesHandler = null;
    testingPurchaseOrdersHandler = null;
    testingStatusUpdateHandler = null;
  }

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static String _generatePoNumber() {
    final random = math.Random();
    final hex = List.generate(
      8,
      (_) => random.nextInt(16).toRadixString(16),
    ).join().toUpperCase();
    return 'PO-$hex';
  }

  /// Generates a cryptographically random RFC 4122 v4 UUID for receipt idempotency.
  static String generateIdempotencyKey() {
    final random = math.Random.secure();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    final p1 = hex(8);
    final p2 = hex(4);
    final p3 = '4${hex(3)}';
    final p4 = (8 + random.nextInt(4)).toRadixString(16) + hex(3);
    final p5 = hex(12);
    return '$p1-$p2-$p3-$p4-$p5';
  }

  Future<List<Map<String, dynamic>>> getPurchaseOrders({
    required String businessId,
  }) async {
    if (testingPurchaseOrdersHandler != null) {
      return testingPurchaseOrdersHandler!(businessId);
    }

    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      return [];
    }

    try {
      final response = await SupabasePagination.fetchAllPaged(
        (from, to) => sb
            .from('purchase_orders')
            .select(
              'id, po_number, status, supplier_id, created_at, expected_delivery_date, total_amount_cents, notes, reference, created_by, '
              'suppliers:supplier_id(id, name), locations:destination_location_id(id, name), '
              'profiles:created_by(id, full_name), '
              'lines:purchase_order_lines(id, product_id, variant_id, product_name, sku, quantity, received_quantity, unit_cost_cents, total_cost_cents)',
            )
            .eq('business_id', businessId)
            .order('created_at', ascending: false)
            .order('id')
            .range(from, to),
        tag: 'PurchasingRepository',
        entity: 'purchase_orders',
      );

      return response;
    } catch (e) {
      AppLogger.warn('PurchasingRepository', 'getPurchaseOrders error: $e');
      return [];
    }
  }

  /// Updates status of a purchase order (e.g. approving or rejecting).
  Future<void> updatePurchaseOrderStatus({
    required String purchaseOrderId,
    required String status,
  }) async {
    if (testingStatusUpdateHandler != null) {
      return testingStatusUpdateHandler!(purchaseOrderId, status);
    }

    final sb = _resolvedClient;
    if (sb == null) {
      throw const PurchasingNetworkException(
        userMessage: 'Supabase client is not available.',
      );
    }

    try {
      await sb
          .from('purchase_orders')
          .update({
            'status': status,
            'updated_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', purchaseOrderId);

      // Invalidate change listener
      InventoryChangeNotifier.instance.notifyInventoryChanged();
    } catch (e) {
      throw mapPurchasingError(e);
    }
  }

  Future<void> approvePurchaseOrder(String purchaseOrderId) async {
    await updatePurchaseOrderStatus(
      purchaseOrderId: purchaseOrderId,
      status: 'ordered',
    );
  }

  Future<void> rejectPurchaseOrder(String purchaseOrderId) async {
    await updatePurchaseOrderStatus(
      purchaseOrderId: purchaseOrderId,
      status: 'cancelled',
    );
  }

  Future<Map<String, dynamic>> createPurchaseOrder({
    required String businessId,
    String? supplierId,
    String? destinationLocationId,
    String? poNumber,
    String status = 'draft',
    String? expectedDeliveryDate,
    String? reference,
    String? notes,
    List<Map<String, dynamic>> lines = const [],
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw Exception('Supabase client not available');
    }

    final effectivePoNumber = (poNumber != null && poNumber.trim().isNotEmpty)
        ? poNumber.trim()
        : _generatePoNumber();

    // 1. Try RPC create_purchase_order first
    try {
      final rpcRes = await sb.rpc(
        'create_purchase_order',
        params: {
          'payload': {
            'business_id': businessId,
            'supplier_id': supplierId,
            'destination_location_id': destinationLocationId,
            'po_number': effectivePoNumber,
            'status': status,
            'expected_delivery_date': expectedDeliveryDate,
            'reference': reference,
            'notes': notes,
            'lines': lines,
          },
        },
      );
      if (rpcRes != null) {
        return Map<String, dynamic>.from(rpcRes as Map);
      }
    } catch (rpcError) {
      AppLogger.warn('PurchasingRepository', 'create_purchase_order RPC failed, falling back to direct table insert: $rpcError');
    }

    // 2. Direct table insert fallback
    int totalCents = 0;
    for (final l in lines) {
      final qty = (l['quantity'] as num?)?.toInt() ?? 1;
      final cost = (l['unit_cost_cents'] as num?)?.toInt() ?? 0;
      totalCents += (qty * cost);
    }

    final insertPayload = <String, dynamic>{
      'business_id': businessId,
      'po_number': effectivePoNumber,
      'status': status,
      'total_amount_cents': totalCents,
      if (supplierId != null && supplierId.isNotEmpty)
        'supplier_id': supplierId,
      if (destinationLocationId != null && destinationLocationId.isNotEmpty)
        'destination_location_id': destinationLocationId,
      if (expectedDeliveryDate != null && expectedDeliveryDate.isNotEmpty)
        'expected_delivery_date': expectedDeliveryDate,
      if (reference != null && reference.isNotEmpty) 'reference': reference,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
      if (sb.auth.currentUser != null) 'created_by': sb.auth.currentUser!.id,
    };

    final poRow = await sb
        .from('purchase_orders')
        .insert(insertPayload)
        .select()
        .single();
    final poId = poRow['id'] as String;

    if (lines.isNotEmpty) {
      final lineRows = lines.map((l) {
        final qty = (l['quantity'] as num?)?.toInt() ?? 1;
        final unitCost = (l['unit_cost_cents'] as num?)?.toInt() ?? 0;
        return <String, dynamic>{
          'purchase_order_id': poId,
          'business_id': businessId,
          'product_name': l['product_name'] ?? 'Item',
          'sku': l['sku'],
          'quantity': qty,
          'received_quantity': 0,
          'unit_cost_cents': unitCost,
          'total_cost_cents': qty * unitCost,
          if (l['product_id'] != null) 'product_id': l['product_id'],
          if (l['variant_id'] != null) 'variant_id': l['variant_id'],
        };
      }).toList();

      await sb.from('purchase_order_lines').insert(lineRows);
    }

    InventoryChangeNotifier.instance.notifyInventoryChanged();
    ReportingRefreshCoordinator.instance.notifySalesDataChanged(
      businessId: businessId,
    );

    return {
      'success': true,
      'id': poId,
      'po_number': effectivePoNumber,
      'status': status,
      'total_amount_cents': totalCents,
    };
  }

  /// Fetches authoritative Purchase Order details, enriched with lines,
  /// destination location, supplier, variant attributes, and resolved media.
  Future<PurchaseOrderDetail> getPurchaseOrderDetail(
    String purchaseOrderId,
  ) async {
    if (testingPurchaseOrderDetailHandler != null) {
      return testingPurchaseOrderDetailHandler!(purchaseOrderId);
    }

    final sb = _resolvedClient;
    if (sb == null) {
      throw const PurchasingNetworkException(
        userMessage: 'Supabase client is not available.',
      );
    }

    try {
      final poData = await sb
          .from('purchase_orders')
          .select('''
            id,
            business_id,
            supplier_id,
            destination_location_id,
            po_number,
            status,
            expected_delivery_date,
            total_amount_cents,
            notes,
            reference,
            created_by,
            created_at,
            updated_at,
            profiles:created_by (
              id,
              full_name
            ),
            suppliers:supplier_id (
              id,
              name
            ),
            locations:destination_location_id (
              id,
              name
            ),
            purchase_order_lines (
              id,
              purchase_order_id,
              business_id,
              product_id,
              variant_id,
              product_name,
              sku,
              quantity,
              received_quantity,
              unit_cost_cents,
              total_cost_cents
            )
          ''')
          .eq('id', purchaseOrderId)
          .maybeSingle();

      if (poData == null) {
        throw PurchaseOrderNotFoundException(
          userMessage:
              'Purchase order with ID "$purchaseOrderId" was not found.',
        );
      }

      final linesRaw = (poData['purchase_order_lines'] as List? ?? []);
      final productIds = <String>{};
      final variantIds = <String>{};
      for (final l in linesRaw) {
        final pid = l['product_id']?.toString();
        final vid = l['variant_id']?.toString();
        if (pid != null && pid.isNotEmpty) productIds.add(pid);
        if (vid != null && vid.isNotEmpty) variantIds.add(vid);
      }

      final variantMap = <String, Map<String, dynamic>>{};
      if (variantIds.isNotEmpty) {
        try {
          final vIdList = variantIds.toList();
          const chunkSize = 50;
          for (var i = 0; i < vIdList.length; i += chunkSize) {
            final chunk = vIdList.sublist(
              i,
              i + chunkSize > vIdList.length ? vIdList.length : i + chunkSize,
            );
            final vRows = await SupabasePagination.fetchAllPaged(
              (from, to) => sb
                  .from('product_variants')
                  .select('id, barcode, color, size, color_option_value_id')
                  .inFilter('id', chunk)
                  .order('id')
                  .range(from, to),
              tag: 'PurchasingRepository',
              entity: 'product_variants',
            );
            for (final row in vRows) {
              final vid = row['id']?.toString();
              if (vid != null) {
                variantMap[vid] = row;
              }
            }
          }
        } catch (vErr) {
          AppLogger.warn('PurchasingRepository', 'Variant enrichment error: $vErr');
        }
      }

      final mediaByProduct = <String, List<ProductImageItem>>{};
      if (productIds.isNotEmpty) {
        try {
          final idList = productIds.toList();
          final mRowsList = <Map<String, dynamic>>[];
          const chunkSize = 50;
          for (var i = 0; i < idList.length; i += chunkSize) {
            final chunk = idList.sublist(
              i,
              i + chunkSize > idList.length ? idList.length : i + chunkSize,
            );
            final mRows = await sb
                .from('product_media')
                .select(
                  'id, product_id, storage_path, is_primary, sort_order, color_option_value_id',
                )
                .inFilter('product_id', chunk)
                .order('is_primary', ascending: false)
                .limit(500);
            for (final m in mRows as List) {
              mRowsList.add(Map<String, dynamic>.from(m as Map));
            }
          }
          final pathsToSign = <String>[];
          for (final m in mRowsList) {
            final sp = m['storage_path']?.toString();
            if (sp != null && sp.isNotEmpty) pathsToSign.add(sp);
          }
          final signedUrls = pathsToSign.isEmpty
              ? const <String, String>{}
              : await SignedMediaUrlService.instance.resolveUrls(
                  client: sb,
                  storagePaths: pathsToSign,
                );
          for (final m in mRowsList) {
            final pid = m['product_id']?.toString();
            if (pid != null) {
              final item = ProductImageItem.fromStorageJson(m);
              final sp = m['storage_path']?.toString();
              ProductImageItem resolvedItem = item;
              if (sp != null &&
                  sp.isNotEmpty &&
                  (item.remoteUrl == null || item.remoteUrl!.isEmpty)) {
                final url = signedUrls[sp];
                if (url != null && url.isNotEmpty) {
                  resolvedItem = item.copyWith(remoteUrl: url);
                }
              }
              mediaByProduct.putIfAbsent(pid, () => []).add(resolvedItem);
            }
          }
        } catch (mErr) {
          AppLogger.warn('PurchasingRepository', 'Media enrichment error: $mErr');
        }
      }

      final resolvedLines = <PurchaseOrderLineDetail>[];
      for (final l in linesRaw) {
        final lMap = Map<String, dynamic>.from(l as Map);
        final vid = lMap['variant_id']?.toString();
        final pid = lMap['product_id']?.toString();

        final vInfo = vid != null ? variantMap[vid] : null;
        final barcode = vInfo?['barcode']?.toString();
        final color = vInfo?['color']?.toString();
        final size = vInfo?['size']?.toString();
        final colorOptionId = vInfo?['color_option_value_id']?.toString();

        String? imageUrl;
        if (pid != null && mediaByProduct.containsKey(pid)) {
          imageUrl = ProductImageResolver.resolveVariantImageUrl(
            images: mediaByProduct[pid]!,
            colorOptionValueId: colorOptionId,
            colorName: color,
          );
        }

        resolvedLines.add(
          PurchaseOrderLineDetail.fromJson(
            lMap,
            barcode: barcode,
            color: color,
            size: size,
            imageUrl: imageUrl,
          ),
        );
      }

      return PurchaseOrderDetail.fromJson(poData, resolvedLines: resolvedLines);
    } catch (e) {
      throw mapPurchasingError(e);
    }
  }

  /// Fetches historical receipts recorded for a purchase order.
  Future<List<PurchaseOrderReceipt>> getPurchaseOrderReceiptHistory(
    String purchaseOrderId,
  ) async {
    if (testingReceiptHistoryHandler != null) {
      return testingReceiptHistoryHandler!(purchaseOrderId);
    }

    final sb = _resolvedClient;
    if (sb == null) {
      throw const PurchasingNetworkException(
        userMessage: 'Supabase client is not available.',
      );
    }

    try {
      final receiptRows = await sb
          .from('purchase_order_receipts')
          .select('''
            id,
            purchase_order_id,
            destination_location_id,
            received_by,
            received_at,
            locations:destination_location_id (
              id,
              name
            ),
            profiles:received_by (
              id,
              full_name
            ),
            purchase_order_receipt_lines (
              id,
              receipt_id,
              purchase_order_line_id,
              variant_id,
              quantity,
              unit_cost_cents,
              purchase_order_lines:purchase_order_line_id (
                id,
                product_name,
                sku
              ),
              product_variants:variant_id (
                id,
                color,
                size
              )
            )
          ''')
          .eq('purchase_order_id', purchaseOrderId)
          .order('received_at', ascending: false)
          .limit(200);

      final list = receiptRows as List;
      if (list.isEmpty) {
        return [];
      }

      return list.map((r) {
        final rMap = Map<String, dynamic>.from(r as Map);
        final rawLines = (rMap['purchase_order_receipt_lines'] as List? ?? []);

        final lines = rawLines.map((l) {
          final lMap = Map<String, dynamic>.from(l as Map);
          final poLine = lMap['purchase_order_lines'] is Map
              ? lMap['purchase_order_lines'] as Map
              : null;
          final variant = lMap['product_variants'] is Map
              ? lMap['product_variants'] as Map
              : null;

          return PurchaseOrderReceiptLine.fromJson(
            lMap,
            productName: poLine?['product_name']?.toString(),
            sku: poLine?['sku']?.toString(),
            color: variant?['color']?.toString(),
            size: variant?['size']?.toString(),
          );
        }).toList();

        return PurchaseOrderReceipt.fromJson(rMap, lines: lines);
      }).toList();
    } catch (e) {
      throw mapPurchasingError(e);
    }
  }

  /// Receives specific purchase order line items using the server-authoritative
  /// receive_purchase_order_lines RPC with caller-provided idempotency key.
  Future<PurchaseOrderReceiptResult> receivePurchaseOrderLines({
    required String purchaseOrderId,
    required String idempotencyKey,
    required List<ReceivePurchaseOrderLineInput> items,
  }) async {
    if (testingReceiveLinesHandler != null) {
      final result = testingReceiveLinesHandler!(
        purchaseOrderId: purchaseOrderId,
        idempotencyKey: idempotencyKey,
        items: items,
      );
      if (result.success || result.idempotentReplay) {
        try {
          InventoryChangeNotifier.instance.notifyInventoryChanged();
          final bizId = CurrentBusinessService.instance.currentBusinessId;
          if (bizId != null) {
            ReportingRefreshCoordinator.instance.notifySalesDataChanged(
              businessId: bizId,
              locationId: result.destinationLocationId,
            );
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('PurchasingRepository', 'Handled exception in receivePurchaseOrderLines', error, stackTrace);
        }
      }
      return result;
    }

    if (items.isEmpty) {
      throw const InvalidReceiptPayloadException(
        userMessage: 'At least one line item must be received.',
      );
    }

    final sb = _resolvedClient;
    if (sb == null) {
      throw const PurchasingNetworkException(
        userMessage: 'Supabase client is not available.',
      );
    }

    try {
      final rpcPayload = {
        'p_purchase_order_id': purchaseOrderId,
        'p_receipt_idempotency_key': idempotencyKey,
        'p_received_items': items.map((i) => i.toJson()).toList(),
      };

      final res = await sb.rpc(
        'receive_purchase_order_lines',
        params: rpcPayload,
      );

      if (res == null || res is! Map) {
        throw const GenericPurchasingException(
          userMessage: 'Malformed response returned from receiving service.',
        );
      }

      final result = PurchaseOrderReceiptResult.fromJson(
        Map<String, dynamic>.from(res),
      );

      // Invalidate app-wide inventory & reporting caches
      try {
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        final bizId = CurrentBusinessService.instance.currentBusinessId;
        if (bizId != null) {
          ReportingRefreshCoordinator.instance.notifySalesDataChanged(
            businessId: bizId,
            locationId: result.destinationLocationId,
          );
        }
      } catch (invalErr) {
        AppLogger.debug('PurchasingRepository', 'Cache invalidation note: $invalErr');
      }

      return result;
    } catch (e) {
      throw mapPurchasingError(e);
    }
  }

  Future<Map<String, dynamic>> processSupplierReturn({
    required String businessId,
    required String locationId,
    String? supplierId,
    String? reason,
    List<Map<String, dynamic>> items = const [],
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw Exception('Supabase client not available');
    }

    final payload = {
      'business_id': businessId,
      'location_id': locationId,
      'supplier_id': supplierId,
      'reason': reason ?? 'Return to Supplier',
      'items': items,
    };

    final res = await sb.rpc(
      'process_supplier_return',
      params: {'payload': payload},
    );
    if (res is Map<String, dynamic>) {
      return res;
    }
    return {'success': true, 'result': res};
  }

  Future<String?> resolveCurrentBusinessId() async {
    final centralId = CurrentBusinessService.instance.currentBusinessId;
    if (centralId != null &&
        centralId.isNotEmpty &&
        !centralId.startsWith('biz_')) {
      return centralId;
    }

    final sb = _resolvedClient;
    if (sb == null) return null;
    final user = sb.auth.currentUser;
    if (user == null) return null;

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

      return business?['id'] as String?;
    } catch (e) {
      AppLogger.warn('PurchasingRepository', 'Error resolving business_id: $e');
      return null;
    }
  }

  /// Authoritative query for purchasable products and variants.
  /// Fashion inventory requires purchasing variants/SKUs.
  /// Stock balance at destination location does NOT filter out purchasable items.
  Future<List<PurchasableVariant>> getPurchasableVariants({
    required String businessId,
    String? destinationLocationId,
  }) async {
    if (testingError != null) {
      throw testingError!;
    }
    if (testingPurchasableVariants != null) {
      return List<PurchasableVariant>.from(testingPurchasableVariants!);
    }

    final resolvedBusinessId =
        businessId.isNotEmpty && !businessId.startsWith('biz_')
        ? businessId
        : (await resolveCurrentBusinessId() ?? businessId);

    final sb = _resolvedClient;
    if (sb == null || sb.auth.currentUser == null) {
      AppLogger.warn('PurchasingRepository', 'Cannot fetch purchasable variants: client unauthenticated or null.');
      throw Exception('Authentication required to load purchasing catalog.');
    }

    try {
      AppLogger.debug('PurchasingDiagnostics', 'Current business ID: $resolvedBusinessId');
      AppLogger.debug('PurchasingDiagnostics', 'Destination location ID: $destinationLocationId');

      // 1. Fetch products and stock-bearing variants with color-aware media (paged)
      final rawProducts = await SupabasePagination.fetchAllPaged(
        (from, to) => sb
            .from('products')
            .select('''
              id,
              name,
              supplier_id,
              status,
              product_variants (
                id,
                product_id,
                sku,
                barcode,
                color,
                color_option_value_id,
                size,
                material,
                cost_price_cents,
                retail_price_cents,
                status
              ),
              product_media (
                id,
                storage_path,
                is_primary,
                sort_order,
                color_option_value_id
              )
            ''')
            .eq('business_id', resolvedBusinessId)
            .neq('status', 'archived')
            .order('name')
            .order('id')
            .range(from, to),
        tag: 'PurchasingRepository',
        entity: 'products',
      );
      int rawVariantsCount = 0;
      for (final p in rawProducts) {
        final vList = (p['product_variants'] as List? ?? []);
        rawVariantsCount += vList.length;
      }
      AppLogger.debug('PurchasingDiagnostics', 'Raw products returned: ${rawProducts.length}');
      AppLogger.debug('PurchasingDiagnostics', 'Raw variants returned: $rawVariantsCount');

      // 2. Fetch suppliers mapping safely (isolated query, no fragile joins)
      final Map<String, String> supplierMap = {};
      try {
        final suppRows = await SupabasePagination.fetchAllPaged(
          (from, to) => sb
              .from('suppliers')
              .select('id, name')
              .eq('business_id', resolvedBusinessId)
              .order('id')
              .range(from, to),
          tag: 'PurchasingRepository',
          entity: 'suppliers',
        );
        for (final s in suppRows) {
          final sid = s['id'] as String?;
          final sname = s['name'] as String?;
          if (sid != null && sname != null) {
            supplierMap[sid] = sname;
          }
        }
      } catch (sErr) {
        AppLogger.warn('PurchasingRepository', 'suppliers lookup error: $sErr');
      }

      // 3. Location balances for destination if provided (display-only, never filters out items)
      final Map<String, int> availableMap = {};
      if (destinationLocationId != null &&
          destinationLocationId.isNotEmpty &&
          destinationLocationId != 'all') {
        try {
          final bRows = await SupabasePagination.fetchAllPaged(
            (from, to) => sb
                .from('inventory_balances')
                .select('id, variant_id, available_qty')
                .eq('business_id', resolvedBusinessId)
                .eq('location_id', destinationLocationId)
                .order('id')
                .range(from, to),
            tag: 'PurchasingRepository',
            entity: 'inventory_balances',
          );
          for (final b in bRows) {
            final vid = b['variant_id'] as String?;
            final qty = (b['available_qty'] as num?)?.toInt() ?? 0;
            if (vid != null) availableMap[vid] = qty;
          }
        } catch (bErr) {
          AppLogger.warn('PurchasingRepository', 'inventory_balances query error: $bErr');
        }
      }

      final List<PurchasableVariant> result = [];
      int productsAfterStatusFilter = 0;

      final purchasableMediaPaths = <String>[];
      for (final pMap in rawProducts) {
        if ((pMap['status'] as String? ?? 'active') == 'archived') continue;
        for (final m in (pMap['product_media'] as List? ?? [])) {
          final sp = (m as Map)['storage_path'] as String?;
          if (sp != null && sp.isNotEmpty) purchasableMediaPaths.add(sp);
        }
      }
      final signedMediaMap = purchasableMediaPaths.isEmpty
          ? const <String, String>{}
          : await SignedMediaUrlService.instance.resolveUrls(
              client: sb,
              storagePaths: purchasableMediaPaths,
            );

      for (final pMap in rawProducts) {
        final prodId = pMap['id'] as String;
        final prodName = pMap['name'] as String? ?? 'Product';
        final prodStatus = pMap['status'] as String? ?? 'active';

        // Filter: only exclude archived products (active, published, and draft are purchasable)
        if (prodStatus == 'archived') continue;
        productsAfterStatusFilter++;

        final suppId = pMap['supplier_id'] as String?;
        final suppName = suppId != null ? supplierMap[suppId] : null;

        final mediaList = (pMap['product_media'] as List? ?? []).map((m) {
          final item = ProductImageItem.fromStorageJson(
            m as Map<String, dynamic>,
          );
          final sp = m['storage_path'] as String?;
          if (sp != null &&
              sp.isNotEmpty &&
              (item.remoteUrl == null || item.remoteUrl!.isEmpty)) {
            final resolvedUrl = signedMediaMap[sp];
            if (resolvedUrl != null && resolvedUrl.isNotEmpty) {
              return item.copyWith(remoteUrl: resolvedUrl);
            }
          }
          return item;
        }).toList();

        final variants = (pMap['product_variants'] as List? ?? [])
            .map((v) => Map<String, dynamic>.from(v as Map))
            .toList();

        for (final v in variants) {
          final vStatus = v['status'] as String? ?? 'active';
          // Filter: only exclude archived variants
          if (vStatus == 'archived') continue;

          final costCents = (v['cost_price_cents'] as num?)?.toInt() ?? 0;
          final retailCents = (v['retail_price_cents'] as num?)?.toInt() ?? 0;
          final costPrice = costCents > 0 ? (costCents ~/ 100) : 0;
          final retailPrice = retailCents > 0 ? (retailCents ~/ 100) : 0;
          final colorOptionId = v['color_option_value_id'] as String?;
          final colorName = v['color'] as String?;

          String? imgUrl;
          if (mediaList.isNotEmpty) {
            imgUrl = ProductImageResolver.resolveVariantImageUrl(
              images: mediaList,
              colorOptionValueId: colorOptionId,
              colorName: colorName,
            );
          }

          final variantId = v['id'] as String;
          result.add(
            PurchasableVariant(
              variantId: variantId,
              productId: prodId,
              productName: prodName,
              sku: v['sku'] as String? ?? 'SKU',
              barcode: v['barcode'] as String?,
              color: colorName,
              colorOptionValueId: colorOptionId,
              size: v['size'] as String?,
              material: v['material'] as String?,
              costPrice: costPrice,
              retailPrice: retailPrice,
              supplierId: suppId,
              supplierName: suppName,
              imageUrl: imgUrl,
              availableStock: availableMap[variantId] ?? 0,
              productStatus: prodStatus,
              variantStatus: vStatus,
            ),
          );
        }
      }

      AppLogger.debug('PurchasingDiagnostics', 'Products after status filter: $productsAfterStatusFilter');
      AppLogger.debug('PurchasingDiagnostics', 'Variants after status filter: ${result.length}');
      return result;
    } catch (e, st) {
      AppLogger.warn('PurchasingRepository', 'getPurchasableVariants error: $e\n$st');
      rethrow;
    }
  }

  /// Links a product to a supplier for future purchase orders.
  Future<bool> linkProductToSupplier({
    required String productId,
    required String supplierId,
  }) async {
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        await sb
            .from('products')
            .update({
              'supplier_id': supplierId,
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', productId);
        return true;
      } catch (e) {
        AppLogger.warn('PurchasingRepository', 'linkProductToSupplier error: $e');
        return false;
      }
    }
    return false;
  }
}
