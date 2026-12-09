import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/router/app_router.dart';

import '../harness/explorer.dart';
import '../harness/helpers.dart';
import '../harness/ui_actions.dart';
import 'session.dart';

const _m = 'Auth screens';

EditableText _editableOf(WidgetTester t, String key) {
  final f = find.descendant(of: find.byKey(Key(key)), matching: find.byType(EditableText));
  if (f.evaluate().isEmpty) failTest('Field "$key" not found');
  return t.widget<EditableText>(f.first);
}

Future<void> _submitLogin(WidgetTester t) => tapKey(t, 'login_submit_button');

Future<void> runAuthSuite(TestSession s) async {
  final t = s.t;
  final rec = s.rec;

  // ------------------------------------------------------------------ LOGIN
  await rec.runCase(_m, 'LOGIN-01', 'Login screen shows all expected controls', () async {
    await goToRoute(t, AppRoutes.login);
    for (final key in [
      'login_email_input',
      'login_password_input',
      'login_submit_button',
      'tab_password',
      'tab_otp',
      'login_forgot_password_link',
    ]) {
      await expectVisible(t, find.byKey(Key(key)), key, timeoutSec: 5);
    }
    await expectVisible(t, find.text('Sign In'), '"Sign In" button label', timeoutSec: 3);
  }, tester: t);

  await rec.runCase(_m, 'LOGIN-02', 'Empty login form shows both validation messages', () async {
    await goToRoute(t, AppRoutes.login);
    await _submitLogin(t);
    await expectVisible(t, find.text('Enter your email address.'), 'email required message');
    await expectVisible(t, find.text('Enter your password.'), 'password required message');
  }, tester: t);

  await rec.runCase(_m, 'LOGIN-03', 'Login rejects malformed email addresses', () async {
    await goToRoute(t, AppRoutes.login);
    for (final bad in ['abc', 'abc@', 'abc@x', '@x.com']) {
      await enterKey(t, 'login_email_input', bad);
      await enterKey(t, 'login_password_input', 'whatever1');
      await _submitLogin(t);
      final shown = find.text('Enter a valid email address.').evaluate().isNotEmpty;
      if (!shown) rec.fail('"$bad" was accepted as an email address');
    }
  }, tester: t);

  await rec.runCase(_m, 'LOGIN-04', 'Valid email with empty password asks for a password', () async {
    await goToRoute(t, AppRoutes.login);
    await enterKey(t, 'login_email_input', 'someone@example.com');
    await _submitLogin(t);
    await expectVisible(t, find.text('Enter your password.'), 'password required message');
    await expectNotVisible(t, find.text('Enter a valid email address.'), 'email error for a valid email');
  }, tester: t);

  await rec.runCase(_m, 'LOGIN-05', 'Password field is masked and the eye button reveals it', () async {
    await goToRoute(t, AppRoutes.login);
    await enterKey(t, 'login_password_input', 'Secret123');
    check(_editableOf(t, 'login_password_input').obscureText, 'Password is not masked by default');
    final eye = find.descendant(
        of: find.byKey(const Key('login_password_input')), matching: find.byType(IconButton));
    if (eye.evaluate().isEmpty) {
      failTest('No show/hide password button inside the password field');
    }
    await t.tap(eye.first);
    await pumpFor(t, 300);
    check(!_editableOf(t, 'login_password_input').obscureText,
        'Eye button did not reveal the password');
    await t.tap(eye.first);
    await pumpFor(t, 300);
    check(_editableOf(t, 'login_password_input').obscureText,
        'Eye button did not hide the password again');
  }, tester: t);

  await rec.runCase(_m, 'LOGIN-06', 'Mobile OTP tab: controls, validation and switching back',
      () async {
    await goToRoute(t, AppRoutes.login);
    await tapKey(t, 'tab_otp');
    for (final key in ['login_phone_input', 'login_send_otp_button', 'login_isd_picker']) {
      await expectVisible(t, find.byKey(Key(key)), key, timeoutSec: 5);
    }
    await tapKey(t, 'login_send_otp_button');
    await expectVisible(t, find.text('Enter your mobile number.'), 'mobile required message');
    await enterKey(t, 'login_phone_input', '123');
    await tapKey(t, 'login_send_otp_button');
    await expectVisible(t, find.text('Enter a valid mobile number.'), 'mobile length message');
    await tapKey(t, 'tab_password');
    await expectVisible(t, find.byKey(const Key('login_email_input')), 'password tab returns');
  }, tester: t);

  await rec.runCase(_m, 'LOGIN-07', 'Country / dial-code picker opens, searches and selects', () async {
    await goToRoute(t, AppRoutes.login);
    await tapKey(t, 'tab_otp');
    await tapKey(t, 'login_isd_picker');
    await expectVisible(t, find.byKey(const Key('country_search_input')), 'country search box');
    await t.enterText(find.byKey(const Key('country_search_input')), 'india');
    await pumpFor(t, 400);
    check(find.textContaining('India').evaluate().isNotEmpty, 'Searching "india" found nothing');
    await t.enterText(find.byKey(const Key('country_search_input')), 'zzzzqq');
    await pumpFor(t, 400);
    await t.enterText(find.byKey(const Key('country_search_input')), 'india');
    await pumpFor(t, 400);
    await tapFinder(t, find.textContaining('India').first, 'India row');
    await expectNotVisible(t, find.byKey(const Key('country_search_input')), 'picker still open');
    await tapKey(t, 'tab_password');
  }, tester: t);

  // --------------------------------------------------------- FORGOT PASSWORD
  await rec.runCase(_m, 'FORGOT-01', 'Forgot-password page: open, validate, go back', () async {
    await goToRoute(t, AppRoutes.login);
    await tapKey(t, 'login_forgot_password_link');
    await expectVisible(t, find.byKey(const Key('forgot_password_email_input')), 'reset email field');
    await tapKey(t, 'forgot_password_submit_button');
    await expectVisible(t, find.text('Enter your email address.'), 'email required message');
    await enterKey(t, 'forgot_password_email_input', 'nope');
    await tapKey(t, 'forgot_password_submit_button');
    await expectVisible(t, find.text('Enter a valid email address.'), 'invalid email message');
    await tapKey(t, 'forgot_password_back_link');
    await expectVisible(t, find.byKey(const Key('login_email_input')), 'back on login');
  }, tester: t);

  await rec.runCase(_m, 'LOGIN-08', 'Bottom "forgot password" link and "sign up" link navigate', () async {
    await goToRoute(t, AppRoutes.login);
    final bottom = find.byKey(const Key('login_forgot_password_bottom'));
    if (bottom.evaluate().isNotEmpty) {
      await tapFinder(t, bottom, 'bottom forgot password');
      await expectVisible(t, find.byKey(const Key('forgot_password_email_input')), 'forgot page');
      await goToRoute(t, AppRoutes.login);
    } else {
      rec.warn('Bottom "forgot password" link is not on the OTP-less password tab');
    }
    await mustTap(t, 'Create Account');
    await expectVisible(t, find.byKey(const Key('signup_submit_button')), 'sign-up form (Create Account tab)');
  }, tester: t);

  // ------------------------------------------------------------------ SIGNUP
  await rec.runCase(_m, 'SIGNUP-01', 'Sign-up page shows every field and the submit button', () async {
    await goToRoute(t, AppRoutes.signup);
    for (final key in [
      'signup_business_name_input',
      'signup_email_input',
      'signup_password_input',
      'signup_confirm_password_input',
      'signup_submit_button',
      'signup_login_link',
    ]) {
      await expectVisible(t, find.byKey(Key(key)), key, timeoutSec: 5);
    }
  }, tester: t);

  await rec.runCase(_m, 'SIGNUP-02', 'Empty sign-up form shows every required message', () async {
    await goToRoute(t, AppRoutes.signup);
    await tapKey(t, 'signup_submit_button');
    for (final msg in [
      'Enter your business name.',
      'Enter your email address.',
      'Enter a password.',
    ]) {
      await expectVisible(t, find.text(msg), msg, timeoutSec: 3);
    }
  }, tester: t);

  await rec.runCase(_m, 'SIGNUP-03', 'Business name is required and blank-only names are rejected', () async {
    await goToRoute(t, AppRoutes.signup);
    await enterKey(t, 'signup_business_name_input', 'QA Retail Co');
    final typed = _editableOf(t, 'signup_business_name_input').controller.text;
    check(typed == 'QA Retail Co', 'Business name field did not accept typing (holds "$typed")');
    await tapKey(t, 'signup_submit_button');
    await expectNotVisible(t, find.text('Enter your business name.'), 'business name error for a valid name');
    await goToRoute(t, AppRoutes.signup);
    await enterKey(t, 'signup_business_name_input', '   ');
    await tapKey(t, 'signup_submit_button');
    await expectVisible(t, find.text('Enter your business name.'), 'blank business name message');
  }, tester: t);

  await rec.runCase(_m, 'SIGNUP-04', 'Email validation on the sign-up form', () async {
    await goToRoute(t, AppRoutes.signup);
    for (final bad in ['plain', 'a@b', '@c.com']) {
      await enterKey(t, 'signup_email_input', bad);
      await tapKey(t, 'signup_submit_button');
      if (find.text('Enter a valid email address.').evaluate().isEmpty) {
        rec.fail('"$bad" was accepted as an email address');
      }
    }
  }, tester: t);

  await rec.runCase(_m, 'SIGNUP-06', 'Password rules, confirmation and show/hide button', () async {
    await goToRoute(t, AppRoutes.signup);
    await enterKey(t, 'signup_password_input', 'short');
    await tapKey(t, 'signup_submit_button');
    await expectVisible(t, find.text('Password must be at least 8 characters.'), 'length message');
    await enterKey(t, 'signup_password_input', 'LongEnough1');
    await enterKey(t, 'signup_confirm_password_input', 'Different1');
    await tapKey(t, 'signup_submit_button');
    await expectVisible(t, find.text('Passwords do not match.'), 'mismatch message');
    check(_editableOf(t, 'signup_password_input').obscureText, 'Password is not masked');
    final eye = find.descendant(
        of: find.byKey(const Key('signup_password_input')), matching: find.byType(IconButton));
    if (eye.evaluate().isEmpty) {
      rec.fail('No show/hide button on the sign-up password field');
    } else {
      await t.tap(eye.first);
      await pumpFor(t, 300);
      check(!_editableOf(t, 'signup_password_input').obscureText, 'Eye button does not reveal password');
    }
  }, tester: t);

  await rec.runCase(_m, 'SIGNUP-07', '"Log in" link on sign-up returns to login', () async {
    await goToRoute(t, AppRoutes.signup);
    await tapKey(t, 'signup_login_link');
    await expectVisible(t, find.byKey(const Key('login_email_input')), 'login page');
  }, tester: t);

  // ------------------------------------------- generic crawl of every control
  final ex = Explorer(t, module: _m);
  Future<void> crawl(String name, String route) async {
    await goToRoute(t, route);
    await ex.explore(screen: name, restore: () => goToRoute(t, route));
  }

  await crawl('Login', AppRoutes.login);
  await crawl('Sign-up', AppRoutes.signup);
  await crawl('Forgot password', AppRoutes.forgotPassword);

  // Backend-dependent
  if (s.canUseBackend) {
    await rec.runCase(_m, 'LOGIN-09', 'Wrong credentials show a readable error and keep you on login',
        () async {
      await goToRoute(t, AppRoutes.login);
      await enterKey(t, 'login_email_input', 'no.such.user.${DateTime.now().millisecondsSinceEpoch}@example.com');
      await enterKey(t, 'login_password_input', 'WrongPass123');
      await _submitLogin(t);
      await pumpFor(t, 2500);
      await expectVisible(t, find.byKey(const Key('login_email_input')), 'still on login');
      final tech = technicalErrorsOnScreen(t);
      for (final e in tech) {
        rec.fail('Raw technical error shown to the user: $e');
      }
      final texts = visibleTexts(t);
      if (texts.any((x) => RegExp(r'logins? (are|is) disabled', caseSensitive: false).hasMatch(x))) {
        failTest('The Supabase test project has the Email provider switched OFF ("Email logins are disabled"). '
            'Turn it on: Authentication > Sign In / Providers > Email.');
      }
      final visible = texts.any((x) => RegExp(r'invalid|incorrect|wrong|not found|credentials',
              caseSensitive: false)
          .hasMatch(x));
      check(visible, 'No error message appeared for wrong credentials');
    }, tester: t);
  } else {
    rec.skip(_m, 'LOGIN-09', 'Wrong credentials show a readable error', 'Smoke mode: no backend calls');
  }
}
