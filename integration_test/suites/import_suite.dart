import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:threadstock/features/inventory/data/inventory_file_parser.dart';
import 'package:threadstock/features/inventory/domain/models/inventory_import_draft.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';
import 'app_suite.dart';
import 'session.dart';

const _m = 'Inventory import';
const _xlsxName = 'ThreadStock_Sample_Inventory_Import.xlsx';
const _csvName = 'ThreadStock_Sample_Inventory_Import.csv';

// What the sample workbook in docs/sample_data contains (see docs/antigravity brief, TS-18).
const _rows = 118;
const _columns = 13;
const _products = 14;
const _units = 2203;
const _costValue = 2658970;
const _retailValue = 6847297;

/// Stands in for the Windows file dialog: "picks" the given bytes without opening anything.
class _FakePicker extends FilePickerWindows {
  _FakePicker(this.name, this.bytes);
  final String name;
  final Uint8List bytes;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
    int compressionQuality = 0,
  }) async {
    return FilePickerResult([PlatformFile(name: name, size: bytes.length, bytes: bytes)]);
  }
}

File? _findSample(String name) {
  final candidates = <String>[
    '${RunSettings.sampleDir}${Platform.pathSeparator}$name',
    'docs/sample_data/$name',
    '../docs/sample_data/$name',
    '../../docs/sample_data/$name',
  ];
  for (final c in candidates) {
    final f = File(c);
    if (f.existsSync()) return f;
  }
  return null;
}

Finder _buttonWithText(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
);

/// Opens Inventory and starts the Import wizard (Upload File step).
Future<void> _openWizard(WidgetTester t) async {
  await openNav(t, 'Inventory');
  await pumpFor(t, 800);
  final btn = _buttonWithText('Import');
  await waitFor(t, btn, timeoutSec: 30);
  if (btn.evaluate().isEmpty) {
    failTest('The "Import" button was not found on the Inventory page');
  }
  await t.ensureVisible(btn.first);
  await t.tap(btn.first, warnIfMissed: false);
  await pumpFor(t, 800);
  await expectVisible(t, find.text('Choose File'), '"Choose File" (Upload step)', timeoutSec: 10);
}

Future<void> _chooseFile(WidgetTester t, String name, List<int> bytes) async {
  FilePicker.platform = _FakePicker(name, Uint8List.fromList(bytes));
  await tapFinder(t, find.text('Choose File'), 'Choose File');
  await pumpFor(t, 1200);
}

Future<void> _goToMapStep(WidgetTester t, String name, List<int> bytes) async {
  await _openWizard(t);
  await _chooseFile(t, name, bytes);
  await expectVisible(t, find.textContaining('Continue with'), 'the Map Columns step ("Continue with N rows")',
      timeoutSec: 15);
}

Future<void> _continueToValidate(WidgetTester t) async {
  await tapFinder(t, find.textContaining('Continue with'), 'Continue with N rows');
  await expectVisible(t, find.textContaining('Continue to Review'), 'the Validate Rows step', timeoutSec: 15);
}

Future<void> _continueToReview(WidgetTester t) async {
  await tapFinder(t, find.textContaining('Continue to Review'), 'Continue to Review & Import');
  await expectVisible(t, find.text('Start Import'), 'the Review & Import step', timeoutSec: 15);
}

Future<void> runImportSuite(TestSession s) async {
  final t = s.t;
  final rec = s.rec;

  // Offline check of the sample files with the app's own parser and column mapper.
  InventoryImportDraft? xlsxDraft;
  Uint8List? xlsxBytes;
  Uint8List? csvBytes;
  await rec.runCase(_m, 'IMP-01', 'Sample files parse with the app\'s own reader (118 rows, 13 columns, all valid)',
      () async {
    final xf = _findSample(_xlsxName);
    final cf = _findSample(_csvName);
    if (xf == null || cf == null) {
      failTest('Sample files not found. Expected docs/sample_data/$_xlsxName and $_csvName '
          '(searched in "${RunSettings.sampleDir}").');
    }
    xlsxBytes = xf.readAsBytesSync();
    csvBytes = cf.readAsBytesSync();
    for (final entry in {_xlsxName: xlsxBytes!, _csvName: csvBytes!}.entries) {
      final draft = const InventoryFileParser().parse(fileName: entry.key, bytes: entry.value);
      if (entry.key == _xlsxName) xlsxDraft = draft;
      check(draft.totalRows == _rows, '${entry.key}: expected $_rows rows but read ${draft.totalRows}');
      check(draft.headers.length == _columns,
          '${entry.key}: expected $_columns columns but read ${draft.headers.length}');
      final mapping = {for (final h in draft.headers) h: InventoryImportColumnMapper.suggest(h)};
      final skipped = mapping.entries.where((e) => e.value == InventoryImportTargetField.skip).map((e) => e.key);
      check(skipped.isEmpty, '${entry.key}: columns not recognised automatically: ${skipped.join(', ')}');
      int col(InventoryImportTargetField f) =>
          draft.headers.indexWhere((h) => mapping[h] == f);
      final qi = col(InventoryImportTargetField.quantity);
      final ci = col(InventoryImportTargetField.cost);
      final ri = col(InventoryImportTargetField.retailPrice);
      final si = col(InventoryImportTargetField.sku);
      var units = 0, cost = 0.0, retail = 0.0;
      final skus = <String>{};
      for (final r in draft.rows) {
        final q = int.tryParse(r[qi]);
        check(q != null && q >= 0, '${entry.key}: bad quantity "${r[qi]}"');
        units += q!;
        cost += q * double.parse(r[ci]);
        retail += q * double.parse(r[ri]);
        check(r[si].isNotEmpty && skus.add(r[si]), '${entry.key}: empty or duplicate SKU "${r[si]}"');
      }
      check(units == _units, '${entry.key}: total units $units, expected $_units');
      check(cost.round() == _costValue, '${entry.key}: cost value ${cost.round()}, expected $_costValue');
      check(retail.round() == _retailValue, '${entry.key}: retail value ${retail.round()}, expected $_retailValue');
      rec.step('${entry.key}: $_rows rows, $_columns columns, $units units, all valid');
    }
  });
  if (xlsxDraft == null || xlsxBytes == null) {
    rec.skip(_m, 'IMP-02', 'Import wizard with the sample file', 'Blocked: sample files not readable');
    return;
  }

  if (!s.canUseBackend || !s.onboardingDone) {
    rec.skip(_m, 'IMP-02', 'Import wizard with the sample file',
        RunSettings.smokeOnly ? 'Smoke mode: no signed-in session' : 'Blocked: onboarding did not finish');
    return;
  }

  FilePicker? originalPicker;
  try {
    originalPicker = FilePicker.platform;
  } catch (_) {}

  try {
    // ---------------------------------------------------------- happy path (.xlsx)
    await rec.runCase(_m, 'IMP-02', 'Wizard: open Inventory → Import and reach the Map Columns step with the .xlsx file',
        () async {
      await _goToMapStep(t, _xlsxName, xlsxBytes!);
      final texts = visibleTexts(t);
      check(texts.any((x) => x.contains('$_rows')), 'The screen does not show the $_rows rows of the file');
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error: $e');
      }
    }, tester: t);

    await rec.runCase(_m, 'IMP-03', 'Wizard: every column is mapped automatically and Continue is enabled', () async {
      if (find.textContaining('Continue with').evaluate().isEmpty) {
        failTest('Not on the Map Columns step (IMP-02 failed)');
      }
      for (final header in xlsxDraft!.headers) {
        if (!screenHasText(t, header)) rec.warn('Column "$header" is not visible on the mapping screen');
      }
      check(screenHasText(t, 'Continue with $_rows rows'),
          'The Continue button should say "Continue with $_rows rows"');
    }, tester: t);

    await rec.runCase(_m, 'IMP-04', 'Wizard: Validate Rows shows the real rows, all valid', () async {
      if (find.textContaining('Continue with').evaluate().isEmpty) failTest('Not on the Map Columns step');
      await _continueToValidate(t);
      await pumpFor(t, 800);
      check(screenHasText(t, 'OXF-WHI-S') || screenHasText(t, 'Classic Oxford Shirt'),
          'The first row of the file ("Classic Oxford Shirt", SKU OXF-WHI-S) is not listed');
      for (final bad in ['Missing SKU', 'Invalid quantity', 'Negative quantity', 'Missing product name']) {
        if (screenHasText(t, bad)) rec.fail('A valid file was flagged: "$bad"');
      }
      check(screenHasText(t, '$_rows'), 'The row count $_rows is not shown');
    }, tester: t);

    await rec.runCase(_m, 'IMP-05', 'Wizard: Review & Import shows this file\'s real numbers, not sample text', () async {
      if (find.textContaining('Continue to Review').evaluate().isEmpty) failTest('Not on the Validate Rows step');
      await _continueToReview(t);
      await pumpFor(t, 600);
      final fake = <String>[
        'ThreadStock_Inventory_Jan2027.xlsx',
        'Primary Facility (Zone A)',
        '2,456',
        '2,315',
      ].where((x) => screenHasText(t, x)).toList();
      if (fake.isNotEmpty) {
        rec.fail('The Review screen shows made-up values that are not from the uploaded file: ${fake.join(', ')}');
      }
      check(screenHasText(t, _xlsxName), 'The Review screen does not show the uploaded file name "$_xlsxName"');
      check(screenHasText(t, '$_rows'), 'The Review screen does not show $_rows rows');
    }, tester: t);

    await rec.runCase(_m, 'IMP-06', 'Wizard: "Start Import" completes without an error', () async {
      if (find.text('Start Import').evaluate().isEmpty) failTest('Not on the Review & Import step');
      await tapFinder(t, find.text('Start Import'), 'Start Import');
      final outcome = await waitForAny(t, [
        find.textContaining('Import job created'),
        find.textContaining('Unable to create import job'),
      ], timeoutSec: 30);
      if (outcome == 1) failTest('The app reported: "Unable to create import job…"');
      if (outcome == -1) failTest('No confirmation or error appeared within 30s after Start Import');
      rec.step('The app confirmed: an import job was created');
      await pumpFor(t, 1200);
    }, tester: t);

    // ------------------------------------------------------------- what really changed
    final sb = Supabase.instance.client;
    await rec.runCase(_m, 'IMP-07', 'Database: an import job for the file was recorded with the right row count', () async {
      final jobs = await sb
          .from('inventory_import_jobs')
          .select()
          .eq('business_id', s.businessId!)
          .eq('source_filename', _xlsxName);
      check((jobs as List).isNotEmpty, 'No import job row exists for $_xlsxName');
      final job = jobs.last;
      check(job['total_rows'] == _rows, 'Job total_rows is ${job['total_rows']}, expected $_rows');
      if ((job['accepted_rows'] as num?) == 0) {
        rec.warn('The job records 0 accepted rows and status "${job['status']}": nothing processed it.');
      }
    });

    await rec.runCase(_m, 'IMP-08', 'Database: the 118 rows became 14 products, 118 variants and 2,203 units in stock',
        () async {
      final names = xlsxDraft!.rows.map((r) => r[0]).toSet().toList();
      final skus = xlsxDraft!.rows.map((r) => r[1]).toList();
      final prods = await sb.from('products').select('id, name').eq('business_id', s.businessId!).inFilter('name', names);
      final vars = await sb.from('product_variants').select('id, sku').inFilter('sku', skus);
      var units = 0;
      if ((vars as List).isNotEmpty) {
        final ids = vars.map((v) => v['id']).toList();
        final bal = await sb
            .from('inventory_balances')
            .select('available_qty')
            .eq('business_id', s.businessId!)
            .inFilter('variant_id', ids);
        for (final b in bal as List) {
          units += (b['available_qty'] as num).toInt();
        }
      }
      rec.step('Found ${(prods as List).length} of $_products products, ${vars.length} of $_rows variants, $units of $_units units');
      check(prods.length == _products && vars.length == _rows && units == _units,
          'The import did not create the inventory: found ${prods.length} of $_products products, '
          '${vars.length} of $_rows variants and $units of $_units units. The wizard only records a job '
          '(see TS-18).');
    });

    // ------------------------------------------------------------ CSV twin
    await rec.runCase(_m, 'IMP-09', 'Wizard: the .csv version of the same file reaches the Validate step with 118 rows', () async {
      await restartApp(t);
      await _goToMapStep(t, _csvName, csvBytes!);
      check(screenHasText(t, 'Continue with $_rows rows'), 'Continue button does not say "Continue with $_rows rows"');
      await _continueToValidate(t);
    }, tester: t);

    // ------------------------------------------------------- bad rows are reported
    await rec.runCase(_m, 'IMP-10', 'Wizard: bad rows are flagged (missing SKU, negative or text quantity, bad price)', () async {
      await restartApp(t);
      const csv = 'Product Name,SKU,Color,Size,Unit Cost,Retail Price,Quantity,Location\n'
          'Good Shirt,GOOD-1,White,M,500,1200,10,Main Store\n'
          'No Sku Shirt,,White,M,500,1200,4,Main Store\n'
          'Negative Shirt,NEG-1,White,M,500,1200,-5,Main Store\n'
          'Text Qty Shirt,TXT-1,White,M,500,1200,abc,Main Store\n'
          'Bad Price Shirt,PRC-1,White,M,500,twelve hundred,3,Main Store\n';
      await _goToMapStep(t, 'bad_rows.csv', utf8.encode(csv));
      await _continueToValidate(t);
      await pumpFor(t, 800);
      for (final expected in ['Missing SKU', 'Negative quantity', 'Invalid quantity', 'Unrecognized retail price format']) {
        if (!screenHasText(t, expected)) rec.fail('Expected the row problem "$expected" to be shown');
      }
    }, tester: t);

    // ---------------------------------------------------------- unusable files
    final badFiles = <(String, String, String, List<int>)>[
      ('IMP-11', 'an empty file', 'empty.csv', <int>[]),
      ('IMP-12', 'an unsupported file type (.txt)', 'notes.txt', utf8.encode('hello')),
      ('IMP-13', 'a corrupt .xlsx', 'broken.xlsx', utf8.encode('this is not a real workbook')),
    ];
    for (final bad in badFiles) {
      await rec.runCase(_m, bad.$1, 'Wizard: ${bad.$2} shows a clear message and does not crash', () async {
        await restartApp(t);
        await _openWizard(t);
        await _chooseFile(t, bad.$3, bad.$4);
        await pumpFor(t, 800);
        check(find.textContaining('Continue with').evaluate().isEmpty, 'The wizard moved on with an unusable file');
        final msgs = visibleTexts(t).where((x) => RegExp(
                r'empty|unsupported|could not|unable|no readable|invalid|not a|corrupt|choose a',
                caseSensitive: false)
            .hasMatch(x));
        check(msgs.isNotEmpty, 'No error message was shown for ${bad.$2}');
        for (final e in technicalErrorsOnScreen(t)) {
          rec.fail('Raw technical error shown to the user: $e');
        }
        rec.step('Message shown: ${msgs.first}');
      }, tester: t);
    }
  } finally {
    if (originalPicker != null) FilePicker.platform = originalPicker;
    await restartApp(t);
  }
}
