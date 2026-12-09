import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/main.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';

/// State shared by all suites during one run.
class TestSession {
  TestSession(this.t) {
    final rnd = Random();
    final stamp = DateTime.now().millisecondsSinceEpoch;
    email = 'tsauto.$stamp@${RunSettings.emailDomain}';
    username = 'tsauto_${stamp}_${rnd.nextInt(999)}';
    password = 'TsAuto#${rnd.nextInt(90000) + 10000}x';
    fullName = 'QA Automation';
  }

  final WidgetTester t;
  late final String email;
  late final String username;
  late final String password;
  late final String fullName;

  bool supabaseReady = false;
  bool accountCreated = false;
  bool onboardingDone = false;
  bool signedIn = false;
  String? businessId;

  /// Logins of the employees created by the scenario suite (email, password, role, user id).
  final List<({String email, String password, String role, String userId})> employeeLogins = [];

  Recorder get rec => Recorder.instance;

  bool get canUseBackend => supabaseReady && !RunSettings.smokeOnly;
}

/// Starts the real app the same way main() does, but inside the test.
Future<bool> bootApp(TestSession s) async {
  final t = s.t;
  final rec = s.rec;
  var ok = true;

  await rec.runCase('Startup', 'BOOT-01', 'Config file is found and Supabase initialises',
      () async {
    try {
      await AppEnvironment.initializeSupabase();
      s.supabaseReady = true;
      rec.step('Supabase client created for ${AppEnvironment.supabaseUrl}');
    } catch (e) {
      ok = false;
      failTest('App could not start: $e. Check config/supabase.local.json '
          '(the runner writes it from test_settings.json).');
    }
  });
  if (!ok) return false;

  var route = AppRoutes.login;
  await rec.runCase('Startup', 'BOOT-02', 'App bootstrap decides the first screen', () async {
    if (Supabase.instance.client.auth.currentSession != null ||
        AuthService.instance.isAuthenticated) {
      rec.step('A previous session was still stored; signing it out for a clean start');
      await AuthService.instance.signOut();
      await Supabase.instance.client.auth.signOut();
    }
    check(Supabase.instance.client.auth.currentSession == null,
        'Could not start from a signed-out state');
    final result = await AppBootstrapService.bootstrap();
    route = result.initialRoute;
    rec.step('Bootstrap route: $route');
    check(route == AppRoutes.login,
        'A signed-out app should start on the login screen but started on "$route"');
  });

  await rec.runCase('Startup', 'BOOT-03', 'App window renders the login screen', () async {
    await t.pumpWidget(
      RepaintBoundary(
        key: rec.rootKey,
        child: ThreadStockApp(initialRoute: AppRoutes.login),
      ),
    );
    await pumpFor(t, 1500);
    await expectVisible(t, find.byKey(const Key('login_email_input')), 'login email field',
        timeoutSec: 20);
  }, tester: t);
  return true;
}

/// Sends the app to a public route (login/signup/...) from anywhere.
Future<void> goToRoute(WidgetTester t, String route) async {
  final navFinder = find.byType(Navigator);
  if (navFinder.evaluate().isEmpty) failTest('No Navigator on screen');
  final nav = t.state<NavigatorState>(navFinder.first);
  unawaited(nav.pushNamedAndRemoveUntil(route, (_) => false));
  await pumpFor(t, 900);
}

Future<void> goToLogin(WidgetTester t) async {
  if (AuthService.instance.isAuthenticated) {
    await AuthService.instance.signOut();
  }
  await goToRoute(t, AppRoutes.login);
}


/// Throws away the whole widget tree and starts the app view again (the user
/// stays signed in). Used to recover after a framework error leaves Flutter's
/// render / semantics tree in a broken state, so one bug does not hide the rest.
Future<void> restartApp(WidgetTester t) async {
  await t.pumpWidget(const SizedBox());
  await pumpFor(t, 300);
  await t.pumpWidget(
    RepaintBoundary(
      key: Recorder.instance.rootKey,
      child: ThreadStockApp(initialRoute: AppRoutes.overview),
    ),
  );
  await pumpFor(t, 1800);
}
