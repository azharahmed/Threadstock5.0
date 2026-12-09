import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../../sales/data/sales_repository.dart';
import '../domain/models/product_variant.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class ProductActivityEvent {
  final String id;
  final String eventType;
  final String title;
  final String variantDescription;
  final String detail;
  final String? referenceId;
  final DateTime timestamp;
  final IconData icon;
  final Color iconColor;
  final Color badgeBg;

  const ProductActivityEvent({
    required this.id,
    required this.eventType,
    required this.title,
    required this.variantDescription,
    required this.detail,
    this.referenceId,
    required this.timestamp,
    required this.icon,
    required this.iconColor,
    required this.badgeBg,
  });
}

class ProductActivityService {
  ProductActivityService._();
  static final ProductActivityService instance = ProductActivityService._();

  SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  Future<List<ProductActivityEvent>> getProductActivity({
    required String productId,
    required String productName,
    required List<ProductVariant> variants,
    String? businessId,
  }) async {
    final events = <ProductActivityEvent>[];
    final seenKeys = <String>{};

    final resolvedBizId =
        businessId ??
        CurrentBusinessService.instance.currentBusinessId ??
        'default_business';

    final variantMap = <String, ProductVariant>{
      for (final v in variants) v.id: v,
    };
    final variantIds = variants.map((v) => v.id).toList();

    String formatVariantDesc(String? variantId) {
      if (variantId != null && variantMap.containsKey(variantId)) {
        final v = variantMap[variantId]!;
        final parts = <String>[];
        if (v.color != null && v.color!.isNotEmpty) parts.add(v.color!);
        if (v.size != null && v.size!.isNotEmpty) parts.add(v.size!);
        if (parts.isNotEmpty) {
          return '$productName • ${parts.join(" / ")}';
        }
        if (v.sku.isNotEmpty) {
          return '$productName • ${v.sku}';
        }
      }
      return productName;
    }

    final sb = _client;

    // 1. Check in-memory fallback sales first (test environments)
    if (SalesRepository.inMemorySales.isNotEmpty) {
      for (final sale in SalesRepository.inMemorySales) {
        if (sale.businessId != resolvedBizId) continue;
        for (final item in sale.items) {
          if (item.productId == productId ||
              variantIds.contains(item.variantId)) {
            final key = 'sale_${sale.id}_${item.variantId}_${item.id}';
            if (!seenKeys.add(key)) continue;

            final time = sale.completedAt ?? sale.createdAt ?? DateTime.now();
            final ref = sale.saleNumber.isNotEmpty
                ? sale.saleNumber
                : 'TS-${sale.id.substring(0, sale.id.length > 8 ? 8 : sale.id.length)}';
            events.add(
              ProductActivityEvent(
                id: key,
                eventType: 'sale',
                title: 'Sale completed',
                variantDescription: formatVariantDesc(item.variantId),
                detail:
                    '${item.quantity} unit${item.quantity == 1 ? '' : 's'} sold',
                referenceId: ref,
                timestamp: time,
                icon: Icons.shopping_bag_outlined,
                iconColor: const Color(0xFF15803D),
                badgeBg: const Color(0xFFDCFCE7),
              ),
            );
          }
        }
      }
    }

    // 2. Authoritative database queries if client is available
    if (sb != null && sb.auth.currentUser != null) {
      try {
        // Query inventory ledger for all variants of this product
        if (variantIds.isNotEmpty) {
          final ledgerRows = await sb
              .from('inventory_ledger')
              .select('''
                id,
                variant_id,
                event_type,
                quantity_delta,
                available_delta,
                reference_type,
                reference_id,
                created_at,
                metadata
              ''')
              .eq('business_id', resolvedBizId)
              .inFilter('variant_id', variantIds)
              .order('created_at', ascending: false)
              .limit(50);

          for (final row in (ledgerRows as List)) {
            final map = row as Map<String, dynamic>;
            final id = map['id'] as String;
            final evType = (map['event_type'] as String? ?? 'adjustment')
                .toLowerCase();
            final vid = map['variant_id'] as String?;
            final refId = map['reference_id'] as String?;
            final qDelta = (map['quantity_delta'] as num?)?.toInt() ?? 0;
            final createdAt = map['created_at'] != null
                ? DateTime.tryParse(map['created_at'] as String) ??
                      DateTime.now()
                : DateTime.now();

            final key = '${evType}_${refId ?? id}_$vid';
            if (!seenKeys.add(key)) continue;

            final meta = map['metadata'] is Map
                ? map['metadata'] as Map<String, dynamic>
                : null;
            String? metaContext;
            if (meta != null) {
              if (meta['notes'] is String &&
                  (meta['notes'] as String).trim().isNotEmpty) {
                metaContext = (meta['notes'] as String).trim();
              } else if (meta['reason'] is String &&
                  (meta['reason'] as String).trim().isNotEmpty) {
                metaContext = (meta['reason'] as String).trim();
              } else if (meta['description'] is String &&
                  (meta['description'] as String).trim().isNotEmpty) {
                metaContext = (meta['description'] as String).trim();
              }
            }

            String title;
            String detail;
            IconData icon;
            Color iconColor;
            Color badgeBg;

            if (evType == 'sale') {
              title = 'Sale completed';
              final unitsSold = qDelta.abs();
              detail = '$unitsSold unit${unitsSold == 1 ? '' : 's'} sold';
              icon = Icons.shopping_bag_outlined;
              iconColor = const Color(0xFF15803D);
              badgeBg = const Color(0xFFDCFCE7);
            } else if (evType.contains('return')) {
              title = 'Item returned';
              final unitsRet = qDelta.abs();
              detail = '$unitsRet unit${unitsRet == 1 ? '' : 's'} returned';
              icon = Icons.keyboard_return_rounded;
              iconColor = const Color(0xFFB45309);
              badgeBg = const Color(0xFFFEF3C7);
            } else if (evType == 'stock_in' ||
                evType.contains('purchase') ||
                evType == 'po_receive') {
              final isPo = (map['reference_type'] == 'purchase_order') ||
                  (meta != null && (meta.containsKey('purchase_order_id') || meta.containsKey('purchase_order_number')));
              title = isPo ? 'Purchase Order Received' : 'Stock received';
              detail = '+$qDelta units received';
              icon = Icons.move_to_inbox_rounded;
              iconColor = const Color(0xFF0369A1);
              badgeBg = const Color(0xFFE0F2FE);
            } else if (evType == 'opening_stock') {
              title = 'Opening stock';
              detail = '+$qDelta units initial stock';
              icon = Icons.inventory_2_outlined;
              iconColor = const Color(0xFF4B5563);
              badgeBg = const Color(0xFFF3F4F6);
            } else if (evType == 'adjustment') {
              title = 'Manual stock adjustment';
              detail = '${qDelta >= 0 ? "+$qDelta" : "$qDelta"} units adjusted';
              icon = Icons.tune_rounded;
              iconColor = const Color(0xFF6B7280);
              badgeBg = const Color(0xFFF3F4F6);
            } else if (evType.contains('transfer')) {
              title = evType.contains('in') ? 'Transfer in' : 'Transfer out';
              detail = '${qDelta >= 0 ? "+$qDelta" : "$qDelta"} units';
              icon = Icons.swap_horiz_rounded;
              iconColor = const Color(0xFF7C3AED);
              badgeBg = const Color(0xFFEDE9FE);
            } else if (evType.contains('count')) {
              title = 'Stock count reconciliation';
              detail =
                  '${qDelta >= 0 ? "+$qDelta" : "$qDelta"} units reconciled';
              icon = Icons.fact_check_outlined;
              iconColor = const Color(0xFF0284C7);
              badgeBg = const Color(0xFFE0F2FE);
            } else {
              title = 'Inventory update';
              detail = '${qDelta >= 0 ? "+$qDelta" : "$qDelta"} units';
              icon = Icons.history_rounded;
              iconColor = const Color(0xFF6B7280);
              badgeBg = const Color(0xFFF3F4F6);
            }

            if (metaContext != null && metaContext.isNotEmpty) {
              detail = '$detail • $metaContext';
            }

            final resolvedRef = (meta != null && meta['purchase_order_number'] is String)
                ? meta['purchase_order_number'] as String
                : refId;

            events.add(
              ProductActivityEvent(
                id: id,
                eventType: evType,
                title: title,
                variantDescription: formatVariantDesc(vid),
                detail: detail,
                referenceId: resolvedRef,
                timestamp: createdAt,
                icon: icon,
                iconColor: iconColor,
                badgeBg: badgeBg,
              ),
            );
          }
        }
      } catch (e, st) {
        if (e is PostgrestException && e.code == '42703') {
          AppLogger.warn('ProductActivityService', '42703 undefined_column error: ${e.message}');
          rethrow;
        }
        AppLogger.warn('ProductActivityService', 'Error fetching ledger activity: $e\n$st');
      }

      // Query sales table for any completed sales not captured in ledger
      try {
        final List<dynamic> saleItemRows;
        var q = sb.from('sale_items').select('''
              id,
              quantity,
              variant_id,
              product_id,
              created_at,
              sales:sale_id (
                id,
                sale_number,
                status,
                completed_at,
                created_at
              )
            ''');

        if (variantIds.isNotEmpty) {
          saleItemRows = await q
              .inFilter('variant_id', variantIds)
              .order('created_at', ascending: false)
              .limit(50);
        } else {
          saleItemRows = await q
              .eq('product_id', productId)
              .order('created_at', ascending: false)
              .limit(50);
        }

        for (final row in saleItemRows) {
          final map = row as Map<String, dynamic>;
          final saleMap = map['sales'] as Map<String, dynamic>?;
          if (saleMap == null) continue;
          final status = (saleMap['status'] as String? ?? '').toLowerCase();
          if (status != 'completed') continue;

          final saleId = saleMap['id'] as String;
          final vid = map['variant_id'] as String?;
          final saleNo = saleMap['sale_number'] as String? ?? 'TS-$saleId';

          final key = 'sale_${saleNo}_$vid';
          if (!seenKeys.add(key)) continue;

          final qty = (map['quantity'] as num?)?.toInt() ?? 1;
          final timeStr =
              saleMap['completed_at'] as String? ??
              saleMap['created_at'] as String?;
          final time = timeStr != null
              ? DateTime.tryParse(timeStr) ?? DateTime.now()
              : DateTime.now();

          events.add(
            ProductActivityEvent(
              id: 'si_${map['id']}',
              eventType: 'sale',
              title: 'Sale completed',
              variantDescription: formatVariantDesc(vid),
              detail: '$qty unit${qty == 1 ? '' : 's'} sold',
              referenceId: saleNo,
              timestamp: time,
              icon: Icons.shopping_bag_outlined,
              iconColor: const Color(0xFF15803D),
              badgeBg: const Color(0xFFDCFCE7),
            ),
          );
        }
      } catch (e) {
        AppLogger.warn('ProductActivityService', 'Error querying sale items: $e');
      }

      // Query returns via canonical reporting layer
      try {
        final returns = await SalesRepository.instance.getSaleReturns(
          businessId: resolvedBizId,
        );
        for (final ret in returns) {
          if (ret.status.toLowerCase() != 'completed') continue;
          for (final line in ret.lines) {
            final vid = line.variantId ?? line.originalItem.variantId;
            if (vid != null &&
                (variantIds.contains(vid) ||
                    line.originalItem.productId == productId)) {
              final key = 'return_${ret.number}_$vid';
              if (!seenKeys.add(key)) continue;

              final time = ret.createdAt;
              events.add(
                ProductActivityEvent(
                  id: 'ret_${ret.id}_${line.saleItemId}',
                  eventType: 'return',
                  title: 'Item returned',
                  variantDescription: formatVariantDesc(vid),
                  detail:
                      '${line.quantity} unit${line.quantity == 1 ? '' : 's'} returned',
                  referenceId: ret.number,
                  timestamp: time,
                  icon: Icons.keyboard_return_rounded,
                  iconColor: const Color(0xFFB45309),
                  badgeBg: const Color(0xFFFEF3C7),
                ),
              );
            }
          }
        }
      } catch (e) {
        AppLogger.warn('ProductActivityService', 'Error querying returns for activity: $e');
      }
    }

    // Sort all events descending by timestamp
    events.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return events;
  }
}
