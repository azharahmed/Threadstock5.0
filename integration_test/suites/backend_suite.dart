import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';
import 'session.dart';

const _m = 'Business logic (database)';

SupabaseClient get _sb => Supabase.instance.client;

/// Calls an RPC and returns the JSON result, or throws the database message.
Future<Map<String, dynamic>> _rpc(String fn, Map<String, dynamic> payload,
    {SupabaseClient? client}) async {
  final res = await (client ?? _sb).rpc(fn, params: {'payload': payload});
  return Map<String, dynamic>.from(res as Map);
}

/// Returns the error message an RPC raises, or null if it succeeded.
Future<String?> _rpcError(String fn, Map<String, dynamic> payload,
    {SupabaseClient? client}) async {
  try {
    final res = await _rpc(fn, payload, client: client);
    if (res['success'] == false) return '${res['message'] ?? res}';
    return null;
  } on PostgrestException catch (e) {
    return e.message;
  } catch (e) {
    return '$e';
  }
}

class _Fixture {
  late String businessId;
  late String locationId;
  late String brandId;
  late String categoryId;
  late String supplierId;
  late String trackedProductId;
  late String trackedVariantId;
  late String untrackedProductId;
  late String untrackedVariantId;
  int trackedPriceMinor = 100000; // 1,000.00
  int untrackedPriceMinor = 50000; // 500.00
}

Future<int> _available(String businessId, String locationId, String variantId) async {
  final row = await _sb
      .from('inventory_balances')
      .select('available_qty')
      .eq('business_id', businessId)
      .eq('location_id', locationId)
      .eq('variant_id', variantId)
      .maybeSingle();
  return (row?['available_qty'] as num?)?.toInt() ?? 0;
}

Future<Map<String, dynamic>?> _balanceRow(String b, String l, String v) => _sb
    .from('inventory_balances')
    .select()
    .eq('business_id', b)
    .eq('location_id', l)
    .eq('variant_id', v)
    .maybeSingle();

Future<int> _ledgerCount(String b, String variantId, String eventType) async {
  final rows = await _sb
      .from('inventory_ledger')
      .select('id')
      .eq('business_id', b)
      .eq('variant_id', variantId)
      .eq('event_type', eventType);
  return (rows as List).length;
}

Map<String, dynamic> _item(_Fixture f, {bool tracked = true, int qty = 1}) => {
  'product_id': tracked ? f.trackedProductId : f.untrackedProductId,
  'variant_id': tracked ? f.trackedVariantId : f.untrackedVariantId,
  'quantity': qty,
};

Future<Map<String, dynamic>> _quote(_Fixture f, List<Map<String, dynamic>> items,
    {String discountType = 'none', num rate = 0, int flat = 0}) async {
  final res = await _sb.rpc('quote_sale_tax_and_total', params: {
    'p_business_id': f.businessId,
    'p_items': items,
    'p_discount_type': discountType,
    'p_discount_rate': rate,
    'p_flat_minor': flat,
  });
  return Map<String, dynamic>.from(res as Map);
}

Map<String, dynamic> _salePayload(_Fixture f, List<Map<String, dynamic>> items, int total,
    {String? key, String? saleId, String discountType = 'none', num rate = 0, int flat = 0, int? payAmount}) {
  return {
    'business_id': f.businessId,
    'location_id': f.locationId,
    'items': items,
    'discount_type': discountType,
    'discount_rate': rate,
    'discount_minor': flat,
    'idempotency_key': ?key,
    'sale_id': ?saleId,
    'payments': total == 0
        ? []
        : [
            {'payment_method': 'cash', 'amount_minor': payAmount ?? total, 'processing_type': 'recorded'},
          ],
  };
}

Future<void> runBackendSuite(TestSession s) async {
  final rec = s.rec;

  if (!s.canUseBackend || !s.onboardingDone) {
    rec.skip(_m, 'DB-00', 'Sales / stock / stock-count rules against the real database',
        _blockedReason(s));
    return;
  }

  final f = _Fixture();
  var setupOk = true;

  // ------------------------------------------------------------------ setup
  await rec.runCase(_m, 'DB-01', 'Test data can be created (brand, category, supplier, location)', () async {
    f.businessId = s.businessId!;
    final locations = await LocationRepository().getLocations(businessId: f.businessId);
    check(locations.isNotEmpty, 'Onboarding left the business without any stock location');
    f.locationId = locations.first.id;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    f.brandId = (await BrandRepository().createBrand(name: 'QA Brand $stamp', businessId: f.businessId)).id;
    f.categoryId = (await CategoryRepository().createCategory(name: 'QA Category $stamp', businessId: f.businessId)).id;
    f.supplierId = (await SupplierRepository().createSupplier(name: 'QA Supplier $stamp', businessId: f.businessId)).id;
  });
  setupOk = rec.results.last.failures.isEmpty;

  Future<Map<String, String>> publish(String name, String sku,
      {required bool tracked, required int priceMinor, int opening = 0}) async {
    final p = await ProductRepository().publishProduct(
      businessId: f.businessId,
      name: name,
      brandId: f.brandId,
      categoryId: f.categoryId,
      supplierId: f.supplierId,
      taxCategory: 'Apparel Standard (12% GST)',
      costPriceCents: priceMinor ~/ 2,
      retailPriceCents: priceMinor,
      sku: sku,
      trackStockLevels: tracked,
      locationId: f.locationId,
      openingStock: opening,
    );
    final v = await _sb.from('product_variants').select('id').eq('product_id', p.id).limit(1);
    check((v as List).isNotEmpty, 'Product ${p.id} was created without any variant');
    return {'product': p.id, 'variant': (v.first['id'] as String)};
  }

  if (setupOk) {
    await rec.runCase(_m, 'DB-02', 'Publish a stock-tracked product with opening stock 10', () async {
      final ids = await publish('QA Tracked Shirt', 'QA-T-${DateTime.now().millisecondsSinceEpoch}',
          tracked: true, priceMinor: f.trackedPriceMinor, opening: 10);
      f.trackedProductId = ids['product']!;
      f.trackedVariantId = ids['variant']!;
      final qty = await _available(f.businessId, f.locationId, f.trackedVariantId);
      check(qty == 10, 'Opening stock should be 10 but the balance is $qty');
      final ledger = await _ledgerCount(f.businessId, f.trackedVariantId, 'stock_in');
      if (ledger == 0) rec.warn('Opening stock created no "stock_in" ledger row');
    });
    await rec.runCase(_m, 'DB-03', 'Publish a product that does NOT track stock', () async {
      final ids = await publish('QA Untracked Service', 'QA-U-${DateTime.now().millisecondsSinceEpoch}',
          tracked: false, priceMinor: f.untrackedPriceMinor);
      f.untrackedProductId = ids['product']!;
      f.untrackedVariantId = ids['variant']!;
    });
  } else {
    rec.skip(_m, 'DB-02', 'Publish a stock-tracked product', 'Blocked: DB-01 failed');
    rec.skip(_m, 'DB-03', 'Publish an untracked product', 'Blocked: DB-01 failed');
  }

  final haveProducts = setupOk &&
      rec.results.where((r) => r.id == 'DB-02' || r.id == 'DB-03').every((r) => r.failures.isEmpty);
  if (!haveProducts) {
    for (final id in [
      'DB-04 adjust stock up', 'DB-05 adjust below zero', 'DB-06 zero adjustment',
      'DB-07 concurrency guard', 'DB-08 damaged stock', 'DB-09 tax quote',
      'DB-10 complete sale', 'DB-11 idempotency', 'DB-12 payment mismatch',
      'DB-13 oversell', 'DB-14 untracked sale', 'DB-15 sale numbers',
      'DB-16 discounts', 'DB-17 hold and resume', 'DB-18 stock count clean',
      'DB-19 stock count variance', 'DB-20 second active count', 'DB-21 GST sale',
      'DB-22 signed-out access', 'DB-23 other business access',
    ]) {
      rec.skip(_m, id.split(' ').first, id.substring(id.indexOf(' ') + 1),
          'Blocked: test products could not be created');
    }
    return;
  }

  final b = f.businessId;
  final loc = f.locationId;
  final tv = f.trackedVariantId;

  // ------------------------------------------------------------ stock moves
  await rec.runCase(_m, 'DB-04', 'adjust_stock +5 raises stock to 15 and writes a ledger row', () async {
    final res = await _rpc('adjust_stock', {
      'business_id': b, 'location_id': loc, 'variant_id': tv,
      'quantity_delta': 5, 'reason': 'QA add',
    });
    check(res['success'] == true, 'adjust_stock did not report success: $res');
    check(await _available(b, loc, tv) == 15, 'Balance is not 15 after +5');
    check(await _ledgerCount(b, tv, 'adjustment') >= 1, 'No "adjustment" ledger row was written');
  });

  await rec.runCase(_m, 'DB-05', 'adjust_stock below zero is rejected and changes nothing', () async {
    final err = await _rpcError('adjust_stock', {
      'business_id': b, 'location_id': loc, 'variant_id': tv,
      'quantity_delta': -999, 'reason': 'QA remove too much',
    });
    check(err != null, 'Removing 999 units from 15 was accepted');
    check(await _available(b, loc, tv) == 15, 'Balance changed despite the rejection');
  });

  await rec.runCase(_m, 'DB-06', 'adjust_stock with a zero change is rejected', () async {
    final err = await _rpcError('adjust_stock', {
      'business_id': b, 'location_id': loc, 'variant_id': tv, 'quantity_delta': 0, 'reason': 'QA zero',
    });
    check(err != null, 'A zero adjustment was accepted');
  });

  await rec.runCase(_m, 'DB-07', 'adjust_stock refuses when expected quantity is stale', () async {
    final err = await _rpcError('adjust_stock', {
      'business_id': b, 'location_id': loc, 'variant_id': tv,
      'quantity_delta': 1, 'reason': 'QA stale', 'expected_current_qty': 3,
    });
    check(err != null, 'A stale expected_current_qty was ignored');
    check(await _available(b, loc, tv) == 15, 'Balance changed despite the rejection');
  });

  await rec.runCase(_m, 'DB-08', 'Damaged stock: mark, restore, write off, and invalid requests', () async {
    Future<Map<String, dynamic>> dmg(String action, int q, {String? reason = 'QA'}) =>
        _rpc('record_damaged_stock', {
          'business_id': b, 'location_id': loc, 'variant_id': tv,
          'action': action, 'quantity': q, 'reason': ?reason,
        });
    await dmg('mark_damaged', 3);
    var row = await _balanceRow(b, loc, tv);
    check(row?['available_qty'] == 12 && row?['damaged_qty'] == 3,
        'After marking 3 damaged expected available 12 / damaged 3, got ${row?['available_qty']} / ${row?['damaged_qty']}');
    await dmg('restore_sellable', 1);
    row = await _balanceRow(b, loc, tv);
    check(row?['available_qty'] == 13 && row?['damaged_qty'] == 2,
        'After restoring 1 expected 13 / 2, got ${row?['available_qty']} / ${row?['damaged_qty']}');
    await dmg('write_off', 2);
    row = await _balanceRow(b, loc, tv);
    check(row?['available_qty'] == 13 && row?['damaged_qty'] == 0,
        'After writing off 2 expected 13 / 0, got ${row?['available_qty']} / ${row?['damaged_qty']}');
    check(await _rpcError('record_damaged_stock', {
          'business_id': b, 'location_id': loc, 'variant_id': tv,
          'action': 'write_off', 'quantity': 5, 'reason': 'QA',
        }) != null, 'Writing off more damaged units than exist was accepted');
    check(await _rpcError('record_damaged_stock', {
          'business_id': b, 'location_id': loc, 'variant_id': tv,
          'action': 'mark_damaged', 'quantity': 1,
        }) != null, 'Marking damaged without a reason was accepted');
  });

  // ------------------------------------------------------------------- tax
  await rec.runCase(_m, 'DB-09', 'Tax quote: unregistered business charges no tax, lines are returned', () async {
    final q = await _quote(f, [_item(f, qty: 2)]);
    check(q['subtotal_minor'] == 2 * f.trackedPriceMinor,
        'Subtotal should be ${2 * f.trackedPriceMinor} but is ${q['subtotal_minor']}');
    check(q['total_minor'] == q['subtotal_minor'] - q['discount_minor'] + q['tax_minor'],
        'total != subtotal - discount + tax in $q');
    check((q['lines'] as List).length == 1, 'Quote returned the wrong number of lines');
    if (q['gst_registered'] == false) {
      check(q['tax_minor'] == 0, 'Unregistered business was charged tax: ${q['tax_minor']}');
    }
  });

  // ----------------------------------------------------------------- sales
  var saleNumber1 = '';
  await rec.runCase(_m, 'DB-10', 'Complete a cash sale: totals, stock decrement and ledger row', () async {
    final q = await _quote(f, [_item(f, qty: 2)]);
    final total = (q['total_minor'] as num).toInt();
    final before = await _available(b, loc, tv);
    final ledgerBefore = await _ledgerCount(b, tv, 'sale');
    final res = await _rpc('complete_sale', _salePayload(f, [_item(f, qty: 2)], total, key: 'qa-${DateTime.now().microsecondsSinceEpoch}'));
    check(res['success'] == true, 'complete_sale failed: $res');
    saleNumber1 = '${res['sale_number']}';
    check(RegExp(r'^TS-\d{4}-\d+$').hasMatch(saleNumber1), 'Unexpected sale number "$saleNumber1"');
    check(res['total_minor'] == total, 'Sale total ${res['total_minor']} differs from the quote $total');
    check(await _available(b, loc, tv) == before - 2, 'Stock did not drop by 2');
    check(await _ledgerCount(b, tv, 'sale') == ledgerBefore + 1,
        'The sale did not write a "sale" row to inventory_ledger');
  });

  await rec.runCase(_m, 'DB-11', 'Retrying with the same idempotency key sells only once', () async {
    final key = 'qa-idem-${DateTime.now().microsecondsSinceEpoch}';
    final q = await _quote(f, [_item(f)]);
    final total = (q['total_minor'] as num).toInt();
    final before = await _available(b, loc, tv);
    final r1 = await _rpc('complete_sale', _salePayload(f, [_item(f)], total, key: key));
    final r2 = await _rpc('complete_sale', _salePayload(f, [_item(f)], total, key: key));
    check(r1['success'] == true && r2['success'] == true, 'Sale or its retry failed: $r1 / $r2');
    check(r1['sale_id'] == r2['sale_id'], 'The retry created a second sale');
    check(await _available(b, loc, tv) == before - 1, 'Stock dropped more than once');
  });

  await rec.runCase(_m, 'DB-12', 'A payment that does not equal the total is rejected', () async {
    final q = await _quote(f, [_item(f)]);
    final total = (q['total_minor'] as num).toInt();
    final before = await _available(b, loc, tv);
    final err = await _rpcError('complete_sale', _salePayload(f, [_item(f)], total, payAmount: total - 100));
    check(err != null, 'A short payment was accepted');
    check(await _available(b, loc, tv) == before, 'Stock changed despite the rejection');
  });

  await rec.runCase(_m, 'DB-13', 'Selling more than is in stock is rejected', () async {
    final before = await _available(b, loc, tv);
    final q = await _quote(f, [_item(f, qty: before + 5)]);
    final err = await _rpcError('complete_sale', _salePayload(f, [_item(f, qty: before + 5)], (q['total_minor'] as num).toInt()));
    check(err != null, 'Sold ${before + 5} units with only $before in stock');
    check(await _available(b, loc, tv) == before, 'Stock changed despite the rejection');
  });

  await rec.runCase(_m, 'DB-14', 'A product that does not track stock can be sold', () async {
    final q = await _quote(f, [_item(f, tracked: false)]);
    final res = await _rpc('complete_sale',
        _salePayload(f, [_item(f, tracked: false)], (q['total_minor'] as num).toInt()));
    check(res['success'] == true, 'Untracked product sale failed: $res');
  });

  await rec.runCase(_m, 'DB-15', 'Consecutive sales get different, increasing sale numbers', () async {
    final q = await _quote(f, [_item(f)]);
    final total = (q['total_minor'] as num).toInt();
    final r1 = await _rpc('complete_sale', _salePayload(f, [_item(f)], total));
    final r2 = await _rpc('complete_sale', _salePayload(f, [_item(f)], total));
    final n1 = '${r1['sale_number']}';
    final n2 = '${r2['sale_number']}';
    check(n1 != n2, 'Two sales share the number $n1');
    int seq(String n) => int.parse(n.split('-').last);
    check(seq(n2) > seq(n1), 'Sale numbers are not increasing: $n1 then $n2');
  });

  await rec.runCase(_m, 'DB-16', 'Discounts: percentage math, and invalid discounts / quantities are rejected', () async {
    final items = [_item(f, qty: 2)];
    final q = await _quote(f, items, discountType: 'percentage', rate: 10);
    final subtotal = 2 * f.trackedPriceMinor;
    check(q['discount_minor'] == (subtotal * 0.10).round(),
        '10% of $subtotal should be ${(subtotal * 0.10).round()} but is ${q['discount_minor']}');
    check(await _quoteError(f, items, 'flat', 0, subtotal + 1) != null, 'A flat discount above the subtotal was accepted');
    check(await _quoteError(f, items, 'percentage', 101, 0) != null, 'A 101% discount was accepted');
    check(await _quoteError(f, [_item(f, qty: 0)], 'none', 0, 0) != null, 'Quantity 0 was accepted');
    check(await _quoteError(f, [_item(f, qty: -2)], 'none', 0, 0) != null, 'A negative quantity was accepted');
  });

  await rec.runCase(_m, 'DB-17', 'Hold a sale (no stock change), inspect it, then complete it once', () async {
    final items = [_item(f)];
    final q = await _quote(f, items);
    final total = (q['total_minor'] as num).toInt();
    final before = await _available(b, loc, tv);
    final held = await _rpc('hold_sale_with_session', {
      'business_id': b, 'location_id': loc, 'items': items,
    });
    check(held['success'] == true, 'hold_sale_with_session failed: $held');
    check(await _available(b, loc, tv) == before, 'Holding a sale changed stock');
    final saleId = '${held['sale_id']}';
    final details = await _sb.rpc('get_sale_details', params: {'p_business_id': b, 'p_sale_id': saleId});
    final d = Map<String, dynamic>.from(details as Map);
    check(d['success'] == true, 'get_sale_details failed: $d');
    check((d['items'] as List).length == 1, 'Held sale should contain one item');
    check(d['sale']['status'] == 'held', 'Held sale has status ${d['sale']['status']}');
    final done = await _rpc('complete_sale', _salePayload(f, items, total, saleId: saleId));
    check(done['success'] == true, 'Completing the held sale failed: $done');
    check(done['sale_number'] == held['sale_number'], 'Completing a held sale changed its number');
    check(await _available(b, loc, tv) == before - 1, 'Stock did not drop exactly once');
    final again = await _rpcError('complete_sale', _salePayload(f, items, total, saleId: saleId));
    check(again != null, 'A completed sale could be completed a second time');
  });

  // ------------------------------------------------------------ stock count
  String? countId;
  await rec.runCase(_m, 'DB-18', 'Stock count: start, count everything as expected, complete', () async {
    final start = await _rpc('start_stock_count', {'business_id': b, 'location_id': loc, 'count_type': 'full'});
    check(start['success'] == true, 'start_stock_count failed: $start');
    countId = '${start['count_id']}';
    final lines = await _sb.from('stock_count_lines').select('variant_id, expected_qty').eq('count_id', countId!);
    check((lines as List).isNotEmpty, 'The count contains no lines');
    check(lines.any((l) => l['variant_id'] == tv), 'The tracked test product is missing from the count');
    final sub = await _rpc('submit_stock_count', {
      'count_id': countId,
      'lines': lines.map((l) => {'variant_id': l['variant_id'], 'counted_qty': l['expected_qty']}).toList(),
    });
    check(sub['success'] == true, 'submit_stock_count failed: $sub');
    final done = await _rpc('complete_stock_count', {'count_id': countId});
    check(done['success'] == true, 'complete_stock_count failed: $done');
    check(done['status'] == 'completed', 'Count status is ${done['status']}');
    final second = await _rpcError('complete_stock_count', {'count_id': countId});
    check(second != null, 'A completed count could be completed again');
  });

  await rec.runCase(_m, 'DB-19', 'Stock count: a shortage of 1 lowers stock and writes a ledger row', () async {
    final before = await _available(b, loc, tv);
    final start = await _rpc('start_stock_count', {'business_id': b, 'location_id': loc, 'count_type': 'full'});
    check(start['success'] == true, 'start_stock_count failed: $start');
    final id = '${start['count_id']}';
    final lines = await _sb.from('stock_count_lines').select('variant_id, expected_qty').eq('count_id', id);
    await _rpc('submit_stock_count', {
      'count_id': id,
      'lines': (lines as List)
          .map((l) => {
                'variant_id': l['variant_id'],
                'counted_qty': l['variant_id'] == tv ? (l['expected_qty'] as int) - 1 : l['expected_qty'],
              })
          .toList(),
    });
    final done = await _rpc('complete_stock_count', {'count_id': id});
    check(done['success'] == true, 'complete_stock_count failed: $done');
    check(await _available(b, loc, tv) == before - 1, 'Stock should have dropped by 1');
    check(await _ledgerCount(b, tv, 'count_reconciliation') >= 1, 'No "count_reconciliation" ledger row');
  });

  await rec.runCase(_m, 'DB-20', 'Only one active stock count per location', () async {
    final first = await _rpc('start_stock_count', {'business_id': b, 'location_id': loc, 'count_type': 'full'});
    check(first['success'] == true, 'start_stock_count failed: $first');
    final err = await _rpcError('start_stock_count', {'business_id': b, 'location_id': loc, 'count_type': 'full'});
    check(err != null, 'A second active count was allowed for the same location');
    final cancel = await _rpc('cancel_stock_count', {'count_id': first['count_id'], 'reason': 'QA cleanup'});
    check(cancel['success'] == true, 'cancel_stock_count failed: $cancel');
  });

  // -------------------------------------------------------------------- GST
  await rec.runCase(_m, 'DB-21', 'GST-registered business: server adds tax and requires tax-inclusive payment', () async {
    try {
      final updated = await _sb
          .from('business_commerce_profiles')
          .update({'gst_registered': true, 'gstin': '29ABCDE1234F1Z5', 'tax_system': 'GST — India'})
          .eq('business_id', b)
          .select();
      if ((updated as List).isEmpty) {
        rec.warn('Could not switch the test business to GST-registered (no commerce profile row was '
            'updated, or row-level security blocked it). The app has no screen for this either.');
        return;
      }
    } catch (e) {
      rec.warn('Could not switch the test business to GST-registered from the client ($e); '
          'the app has no screen for this either.');
      return;
    }
    final items = [_item(f)];
    final q = await _quote(f, items);
    final expectedTax = (f.trackedPriceMinor * 0.12).round();
    check(q['gst_registered'] == true, 'Quote does not report the business as GST-registered');
    check(q['tax_minor'] == expectedTax, 'Expected 12% tax $expectedTax but got ${q['tax_minor']}');
    final total = (q['total_minor'] as num).toInt();
    check(total == f.trackedPriceMinor + expectedTax, 'Total should include tax');
    check(await _rpcError('complete_sale', _salePayload(f, items, total, payAmount: f.trackedPriceMinor)) != null,
        'A tax-exclusive payment was accepted for a GST sale');
    final ok = await _rpc('complete_sale', _salePayload(f, items, total));
    check(ok['success'] == true && ok['tax_minor'] == expectedTax, 'GST sale failed: $ok');
  });

  // --------------------------------------------------------------- security
  await rec.runCase(_m, 'DB-22', 'Signed-out callers cannot use stock or sales functions', () async {
    final anon = SupabaseClient(AppEnvironment.supabaseUrl, AppEnvironment.supabasePublishableKey);
    for (final fn in ['adjust_stock', 'complete_sale', 'start_stock_count', 'record_damaged_stock']) {
      final err = await _rpcError(fn, {'business_id': b, 'location_id': loc, 'variant_id': tv, 'quantity_delta': 1, 'reason': 'x'},
          client: anon);
      if (err == null) rec.fail('$fn worked without signing in');
    }
    await anon.dispose();
  });

  await rec.runCase(_m, 'DB-23', 'A user from another business cannot touch this business', () async {
    final other = SupabaseClient(
      AppEnvironment.supabaseUrl,
      AppEnvironment.supabasePublishableKey,
      authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit),
    );
    final stamp = DateTime.now().millisecondsSinceEpoch;
    try {
      final res = await other.auth.signUp(
        email: 'tsauto.other.$stamp@${RunSettings.emailDomain}',
        password: 'TsOther#99887x',
        data: {'full_name': 'QA Outsider', 'username': 'tsother_$stamp'},
      );
      if (res.session == null) {
        rec.warn('Second test user needs e-mail confirmation; cross-business check not run.');
        return;
      }
    } catch (e) {
      rec.warn('Could not create a second test user ($e); cross-business check not run.');
      return;
    }
    for (final call in [
      ('adjust_stock', {'business_id': b, 'location_id': loc, 'variant_id': tv, 'quantity_delta': 1, 'reason': 'x'}),
      ('complete_sale', _salePayload(f, [_item(f)], 100000)),
      ('start_stock_count', {'business_id': b, 'location_id': loc, 'count_type': 'full'}),
    ]) {
      final err = await _rpcError(call.$1, call.$2, client: other);
      if (err == null) rec.fail('${call.$1} succeeded for a user who is not in this business');
    }
    final rows = await other.from('inventory_balances').select('id').eq('business_id', b);
    if ((rows as List).isNotEmpty) rec.fail('Another business can read this business\'s stock balances');
    await other.auth.signOut();
    await other.dispose();
  });
}

Future<String?> _quoteError(_Fixture f, List<Map<String, dynamic>> items, String type, num rate, int flat) async {
  try {
    await _quote(f, items, discountType: type, rate: rate, flat: flat);
    return null;
  } on PostgrestException catch (e) {
    return e.message;
  }
}

String _blockedReason(TestSession s) =>
    'Blocked: ${s.onboardingDone ? 'smoke mode' : 'sign-up / onboarding did not finish'}';
