import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';
import '../harness/ui_actions.dart';
import 'app_suite.dart';
import 'session.dart';

const _m = 'UI layout (overflow)';

/// Logical window sizes: (name, width, height, supported). The app supports a compact minimum
/// window of 800x600 logical client viewport (DesktopWindowService / win32_window.cpp).
const _sizes = <(String, double, double, bool)>[
  ('800x600', 800, 600, true),
  ('1024x768', 1024, 768, true),
  ('1100x720', 1100, 720, true),
  ('1280x720', 1280, 720, true),
  ('1366x768', 1366, 768, true),
  ('1440x900', 1440, 900, true),
  ('1600x900', 1600, 900, true),
  ('1920x1080', 1920, 1080, true),
];

/// Screens opened from a page by pressing a button: (page, button label, name).
const _dialogs = <(String, String, String)>[
  ('Collections', '+ Add Collection', 'Add Collection dialog'),
  ('Attributes', '+ Add Attribute', 'Add Attribute dialog'),
  ('Brands', '+ Add Brand', 'Add Brand dialog'),
  ('Catalog Manager', '+ Add Category', 'Add Category dialog'),
  ('Suppliers', 'Add Supplier', 'Add Supplier dialog'),
  ('Transfers', 'Create Transfer', 'New Transfer form'),
  ('Purchasing', 'Create PO', 'Create Purchase Order form'),
  ('Inventory', 'Add Product', 'Add Product form'),
  ('Inventory', 'Import', 'Import wizard'),
];

Future<bool> _setSize(WidgetTester t, double w, double h) async {
  bool applied() {
    final scaffolds = find.byType(Scaffold).evaluate();
    if (scaffolds.isEmpty) return false;
    final size = MediaQuery.sizeOf(scaffolds.first);
    return (size.width - w).abs() < 3 && (size.height - h).abs() < 3;
  }

  try {
    t.view.devicePixelRatio = 1.0;
    t.view.physicalSize = Size(w, h);
    await pumpFor(t, 400);
    if (applied()) return true;
  } catch (_) {}
  try {
    await t.binding.setSurfaceSize(Size(w, h));
    await pumpFor(t, 400);
    if (applied()) return true;
  } catch (_) {}
  return false;
}

Future<void> _resetSize(WidgetTester t) async {
  try {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  } catch (_) {}
  try {
    await t.binding.setSurfaceSize(null);
  } catch (_) {}
  await pumpFor(t, 300);
}

/// Turns every "UI overflow" note recorded in the current case into a failure.
void _overflowIsFailure(Recorder rec) {
  final c = rec.current;
  if (c == null) return;
  for (final w in List<String>.of(c.warnings)) {
    if (w.startsWith('UI overflow')) rec.fail(w);
  }
}

Future<void> runLayoutSuite(TestSession s) async {
  final t = s.t;
  final rec = s.rec;
  if (!s.canUseBackend || !s.onboardingDone) {
    rec.skip(_m, 'LAY-00', 'Overflow checks at several window sizes',
        RunSettings.smokeOnly ? 'Smoke mode: no signed-in session' : 'Blocked: onboarding did not finish');
    return;
  }

  try {
    for (final size in _sizes) {
      final name = size.$1;
      final supported = size.$4;
      final okSize = await _setSize(t, size.$2, size.$3);
      if (!okSize) {
        rec.skip(_m, 'LAY-$name', 'All screens at $name',
            'The test window cannot be resized to $name on this machine (the app kept its real size)');
        continue;
      }
      await restartApp(t);
      await pumpFor(t, 800);

      for (final page in navPages) {
        await rec.runCase(_m, 'LAY-$name-$page', '$page at $name has no overflowing widgets', () async {
          await openNav(t, page);
          await pumpFor(t, 1800);
          if (supported) _overflowIsFailure(rec);
          for (final e in technicalErrorsOnScreen(t)) {
            rec.fail('Raw technical error: $e');
          }
        }, kind: 'ui', tester: t);
        if (rec.results.last.status == CaseStatus.failed) {
          await restartApp(t);
          await pumpFor(t, 500);
        }
      }

      // Dialogs and forms are the usual place for overflow on small windows.
      if (name == '1100x720' || name == '1366x768' || name == '1440x900') {
        for (final d in _dialogs) {
          await rec.runCase(_m, 'LAY-$name-${d.$3}', '${d.$3} at $name has no overflowing widgets', () async {
            await openNav(t, d.$1);
            await pumpFor(t, 1500);
            if (!await tapLabel(t, d.$2)) {
              rec.warn('The "${d.$2}" control was not found on ${d.$1} at $name');
              return;
            }
            await pumpFor(t, 1500);
            if (supported) _overflowIsFailure(rec);
            await dismissOverlays(t);
          }, kind: 'ui', tester: t);
          if (rec.results.last.status == CaseStatus.failed) {
            await restartApp(t);
            await pumpFor(t, 500);
          }
        }
      }
    }

    // Large text (accessibility setting) on a laptop-size window.
    final okSize = await _setSize(t, 1100, 720);
    if (okSize) {
      t.platformDispatcher.textScaleFactorTestValue = 1.4;
      await restartApp(t);
      for (final page in navPages) {
        await rec.runCase(_m, 'LAY-text140-$page', '$page with 140% text size has no overflowing widgets', () async {
          await openNav(t, page);
          await pumpFor(t, 1800);
          _overflowIsFailure(rec);
        }, kind: 'ui', tester: t);
        if (rec.results.last.status == CaseStatus.failed) {
          await restartApp(t);
          await pumpFor(t, 500);
        }
      }
      t.platformDispatcher.clearTextScaleFactorTestValue();
    } else {
      rec.skip(_m, 'LAY-text140', 'All screens with 140% text', 'The window cannot be resized here');
    }
  } finally {
    try {
      t.platformDispatcher.clearTextScaleFactorTestValue();
    } catch (_) {}
    await _resetSize(t);
    await restartApp(t);
  }
}
