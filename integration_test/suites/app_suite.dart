import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/shell/app_shell.dart';

import '../harness/explorer.dart';
import '../harness/helpers.dart';
import '../harness/recorder.dart';
import 'session.dart';

const _m = 'App screens';

/// Sidebar entries of the main shell, in the order they appear.
const navPages = [
  'Overview',
  'Inventory',
  'Sales',
  'Customers',
  'Purchasing',
  'Transfers',
  'Suppliers',
  'Insights',
  'AI Studio',
  'Automations',
  'Catalog Manager',
  'Collections',
  'Brands',
  'Attributes',
  'Team',
  'Settings',
];

/// Taps a sidebar entry (the left-most InkWell that carries this label).
Future<void> openNav(WidgetTester t, String label) async {
  final candidates = find.widgetWithText(InkWell, label).evaluate().toList();
  if (candidates.isEmpty) failTest('Sidebar entry "$label" not found');
  candidates.sort((a, b) {
    final ra = (a.renderObject as RenderBox).localToGlobal(Offset.zero).dx;
    final rb = (b.renderObject as RenderBox).localToGlobal(Offset.zero).dx;
    return ra.compareTo(rb);
  });
  // The sidebar list scrolls: bring the entry into view first, otherwise the tap can land on
  // the fixed footer (Team / Settings) instead.
  try {
    await Scrollable.ensureVisible(candidates.first, duration: Duration.zero, alignment: 0.5);
  } catch (_) {}
  await pumpFor(t, 250);
  final box = candidates.first.renderObject as RenderBox;
  await t.tapAt(box.localToGlobal(box.size.center(Offset.zero)));
  await pumpFor(t, 1200);
}

Future<void> runAppSuite(TestSession s) async {
  final t = s.t;
  final rec = s.rec;

  if (!s.canUseBackend || !s.onboardingDone) {
    final why = RunSettings.smokeOnly
        ? 'Smoke mode: no signed-in session'
        : 'Blocked: sign-up / onboarding did not finish';
    rec.skip(_m, 'APP-00', 'Open and crawl every main screen', why);
    return;
  }

  final ex = Explorer(t, module: _m)..onBroken = () => restartApp(t);

  await rec.runCase(_m, 'APP-01', 'Main shell shows every sidebar entry', () async {
    await expectVisible(t, find.byType(AppShell), 'main shell');
    for (final label in navPages) {
      if (find.widgetWithText(InkWell, label).evaluate().isEmpty) {
        rec.fail('Sidebar entry "$label" is missing');
      }
    }
  }, tester: t);

  // Work out which controls are persistent chrome (sidebar / top bar) so they
  // are tested once instead of on every screen.
  await openNav(t, 'Overview');
  final overviewControls = controlNames(t);
  await openNav(t, 'Sales');
  final salesControls = controlNames(t);
  ex.chrome.addAll(overviewControls.intersection(salesControls));
  rec.meta['chromeControls'] = ex.chrome.length;
  await openNav(t, 'Overview');

  for (final page in navPages) {
    await rec.runCase(_m, 'NAV-$page', 'Sidebar → "$page" opens without errors', () async {
      await openNav(t, page);
      await pumpFor(t, 1200);
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error on "$page": $e');
      }
      for (final e in softErrorsOnScreen(t)) {
        rec.warn('Error text on "$page": $e');
      }
      final spinners = find.byType(CircularProgressIndicator).evaluate().length;
      if (spinners > 0) {
        await pumpFor(t, 4000);
        if (find.byType(CircularProgressIndicator).evaluate().isNotEmpty) {
          rec.warn('Still showing a loading spinner 5s after opening "$page"');
        }
      }
    }, tester: t);

    if (rec.results.last.status == CaseStatus.failed) {
      await restartApp(t);
      await openNav(t, page);
    }

    // Chrome is tested together with the Overview page.
    await ex.explore(
      screen: page,
      restore: () => openNav(t, page),
      includeChrome: page == 'Overview',
    );
    await dismissOverlays(t);
  }
  await openNav(t, 'Overview');
}
