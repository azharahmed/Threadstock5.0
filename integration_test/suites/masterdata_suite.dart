import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase, SupabaseClient;
import 'package:threadstock/features/catalog/data/product_attribute_repository.dart';
import 'package:threadstock/features/inventory/data/collection_repository.dart';
import 'package:threadstock/features/inventory/data/supplier_repository.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';
import '../harness/ui_actions.dart';
import 'actors.dart';
import 'app_suite.dart';
import 'session.dart';

const _mc = 'Collections';
const _ma = 'Attributes';
const _ms = 'Suppliers';

class _MasterData {
  _MasterData(this.s)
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
  Actor? cashier;

  Future<Actor> _cashier() async => cashier ??= await createEmployee(s, role: 'Cashier', tag: 'md');

  Future<void> _open(String nav) async {
    await restartApp(t);
    await openNav(t, nav);
    await pumpFor(t, 2000);
    if (nav == 'Suppliers' && screenHasText(t, 'Back to Partner Directory')) {
      rec.warn("Opening Suppliers from the sidebar shows one supplier's profile instead of the supplier directory.");
      await tapLabel(t, 'Back to Partner Directory');
      await pumpFor(t, 1500);
    }
  }

  Future<void> run() async {
    await _collections();
    await _attributes();
    await _suppliers();
    try {
      await cashier?.c.dispose();
    } catch (_) {}
  }

  // =========================================================== Collections
  Future<void> _collections() async {
    final repo = CollectionRepository();
    final a = 'SCN Summer $stamp', b = 'SCN Winter $stamp';
    String? idA;
    String? idB;

    await rec.runCase(_mc, 'COL-01', 'Create collections with a season; they are listed', () async {
      final ca = await repo.createCollection(name: a, season: 'SS26', businessId: biz);
      final cb = await repo.createCollection(name: b, season: 'FW26', businessId: biz);
      idA = ca.id;
      idB = cb.id;
      final list = await repo.getCollections(businessId: biz);
      check(list.any((c) => c.id == ca.id && c.season == 'SS26'), 'Collection "$a" is missing or lost its season');
      check(list.any((c) => c.id == cb.id && c.season == 'FW26'), 'Collection "$b" is missing or lost its season');
    });

    await rec.runCase(_mc, 'COL-02', 'Empty names and duplicate names are rejected (also case-insensitive)', () async {
      Object? e1, e2;
      try {
        await repo.createCollection(name: '   ', businessId: biz);
      } catch (e) {
        e1 = e;
      }
      check(e1 != null, 'A blank collection name was accepted');
      try {
        await repo.createCollection(name: a.toUpperCase(), businessId: biz);
      } catch (e) {
        e2 = e;
      }
      check(e2 != null, 'A duplicate collection name (different capitals) was accepted');
      rec.step('Rejected with: $e2');
      final dbDup = await dbErr(() => owner.from('collections').insert({'business_id': biz, 'name': a.toLowerCase()}));
      if (dbDup == null) {
        rec.warn('The database itself accepts a duplicate collection name; only the app checks it (add a unique index on business + lower(name)).');
        await owner.from('collections').delete().eq('business_id', biz).eq('name', a.toLowerCase());
      }
    });

    await rec.runCase(_mc, 'COL-03', 'Rename a collection and change its season', () async {
      if (idB == null) failTest('Blocked: COL-01 failed');
      final renamed = 'SCN Winter Renamed $stamp';
      await repo.updateCollection(id: idB!, name: renamed, season: 'AW27', businessId: biz);
      final row = await owner.from('collections').select('name, season').eq('id', idB!).single();
      check(row['name'] == renamed && row['season'] == 'AW27', 'The change was not saved: $row');
    });

    await rec.runCase(_mc, 'COL-04', 'Assign products to a collection; deleting the collection keeps the products', () async {
      if (idA == null) failTest('Blocked: COL-01 failed');
      final prods = await owner.from('products').select('id').eq('business_id', biz).limit(3);
      if ((prods as List).length < 3) {
        rec.warn('Fewer than 3 products exist, so assignment could not be tested.');
        return;
      }
      final ids = prods.map((p) => '${p['id']}').toList();
      await owner.from('products').update({'collection_id': idA}).inFilter('id', ids);
      final assigned = await owner.from('products').select('id').eq('collection_id', idA!);
      check((assigned as List).length == 3, 'Expected 3 products in the collection but found ${assigned.length}');
      await repo.deleteCollection(id: idA!, businessId: biz);
      final still = await owner.from('products').select('id, collection_id').inFilter('id', ids);
      check((still as List).length == 3, 'Deleting the collection removed products');
      check(still.every((p) => p['collection_id'] == null), 'Products still point to the deleted collection');
      final gone = await owner.from('collections').select('id').eq('id', idA!);
      check((gone as List).isEmpty, 'The collection was not deleted');
    });

    await rec.runCase(_mc, 'COL-05', 'A cashier cannot create, rename or delete collections', () async {
      final c = await _cashier();
      final ins = await dbErr(() => c.c.from('collections').insert({'business_id': biz, 'name': 'Cashier $stamp'}));
      check(ins != null, 'A cashier created a collection');
      if (idB != null) {
        final upd = await c.c.from('collections').update({'name': 'Hacked $stamp'}).eq('id', idB!).select();
        check((upd as List).isEmpty, 'A cashier renamed a collection');
        final del = await c.c.from('collections').delete().eq('id', idB!).select();
        check((del as List).isEmpty, 'A cashier deleted a collection');
      }
    });

    final uiName = 'SCN UI Collection $stamp';
    await rec.runCase(_mc, 'COL-06', 'UI: Collections page lists collections and search filters them', () async {
      await _open('Collections');
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error: $e');
      }
      check(hasField(t, 'Search collections'), 'The search box "Search collections..." is missing');
      check(screenHasText(t, 'SCN Winter Renamed $stamp'), 'The renamed collection is not listed');
      await fillField(t, 'Search collections', 'zzzz-nothing-$stamp');
      await pumpFor(t, 600);
      check(!screenHasText(t, 'SCN Winter Renamed $stamp'), 'Search did not hide non-matching collections');
      await fillField(t, 'Search collections', 'Renamed $stamp');
      await pumpFor(t, 600);
      check(screenHasText(t, 'SCN Winter Renamed $stamp'), 'Search did not find the collection by part of its name');
    }, tester: t);

    await rec.runCase(_mc, 'COL-07', 'UI: Add Collection: blank name shows a message, a valid one is saved', () async {
      await _open('Collections');
      await mustTap(t, '+ Add Collection');
      check(screenHasText(t, 'Add Collection'), 'The Add Collection dialog did not open');
      await mustTap(t, 'Create Collection');
      check(screenHasText(t, 'Enter a collection name.'), 'A blank name gave no message');
      await fillField(t, 'e.g. Summer Essentials, FW26 Line', uiName);
      if (hasField(t, 'e.g. FW26, SS26, Core')) await fillField(t, 'e.g. FW26, SS26, Core', 'SS27');
      await mustTap(t, 'Create Collection');
      await pumpFor(t, 2000);
      final row = await owner.from('collections').select('name, season').eq('business_id', biz).eq('name', uiName);
      check((row as List).length == 1, 'The collection created in the dialog is not in the database');
      check(row.first['season'] == 'SS27', 'The season was not saved (${row.first['season']})');
      check(screenHasText(t, uiName), 'The new collection is not shown in the list');
    }, tester: t);

    await rec.runCase(_mc, 'COL-08', 'UI: edit a collection from its row menu', () async {
      await _open('Collections');
      await fillField(t, 'Search collections', uiName);
      await pumpFor(t, 600);
      if (!await popupAction(t, 'Edit Collection', anchorText: uiName)) failTest('The row menu with "Edit Collection" was not found');
      check(screenHasText(t, 'Edit Collection'), 'The Edit dialog did not open');
      await fillField(t, 'e.g. Summer Essentials, FW26 Line', '$uiName edited');
      await mustTap(t, 'Save Changes');
      await pumpFor(t, 2000);
      final row = await owner.from('collections').select('id').eq('business_id', biz).eq('name', '$uiName edited');
      check((row as List).length == 1, 'The edit was not saved');
    }, tester: t);

    await rec.runCase(_mc, 'COL-09', 'UI: delete a collection from its row menu (after confirming)', () async {
      await _open('Collections');
      await fillField(t, 'Search collections', '$uiName edited');
      await pumpFor(t, 600);
      if (!await popupAction(t, 'Delete', anchorText: '$uiName edited')) failTest('The row menu with "Delete" was not found');
      check(screenHasText(t, 'Delete Collection'), 'No confirmation dialog appeared');
      await mustTap(t, 'Delete', last: true);
      await pumpFor(t, 2000);
      final row = await owner.from('collections').select('id').eq('business_id', biz).eq('name', '$uiName edited');
      check((row as List).isEmpty, 'The collection is still in the database after deleting');
    }, tester: t);
  }

  // =========================================================== Attributes
  Future<void> _attributes() async {
    final repo = ProductAttributeRepository();
    final created = <String, String>{}; // name -> id

    await rec.runCase(_ma, 'ATT-01', 'Create one attribute of every data type (product and variant level, required flag)', () async {
      final specs = <(String, String, String, List<String>, bool)>[
        ('Fabric Weight $stamp', 'select', 'product', ['180 GSM', '220 GSM', '280 GSM'], true),
        ('Care Notes $stamp', 'text', 'product', [], false),
        ('Sleeve Length Cm $stamp', 'number', 'variant', [], false),
        ('Style Tags $stamp', 'multi_select', 'product', ['Casual', 'Formal', 'Party'], false),
        ('Is Limited $stamp', 'boolean', 'variant', [], false),
      ];
      for (final sp in specs) {
        final a = await repo.createAttribute(
          name: sp.$1,
          dataType: sp.$2,
          appliesTo: sp.$3,
          options: sp.$4,
          required: sp.$5,
          businessId: biz,
        );
        created[sp.$1] = a.id;
      }
      final rows = await owner
          .from('product_attribute_definitions')
          .select('name, code, data_type, applies_to, options, required, status')
          .eq('business_id', biz)
          .inFilter('name', created.keys.toList());
      check((rows as List).length == 5, 'Found ${rows.length} of 5 attributes in the database');
      final codes = rows.map((r) => r['code']).toSet();
      check(codes.length == 5, 'Attribute codes are not unique');
      final sel = rows.firstWhere((r) => r['data_type'] == 'select');
      check((sel['options'] as List).length == 3 && sel['required'] == true, 'The select attribute lost its options or required flag: $sel');
      check(rows.every((r) => r['status'] == 'active'), 'A new attribute is not active');
    });

    await rec.runCase(_ma, 'ATT-02', 'Blank and duplicate attribute names are rejected', () async {
      Object? e1, e2;
      try {
        await repo.createAttribute(name: '  ', dataType: 'text', appliesTo: 'product', businessId: biz);
      } catch (e) {
        e1 = e;
      }
      check(e1 != null, 'A blank attribute name was accepted');
      try {
        await repo.createAttribute(name: 'fabric weight $stamp', dataType: 'text', appliesTo: 'product', businessId: biz);
      } catch (e) {
        e2 = e;
      }
      check(e2 != null, 'A duplicate attribute name (different capitals) was accepted');
      final existing = await owner
          .from('product_attribute_definitions')
          .select('code')
          .eq('business_id', biz)
          .eq('name', 'Fabric Weight $stamp')
          .single();
      final dbDup = await dbErr(() => owner.from('product_attribute_definitions').insert({
            'business_id': biz, 'name': 'Direct Dup $stamp', 'code': existing['code'],
            'data_type': 'text', 'applies_to': 'product',
          }));
      rec.step('Direct duplicate-code insert: ${dbDup ?? 'ACCEPTED'}');
      if (dbDup == null) rec.fail('The database accepted a duplicate attribute code');
    });

    await rec.runCase(_ma, 'ATT-03', 'The database refuses invalid types, targets and statuses', () async {
      Future<String?> ins(Map<String, dynamic> patch) => dbErr(() => owner.from('product_attribute_definitions').insert({
            'business_id': biz, 'name': 'Bad ${patch.hashCode} $stamp', 'code': 'bad_${patch.hashCode}_$stamp',
            'data_type': 'text', 'applies_to': 'product', ...patch,
          }));
      check(await ins({'data_type': 'colour_wheel'}) != null, 'An unknown data type was accepted');
      check(await ins({'applies_to': 'warehouse'}) != null, 'An unknown "applies to" was accepted');
      check(await ins({'status': 'deleted'}) != null, 'An unknown status was accepted');
    });

    await rec.runCase(_ma, 'ATT-04', 'Attribute values: one target only, one value per product, checked by the database', () async {
      final defId = created.values.isEmpty ? null : created.values.first;
      final prods = await owner.from('products').select('id').eq('business_id', biz).limit(1);
      final vars = await owner.from('product_variants').select('id').limit(1);
      if (defId == null || (prods as List).isEmpty || (vars as List).isEmpty) failTest('Blocked: no attribute or product to use');
      final pid = '${prods.first['id']}', vid = '${vars.first['id']}';
      final ok1 = await dbErr(() => owner.from('product_attribute_values').insert({
            'business_id': biz, 'attribute_definition_id': defId, 'product_id': pid, 'value': '220 GSM',
          }));
      check(ok1 == null, 'A product attribute value could not be stored: $ok1');
      final both = await dbErr(() => owner.from('product_attribute_values').insert({
            'business_id': biz, 'attribute_definition_id': defId, 'product_id': pid, 'variant_id': vid, 'value': 'x',
          }));
      check(both != null, 'A value pointing at both a product and a variant was accepted');
      final none = await dbErr(() => owner.from('product_attribute_values').insert({
            'business_id': biz, 'attribute_definition_id': defId, 'value': 'x',
          }));
      check(none != null, 'A value with no product or variant was accepted');
      final dup = await dbErr(() => owner.from('product_attribute_values').insert({
            'business_id': biz, 'attribute_definition_id': defId, 'product_id': pid, 'value': '280 GSM',
          }));
      check(dup != null, 'The same attribute could be set twice on one product');
    });

    await rec.runCase(_ma, 'ATT-05', 'A cashier cannot create attributes; a stranger sees none', () async {
      final c = await _cashier();
      final ins = await dbErr(() => c.c.from('product_attribute_definitions').insert({
            'business_id': biz, 'name': 'Cashier Attr $stamp', 'code': 'cashier_attr_$stamp',
            'data_type': 'text', 'applies_to': 'product',
          }));
      check(ins != null, 'A cashier created an attribute definition');
      final stranger = newClient();
      try {
        final res = await stranger.auth.signUp(
          email: 'tsx.stranger.$stamp@${RunSettings.emailDomain}',
          password: 'TsStr#77213x',
          data: {'full_name': 'Stranger', 'username': 'tsx_str_$stamp'},
        );
        if (res.session == null) {
          rec.warn('Could not create an outsider to test data isolation');
          return;
        }
        final seen = await stranger.from('product_attribute_definitions').select('id').eq('business_id', biz);
        check((seen as List).isEmpty, 'A user outside the business can read attribute definitions');
      } finally {
        await stranger.dispose();
      }
    });

    final uiAttr = 'SCN UI Weave $stamp';
    await rec.runCase(_ma, 'ATT-06', 'UI: Attributes page lists attributes; Create Attribute validates name and options', () async {
      await _open('Attributes');
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error: $e');
      }
      check(screenHasText(t, 'Fabric Weight $stamp'), 'A created attribute is not listed');
      await mustTap(t, '+ Add Attribute');
      await mustTap(t, 'Create Attribute');
      check(screenHasText(t, 'Enter an attribute name.'), 'A blank name gave no message');
      await fillField(t, 'e.g. Fabric Weight, Weave, Sleeve Length', uiAttr);
      await chooseOption(t, 'Text', 'Select');
      await mustTap(t, 'Create Attribute');
      check(screenHasText(t, 'Provide at least one option.'), 'A select attribute without options gave no message');
    }, tester: t);

    await rec.runCase(_ma, 'ATT-07', 'UI: create a Select attribute for variants with options and "required"', () async {
      await _open('Attributes');
      await mustTap(t, '+ Add Attribute');
      await fillField(t, 'e.g. Fabric Weight, Weave, Sleeve Length', uiAttr);
      await chooseOption(t, 'Text', 'Select');
      await chooseOption(t, 'Product', 'Variant');
      await fillField(t, 'e.g. 180 GSM, 220 GSM, 280 GSM', 'Twill, Plain, Satin');
      final box = find.byType(Checkbox);
      if (box.evaluate().isNotEmpty) {
        await t.tap(box.first, warnIfMissed: false);
        await pumpFor(t, 300);
      }
      await mustTap(t, 'Create Attribute');
      await pumpFor(t, 2500);
      final row = await owner
          .from('product_attribute_definitions')
          .select('data_type, applies_to, options, required')
          .eq('business_id', biz)
          .eq('name', uiAttr);
      check((row as List).length == 1, 'The attribute created in the dialog is not in the database');
      final r = row.first;
      check(r['data_type'] == 'select' && r['applies_to'] == 'variant', 'Wrong type or target saved: $r');
      check((r['options'] as List).length == 3, 'Options were not saved as three values: ${r['options']}');
      check(r['required'] == true, 'The "required" tick was not saved');
      check(screenHasText(t, uiAttr), 'The new attribute is not shown in the list');
    }, tester: t);
  }

  // =========================================================== Suppliers
  Future<void> _suppliers() async {
    final repo = SupplierRepository();
    final name = 'SCN Sup $stamp';
    String? supplierId;

    await rec.runCase(_ms, 'SUP-01', 'Create a supplier with contact details; it is listed', () async {
      final sup = await repo.createSupplier(
        name: name,
        businessId: biz,
        contactEmail: 'orders.$stamp@mailinator.com',
        contactPhone: '+919876500001',
      );
      supplierId = sup.id;
      final list = await repo.getSuppliers(businessId: biz);
      final mine = list.where((x) => x.id == sup.id).toList();
      check(mine.length == 1, 'The supplier is not listed');
      check(mine.first.contactEmail == 'orders.$stamp@mailinator.com' && mine.first.contactPhone == '+919876500001',
          'Contact details were not saved');
      check(mine.first.status == 'active', 'A new supplier is not active (${mine.first.status})');
    });

    await rec.runCase(_ms, 'SUP-02', 'Blank and duplicate supplier names are rejected', () async {
      Object? e1, e2;
      try {
        await repo.createSupplier(name: '   ', businessId: biz);
      } catch (e) {
        e1 = e;
      }
      check(e1 != null, 'A blank supplier name was accepted');
      try {
        await repo.createSupplier(name: name.toUpperCase(), businessId: biz);
      } catch (e) {
        e2 = e;
      }
      check(e2 != null, 'A duplicate supplier name (different capitals) was accepted');
      final dbDup = await dbErr(() => owner.from('suppliers').insert({'business_id': biz, 'name': name.toLowerCase()}));
      if (dbDup == null) {
        rec.warn('The database itself accepts a duplicate supplier name; only the app checks it.');
        await owner.from('suppliers').delete().eq('business_id', biz).eq('name', name.toLowerCase());
      }
    });

    await rec.runCase(_ms, 'SUP-03', 'Supplier status: active → inactive → archived; invalid status refused', () async {
      if (supplierId == null) failTest('Blocked: SUP-01 failed');
      for (final st in ['inactive', 'archived', 'active']) {
        final r = await owner.from('suppliers').update({'status': st}).eq('id', supplierId!).select();
        check((r as List).length == 1 && r.first['status'] == st, 'Could not set the status to $st');
      }
      final bad = await dbErr(() => owner.from('suppliers').update({'status': 'deleted'}).eq('id', supplierId!));
      check(bad != null, 'An invalid supplier status was accepted');
    });

    await rec.runCase(_ms, 'SUP-04', 'A cashier cannot create or change suppliers', () async {
      final c = await _cashier();
      final ins = await dbErr(() => c.c.from('suppliers').insert({'business_id': biz, 'name': 'Cashier Sup $stamp'}));
      check(ins != null, 'A cashier created a supplier');
      if (supplierId != null) {
        final upd = await c.c.from('suppliers').update({'name': 'Hacked $stamp'}).eq('id', supplierId!).select();
        check((upd as List).isEmpty, 'A cashier renamed a supplier');
      }
    });

    await rec.runCase(_ms, 'SUP-05', 'UI: the directory lists suppliers, the count matches, and search filters', () async {
      await _open('Suppliers');
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error: $e');
      }
      final all = await owner.from('suppliers').select('id').eq('business_id', biz);
      final count = (all as List).length;
      check(screenHasText(t, 'All Suppliers'), 'The "All Suppliers" tab is missing');
      check(visibleTexts(t).any((x) => x == '$count'), 'The "All Suppliers" count should be $count');
      check(hasField(t, 'Search supplier name'), 'The search box is missing');
      await fillField(t, 'Search supplier name', 'zzzz-$stamp');
      await pumpFor(t, 700);
      check(!screenHasText(t, name), 'Search did not hide non-matching suppliers');
      await fillField(t, 'Search supplier name', 'SCN Sup $stamp');
      await pumpFor(t, 700);
      check(screenHasText(t, name), 'Search did not find the supplier');
    }, tester: t);

    final uiName = 'SCN UI Mill $stamp';
    await rec.runCase(_ms, 'SUP-06', 'UI: Add Supplier saves the supplier and shows it', () async {
      await _open('Suppliers');
      await mustTap(t, 'Add Supplier');
      if (!hasField(t, 'Company / Mill Name')) {
        failTest('Pressing "Add Supplier" opens no form; it only shows the message '
            '"${snackTexts(t).firstOrNull ?? '(none)'}"');
      }
      await fillField(t, 'Company / Mill Name', uiName);
      await fillField(t, 'Contact Email', 'mill.$stamp@mailinator.com');
      await fillField(t, 'Contact Phone', '+919876500002');
      await mustTap(t, 'Add Partner');
      await pumpFor(t, 2500);
      final row = await owner.from('suppliers').select('contact_email, contact_phone').eq('business_id', biz).eq('name', uiName);
      check((row as List).length == 1, 'The supplier added in the dialog is not in the database');
      check(row.first['contact_email'] == 'mill.$stamp@mailinator.com', 'The email was not saved');
      check(screenHasText(t, uiName), 'The new supplier is not shown in the directory');
    }, tester: t);

    await rec.runCase(_ms, 'SUP-07', 'UI: Add Supplier with a blank name tells the user what is wrong', () async {
      await _open('Suppliers');
      await mustTap(t, 'Add Supplier');
      if (!hasField(t, 'Company / Mill Name')) {
        failTest('Pressing "Add Supplier" opens no form; it only shows the message '
            '"${snackTexts(t).firstOrNull ?? '(none)'}"');
      }
      await mustTap(t, 'Add Partner');
      await pumpFor(t, 800);
      final hint = visibleTexts(t).where((x) => RegExp(r'enter|required|name', caseSensitive: false).hasMatch(x) && x != 'Company / Mill Name' && !x.contains('Search'));
      check(hint.isNotEmpty || snackTexts(t).isNotEmpty,
          'Pressing "Add Partner" with no name does nothing and shows no message');
    }, tester: t);

    await rec.runCase(_ms, 'SUP-08', 'UI: the row menu "Create Purchase Order" really opens a purchase order', () async {
      await _open('Suppliers');
      await fillField(t, 'Search supplier name', name);
      await pumpFor(t, 700);
      if (!await popupAction(t, 'Create Purchase Order', anchorText: name)) failTest('The row menu with "Create Purchase Order" was not found');
      await pumpFor(t, 1500);
      final opened = screenHasText(t, 'Create PO') || screenHasText(t, 'SHIP TO') || screenHasText(t, 'EXPECTED DATE');
      check(opened, 'Only a message appears ("${snackTexts(t).firstOrNull ?? '?'}"); no purchase order screen opens');
    }, tester: t);

    await rec.runCase(_ms, 'SUP-09', 'UI: supplier profile opens and every tab shows different content', () async {
      await _open('Suppliers');
      await fillField(t, 'Search supplier name', name);
      await pumpFor(t, 700);
      if (!await popupAction(t, 'View Full Profile', anchorText: name)) failTest('The row menu with "View Full Profile" was not found');
      await pumpFor(t, 1500);
      var dead = <String>[];
      for (final tab in ['Purchase Orders', 'Documents', 'Compliance', 'Activity Log']) {
        if (find.text(tab).evaluate().isEmpty) {
          rec.warn('Profile tab "$tab" is not on screen');
          continue;
        }
        final before = textSet(t);
        await tapLabel(t, tab);
        await pumpFor(t, 800);
        if (textSet(t).difference(before).isEmpty && before.difference(textSet(t)).isEmpty) dead.add(tab);
      }
      check(dead.isEmpty, 'These profile tabs show nothing different when pressed: ${dead.join(', ')}');
    }, tester: t);
  }
}

Future<void> runMasterDataSuite(TestSession s) async {
  final rec = s.rec;
  if (!s.canUseBackend || !s.onboardingDone) {
    rec.skip(_mc, 'COL-00', 'Collections, Attributes and Suppliers',
        RunSettings.smokeOnly ? 'Smoke mode: no backend calls' : 'Blocked: onboarding did not finish');
    return;
  }
  await _MasterData(s).run();
}
