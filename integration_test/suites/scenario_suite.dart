import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, AuthFlowType, PostgrestException, Supabase, SupabaseClient;
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/brand_repository.dart';
import 'package:threadstock/features/inventory/data/category_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';
import 'app_suite.dart';
import 'session.dart';

const _m = 'Scenario: retail chain';

// ------------------------------------------------------------------ definitions

class _P {
  const _P(this.name, this.category, this.brand, this.supplier, this.cost, this.price, this.colors);
  final String name;
  final int category;
  final int brand;
  final int supplier;
  final int cost; // rupees
  final int price; // rupees
  final List<String> colors;
}

const _products = <_P>[
  _P('Classic Oxford Shirt', 0, 0, 0, 620, 1499, ['White', 'Sky Blue']),
  _P('Linen Summer Shirt', 0, 0, 0, 780, 1899, ['Beige', 'Olive']),
  _P('Slim Fit Chinos', 1, 1, 1, 850, 2199, ['Khaki', 'Navy']),
  _P('Indigo Denim Jeans', 1, 1, 1, 980, 2599, ['Indigo', 'Black']),
  _P('Merino Wool Sweater', 2, 2, 2, 1350, 3499, ['Charcoal', 'Burgundy']),
  _P('Cashmere Scarf', 6, 2, 2, 900, 2499, ['Camel']),
  _P('Silk Wrap Dress', 3, 3, 0, 2100, 5499, ['Emerald', 'Black']),
  _P('Floral Midi Dress', 3, 3, 0, 1150, 2999, ['Blush', 'Teal']),
  _P('Cotton Kurta', 4, 0, 1, 700, 1799, ['Mustard', 'Maroon']),
  _P('Embroidered Nehru Jacket', 4, 0, 1, 1900, 4599, ['Navy']),
  _P('Leather Belt', 6, 3, 2, 480, 1299, ['Black', 'Brown']),
  _P('Canvas Sneakers', 5, 1, 0, 780, 1999, ['White', 'Black']),
  _P('Leather Derby Shoes', 5, 3, 2, 2200, 5499, ['Tan']),
  _P('Athleisure Track Jacket', 7, 1, 1, 1100, 2799, ['Black', 'Navy']),
  _P('Wool Blend Blazer', 7, 2, 2, 2800, 6999, ['Charcoal']),
  _P('Silk Tie', 6, 3, 0, 450, 1199, ['Burgundy', 'Navy']),
  _P('Leather Tote Bag', 6, 3, 2, 2400, 5999, ['Brown']),
  _P('Aviator Sunglasses', 6, 1, 1, 650, 1799, ['Gold']),
  _P('Cotton Boxer Pack', 1, 0, 0, 380, 999, ['Grey']),
  _P('Wool Overcoat', 7, 2, 2, 3600, 8999, ['Camel']),
];
const _categories = ['Shirts', 'Bottoms', 'Knitwear', 'Dresses', 'Ethnic Wear', 'Footwear', 'Accessories', 'Outerwear'];
const _brands = ['Loomcraft', 'Urban Weave', 'Himalaya', 'Stride'];
const _suppliers = ['Loomcraft Textiles', 'Urban Weave Mills', 'Himalaya Knits'];
const _cities = ['Bengaluru', 'Mumbai', 'Delhi', 'Chennai', 'Hyderabad', 'Pune', 'Kolkata', 'Ahmedabad', 'Jaipur', 'Kochi'];
const _sizes = ['S', 'M', 'L'];

class _Var {
  _Var(this.id, this.productId, this.sku, this.price, this.cost);
  final String id;
  final String productId;
  final String sku;
  final int price; // minor units
  final int cost;
}

class _Emp {
  _Emp(this.n, this.role, this.store, {required this.sells});
  final int n;
  final String role;
  final int store; // index into the ten stores
  final bool sells;
  late SupabaseClient c;
  late String userId;
  late String email;
  final String password = 'TsEmp#48213x';
  String? token;
  String get fullName => 'Scenario Employee ${n.toString().padLeft(2, '0')}';
}

// ------------------------------------------------------------------ small helpers

SupabaseClient _newClient() => SupabaseClient(
  AppEnvironment.supabaseUrl,
  AppEnvironment.supabasePublishableKey,
  authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit),
);

Future<Map<String, dynamic>> _rpc(SupabaseClient c, String fn, Map<String, dynamic> params) async {
  final res = await c.rpc(fn, params: params);
  return res is Map ? Map<String, dynamic>.from(res) : {'result': res};
}

Future<String?> _err(SupabaseClient c, String fn, Map<String, dynamic> params) async {
  try {
    final r = await _rpc(c, fn, params);
    if (r['success'] == false) return '${r['message'] ?? r}';
    return null;
  } on PostgrestException catch (e) {
    return e.message;
  } catch (e) {
    return '$e';
  }
}

int _n(Object? v) => (v as num?)?.toInt() ?? 0;

class _Scenario {
  _Scenario(this.s)
    : t = s.t,
      rec = s.rec,
      owner = Supabase.instance.client,
      biz = s.businessId!;

  final TestSession s;
  final WidgetTester t;
  final Recorder rec;
  final SupabaseClient owner;
  final String biz;
  final stamp = DateTime.now().millisecondsSinceEpoch;

  String hq = '';
  final stores = <String>[];
  final storeNames = <String>[];
  final roleIds = <String, String>{};
  final vars = <_Var>[];
  final productIds = <String>[];
  final stock = <String, int>{}; // "variant|location" -> expected available
  final damaged = <String, int>{}; // "variant|location" -> expected damaged
  final emps = <_Emp>[];
  final customers = <String>[];
  final saleIds = <String>[];
  final saleTotals = <String, int>{};
  final ok = <String, bool>{};
  var saleCounter = 0;
  var imagesFound = 0;

  String k(String v, String l) => '$v|$l';
  int have(String v, String l) => stock[k(v, l)] ?? 0;
  void bump(String v, String l, int d) => stock[k(v, l)] = have(v, l) + d;

  Future<void> run() async {
    await _setupStores();
    await _setupCatalog();
    await _distribute();
    await _team();
    await _permissions();
    await _sales();
    await _holds();
    await _damageReturnsReplacements();
    await _teamManagement();
    await _reconcile();
    await _ui();
    for (final e in emps) {
      try {
        await e.c.dispose();
      } catch (_) {}
    }
  }

  void skipIf(String id, String title, List<String> needs) {
    final missing = needs.where((n) => ok[n] != true).toList();
    if (missing.isNotEmpty) {
      rec.skip(_m, id, title, 'Blocked: ${missing.join(', ')} did not complete');
    }
  }

  bool blocked(List<String> needs) => needs.any((n) => ok[n] != true);

  // ---------------------------------------------------------------- stores
  Future<void> _setupStores() async {
    await rec.runCase(_m, 'SCN-01', 'Create 10 stores (locations) in different cities', () async {
      final repo = LocationRepository();
      final existing = await repo.getLocations(businessId: biz);
      check(existing.isNotEmpty, 'The business has no location after onboarding');
      hq = existing.first.id;
      rec.step('Head location from onboarding: ${existing.first.name}');
      for (var i = 0; i < 10; i++) {
        final no = (i + 1).toString().padLeft(2, '0');
        final name = 'SCN Store $no ${_cities[i]} $stamp';
        final loc = await repo.createLocation(
          name: name,
          locationType: i == 0 ? 'distribution hub' : 'retail store',
          businessId: biz,
          streetAddress: '${i + 1} Test Road',
          city: _cities[i],
          postalCode: '5600$no',
          countryCode: 'IN',
        );
        stores.add(loc.id);
        storeNames.add(name);
      }
      final all = await repo.getLocations(businessId: biz, onlyActive: false);
      check(all.length >= 11, 'Expected at least 11 locations but found ${all.length}');
      ok['stores'] = true;
    });
  }

  // ---------------------------------------------------------------- catalog
  File? _imageFor(int number) {
    final dir = Directory(RunSettings.imageDir);
    if (!dir.existsSync()) return null;
    final prefix = '${number.toString().padLeft(2, '0')}_';
    for (final f in dir.listSync()) {
      if (f is! File) continue;
      final name = f.uri.pathSegments.last.toLowerCase();
      if (name.startsWith(prefix) && RegExp(r'\.(png|jpe?g|webp)$').hasMatch(name)) return f;
    }
    return null;
  }

  Future<void> _setupCatalog() async {
    if (blocked(['stores'])) {
      skipIf('SCN-02', 'Create brands, categories and suppliers', ['stores']);
      skipIf('SCN-03', 'Create 20 products with images and variants', ['stores']);
      return;
    }
    final brandIds = <String>[];
    final categoryIds = <String>[];
    final supplierIds = <String>[];
    await rec.runCase(_m, 'SCN-02', 'Create brands, categories and suppliers', () async {
      for (final b in _brands) {
        brandIds.add((await BrandRepository().createBrand(name: 'SCN $b $stamp', businessId: biz)).id);
      }
      for (final c in _categories) {
        categoryIds.add((await CategoryRepository().createCategory(name: 'SCN $c $stamp', businessId: biz)).id);
      }
      for (final sp in _suppliers) {
        supplierIds.add((await SupplierRepository().createSupplier(name: 'SCN $sp $stamp', businessId: biz)).id);
      }
      ok['refs'] = true;
    });
    if (blocked(['refs'])) {
      skipIf('SCN-03', 'Create 20 products with images and variants', ['refs']);
      return;
    }

    await rec.runCase(_m, 'SCN-03', 'Create 20 products (with pictures from the images folder) and their variants', () async {
      final repo = ProductRepository();
      for (var i = 0; i < _products.length; i++) {
        final def = _products[i];
        final no = (i + 1).toString().padLeft(2, '0');
        final file = _imageFor(i + 1);
        List<ProductImageItem> images = const [];
        if (file != null) {
          final Uint8List bytes = file.readAsBytesSync();
          images = [
            ProductImageItem(
              id: 'scn-img-$no',
              name: file.uri.pathSegments.last,
              size: bytes.length,
              bytes: bytes,
              isPrimary: true,
              createdAt: DateTime.now(),
            ),
          ];
          imagesFound++;
        }
        final p = await repo.publishProduct(
          businessId: biz,
          name: '${def.name} $stamp',
          brandId: brandIds[def.brand],
          categoryId: categoryIds[def.category],
          supplierId: supplierIds[def.supplier],
          taxCategory: 'Apparel Standard (12% GST)',
          costPriceCents: def.cost * 100,
          retailPriceCents: def.price * 100,
          sku: 'SCN$stamp-$no',
          trackStockLevels: true,
          locationId: hq,
          openingStock: 60,
          images: images,
        );
        productIds.add(p.id);
        // 1-2 extra variants (colour / size) with their own stock.
        final extra = 1 + (i % 2);
        for (var j = 0; j < extra; j++) {
          final color = def.colors[j % def.colors.length];
          final size = _sizes[(i + j) % _sizes.length];
          await repo.createVariant(
            productId: p.id,
            businessId: biz,
            sku: 'SCN$stamp-$no-${color.substring(0, 3).toUpperCase()}-$size',
            color: color,
            size: size,
            costPriceCents: def.cost * 100,
            retailPriceCents: def.price * 100 + j * 5000,
            locationId: hq,
            initialStock: 40,
          );
        }
      }
      check(productIds.length == 20, 'Created ${productIds.length} of 20 products');

      final rows = await owner
          .from('product_variants')
          .select('id, product_id, sku, retail_price_cents, cost_price_cents')
          .inFilter('product_id', productIds);
      for (final r in rows as List) {
        vars.add(_Var('${r['id']}', '${r['product_id']}', '${r['sku']}', _n(r['retail_price_cents']), _n(r['cost_price_cents'])));
      }
      final bal = await owner
          .from('inventory_balances')
          .select('variant_id, location_id, available_qty')
          .eq('business_id', biz)
          .inFilter('variant_id', vars.map((v) => v.id).toList());
      for (final b in bal as List) {
        stock[k('${b['variant_id']}', '${b['location_id']}')] = _n(b['available_qty']);
      }
      rec.step('${vars.length} variants, opening stock recorded for ${stock.length} variant/location pairs');
      check(vars.length >= 30, 'Expected at least 30 variants but found ${vars.length}');
      final hqUnits = stock.entries.where((e) => e.key.endsWith('|$hq')).fold<int>(0, (a, e) => a + e.value);
      check(hqUnits > 0, 'No opening stock was recorded at the head location');
      ok['products'] = true;
    });

    await rec.runCase(_m, 'SCN-03B', 'Product pictures were uploaded for the products that have an image file', () async {
      if (blocked(['products'])) failTest('Blocked: products were not created');
      final media = await owner.from('product_media').select('product_id').eq('business_id', biz).inFilter('product_id', productIds);
      final uploaded = (media as List).map((m) => m['product_id']).toSet().length;
      rec.step('Image files found: $imagesFound of 20; products with an uploaded picture: $uploaded');
      if (imagesFound == 0) {
        rec.warn('No image files found in "${RunSettings.imageDir}". Put AI-generated pictures named 01_… to 20_… there '
            '(see test_assets/product_images/README.md); products were created without pictures.');
        return;
      }
      check(uploaded == imagesFound,
          'Only $uploaded of $imagesFound pictures reached storage (bucket "product-media" or its policies may be failing)');
    });
  }

  // ---------------------------------------------------------------- shipments
  Future<void> _distribute() async {
    if (blocked(['stores', 'products'])) {
      skipIf('SCN-04', 'Ship stock from the head location to 10 stores', ['stores', 'products']);
      skipIf('SCN-05', 'Real stock-transfer feature', ['stores']);
      return;
    }
    await rec.runCase(_m, 'SCN-04', 'Ship stock from the head location to all 10 stores (stock out / stock in)', () async {
      var moves = 0;
      for (var st = 0; st < stores.length; st++) {
        for (var q = 0; q < 6; q++) {
          final v = vars[(st * 3 + q) % vars.length];
          if (have(v.id, hq) < 12) continue;
          await _rpc(owner, 'adjust_stock', {
            'payload': {
              'business_id': biz, 'location_id': hq, 'variant_id': v.id, 'quantity_delta': -12,
              'reason': 'Shipment to ${storeNames[st]}', 'reference_type': 'transfer',
            },
          });
          await _rpc(owner, 'adjust_stock', {
            'payload': {
              'business_id': biz, 'location_id': stores[st], 'variant_id': v.id, 'quantity_delta': 12,
              'reason': 'Shipment from head location', 'reference_type': 'transfer',
            },
          });
          bump(v.id, hq, -12);
          bump(v.id, stores[st], 12);
          moves++;
        }
      }
      rec.step('$moves shipments of 12 units each (recorded as paired stock adjustments)');
      check(moves >= 40, 'Only $moves shipments could be made');
      final bal = await owner.from('inventory_balances').select('location_id').eq('business_id', biz).inFilter('location_id', stores);
      final stocked = (bal as List).map((b) => b['location_id']).toSet().length;
      check(stocked == 10, 'Only $stocked of 10 stores hold stock after the shipments');
      ok['distributed'] = true;
    });

    await rec.runCase(_m, 'SCN-05', 'Real stock-transfer feature (create, ship, receive) is available', () async {
      try {
        await owner.from('stock_transfers').select('id').limit(1);
      } on PostgrestException catch (e) {
        if (e.code == 'PGRST205' || e.message.contains('schema cache')) {
          rec.warn('The stock-transfer tables do not exist in this database (migration 028 is not applied; it also '
              'has a known defect, TS-14). Shipments above were made with paired stock adjustments instead.');
          return;
        }
        rethrow;
      }
      rec.warn('Stock-transfer tables exist, but the app has no create / receive function and the Transfers '
          'screens are not connected to them (only ship_stock_transfer exists), so a full shipment cannot be run.');
    });
  }

  // ---------------------------------------------------------------- team
  Future<void> _team() async {
    if (blocked(['stores', 'products'])) {
      skipIf('SCN-06', 'Invite and onboard 10 employees', ['stores', 'products']);
      return;
    }
    emps.addAll([
      _Emp(1, 'Cashier', 0, sells: true),
      _Emp(2, 'Cashier', 1, sells: true),
      _Emp(3, 'Cashier', 2, sells: true),
      _Emp(4, 'Cashier', 3, sells: true),
      _Emp(5, 'Store Manager', 4, sells: true),
      _Emp(6, 'Store Manager', 5, sells: true),
      _Emp(7, 'Inventory Staff', 6, sells: false),
      _Emp(8, 'Inventory Staff', 7, sells: false),
      _Emp(9, 'Cashier', 8, sells: true),
      _Emp(10, 'Cashier', 9, sells: true),
    ]);
    await rec.runCase(_m, 'SCN-06', 'Owner invites 10 employees (roles, stores); each signs up and accepts', () async {
      final roles = await owner.from('roles').select('id, name').eq('business_id', biz);
      for (final r in roles as List) {
        roleIds['${r['name']}'] = '${r['id']}';
      }
      rec.step('Roles available: ${roleIds.keys.join(', ')}');
      for (final needed in ['Store Manager', 'Cashier', 'Inventory Staff']) {
        check(roleIds.containsKey(needed), 'Role "$needed" does not exist (found: ${roleIds.keys.join(', ')})');
      }

      for (final e in emps) {
        e.c = _newClient();
        e.email = 'tsscn.emp${e.n}.$stamp@${RunSettings.emailDomain}';
        final res = await e.c.auth.signUp(
          email: e.email,
          password: e.password,
          data: {'full_name': e.fullName, 'username': 'tsemp_${stamp}_${e.n}'},
        );
        if (res.session == null || res.user == null) {
          failTest('Employee ${e.n} could not be signed in after sign-up (is "Confirm email" off?)');
        }
        e.userId = res.user!.id;
        s.employeeLogins.add((email: e.email, password: e.password, role: e.role, userId: e.userId));
      }
      for (final e in emps) {
        final inv = await _rpc(owner, 'create_team_invitation', {
          'p_business_id': biz,
          'p_email': e.email,
          'p_role_id': roleIds[e.role],
          'p_location_id': stores[e.store],
        });
        e.token = '${inv['token']}';
        check(e.token != 'null' && e.token!.length > 20, 'Invitation for employee ${e.n} returned no token: $inv');
      }
      // Security: someone else's token must not work for another user.
      final wrong = await _err(emps[1].c, 'accept_team_invitation', {'p_token': emps[0].token});
      check(wrong != null, 'Employee 2 could accept the invitation meant for employee 1');
      rec.step('Wrong-user acceptance was refused: $wrong');
      for (final e in emps) {
        final r = await _rpc(e.c, 'accept_team_invitation', {'p_token': e.token});
        check(r['success'] != false, 'Employee ${e.n} could not accept: $r');
      }
      final again = await _err(emps[0].c, 'accept_team_invitation', {'p_token': emps[0].token});
      check(again != null, 'An invitation could be accepted a second time');
      final members = await owner.from('team_members').select('user_id, status').eq('business_id', biz);
      final active = (members as List).where((m) => m['status'] == 'active').length;
      check(active >= 11, 'Expected 11 active members (owner + 10) but found $active');
      ok['team'] = true;
    });
  }

  Future<bool> _can(_Emp e, String code) async {
    final r = await e.c.rpc('has_business_permission', params: {'p_business_id': biz, 'p_permission_code': code});
    return r == true;
  }

  Future<void> _permissions() async {
    if (blocked(['team'])) {
      skipIf('SCN-07', 'Permission matrix per role', ['team']);
      return;
    }
    final cashier = emps[0], manager = emps[4], staff = emps[6];
    await rec.runCase(_m, 'SCN-07A', 'Cashier can sell and view, but cannot adjust stock, publish products or manage the team', () async {
      check(await _can(cashier, 'sales.create'), 'Cashier lacks sales.create');
      check(!await _can(cashier, 'inventory.adjust'), 'Cashier has inventory.adjust');
      check(!await _can(cashier, 'team.manage'), 'Cashier has team.manage');
      final adj = await _err(cashier.c, 'adjust_stock', {
        'payload': {'business_id': biz, 'location_id': hq, 'variant_id': vars.first.id, 'quantity_delta': 1, 'reason': 'x'},
      });
      check(adj != null, 'A cashier was allowed to adjust stock');
      final inv = await _err(cashier.c, 'create_team_invitation', {
        'p_business_id': biz, 'p_email': 'x.$stamp@mailinator.com', 'p_role_id': roleIds['Cashier'],
      });
      check(inv != null, 'A cashier was allowed to invite team members');
    });
    await rec.runCase(_m, 'SCN-07B', 'Inventory Staff can adjust stock and record damage, but cannot sell or manage the team', () async {
      check(await _can(staff, 'inventory.adjust'), 'Inventory Staff lacks inventory.adjust');
      check(!await _can(staff, 'sales.create'), 'Inventory Staff has sales.create');
      final sale = await _err(staff.c, 'complete_sale', {
        'payload': {
          'business_id': biz, 'location_id': stores[staff.store],
          'items': [{'product_id': vars.first.productId, 'variant_id': vars.first.id, 'quantity': 1}],
          'payments': [{'payment_method': 'cash', 'amount_minor': 1000, 'processing_type': 'recorded'}],
        },
      });
      check(sale != null, 'Inventory Staff was allowed to complete a sale');
      final inv = await _err(staff.c, 'create_team_invitation', {
        'p_business_id': biz, 'p_email': 'y.$stamp@mailinator.com', 'p_role_id': roleIds['Cashier'],
      });
      check(inv != null, 'Inventory Staff was allowed to invite team members');
    });
    await rec.runCase(_m, 'SCN-07C', 'Store Manager can sell, adjust stock and manage the team', () async {
      for (final code in ['sales.create', 'inventory.adjust', 'team.manage', 'inventory.manage']) {
        check(await _can(manager, code), 'Store Manager lacks $code');
      }
    });
  }

  // ---------------------------------------------------------------- sales
  List<(_Var, int)> _pickLines(int store, int seed, int maxLines) {
    final loc = stores[store];
    final candidates = vars.where((v) => have(v.id, loc) >= 3).toList();
    final lines = <(_Var, int)>[];
    for (var i = 0; i < candidates.length && lines.length < maxLines; i++) {
      final v = candidates[(seed + i * 5) % candidates.length];
      if (lines.any((l) => l.$1.id == v.id)) continue;
      lines.add((v, 1 + (seed + i) % 2));
    }
    return lines;
  }

  /// Runs one sale as [e]. Returns the RPC result (throws on failure).
  Future<Map<String, dynamic>> _sell(
    _Emp e,
    List<(_Var, int)> lines, {
    String discountType = 'none',
    num rate = 0,
    String pay = 'cash',
    String? customerId,
    String? saleId,
    int? locationIndex,
  }) async {
    final items = [
      for (final l in lines) {'product_id': l.$1.productId, 'variant_id': l.$1.id, 'quantity': l.$2},
    ];
    final loc = stores[locationIndex ?? e.store];
    int flat = 0;
    if (discountType == 'flat') {
      final sub = lines.fold<int>(0, (a, l) => a + l.$1.price * l.$2);
      flat = (sub * 0.08).round();
    }
    final quote = _rpcMap(await e.c.rpc('quote_sale_tax_and_total', params: {
      'p_business_id': biz, 'p_items': items, 'p_discount_type': discountType,
      'p_discount_rate': rate, 'p_flat_minor': flat,
    }));
    final total = _n(quote['total_minor']);
    final payments = <Map<String, dynamic>>[];
    if (total > 0) {
      if (pay == 'split') {
        final first = total ~/ 2;
        payments.addAll([
          {'payment_method': 'cash', 'amount_minor': first, 'processing_type': 'recorded'},
          {'payment_method': 'card', 'amount_minor': total - first, 'processing_type': 'recorded', 'reference_number': 'CARD-$saleCounter'},
        ]);
      } else {
        payments.add({'payment_method': pay, 'amount_minor': total, 'processing_type': 'recorded', if (pay != 'cash') 'reference_number': 'REF-$saleCounter'});
      }
    }
    saleCounter++;
    final res = await _rpc(e.c, 'complete_sale', {
      'payload': {
        'business_id': biz, 'location_id': loc, 'items': items,
        'discount_type': discountType, 'discount_rate': rate, 'discount_minor': flat,
        'customer_id': customerId, 'sale_id': saleId,
        'idempotency_key': 'scn-$stamp-$saleCounter',
        'payments': payments,
      },
    });
    check(res['success'] == true, 'complete_sale did not succeed: $res');
    check(_n(res['total_minor']) == total, 'Sale total ${res['total_minor']} differs from the quote $total');
    for (final l in lines) {
      bump(l.$1.id, loc, -l.$2);
    }
    final id = '${res['sale_id']}';
    saleIds.add(id);
    saleTotals[id] = total;
    return res;
  }

  Map<String, dynamic> _rpcMap(Object? r) => r is Map ? Map<String, dynamic>.from(r) : {'result': r};

  Future<void> _sales() async {
    if (blocked(['team', 'distributed'])) {
      skipIf('SCN-08', 'Employees make sales', ['team', 'distributed']);
      skipIf('SCN-11', 'Two cashiers race for the last unit', ['team', 'distributed']);
      return;
    }
    await rec.runCase(_m, 'SCN-08A', 'Create 5 customers (by a cashier)', () async {
      for (var i = 1; i <= 5; i++) {
        final row = await emps[0].c
            .from('customers')
            .insert({'business_id': biz, 'name': 'Scenario Customer $i', 'email': 'cust$i.$stamp@mailinator.com', 'phone': '+9198765${40000 + i}'})
            .select()
            .single();
        customers.add('${row['id']}');
      }
      check(customers.length == 5, 'Only ${customers.length} of 5 customers were created');
    });

    const pays = ['cash', 'card', 'upi', 'split', 'bank_transfer'];
    const discs = ['none', 'percentage', 'flat', 'none'];
    await rec.runCase(_m, 'SCN-08B', 'Six active employees each make 4 different sales (cash, card, UPI, bank transfer, split, discounts, customers)', () async {
      var done = 0;
      for (final e in emps.where((e) => e.sells && e.n <= 6)) {
        for (var j = 0; j < 4; j++) {
          final lines = _pickLines(e.store, e.n * 7 + j, 1 + (j % 3));
          check(lines.isNotEmpty, 'Employee ${e.n}: no stock left at store ${e.store + 1} to sell');
          await _sell(
            e, lines,
            discountType: discs[(e.n + j) % discs.length],
            rate: discs[(e.n + j) % discs.length] == 'percentage' ? 10 : 0,
            pay: pays[(e.n + j) % pays.length],
            customerId: (j % 2 == 0) ? customers[(e.n + j) % customers.length] : null,
          );
          done++;
        }
      }
      rec.step('$done sales completed by 6 employees');
      check(done == 24, 'Expected 24 sales but completed $done');
      ok['sales'] = true;
    });

    await rec.runCase(_m, 'SCN-08C', 'The inactive-role employees (Inventory Staff) never sell; sellers see only permitted data', () async {
      final r = await emps[6].c.from('sales').select('id').eq('business_id', biz).limit(1);
      // Inventory Staff has no sales.view: the list must be empty.
      check((r as List).isEmpty, 'Inventory Staff can read sales although they have no sales permission');
    });

    await rec.runCase(_m, 'SCN-11', 'Two cashiers race for the last unit: exactly one sale succeeds and stock never goes negative', () async {
      final loc = stores[0];
      final v = vars.firstWhere((v) => have(v.id, loc) >= 2, orElse: () => vars.first);
      final cur = have(v.id, loc);
      if (cur != 1) {
        await _rpc(owner, 'adjust_stock', {
          'payload': {'business_id': biz, 'location_id': loc, 'variant_id': v.id, 'quantity_delta': 1 - cur, 'reason': 'Scenario: leave exactly one unit'},
        });
        stock[k(v.id, loc)] = 1;
      }
      Future<String?> attempt(_Emp e) async {
        final items = [{'product_id': v.productId, 'variant_id': v.id, 'quantity': 1}];
        final q = _rpcMap(await e.c.rpc('quote_sale_tax_and_total', params: {
          'p_business_id': biz, 'p_items': items, 'p_discount_type': 'none', 'p_discount_rate': 0, 'p_flat_minor': 0,
        }));
        return _err(e.c, 'complete_sale', {
          'payload': {
            'business_id': biz, 'location_id': loc, 'items': items,
            'idempotency_key': 'race-$stamp-${e.n}',
            'payments': [{'payment_method': 'cash', 'amount_minor': _n(q['total_minor']), 'processing_type': 'recorded'}],
          },
        });
      }
      final results = await Future.wait([attempt(emps[0]), attempt(emps[1])]);
      final wins = results.where((r) => r == null).length;
      rec.step('Results: ${results.map((r) => r ?? 'sold').join(' | ')}');
      final row = await owner.from('inventory_balances').select('available_qty').eq('business_id', biz).eq('location_id', loc).eq('variant_id', v.id).single();
      check(_n(row['available_qty']) >= 0, 'Stock went negative: ${row['available_qty']}');
      check(wins == 1, 'Expected exactly one successful sale of the last unit but $wins succeeded');
      stock[k(v.id, loc)] = 0;
      // The winning sale is not in saleIds; refresh the model from the database.
    });
  }

  Future<void> _holds() async {
    if (blocked(['sales'])) {
      skipIf('SCN-09', 'Hold, resume and discard sales', ['sales']);
      return;
    }
    await rec.runCase(_m, 'SCN-09', 'Hold three sales: one is completed later, one discarded, one stays held; stock only moves on completion', () async {
      String holdId = '';
      Future<String> hold(_Emp e, int seed) async {
        final lines = _pickLines(e.store, seed, 2);
        final items = [for (final l in lines) {'product_id': l.$1.productId, 'variant_id': l.$1.id, 'quantity': l.$2}];
        final r = await _rpc(e.c, 'hold_sale', {
          'payload': {'business_id': biz, 'location_id': stores[e.store], 'items': items},
        });
        check(r['success'] == true, 'hold_sale failed: $r');
        return '${r['sale_id']}';
      }

      final e2 = emps[1], e3 = emps[2], e4 = emps[3];
      final before = Map<String, int>.from(stock);
      final id2 = await hold(e2, 3);
      final id3 = await hold(e3, 4);
      holdId = await hold(e4, 5);
      check(mapEquals(before, stock), 'model changed while holding (test bug)');
      final bal = await owner.from('inventory_balances').select('variant_id, location_id, available_qty').eq('business_id', biz).inFilter('variant_id', vars.map((v) => v.id).toList());
      for (final b in bal as List) {
        final key = k('${b['variant_id']}', '${b['location_id']}');
        if ((stock[key] ?? 0) != _n(b['available_qty'])) {
          rec.warn('Stock differs from expectation after holds at ${b['variant_id']}: model ${stock[key]} vs ${b['available_qty']}');
        }
      }
      final held = await e2.c.rpc('list_held_sales', params: {'p_business_id': biz});
      check(held is List && held.isNotEmpty, 'list_held_sales returned nothing');

      // discard
      final d = await _rpc(e3.c, 'discard_held_sale', {'payload': {'business_id': biz, 'sale_id': id3}});
      check(d['success'] != false, 'discard_held_sale failed: $d');
      // resume + complete
      final res = await _rpc(e2.c, 'resume_held_sale', {'payload': {'business_id': biz, 'sale_id': id2}});
      check(res['success'] != false, 'resume_held_sale failed: $res');
      final lines2 = _pickLines(e2.store, 3, 2);
      await _sell(e2, lines2, saleId: id2, pay: 'upi');
      rec.step('Sale $id2 completed after hold; $id3 discarded; $holdId left held');
    });
  }

  // ---------------------------------------------------------------- damage, returns, replacements
  Future<void> _damageReturnsReplacements() async {
    if (blocked(['sales'])) {
      skipIf('SCN-12', 'Damaged stock', ['sales']);
      skipIf('SCN-13', 'Customer returns', ['sales']);
      skipIf('SCN-14', 'Replacement', ['sales']);
      return;
    }
    final staff7 = emps[6], staff8 = emps[7], manager = emps[4], cashier = emps[0];

    await rec.runCase(_m, 'SCN-12', 'Inventory Staff record damage: mark damaged, restore, write off (per store); cashier cannot', () async {
      Future<_Var> withStock(int store) async => vars.firstWhere((v) => have(v.id, stores[store]) >= 4);
      final v7 = await withStock(staff7.store);
      final loc7 = stores[staff7.store];
      Map<String, dynamic> dmg(String action, int q) => {
        'payload': {'business_id': biz, 'location_id': loc7, 'variant_id': v7.id, 'action': action, 'quantity': q, 'reason': 'Scenario damage'},
      };
      await _rpc(staff7.c, 'record_damaged_stock', dmg('mark_damaged', 3));
      damaged[k(v7.id, loc7)] = 3;
      bump(v7.id, loc7, -3);
      await _rpc(staff7.c, 'record_damaged_stock', dmg('restore_sellable', 1));
      damaged[k(v7.id, loc7)] = 2;
      bump(v7.id, loc7, 1);
      await _rpc(staff7.c, 'record_damaged_stock', dmg('write_off', 1));
      damaged[k(v7.id, loc7)] = 1;

      final v8 = await withStock(staff8.store);
      final loc8 = stores[staff8.store];
      await _rpc(staff8.c, 'record_damaged_stock', {
        'payload': {'business_id': biz, 'location_id': loc8, 'variant_id': v8.id, 'action': 'mark_damaged', 'quantity': 2, 'reason': 'Scenario damage'},
      });
      damaged[k(v8.id, loc8)] = 2;
      bump(v8.id, loc8, -2);

      final deny = await _err(cashier.c, 'record_damaged_stock', {
        'payload': {'business_id': biz, 'location_id': stores[cashier.store], 'variant_id': v7.id, 'action': 'mark_damaged', 'quantity': 1, 'reason': 'x'},
      });
      check(deny != null, 'A cashier was allowed to record damaged stock');
      final row = await owner.from('inventory_balances').select('available_qty, damaged_qty').eq('business_id', biz).eq('location_id', loc7).eq('variant_id', v7.id).single();
      check(_n(row['damaged_qty']) == 1, 'Damaged quantity is ${row['damaged_qty']}, expected 1');
      check(_n(row['available_qty']) == have(v7.id, loc7), 'Available quantity ${row['available_qty']} != expected ${have(v7.id, loc7)}');
    });

    await rec.runCase(_m, 'SCN-13A', 'A formal sales return / refund function exists (not in the app today)', () async {
      final names = ['process_sale_return', 'create_sale_return', 'refund_sale', 'return_sale', 'void_sale', 'cancel_sale', 'create_exchange'];
      final found = <String>[];
      for (final n in names) {
        final e = await _err(manager.c, n, {'payload': <String, dynamic>{}});
        if (e == null || !(e.contains('Could not find the function') || e.contains('PGRST202') || e.contains('schema cache'))) {
          found.add(n);
        }
      }
      if (found.isEmpty) {
        rec.warn('No return / refund / exchange function exists in the database (tried ${names.join(', ')}). '
            'The permission "sales.refund" is granted to roles but nothing implements it (see TS-04). '
            'Returns below are recorded with stock adjustments as a stop-gap.');
      } else {
        rec.step('Found candidate functions: ${found.join(', ')} (test them once documented)');
      }
    });

    await rec.runCase(_m, 'SCN-13B', 'Customer return handled by a manager (stock back in, reason recorded); a cashier cannot do it', () async {
      final e = emps[0];
      final v = vars.firstWhere((v) => have(v.id, stores[e.store]) >= 1);
      final loc = stores[e.store];
      final deny = await _err(cashier.c, 'adjust_stock', {
        'payload': {'business_id': biz, 'location_id': loc, 'variant_id': v.id, 'quantity_delta': 1, 'reason': 'Customer return'},
      });
      check(deny != null, 'A cashier could put returned stock back');
      final r = await _rpc(manager.c, 'adjust_stock', {
        'payload': {
          'business_id': biz, 'location_id': loc, 'variant_id': v.id, 'quantity_delta': 1,
          'reason': 'Customer return', 'reference_type': 'sale_return',
        },
      });
      check(r['success'] == true, 'Manager adjustment failed: $r');
      bump(v.id, loc, 1);
      rec.step('Note: the return is not linked to the original sale or payment (no refund flow exists).');
    });

    await rec.runCase(_m, 'SCN-14', 'Replacement: damaged unit returned, replacement handed over as a zero-value sale', () async {
      final e = emps[0];
      final loc = stores[e.store];
      final v = vars.firstWhere((v) => have(v.id, loc) >= 3);
      await _rpc(manager.c, 'adjust_stock', {
        'payload': {'business_id': biz, 'location_id': loc, 'variant_id': v.id, 'quantity_delta': 1, 'reason': 'Returned by customer (damaged)', 'reference_type': 'sale_return'},
      });
      bump(v.id, loc, 1);
      await _rpc(manager.c, 'record_damaged_stock', {
        'payload': {'business_id': biz, 'location_id': loc, 'variant_id': v.id, 'action': 'mark_damaged', 'quantity': 1, 'reason': 'Replacement: unit arrived damaged'},
      });
      bump(v.id, loc, -1);
      damaged[k(v.id, loc)] = (damaged[k(v.id, loc)] ?? 0) + 1;
      final res = await _sell(e, [(v, 1)], discountType: 'percentage', rate: 100);
      check(_n(res['total_minor']) == 0, 'The replacement sale should be worth 0 but is ${res['total_minor']}');
    });
  }

  // ---------------------------------------------------------------- team management
  Future<void> _teamManagement() async {
    if (blocked(['team'])) {
      skipIf('SCN-15', 'Deactivate and reactivate an employee', ['team']);
      return;
    }
    final e9 = emps[8], e10 = emps[9], mgr6 = emps[5];

    Future<int> setStatus(_Emp e, String status) async {
      final rows = await owner.from('team_members').update({'status': status}).eq('business_id', biz).eq('user_id', e.userId).select();
      try {
        await owner.from('memberships').update({'status': status == 'active' ? 'active' : 'inactive'}).eq('business_id', biz).eq('user_id', e.userId);
      } catch (_) {}
      return (rows as List).length;
    }

    await rec.runCase(_m, 'SCN-15', 'Owner deactivates an employee (cannot sell), then reactivates (can sell again)', () async {
      check(await _can(e9, 'sales.create'), 'Employee 9 should be able to sell before deactivation');
      final changed = await setStatus(e9, 'inactive');
      check(changed == 1, 'The owner could not deactivate the employee (updated $changed rows)');
      check(!await _can(e9, 'sales.create'), 'A deactivated employee still has sales permission');
      final lines = _pickLines(e9.store, 11, 1);
      final blockedSale = await _err(e9.c, 'complete_sale', {
        'payload': {
          'business_id': biz, 'location_id': stores[e9.store],
          'items': [for (final l in lines) {'product_id': l.$1.productId, 'variant_id': l.$1.id, 'quantity': l.$2}],
          'payments': [{'payment_method': 'cash', 'amount_minor': 100000, 'processing_type': 'recorded'}],
        },
      });
      check(blockedSale != null, 'A deactivated employee completed a sale');
      await setStatus(e9, 'active');
      check(await _can(e9, 'sales.create'), 'Reactivated employee has no sales permission');
      await _sell(e9, _pickLines(e9.store, 12, 1), pay: 'cash');
    });

    await rec.runCase(_m, 'SCN-16A', 'A Store Manager (team.manage) can remove an employee', () async {
      check(await _can(mgr6, 'team.manage'), 'Store Manager lacks team.manage');
      final deleted = await mgr6.c.from('team_members').delete().eq('business_id', biz).eq('user_id', e10.userId).select();
      if ((deleted as List).isEmpty) {
        failTest('A Store Manager with the team.manage permission could not remove an employee: no function exists for it and '
            'the table only lets the business owner delete members. If admins/managers should manage users, add a '
            'server function that checks team.manage.');
      }
    });

    await rec.runCase(_m, 'SCN-16B', 'Owner removes an employee: they lose all access immediately', () async {
      final stillThere = await owner.from('team_members').select('id').eq('business_id', biz).eq('user_id', e10.userId);
      if ((stillThere as List).isNotEmpty) {
        final deleted = await owner.from('team_members').delete().eq('business_id', biz).eq('user_id', e10.userId).select();
        check((deleted as List).isNotEmpty, 'The owner could not remove the employee');
      }
      try {
        await owner.from('memberships').update({'status': 'revoked'}).eq('business_id', biz).eq('user_id', e10.userId);
      } catch (_) {}
      check(!await _can(e10, 'sales.create'), 'A removed employee still has sales permission');
      final rows = await e10.c.from('inventory_balances').select('id').eq('business_id', biz).limit(1);
      check((rows as List).isEmpty, 'A removed employee can still read inventory');
    });

    await rec.runCase(_m, 'SCN-17', 'Changing a role changes what the person can do (Cashier → Inventory Staff)', () async {
      final e3 = emps[2];
      check(await _can(e3, 'sales.create'), 'Employee 3 should sell before the change');
      final r = await _rpc(owner, 'update_team_member_role', {'p_business_id': biz, 'p_user_id': e3.userId, 'p_role_id': roleIds['Inventory Staff']});
      check(r['success'] != false, 'update_team_member_role failed: $r');
      check(!await _can(e3, 'sales.create'), 'Employee 3 can still sell after becoming Inventory Staff');
      check(await _can(e3, 'inventory.adjust'), 'Employee 3 cannot adjust stock after becoming Inventory Staff');
    });

    await rec.runCase(_m, 'SCN-18', 'A revoked invitation cannot be accepted and shows in the invitation list', () async {
      final email = 'tsscn.late.$stamp@${RunSettings.emailDomain}';
      final c = _newClient();
      try {
        final res = await c.auth.signUp(email: email, password: 'TsLate#77123x', data: {'full_name': 'Scenario Late', 'username': 'tslate_$stamp'});
        check(res.session != null, 'Extra user could not be created');
        final inv = await _rpc(owner, 'create_team_invitation', {'p_business_id': biz, 'p_email': email, 'p_role_id': roleIds['Cashier']});
        final revoked = await _rpc(owner, 'revoke_team_invitation', {'p_invitation_id': inv['invitation_id']});
        check(revoked['success'] != false, 'revoke_team_invitation failed: $revoked');
        final err = await _err(c, 'accept_team_invitation', {'p_token': inv['token']});
        check(err != null && err.toLowerCase().contains('revoked'), 'Accepting a revoked invitation gave: $err');
        final list = await owner.rpc('list_team_invitations', params: {'p_business_id': biz});
        check(list is List && list.any((r) => r['email'] == email), 'The invitation is missing from list_team_invitations');
      } finally {
        await c.dispose();
      }
    });
  }

  // ---------------------------------------------------------------- reconciliation
  Future<List<Map<String, dynamic>>> _all(String table, String columns, {String? column, List<String>? inList}) async {
    final out = <Map<String, dynamic>>[];
    for (var from = 0;; from += 1000) {
      var q = owner.from(table).select(columns).eq('business_id', biz);
      if (column != null && inList != null) q = q.inFilter(column, inList);
      final page = await q.range(from, from + 999);
      out.addAll((page as List).cast<Map<String, dynamic>>());
      if (page.length < 1000) break;
    }
    return out;
  }

  Future<void> _reconcile() async {
    if (blocked(['products'])) {
      skipIf('SCN-19', 'Ledger and balances agree', ['products']);
      return;
    }
    final ids = vars.map((v) => v.id).toList();
    await rec.runCase(_m, 'SCN-19', 'Every variant at every store: ledger movements add up to the stock balance (and damaged balance)', () async {
      final ledger = await _all('inventory_ledger', 'variant_id, location_id, available_delta, damaged_delta, event_type', column: 'variant_id', inList: ids);
      final bal = await _all('inventory_balances', 'variant_id, location_id, available_qty, damaged_qty', column: 'variant_id', inList: ids);
      final sumAvail = <String, int>{}, sumDam = <String, int>{};
      for (final l in ledger) {
        final key = k('${l['variant_id']}', '${l['location_id']}');
        sumAvail[key] = (sumAvail[key] ?? 0) + _n(l['available_delta']);
        sumDam[key] = (sumDam[key] ?? 0) + _n(l['damaged_delta']);
      }
      var bad = 0;
      var negative = 0;
      for (final b in bal) {
        final key = k('${b['variant_id']}', '${b['location_id']}');
        if (_n(b['available_qty']) < 0 || _n(b['damaged_qty']) < 0) negative++;
        if ((sumAvail[key] ?? 0) != _n(b['available_qty']) || (sumDam[key] ?? 0) != _n(b['damaged_qty'])) {
          bad++;
          if (bad <= 5) rec.warn('Mismatch at $key: ledger ${sumAvail[key]}/${sumDam[key]} vs balance ${b['available_qty']}/${b['damaged_qty']}');
        }
      }
      rec.step('${ledger.length} ledger rows, ${bal.length} balances checked');
      check(negative == 0, '$negative balances are negative');
      check(bad == 0, '$bad of ${bal.length} balances do not match the ledger (see warnings)');
    });

    await rec.runCase(_m, 'SCN-20', 'Every model expectation matches the database (expected stock per store)', () async {
      final bal = await _all('inventory_balances', 'variant_id, location_id, available_qty', column: 'variant_id', inList: ids);
      var wrong = 0;
      final dbKeys = <String>{};
      for (final b in bal) {
        final key = k('${b['variant_id']}', '${b['location_id']}');
        dbKeys.add(key);
        if (_n(b['available_qty']) != have('${b['variant_id']}', '${b['location_id']}')) {
          wrong++;
          if (wrong <= 5) rec.warn('Stock at $key: database ${b['available_qty']}, expected ${have('${b['variant_id']}', '${b['location_id']}')}');
        }
      }
      check(wrong == 0, '$wrong stock balances differ from what the scenario expects (see warnings)');
    });

    await rec.runCase(_m, 'SCN-21', 'Sales are consistent: unique numbers, payments add up to totals, one ledger entry per line', () async {
      final sales = await owner.from('sales').select('id, sale_number, status, total_minor').inFilter('id', saleIds);
      check((sales as List).length == saleIds.length, 'Found ${sales.length} of ${saleIds.length} sales');
      final numbers = sales.map((r) => r['sale_number']).toSet();
      check(numbers.length == sales.length, 'Sale numbers are not unique');
      final pays = await owner.from('sale_payments').select('sale_id, amount_minor').inFilter('sale_id', saleIds);
      final paid = <String, int>{};
      for (final p in pays as List) {
        paid['${p['sale_id']}'] = (paid['${p['sale_id']}'] ?? 0) + _n(p['amount_minor']);
      }
      var mismatch = 0;
      for (final r in sales) {
        if ((paid['${r['id']}'] ?? 0) != _n(r['total_minor'])) mismatch++;
        check(r['status'] == 'completed', 'Sale ${r['sale_number']} has status ${r['status']}');
      }
      check(mismatch == 0, '$mismatch sales have payments that do not add up to the total');
      final led = await _all('inventory_ledger', 'reference_id, event_type', column: 'reference_id', inList: saleIds);
      final perSale = <String, int>{};
      for (final l in led) {
        if (l['event_type'] == 'sale') perSale['${l['reference_id']}'] = (perSale['${l['reference_id']}'] ?? 0) + 1;
      }
      final items = await owner.from('sale_items').select('sale_id').inFilter('sale_id', saleIds);
      final itemCount = <String, int>{};
      for (final i in items as List) {
        itemCount['${i['sale_id']}'] = (itemCount['${i['sale_id']}'] ?? 0) + 1;
      }
      var ledgerBad = 0;
      itemCount.forEach((id, n) {
        if ((perSale[id] ?? 0) != n) ledgerBad++;
      });
      check(ledgerBad == 0, '$ledgerBad sales do not have one ledger entry per line item');
      rec.step('${sales.length} sales checked; total value ${saleTotals.values.fold<int>(0, (a, b) => a + b) / 100}');
    });
  }

  // ---------------------------------------------------------------- UI (owner session, real app screens)
  Future<void> _ui() async {
    await rec.runCase(_m, 'SCN-22', 'App UI: Inventory shows the products that were created', () async {
      await restartApp(t);
      await openNav(t, 'Inventory');
      await pumpFor(t, 2500);
      final shown = _products.where((p) => screenHasText(t, p.name)).length;
      rec.step('$shown of ${_products.length} product names visible on the first screen');
      check(shown >= 5, 'Only $shown product names are visible on the Inventory screen');
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error on Inventory: $e');
      }
    }, tester: t);

    await rec.runCase(_m, 'SCN-23', 'App UI: the Overview dashboard, switched to a store that made sales, shows a non-zero sales value', () async {
      await restartApp(t);
      await openNav(t, 'Overview');
      await pumpFor(t, 2500);
      // The dashboard is scoped to one location; pick the first store (employee 1 sold there).
      final dd = find.byKey(const ValueKey('topbar_location_dropdown'));
      if (dd.evaluate().isEmpty) failTest('The top-bar location switcher was not found');
      await t.tap(dd.first, warnIfMissed: false);
      await pumpFor(t, 1200);
      final target = find.text(storeNames[0]);
      if (target.evaluate().isEmpty) failTest('Store "${storeNames[0]}" is not listed in the location switcher');
      await t.tap(target.first, warnIfMissed: false);
      await pumpFor(t, 5000);
      final money = visibleTexts(t).where((x) => RegExp(r'₹\s?[1-9][\d,]*').hasMatch(x)).toList();
      check(money.isNotEmpty,
          'The dashboard for "${storeNames[0]}" shows no non-zero rupee amount although that store made sales today');
      for (final line in visibleTexts(t).where((x) => x.startsWith('Sales:') || x.contains('Stock:'))) {
        rec.step('Dashboard shows: $line');
      }
    }, tester: t);

    await rec.runCase(_m, 'SCN-24', 'App UI: the store switcher lists the new stores', () async {
      await restartApp(t);
      final dd = find.byKey(const ValueKey('topbar_location_dropdown'));
      if (dd.evaluate().isEmpty) {
        rec.warn('The top-bar location switcher was not found on the Overview screen');
        return;
      }
      await t.tap(dd.first, warnIfMissed: false);
      await pumpFor(t, 1200);
      final shown = storeNames.where((n) => screenHasText(t, n)).length;
      await dismissOverlays(t);
      check(shown >= 5, 'Only $shown of 10 store names are listed in the switcher');
    }, tester: t);

    await rec.runCase(_m, 'SCN-25', 'App UI: the Sales screen lists sales (sale numbers such as TS-2026-000012)', () async {
      await restartApp(t);
      await openNav(t, 'Sales');
      await pumpFor(t, 2500);
      final allSales = find.text('All Sales');
      if (allSales.evaluate().isNotEmpty) {
        await t.tap(allSales.first, warnIfMissed: false);
        await pumpFor(t, 2000);
      }
      final numbers = visibleTexts(t).where((x) => RegExp(r'TS-\d{4}-\d{3,}').hasMatch(x)).toList();
      check(numbers.isNotEmpty, 'No sale numbers are visible on the Sales screen although ${saleIds.length} sales exist');
    }, tester: t);

    await rec.runCase(_m, 'SCN-26', 'App UI: the Team page lists the invited employees', () async {
      await restartApp(t);
      await openNav(t, 'Team');
      await pumpFor(t, 3000);
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error on Team: $e');
      }
      final listed = emps.where((e) => screenHasText(t, e.fullName)).length;
      check(listed >= 5, 'Only $listed of 10 invited employees appear on the Team page');
    }, tester: t);
  }
}

Future<void> runScenarioSuite(TestSession s) async {
  final rec = s.rec;
  if (!s.canUseBackend || !s.onboardingDone) {
    rec.skip(_m, 'SCN-00', 'Retail-chain scenario: 10 stores, 20 products, 10 employees, sales, damage, returns',
        RunSettings.smokeOnly ? 'Smoke mode: no backend calls' : 'Blocked: onboarding did not finish');
    return;
  }
  await _Scenario(s).run();
}
