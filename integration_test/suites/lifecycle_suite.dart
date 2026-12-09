import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:threadstock/core/auth/auth_service.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';
import '../harness/ui_actions.dart';
import 'actors.dart';
import 'session.dart';

const _m = 'Account lifecycle';

/// Sign out -> sign in again for every user, then removal and account deletion.
Future<void> runLifecycleSuite(TestSession s) async {
  final t = s.t;
  final rec = s.rec;
  if (!s.canUseBackend || !s.onboardingDone || s.businessId == null) {
    rec.skip(_m, 'LIFE-00', 'Sign-out / sign-in / delete-account lifecycle',
        RunSettings.smokeOnly ? 'Smoke mode: no signed-in session' : 'Blocked: onboarding did not finish');
    return;
  }
  final owner = Supabase.instance.client;
  final biz = s.businessId!;
  final ownerId = owner.auth.currentUser?.id;

  // ---- every employee: sign out, sign in again, still has the right access
  if (s.employeeLogins.isEmpty) {
    rec.skip(_m, 'LIFE-01', 'Each employee signs out and signs in again', 'The scenario suite created no employees');
  }
  for (final e in s.employeeLogins) {
    await rec.runCase(_m, 'LIFE-01-${e.email.split('@').first}',
        '${e.role} (${e.email.split('@').first}) signs out, signs in again, and still has access', () async {
      final c = newClient();
      await c.auth.signInWithPassword(email: e.email, password: e.password);
      check(c.auth.currentUser?.id == e.userId, 'Signed in as a different user');
      await c.auth.signOut();
      check(c.auth.currentSession == null, 'Session still present after sign-out');
      final denied = await dbErr(() => c.from('team_members').select('id').eq('business_id', biz).limit(1));
      final rows = denied == null ? await c.from('team_members').select('id').eq('business_id', biz).limit(1) : [];
      check(rows.isEmpty, 'Signed-out client could still read team data');
      final back = await c.auth.signInWithPassword(email: e.email, password: e.password);
      check(back.session != null, 'Second sign-in gave no session');
      final bad = await dbErr(() => c.auth.signInWithPassword(email: e.email, password: 'Wrong#Pass1'));
      check(bad != null, 'Sign-in with a wrong password was accepted');
      // Re-sign-in must restore the same access (removed members are expected to lose it).
      final member = await owner.from('team_members').select('status, role_id').eq('business_id', biz).eq('user_id', e.userId);
      final status = (member as List).isEmpty ? 'removed' : '${member.first['status']}';
      var role = e.role; // the role can change during the scenario (SCN-17), so read the current one
      if (member.isNotEmpty && member.first['role_id'] != null) {
        final r = await owner.from('roles').select('name').eq('id', member.first['role_id']);
        if ((r as List).isNotEmpty) role = '${r.first['name']}';
      }
      final r = await c.rpc('has_business_permission', params: {'p_business_id': biz, 'p_permission_code': 'sales.create'});
      rec.step('Membership status: $status; current role: $role; sales.create = $r');
      if (status == 'active' && role != 'Inventory Staff') {
        check(r == true, 'Active $role lost permissions after signing in again');
      } else if (status == 'active') {
        check(r != true, 'Active Inventory Staff gained sales permission after signing in again');
      } else if (status == 'removed' || status == 'inactive' || status == 'revoked') {
        check(r != true, '$status employee still has permissions after signing in again');
      }
      await c.auth.signOut();
    });
  }

  // ---- the owner through the real UI: sign out, wrong password, sign in again
  await rec.runCase(_m, 'LIFE-02', 'Owner signs out from the user menu and lands on the login screen', () async {
    await restartApp(t);
    final menu = find.byTooltip('User menu');
    if (menu.evaluate().isEmpty) failTest('No "User menu" button in the sidebar');
    await t.ensureVisible(menu.first);
    await t.tap(menu.first, warnIfMissed: false);
    await pumpFor(t, 800);
    await mustTap(t, 'Sign Out');
    check(await waitFor(t, find.byKey(const Key('login_email_input'))), 'No login screen after sign-out');
    check(!AuthService.instance.isAuthenticated, 'App still reports a signed-in user after sign-out');
    check(owner.auth.currentSession == null, 'Supabase session survived the sign-out');
  }, tester: t);

  await rec.runCase(_m, 'LIFE-03', 'Owner signs in with a wrong password: readable error, no session', () async {
    await enterKey(t, 'login_email_input', s.email);
    await enterKey(t, 'login_password_input', 'Wrong#Pass9');
    await tapKey(t, 'login_submit_button');
    await pumpFor(t, 2500);
    check(owner.auth.currentSession == null, 'A wrong password produced a session');
    for (final e in technicalErrorsOnScreen(t)) {
      rec.fail('Raw technical error shown: $e');
    }
    check(
      visibleTexts(t).any((x) => RegExp(r'invalid|incorrect|wrong|credentials', caseSensitive: false).hasMatch(x)),
      'No readable error for a wrong password',
    );
  }, tester: t);

  await rec.runCase(_m, 'LIFE-04', 'Owner signs in again with the right password and reaches the dashboard', () async {
    await enterKey(t, 'login_email_input', s.email);
    await enterKey(t, 'login_password_input', s.password);
    await tapKey(t, 'login_submit_button');
    check(await waitForAny(t, [find.text('Overview'), find.text('Inventory')], timeoutSec: 45) >= 0,
        'Dashboard did not appear after signing in');
    check(owner.auth.currentUser?.id == ownerId, 'Signed in as a different user than before');
    for (final e in technicalErrorsOnScreen(t)) {
      rec.fail('Raw technical error shown: $e');
    }
  }, tester: t);

  // ---- the owner cannot delete the account while other members are still active
  await rec.runCase(_m, 'LIFE-04B', 'Deleting the owner account is refused while the business has other active members', () async {
    final err = await rpcErr(owner, 'delete_my_account', {});
    if (err != null && (err.contains('Could not find the function') || err.contains('schema cache'))) {
      failTest('delete_my_account does not exist');
    }
    check(err != null, 'The owner account was deleted while other members were still active');
    rec.step('Refused with: $err');
    check(owner.auth.currentSession != null, 'The owner was signed out by a refused deletion');
  });

  // ---- admin removes every employee; each can still sign in but sees nothing
  await rec.runCase(_m, 'LIFE-05', 'Owner removes all employees; they can sign in but have no business access', () async {
    final all = await owner.from('team_members').select('user_id').eq('business_id', biz);
    final ids = {for (final m in all as List) '${m['user_id']}'}..remove(ownerId);
    for (final id in ids) {
      await owner.from('team_members').delete().eq('business_id', biz).eq('user_id', id);
      await owner.from('memberships').update({'status': 'revoked'}).eq('business_id', biz).eq('user_id', id);
    }
    var leaks = 0;
    for (final e in s.employeeLogins) {
      final c = newClient();
      await c.auth.signInWithPassword(email: e.email, password: e.password);
      final rows = await c.from('inventory_balances').select('id').eq('business_id', biz).limit(1);
      if ((rows as List).isNotEmpty) leaks++;
      await c.auth.signOut();
    }
    check(leaks == 0, '$leaks removed employees can still read the business inventory');
    final left = await owner.from('team_members').select('user_id').eq('business_id', biz);
    check((left as List).length <= 1, 'Members still present after removal: ${left.length}');
  });

  // ---- delete account at the end
  await rec.runCase(_m, 'LIFE-06', 'The owner can delete their own account', () async {
    var found = '';
    for (final fn in ['delete_my_account', 'delete_account', 'delete_user_account']) {
      final err = await rpcErr(owner, fn, {});
      if (err == null) {
        found = fn;
        break;
      }
      final missing = err.toLowerCase().contains('could not find') || err.toLowerCase().contains('not found');
      if (!missing) {
        found = fn;
        failTest('$fn exists but failed: $err');
      }
    }
    if (found.isEmpty) {
      failTest('There is no way to delete an account: no delete-account function in the database and no such '
          'button on the Profile / Settings screens. Users cannot remove their account or data.');
    }
    final after = await dbErr(() => owner.auth.signInWithPassword(email: s.email, password: s.password));
    check(after != null, 'The account still signs in after deletion');
  });
}
