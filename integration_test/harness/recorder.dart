import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Settings injected by tool/run_tests.ps1 through --dart-define.
class RunSettings {
  static const reportDir =
      String.fromEnvironment('TS_REPORT_DIR', defaultValue: 'test_reports/manual');
  static const smokeOnly = bool.fromEnvironment('TS_SMOKE', defaultValue: false);
  static const emailDomain =
      String.fromEnvironment('TS_EMAIL_DOMAIN', defaultValue: 'mailinator.com');
  static const maxButtonsPerScreen =
      int.fromEnvironment('TS_MAX_BUTTONS', defaultValue: 45);
  static const maxFieldsPerScreen =
      int.fromEnvironment('TS_MAX_FIELDS', defaultValue: 25);
  static const suites = String.fromEnvironment('TS_SUITES', defaultValue: 'all');
  static const imageDir =
      String.fromEnvironment('TS_IMAGE_DIR', defaultValue: 'test_assets/product_images');
  static const sampleDir =
      String.fromEnvironment('TS_SAMPLE_DIR', defaultValue: 'docs/sample_data');
  static const crawlDepth = int.fromEnvironment('TS_CRAWL_DEPTH', defaultValue: 1);

  static bool suiteEnabled(String name) =>
      suites == 'all' || suites.split(',').map((s) => s.trim()).contains(name);
}

enum CaseStatus { passed, failed, warning, skipped }

class CaseResult {
  CaseResult({
    required this.id,
    required this.module,
    required this.title,
    this.kind = 'functional',
  });

  final String id;
  final String module;
  final String title;

  /// functional | field | button | ui | backend
  final String kind;
  CaseStatus status = CaseStatus.passed;
  final List<String> steps = [];
  final List<String> failures = [];
  final List<String> warnings = [];
  String? skipReason;
  String? screenshot;
  int durationMs = 0;

  Map<String, dynamic> toJson() => {
    'id': id,
    'module': module,
    'title': title,
    'kind': kind,
    'status': status.name,
    'steps': steps,
    'failures': failures,
    'warnings': warnings,
    'skipReason': skipReason,
    'screenshot': screenshot,
    'durationMs': durationMs,
  };
}

/// Collects every test outcome and writes them to disk after each case, so a
/// report exists even if the app crashes half way through the run.
class Recorder {
  Recorder._();
  static final Recorder instance = Recorder._();

  final GlobalKey rootKey = GlobalKey(debugLabel: 'ts_test_root');
  final List<CaseResult> results = [];
  final Map<String, dynamic> meta = {};
  CaseResult? _current;
  late Directory outDir;
  late Directory shotDir;
  int _shotCounter = 0;
  final DateTime startedAt = DateTime.now();
  FlutterExceptionHandler? _originalOnError;

  void init() {
    outDir = Directory(RunSettings.reportDir)..createSync(recursive: true);
    shotDir = Directory('${outDir.path}${Platform.pathSeparator}screenshots')
      ..createSync(recursive: true);
    meta['startedAt'] = startedAt.toIso8601String();
    meta['platform'] = Platform.operatingSystem;
    meta['smokeOnly'] = RunSettings.smokeOnly;
    _originalOnError = FlutterError.onError;
    FlutterError.onError = _onFrameworkError;
    _write();
  }

  void dispose() {
    FlutterError.onError = _originalOnError;
    meta['finishedAt'] = DateTime.now().toIso8601String();
    _write();
  }

  CaseResult? get current => _current;

  void step(String message) {
    _current?.steps.add(message);
    debugPrint('    · $message');
  }

  void warn(String message) {
    final c = _current;
    if (c == null) return;
    _addDeduped(c.warnings, message);
  }

  void fail(String message) {
    final c = _current;
    if (c == null) return;
    _addDeduped(c.failures, message);
  }

  /// Identical messages (a broken widget repeats its error on every frame) are
  /// stored once with a repeat counter.
  void _addDeduped(List<String> list, String message) {
    final i = list.indexWhere((m) => m == message || m.startsWith('$message (x'));
    if (i < 0) {
      list.add(message);
      return;
    }
    final m = RegExp(r' \(x(\d+)\)$').firstMatch(list[i]);
    final n = m == null ? 1 : int.parse(m.group(1)!);
    list[i] = '$message (x${n + 1})';
  }

  void _onFrameworkError(FlutterErrorDetails details) {
    final text = details.exceptionAsString();
    final textLines = text.split('\n').where((l) => l.trim().isNotEmpty).toList();
    var firstLine = textLines.isEmpty ? text : textLines.first;
    // Generic headlines ("Incorrect use of ParentDataWidget.") say nothing without the next lines.
    if (textLines.length > 1 &&
        (firstLine.contains('ParentDataWidget') ||
            firstLine.contains('deactivated widget') ||
            firstLine.length < 45)) {
      firstLine = textLines.take(3).map((l) => l.trim()).join(' ');
    }
    final isOverflow = text.contains('overflowed');
    final isImageOrFont = text.contains('Failed to load font') ||
        text.contains('google_fonts') ||
        text.contains('HTTP request failed') ||
        text.contains('Failed host lookup');

    // Where in the app did it happen? Creation locations of the widgets named in
    // the error, else the first application frames of the stack trace.
    String where = '';
    try {
      final full = details.toString().replaceAll(r'\', '/');
      final locs = RegExp(r'lib/[\w/\.\-]+\.dart:\d+(?::\d+)?')
          .allMatches(full)
          .map((m) => m.group(0)!)
          .toSet()
          .take(3)
          .toList();
      if (locs.isNotEmpty) {
        where = locs.join(', ');
      } else {
        final frames = (details.stack?.toString() ?? '')
            .split('\n')
            .where((l) => l.contains('package:threadstock/'))
            .map((l) => l.replaceAll(RegExp(r'^#\d+\s+'), '').trim())
            .take(2)
            .toList();
        where = frames.join(' <- ');
      }
    } catch (_) {}
    final message = where.isEmpty ? firstLine : '$firstLine  [at $where]';

    if (isOverflow) {
      warn('UI overflow: $message');
    } else if (isImageOrFont) {
      warn('Resource load problem: $firstLine');
    } else {
      fail('Unhandled framework exception: $message');
    }
    debugPrint('    ! framework error: $message');
  }

  Future<void> runCase(
    String module,
    String id,
    String title,
    Future<void> Function() body, {
    String kind = 'functional',
    WidgetTester? tester,
  }) async {
    final result = CaseResult(id: id, module: module, title: title, kind: kind);
    final parent = _current;
    _current = result;
    results.add(result);
    debugPrint('▶ [$module] $id — $title');
    final sw = Stopwatch()..start();
    try {
      await body();
    } on TestFailure catch (e) {
      result.failures.add((e.message ?? e.toString()).trim());
    } catch (e, st) {
      result.failures.add('${e.runtimeType}: $e');
      debugPrint('$st');
    }
    sw.stop();
    result.durationMs = sw.elapsedMilliseconds;
    if (result.failures.isNotEmpty) {
      result.status = CaseStatus.failed;
    } else if (result.warnings.isNotEmpty) {
      result.status = CaseStatus.warning;
    } else {
      result.status = CaseStatus.passed;
    }
    if (tester != null && result.status != CaseStatus.passed) {
      result.screenshot = await screenshot(tester, id);
    }
    debugPrint('  ${_icon(result.status)} ${result.status.name}'
        '${result.failures.isNotEmpty ? ' — ${result.failures.first}' : ''}');
    _current = parent;
    _write();
  }

  void skip(String module, String id, String title, String reason,
      {String kind = 'functional'}) {
    final r = CaseResult(id: id, module: module, title: title, kind: kind)
      ..status = CaseStatus.skipped
      ..skipReason = reason;
    results.add(r);
    debugPrint('⏭ [$module] $id — $title ($reason)');
    _write();
  }

  String _icon(CaseStatus s) => switch (s) {
    CaseStatus.passed => '✅',
    CaseStatus.failed => '❌',
    CaseStatus.warning => '⚠️',
    CaseStatus.skipped => '⏭',
  };

  /// Captures the whole app window (needs the root RepaintBoundary).
  Future<String?> screenshot(WidgetTester tester, String label) async {
    try {
      final ctx = rootKey.currentContext;
      if (ctx == null) return null;
      final boundary = ctx.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final safe = label.replaceAll(RegExp(r'[^A-Za-z0-9_\-]'), '_');
      final name = '${(++_shotCounter).toString().padLeft(4, '0')}_$safe.png';
      final file = File('${shotDir.path}${Platform.pathSeparator}$name');
      final bytes = await tester.runAsync<List<int>?>(() async {
        final ui.Image image = await boundary.toImage(pixelRatio: 1.0);
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        return data?.buffer.asUint8List();
      });
      if (bytes == null) return null;
      file.writeAsBytesSync(bytes);
      return 'screenshots/$name';
    } catch (e) {
      debugPrint('screenshot failed: $e');
      return null;
    }
  }

  void _write() {
    try {
      final file = File('${outDir.path}${Platform.pathSeparator}results.json');
      file.writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'meta': meta,
          'results': results.map((r) => r.toJson()).toList(),
        }),
      );
    } catch (e) {
      debugPrint('could not write results.json: $e');
    }
  }
}
