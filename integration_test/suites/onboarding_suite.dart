import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';

import '../harness/explorer.dart';
import '../harness/helpers.dart';
import '../harness/recorder.dart';
import 'session.dart';

const _m = 'Sign-up & onboarding';

Finder _stepFinder() => find.byWidgetPredicate((w) {
  final k = w.key;
  return k is ValueKey<String> && k.value.startsWith('step_');
});

String? _currentStep(WidgetTester t) {
  final f = _stepFinder().evaluate();
  if (f.isEmpty) return null;
  return (f.first.widget.key as ValueKey<String>).value;
}

bool _inShell(WidgetTester t) => find.byType(AppShell).evaluate().isNotEmpty;

const _ctaLabels = [
  'Set Up My Business',
  'Continue Setup',
  'Continue to Locations',
  'Save & Continue',
  'Continue to Inventory',
  'Skip & Go to Dashboard',
  'Open ThreadStock',
  'Skip for now',
  'Continue',
  'Next',
  'Finish',
  'Done',
];

/// The "Select ..." hint text of a closed dropdown (describe() would return the
/// first menu item, because closed dropdowns keep all their items in the tree).
String _dropdownHint(Element e) {
  String? found;
  void visit(Element el) {
    final w = el.widget;
    if (found == null && w is Text) {
      final d = w.data ?? '';
      if (d.toLowerCase().startsWith('select')) found = d;
    }
    el.visitChildren(visit);
  }

  visit(e);
  return found ?? describe(e);
}

/// Fills every empty text field and unselected dropdown on the current step.
Future<void> _fillStep(WidgetTester t, Recorder rec) async {
  final filled = <String>{};
  for (var i = 0; i < 25; i++) {
    final next = collectFields(t).where((f) {
      return !f.editable.readOnly &&
          f.editable.controller.text.trim().isEmpty &&
          !filled.contains(f.label);
    }).toList();
    if (next.isEmpty) break;
    final f = next.first;
    filled.add(f.label);
    final value = sampleValueFor(f);
    final finder = find.byElementPredicate((e) => identical(e, f.element));
    if (finder.evaluate().isEmpty) continue;
    await t.ensureVisible(finder);
    await setFieldText(t, finder, value);
    rec.step('Filled "${f.label}" with "$value"');
  }
  // Dropdowns without a value: open and pick the first entry.
  final tried = <Element>[];
  for (var guard = 0; guard < 10; guard++) {
    final empty = find
        .byWidgetPredicate((w) => w is DropdownButton && (w as dynamic).value == null && (w as dynamic).onChanged != null)
        .evaluate()
        .where((e) => !tried.any((x) => identical(x, e)))
        .toList();
    if (empty.isEmpty) break;
    final e = empty.first;
    tried.add(e);
    try {
      await Scrollable.ensureVisible(e, duration: Duration.zero, alignment: 0.4);
    } catch (_) {}
    await pumpFor(t, 150);
    final box = e.renderObject as RenderBox;
    await t.tapAt(box.localToGlobal(box.size.center(Offset.zero)));
    await pumpFor(t, 700);

    // Country / currency: prefer India / INR so the tax (GST) rules are exercised.
    final hint = _dropdownHint(e).toLowerCase();
    final preferred = hint.contains('country')
        ? 'India (IN)'
        : hint.contains('currency')
            ? 'INR'
            : null;
    if (preferred != null && dropdownItemFinder().evaluate().isNotEmpty) {
      try {
        final target = find.textContaining(preferred);
        final scrollable = find
            .ancestor(of: dropdownItemFinder().first, matching: find.byType(Scrollable))
            .first;
        await t.scrollUntilVisible(target, 120, scrollable: scrollable, maxScrolls: 120);
        await pumpFor(t, 200);
        await t.tap(target.first, warnIfMissed: false);
        await pumpFor(t, 600);
        rec.step('Selected "$preferred"');
      } catch (err) {
        rec.step('Could not scroll to "$preferred" (${err.runtimeType}); taking the first option instead');
      }
    }

    // Pick the first menu entry that can actually be tapped.
    final tappable = dropdownItemFinder().hitTestable();
    if (tappable.evaluate().isNotEmpty) {
      final label = describe(tappable.evaluate().first);
      await t.tap(tappable.first, warnIfMissed: false);
      await pumpFor(t, 600);
      rec.step('Selected dropdown option "$label"');
    } else if (dropdownItemFinder().evaluate().isNotEmpty) {
      await t.tap(dropdownItemFinder().first, warnIfMissed: false);
      await pumpFor(t, 600);
      rec.step('Selected the first dropdown option (not hit-testable)');
    } else {
      rec.step('The dropdown menu did not open');
    }
    // Still empty? use the keyboard (open, arrow down, enter).
    final stillEmpty = e.mounted && (e.widget as dynamic).value == null;
    if (stillEmpty) {
      rec.step('Mouse selection did not stick; trying the keyboard');
      await dismissOverlays(t);
      await t.tapAt(box.localToGlobal(box.size.center(Offset.zero)));
      await pumpFor(t, 500);
      await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await pumpFor(t, 200);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await pumpFor(t, 500);
      if (e.mounted && (e.widget as dynamic).value == null) {
        rec.warn('Could not pick a value in the dropdown "${_dropdownHint(e)}"');
      }
    }
    await dismissOverlays(t);
  }
}

Future<bool> _tapCta(WidgetTester t, Recorder rec) async {
  for (final label in _ctaLabels) {
    // find.byType only matches the exact class, so look for the label inside
    // any ButtonStyleButton (Elevated / Outlined / Text / Filled) instead.
    final f = find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    );
    if (f.evaluate().isNotEmpty) {
      final btn = f.evaluate().first.widget as ButtonStyleButton;
      if (!btn.enabled) continue;
      await t.ensureVisible(f.first);
      await pumpFor(t, 100);
      await t.tap(f.first, warnIfMissed: false);
      rec.step('Pressed "$label"');
      return true;
    }
  }
  return false;
}

Future<void> runSignupAndOnboarding(TestSession s) async {
  final t = s.t;
  final rec = s.rec;

  if (!s.canUseBackend) {
    rec.skip(_m, 'SIGNUP-10', 'Create a fresh account through the sign-up form',
        'Smoke mode: no backend calls');
    rec.skip(_m, 'ONB-00', 'Complete onboarding steps 1-6', 'Smoke mode: no backend calls');
    return;
  }

  await rec.runCase(_m, 'SIGNUP-10', 'Create a fresh account through the sign-up form', () async {
    await goToRoute(t, AppRoutes.signup);
    await enterKey(t, 'signup_business_name_input', 'QA Retail ${s.username.split('_')[1]}');
    await enterKey(t, 'signup_email_input', s.email);
    await enterKey(t, 'signup_password_input', s.password);
    await enterKey(t, 'signup_confirm_password_input', s.password);
    await tapKey(t, 'signup_submit_button');
    rec.step('Submitted sign-up for ${s.email}');

    final outcome = await waitForAny(t, [
      _stepFinder(),
      find.byKey(const Key('check_email_login_button')),
      find.byType(AppShell),
    ], timeoutSec: 45);

    if (outcome == 1) {
      failTest('Supabase requires e-mail confirmation, so the test account cannot sign in. '
          'In the TEST project: Authentication → Providers → Email → turn OFF "Confirm email".');
    }
    if (outcome == -1 && screenHasText(t, 'signups are disabled')) {
      failTest('The Supabase test project has the Email provider switched OFF ("Email signups are disabled"). '
          'Turn it on: Authentication > Sign In / Providers > Email, and keep "Confirm email" OFF.');
    }
    if (outcome == -1) {
      final tech = technicalErrorsOnScreen(t);
      final soft = visibleTexts(t).where((x) => RegExp(r'already|error|failed|limit|invalid|disabled|not allowed|too many|rate|confirm', caseSensitive: false).hasMatch(x));
      failTest('Sign-up did not go anywhere within 45s. '
          '${[...tech, ...soft].take(3).join(' | ')}');
    }
    s.accountCreated = true;
    s.signedIn = AuthService.instance.isAuthenticated;
    check(s.signedIn, 'Account was created but the app is not signed in');
  }, tester: t);

  if (!s.accountCreated) {
    for (final id in ['ONB-00']) {
      rec.skip(_m, id, 'Onboarding walkthrough', 'Blocked: account could not be created');
    }
    return;
  }

  // ---------------------------------------------------------- onboarding loop
  final visitedSteps = <String>[];
  var stuck = false;
  for (var i = 0; i < 30 && !stuck; i++) {
    if (_inShell(t)) break;
    // Between two screens (or while the app opens the dashboard) neither a step nor the
    // shell is on screen for a moment. Wait for one of them instead of failing.
    if (_currentStep(t) == null) {
      await waitForAny(t, [_stepFinder(), find.byType(AppShell)], timeoutSec: 45);
      if (_inShell(t)) break;
    }
    final step = _currentStep(t) ?? 'unknown';
    final n = visitedSteps.where((e) => e == step).length;
    visitedSteps.add(step);
    await rec.runCase(_m, 'ONB-${(i + 1).toString().padLeft(2, '0')}',
        'Onboarding screen "$step" can be completed (attempt ${n + 1})', () async {
      await pumpFor(t, 600);
      // Exercise every field on this step first (without pressing buttons).
      if (n == 0 && step != 'unknown') {
        await Explorer(t, module: _m)
            .explore(screen: 'Onboarding/$step', testButtons: false);
      }
      await _fillStep(t, rec);
      // Option cards that a step needs before it will continue.
      if (step == 'step_1_business') {
        final one = find.widgetWithText(InkWell, '1');
        if (one.evaluate().isNotEmpty) {
          await t.tap(one.first, warnIfMissed: false);
          await pumpFor(t, 200);
          rec.step('Chose "1" active location');
        }
      }
      if (step == 'step_3_commerce' &&
          (n == 0 || screenHasText(t, 'Select at least one sales channel'))) {
        final card = find.textContaining('In-Store Retail');
        if (card.evaluate().isNotEmpty) {
          await t.tap(card.first, warnIfMissed: false);
          await pumpFor(t, 300);
          rec.step('Selected the "In-Store Retail" sales channel');
        }
      }
      final pressed = await _tapCta(t, rec);
      if (!pressed) failTest('No forward button ("${_ctaLabels.take(6).join('", "')}"...) is enabled on this screen');
      final before = step;
      final end = DateTime.now().add(const Duration(seconds: 40));
      while (DateTime.now().isBefore(end)) {
        await pumpFor(t, 500);
        if (_inShell(t) || (_currentStep(t) ?? 'unknown') != before) break;
      }
      for (final e in technicalErrorsOnScreen(t)) {
        rec.fail('Raw technical error: $e');
      }
      if (!_inShell(t) && (_currentStep(t) ?? 'unknown') == before) {
        final msgs = visibleTexts(t)
            .where((x) => RegExp(r'^(Enter|Select|Please|Choose)|required|must|invalid|error|failed',
                    caseSensitive: false)
                .hasMatch(x))
            .toSet()
            .take(6)
            .join(' | ');
        stuck = true;
        failTest('Pressing the forward button did not leave "$before" within 40s. '
            'Messages on screen: ${msgs.isEmpty ? '(none)' : msgs}');
      }
    }, tester: t);
  }

  await rec.runCase(_m, 'ONB-DONE', 'Onboarding ends on the main dashboard', () async {
    await waitFor(t, find.byType(AppShell), timeoutSec: 20);
    check(_inShell(t), 'The app never reached the main dashboard (last screen: ${_currentStep(t)})');
    s.onboardingDone = true;
    s.businessId = CurrentBusinessService.instance.currentBusinessId;
    rec.step('Business id: ${s.businessId}');
    check(s.businessId != null && s.businessId!.isNotEmpty, 'No current business after onboarding');
  }, tester: t);
}
