import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException, Supabase, SupabaseClient;
import 'package:threadstock/features/inventory/data/supplier_repository.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';
import '../harness/ui_actions.dart';
import 'actors.dart';
import 'app_suite.dart';
import 'session.dart';

const _mt = 'Transfers';
const _mp = 'Purchasing';

class _Logistics {
  _Logistics(this.s)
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

  Future<void> _open(String nav) async {
    await restartApp(t);
    await openNav(t, nav);
    await pumpFor(t, 2000);
  }

  /// true = table can be queried, false = it does not exist in this database.
  Future<bool> _tableExists(String table) async {
    try {
      await owner.from(table).select().limit(1);
      return true;
    } on PostgrestException catch (e) {
      final m = e.message.toLowerCase();
      if (e.code == 'PGRST205' || m.contains('schema cache') || m.contains('does not exist')) return false;
      return true; // exists but this user may not read it
    }
  }

  Future<int> _rowCount(String table) async {
    final rows = await owner.from(table).select('id').eq('business_id', biz);
    return (rows as List).length;
  }

  Future<void> run() async {
    // Two suppliers so the purchasing form has something to list.
    try {
      final repo = SupplierRepository();
      await repo.createSupplier(name: 'LOG Supplier A $stamp', businessId: biz);
      await repo.createSupplier(name: 'LOG Supplier B $stamp', businessId: biz);
    } catch (_) {}
    await _transfers();
    await _purchasing();
  }

  // ================================================================ Transfers
  Future<void> _transfers() async {
    var backend = false;
    await rec.runCase(_mt, 'TRF-01', 'Backend: transfer tables and the ship function exist', () async {
      backend = await _tableExists('stock_transfers');
      final fn = await rpcErr(owner, 'ship_stock_transfer', {'p_transfer_id': '00000000-0000-0000-0000-000000000000'});
      final fnMissing = fn != null && (fn.contains('Could not find the function') || fn.contains('schema cache'));
      if (!backend || fnMissing) {
        rec.warn('The stock-transfer backend is not deployed here (tables: ${backend ? 'yes' : 'NO'}, ship function: '
            '${fnMissing ? 'NO' : 'yes'}). Migration 028 is missing and defective (see G-05).');
      }
    });

    await rec.runCase(_mt, 'TRF-02', 'UI: Transfers page opens cleanly, shows status tabs and a working search box', () async {
      await _open('Transfers');
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error: $e');
      }
      for (final tab in ['All', 'In Transit', 'Pending', 'Draft', 'Completed']) {
        check(screenHasText(t, tab), 'Status tab "$tab" is missing');
      }
      check(hasField(t, 'Search transfer ID'), 'The transfer search box is missing');
      await fillField(t, 'Search transfer ID', 'TR-does-not-exist');
      await pumpFor(t, 600);
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error after searching: $e');
      }
    }, tester: t);

    await rec.runCase(_mt, 'TRF-03', 'UI: Create Transfer opens the form; source and destination lists show the stores', () async {
      await _open('Transfers');
      await mustTap(t, 'Create Transfer');
      await pumpFor(t, 1500);
      if (!screenHasText(t, 'Save Draft')) {
        failTest('Pressing "Create Transfer" opens no form. Message shown: "${snackTexts(t).firstOrNull ?? '(none)'}"; '
            'page hint: "${visibleTexts(t).where((x) => x.contains('location')).firstOrNull ?? '(none)'}"');
      }
      for (final label in ['Save Draft', 'Ship Transfer']) {
        check(screenHasText(t, label), 'The form has no "$label" button');
      }
      final dds = find.byWidgetPredicate((w) => w is DropdownButton);
      check(dds.evaluate().length >= 2, 'Expected source and destination dropdowns but found ${dds.evaluate().length}');
      await t.tap(dds.first, warnIfMissed: false);
      await pumpFor(t, 700);
      final items = dropdownItemFinder().evaluate().length;
      await dismissOverlays(t);
      check(items >= 2, 'The location dropdown lists only $items location(s)');
    }, tester: t);

    await rec.runCase(_mt, 'TRF-04', 'UI: an item can be added to the manifest with a quantity', () async {
      await _open('Transfers');
      await mustTap(t, 'Create Transfer');
      await pumpFor(t, 1200);
      await mustTap(t, 'Add Items');
      await pumpFor(t, 800);
      if (hasField(t, 'e.g. Classic Cotton Crewneck')) {
        await fillField(t, 'e.g. Classic Cotton Crewneck', 'Transfer Test Shirt $stamp');
      }
      if (hasField(t, 'e.g. SKU-TS-001')) await fillField(t, 'e.g. SKU-TS-001', 'TRF-$stamp');
      if (hasField(t, 'Enter quantity')) await fillField(t, 'Enter quantity', '5');
      await mustTap(t, 'Add to Manifest');
      await pumpFor(t, 1000);
      // "Add Items" opens a product picker, so the row shown is an existing product, not the typed text.
      check(screenHasText(t, '5 units') || screenHasText(t, 'Transfer Test Shirt $stamp') || screenHasText(t, 'TRF-$stamp'),
          'The added item does not appear in the manifest (no row and no "5 units" total)');
    }, tester: t);

    await rec.runCase(_mt, 'TRF-05', 'UI: "Save Draft" really saves something (no false success message)', () async {
      await _open('Transfers');
      final before = backend ? await _rowCount('stock_transfers') : 0;
      await mustTap(t, 'Create Transfer');
      await pumpFor(t, 1200);
      final save = find.widgetWithText(OutlinedButton, 'Save Draft');
      if (save.evaluate().isEmpty) failTest('The "Save Draft" button was not found');
      final enabled = (save.evaluate().first.widget as OutlinedButton).onPressed != null;
      if (!enabled) {
        rec.warn('"Save Draft" is disabled (needs at least 2 locations).');
        return;
      }
      // A draft needs at least one item and an expected delivery date.
      await tapLabel(t, 'Add Items');
      await pumpFor(t, 800);
      if (hasField(t, 'Enter quantity')) await fillField(t, 'Enter quantity', '3');
      await tapLabel(t, 'Add to Manifest');
      await pumpFor(t, 800);
      for (final icon in [Icons.calendar_today, Icons.calendar_today_outlined, Icons.calendar_month, Icons.calendar_month_outlined]) {
        final f = find.byIcon(icon);
        if (f.evaluate().isNotEmpty) {
          await t.tap(f.first, warnIfMissed: false);
          await pumpFor(t, 700);
          if (!await tapLabel(t, 'OK')) await tapLabel(t, 'Select');
          await pumpFor(t, 500);
          break;
        }
      }
      final saveBtn = find.widgetWithText(OutlinedButton, 'Save Draft').first;
      await t.ensureVisible(saveBtn); // the form is scrolled down after adding items
      await pumpFor(t, 400);
      await t.tap(saveBtn, warnIfMissed: false);
      await pumpFor(t, 1200);
      final said = snackTexts(t).firstOrNull ?? '(no message)';
      rec.step('Message shown: $said');
      if (RegExp(r'required|add at least|select|choose|enter', caseSensitive: false).hasMatch(said) ||
          screenHasText(t, 'is required')) {
        rec.warn('Save Draft was refused with a validation message ("$said") - the test could not fill every required field; check by hand.');
        return;
      }
      final table = await _tableExists('stock_transfers');
      final after = table ? await _rowCount('stock_transfers') : 0;
      final claimsSuccess = snackHas(t, 'saved');
      if (claimsSuccess && (!table || after <= before)) {
        failTest('The app says "$said" but nothing was saved '
            '(${table ? 'no new row in stock_transfers' : 'the stock_transfers table does not exist'}).');
      }
      check(after > before, 'No transfer draft exists in the database after pressing Save Draft');
    }, tester: t);

    await rec.runCase(_mt, 'TRF-06', 'UI: "Ship Transfer" is available once a valid transfer exists, with no developer wording', () async {
      await _open('Transfers');
      await mustTap(t, 'Create Transfer');
      await pumpFor(t, 1200);
      await mustTap(t, 'Add Items');
      if (hasField(t, 'e.g. Classic Cotton Crewneck')) await fillField(t, 'e.g. Classic Cotton Crewneck', 'Ship Test $stamp');
      if (hasField(t, 'e.g. SKU-TS-001')) await fillField(t, 'e.g. SKU-TS-001', 'SHIP-$stamp');
      if (hasField(t, 'Enter quantity')) await fillField(t, 'Enter quantity', '2');
      await tapLabel(t, 'Add to Manifest');
      await pumpFor(t, 800);
      final ship = find.widgetWithText(ElevatedButton, 'Ship Transfer');
      if (ship.evaluate().isEmpty) failTest('The "Ship Transfer" button was not found');
      final tips = t.widgetList<Tooltip>(find.byType(Tooltip)).map((x) => x.message ?? '').where((m) => m.isNotEmpty).toList();
      final dev = tips.where((m) => RegExp(r'migration|rpc|backend deployment', caseSensitive: false).hasMatch(m)).toList();
      if (dev.isNotEmpty) rec.fail('A tooltip shows developer wording to users: "${dev.first}"');
      check((ship.evaluate().first.widget as ElevatedButton).onPressed != null,
          '"Ship Transfer" stays disabled even with two locations and an item in the manifest');
    }, tester: t);

    await rec.runCase(_mt, 'TRF-08', 'UI: Transfers knows the business has several locations (no "add another location" prompt)', () async {
      await _open('Transfers');
      final locs = await owner.from('locations').select('id').eq('business_id', biz);
      final count = (locs as List).length;
      check(count >= 2, 'Test set-up problem: only $count location(s) exist');
      check(!screenHasText(t, 'Add another location'),
          'The page says "Add another location before creating an inter-location transfer" although the business has $count locations');
    }, tester: t);

    await rec.runCase(_mt, 'TRF-09', 'UI: the header count matches the status tabs (no made-up "N transfers active")', () async {
      await _open('Transfers');
      final header = visibleTexts(t).where((x) => RegExp(r'^\d+ transfers? active$').hasMatch(x)).toList();
      final rows = backend ? await _rowCount('stock_transfers') : 0;
      if (header.isNotEmpty) {
        final claimed = int.parse(RegExp(r'\d+').firstMatch(header.first)!.group(0)!);
        check(claimed == rows,
            'The header says "${header.first}" but there are $rows transfers in the database and every tab shows 0');
      }
    }, tester: t);

    await rec.runCase(_mt, 'TRF-07', 'Backend: create → ship → receive moves stock through the ledger', () async {
      if (!backend) {
        rec.warn('Cannot be tested: the transfer backend is not deployed (see TRF-01). Once it is, add: create a transfer, ship it '
            '(source stock falls, ledger row), receive it (destination stock rises), and check a cashier is refused.');
        return;
      }
      rec.warn('Transfer tables exist but the app offers no create / receive function; extend this case when they do.');
    });
  }

  // ================================================================ Purchasing
  Future<void> _purchasing() async {
    var poTable = false;
    await rec.runCase(_mp, 'PUR-01', 'Backend: the purchase order tables exist', () async {
      poTable = await _tableExists('purchase_orders');
      if (!poTable) {
        rec.warn('The table purchase_orders does not exist in this database, although the Purchasing screen queries it (G-05 / TS-06).');
      }
    });

    await rec.runCase(_mp, 'PUR-02', 'UI: Purchasing opens cleanly and shows no made-up purchase orders', () async {
      await _open('Purchasing');
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error: $e');
      }
      final invented = ['PO-8902', 'PO-10482', 'PO-4098'].where((p) => screenHasText(t, p)).toList();
      check(invented.isEmpty, 'A brand-new business shows sample purchase orders: ${invented.join(', ')}');
      if (hasField(t, 'Search PO number')) {
        await fillField(t, 'Search PO number', 'PO-none-$stamp');
        await pumpFor(t, 600);
      }
    }, tester: t);

    await rec.runCase(_mp, 'PUR-03', 'UI: Create PO form shows the fields and lists real suppliers and stores', () async {
      await _open('Purchasing');
      await mustTap(t, 'Create PO');
      await pumpFor(t, 1500);
      if (!screenHasText(t, 'SHIP TO') && !screenHasText(t, 'EXPECTED DATE')) {
        failTest('Pressing "Create PO" opens no form. Message shown: "${snackTexts(t).firstOrNull ?? '(none)'}"; '
            'texts on screen: ${visibleTexts(t).take(12).join(' | ')}');
      }
      for (final label in ['SUPPLIER', 'SHIP TO', 'EXPECTED DATE', 'REFERENCE']) {
        check(screenHasText(t, label), 'The form has no "$label" field');
      }
      final dds = find.byWidgetPredicate((w) => w is DropdownButton);
      check(dds.evaluate().isNotEmpty, 'There is no supplier dropdown');
      await t.tap(dds.first, warnIfMissed: false);
      await pumpFor(t, 800);
      final shown = ['LOG Supplier A $stamp', 'LOG Supplier B $stamp'].where((n) => screenHasText(t, n)).length;
      await dismissOverlays(t);
      check(shown == 2, 'The supplier list shows only $shown of the 2 suppliers that exist');
    }, tester: t);

    await rec.runCase(_mp, 'PUR-04', 'UI: "Create PO" really saves a purchase order (no false success message)', () async {
      await _open('Purchasing');
      final before = poTable ? await _rowCount('purchase_orders') : 0;
      await mustTap(t, 'Create PO');
      await pumpFor(t, 1500);
      final dds = find.byWidgetPredicate((w) => w is DropdownButton);
      for (var i = 0; i < dds.evaluate().length && i < 2; i++) {
        await t.tap(dds.at(i), warnIfMissed: false);
        await pumpFor(t, 600);
        final items = dropdownItemFinder();
        if (items.evaluate().isNotEmpty) {
          await t.tap(items.first, warnIfMissed: false);
          await pumpFor(t, 500);
        }
      }
      // First try the "+ Add Items" picker: tick the first product and confirm.
      if (await tapLabel(t, 'Add Items')) {
        await pumpFor(t, 1200);
        final boxes = find.byWidgetPredicate((w) => w is Checkbox || w is CheckboxListTile);
        final inDialog = find.descendant(of: find.byType(Dialog), matching: boxes);
        final pick = inDialog.evaluate().length > 1 ? inDialog.at(1) : (inDialog.evaluate().isNotEmpty ? inDialog.first : null);
        if (pick != null) {
          await t.tap(pick, warnIfMissed: false);
          await pumpFor(t, 500);
        }
        rec.step('Add Items picker shows: ${visibleTexts(t).where((x) => x.length < 40).take(12).join(' | ')}');
        var confirmed = false;
        for (final label in ['Add Selected', 'Add to PO', 'Add Items', 'Add', 'Done', 'Confirm']) {
          final b = find.descendant(of: find.byType(Dialog), matching: find.text(label));
          if (b.evaluate().isNotEmpty) {
            await t.tap(b.last, warnIfMissed: false);
            await pumpFor(t, 900);
            confirmed = true;
            break;
          }
        }
        if (!confirmed) await dismissOverlays(t);
      }
      // Then try to add a real line item through the search box (the scenario products are "Wool Overcoat ...", etc.).
      for (final q in ['Wool', 'Cotton', 'Shirt', 'a']) {
        if (screenHasText(t, 'PO Line Items (0)') == false) break;
        if (!hasField(t, 'Type product name')) break;
        await fillField(t, 'Type product name', q);
        await pumpFor(t, 1200);
        final hit = find.textContaining(q).evaluate().length;
        if (hit > 1) {
          await tapLabel(t, q, last: true);
          await pumpFor(t, 900);
        }
      }
      // Press the form's own submit button, then a confirmation button if one appears.
      final submit = find.ancestor(of: find.text('Create PO'), matching: find.byWidgetPredicate((w) => w is ButtonStyleButton));
      if (submit.evaluate().isEmpty) failTest('The "Create PO" button was not found in the form');
      await t.tap(submit.last, warnIfMissed: false);
      await pumpFor(t, 1200);
      if (screenHasText(t, 'for 0 items')) {
        await tapLabel(t, 'Cancel');
        failTest('The form lets you confirm "Send PO for 0 items" - a purchase order with no line items must be refused '
            '(and the test could not add an item through the search box).');
      }
      for (final confirm in ['Confirm', 'Create Order', 'Yes, create', 'Create PO']) {
        final c = find.ancestor(of: find.text(confirm), matching: find.byType(Dialog));
        if (c.evaluate().isNotEmpty) {
          await t.tap(c.last, warnIfMissed: false);
          await pumpFor(t, 1200);
          break;
        }
      }
      final said = snackTexts(t).firstOrNull ?? '(no message)';
      rec.step('Message shown: $said');
      final table = await _tableExists('purchase_orders');
      final after = table ? await _rowCount('purchase_orders') : 0;
      if (snackHas(t, 'created') && (!table || after <= before)) {
        failTest('The app says "$said" but no purchase order was saved '
            '(${table ? 'no new row in purchase_orders' : 'the purchase_orders table does not exist'}).');
      }
      check(after > before, 'No purchase order exists in the database after pressing Create PO');
    }, tester: t);

    await rec.runCase(_mp, 'PUR-05', 'UI: saving a purchase order draft really saves it', () async {
      await _open('Purchasing');
      final before = poTable ? await _rowCount('purchase_orders') : 0;
      await mustTap(t, 'Create PO');
      await pumpFor(t, 1500);
      final saved = await tapLabel(t, 'Save Draft') || await tapLabel(t, 'Save as Draft');
      if (!saved) {
        rec.warn('No "Save Draft" control was found on the form.');
        return;
      }
      await pumpFor(t, 1200);
      final said = snackTexts(t).firstOrNull ?? '(no message)';
      rec.step('Message shown: $said');
      final table = await _tableExists('purchase_orders');
      final after = table ? await _rowCount('purchase_orders') : 0;
      if (snackHas(t, 'saved') && (!table || after <= before)) {
        failTest('The app says "$said" but no draft was saved '
            '(${table ? 'no new row in purchase_orders' : 'the purchase_orders table does not exist'}).');
      }
    }, tester: t);

    await rec.runCase(_mp, 'PUR-07', 'UI: no developer / demo controls are visible to normal users', () async {
      await _open('Purchasing');
      final dev = ['Simulate Cashier Role', 'Simulate', 'Debug', 'Test mode'].where((x) => screenHasText(t, x)).toList();
      check(dev.isEmpty, 'A developer / demo control is visible on the Purchasing page: ${dev.join(', ')}');
    }, tester: t);

    await rec.runCase(_mp, 'PUR-06', 'UI: Return to Supplier opens cleanly', () async {
      await _open('Purchasing');
      if (!await tapLabel(t, 'Return to Supplier')) {
        rec.warn('No "Return to Supplier" entry was found on the Purchasing screen.');
        return;
      }
      await pumpFor(t, 1500);
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error: $e');
      }
    }, tester: t);
  }
}

Future<void> runLogisticsSuite(TestSession s) async {
  final rec = s.rec;
  if (!s.canUseBackend || !s.onboardingDone) {
    rec.skip(_mt, 'TRF-00', 'Transfers and Purchasing',
        RunSettings.smokeOnly ? 'Smoke mode: no backend calls' : 'Blocked: onboarding did not finish');
    return;
  }
  await _Logistics(s).run();
}
