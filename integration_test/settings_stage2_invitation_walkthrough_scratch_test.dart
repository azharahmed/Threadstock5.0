import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/auth/presentation/pages/accept_invitation_page.dart';
import 'package:threadstock/features/settings/data/team_roles_repository.dart';
import 'package:threadstock/features/settings/presentation/widgets/team_access_view.dart';

/// Pure-Dart RFC 6234 SHA-256 (used strictly in-memory for clipboard token hash verification).
String sha256Hex(String input) {
  final bytes = utf8.encode(input);
  const k = <int>[
    0x428a2f98,
    0x71374491,
    0xb5c0fbcf,
    0xe9b5dba5,
    0x3956c25b,
    0x59f111f1,
    0x923f82a4,
    0xab1c5ed5,
    0xd807aa98,
    0x12835b01,
    0x243185be,
    0x550c7dc3,
    0x72be5d74,
    0x80deb1fe,
    0x9bdc06a7,
    0xc19bf174,
    0xe49b69c1,
    0xefbe4786,
    0x0fc19dc6,
    0x240ca1cc,
    0x2de92c6f,
    0x4a7484aa,
    0x5cb0a9dc,
    0x76f988da,
    0x983e5152,
    0xa831c66d,
    0xb00327c8,
    0xbf597fc7,
    0xc6e00bf3,
    0xd5a79147,
    0x06ca6351,
    0x14292967,
    0x27b70a85,
    0x2e1b2138,
    0x4d2c6dfc,
    0x53380d13,
    0x650a7354,
    0x766a0abb,
    0x81c2c92e,
    0x92722c85,
    0xa2bfe8a1,
    0xa81a664b,
    0xc24b8b70,
    0xc76c51a3,
    0xd192e819,
    0xd6990624,
    0xf40e3585,
    0x106aa070,
    0x19a4c116,
    0x1e376c08,
    0x2748774c,
    0x34b0bcb5,
    0x391c0cb3,
    0x4ed8aa4a,
    0x5b9cca4f,
    0x682e6ff3,
    0x748f82ee,
    0x78a5636f,
    0x84c87814,
    0x8cc70208,
    0x90befffa,
    0xa4506ceb,
    0xbef9a3f7,
    0xc67178f2,
  ];
  var h0 = 0x6a09e667, h1 = 0xbb67ae85, h2 = 0x3c6ef372, h3 = 0xa54ff53a;
  var h4 = 0x510e527f, h5 = 0x9b05688c, h6 = 0x1f83d9ab, h7 = 0x5be0cd19;

  int rotr(int x, int n) =>
      ((x & 0xffffffff) >>> n) | ((x << (32 - n)) & 0xffffffff);

  final bitLen = bytes.length * 8;
  final padLen = ((bytes.length + 9 + 63) ~/ 64) * 64;
  final padded = Uint8List(padLen);
  padded.setAll(0, bytes);
  padded[bytes.length] = 0x80;
  final bd = ByteData.sublistView(padded);
  bd.setUint64(padLen - 8, bitLen, Endian.big);

  final w = Uint32List(64);
  for (var offset = 0; offset < padLen; offset += 64) {
    for (var i = 0; i < 16; i++) {
      w[i] = bd.getUint32(offset + i * 4, Endian.big);
    }
    for (var i = 16; i < 64; i++) {
      final s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >>> 3);
      final s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >>> 10);
      w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xffffffff;
    }
    var a = h0, b = h1, c = h2, d = h3, e = h4, f = h5, g = h6, h = h7;
    for (var i = 0; i < 64; i++) {
      final s1 = rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25);
      final ch = (e & f) ^ ((~e & 0xffffffff) & g);
      final t1 = (h + s1 + ch + k[i] + w[i]) & 0xffffffff;
      final s0 = rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22);
      final maj = (a & b) ^ (a & c) ^ (b & c);
      final t2 = (s0 + maj) & 0xffffffff;
      h = g;
      g = f;
      f = e;
      e = (d + t1) & 0xffffffff;
      d = c;
      c = b;
      b = a;
      a = (t1 + t2) & 0xffffffff;
    }
    h0 = (h0 + a) & 0xffffffff;
    h1 = (h1 + b) & 0xffffffff;
    h2 = (h2 + c) & 0xffffffff;
    h3 = (h3 + d) & 0xffffffff;
    h4 = (h4 + e) & 0xffffffff;
    h5 = (h5 + f) & 0xffffffff;
    h6 = (h6 + g) & 0xffffffff;
    h7 = (h7 + h) & 0xffffffff;
  }
  final out = [h0, h1, h2, h3, h4, h5, h6, h7];
  return out.map((v) => v.toRadixString(16).padLeft(8, '0')).join();
}

Future<String> readClipboardSafe() async {
  for (var attempt = 0; attempt < 5; attempt++) {
    try {
      final d = await Clipboard.getData(Clipboard.kTextPlain);
      return d?.text ?? '';
    } on PlatformException {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
  final d = await Clipboard.getData(Clipboard.kTextPlain);
  return d?.text ?? '';
}

Future<void> clearClipboardSafe() async {
  for (var attempt = 0; attempt < 5; attempt++) {
    try {
      await Clipboard.setData(const ClipboardData(text: ''));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      return;
    } on PlatformException {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
  await Clipboard.setData(const ClipboardData(text: ''));
  await Future<void>.delayed(const Duration(milliseconds: 150));
}

Future<Map<String, dynamic>> queryDbJsonAsync(
  String containerId,
  String sql,
) async {
  final proc = await Process.start('docker', [
    '--context',
    'desktop-linux',
    'exec',
    '-i',
    containerId,
    'psql',
    '-U',
    'postgres',
    '-d',
    'postgres',
    '-v',
    'ON_ERROR_STOP=1',
    '-X',
    '-t',
    '-A',
  ]);
  proc.stdin.write(sql);
  await proc.stdin.close();
  final stdoutText = await proc.stdout.transform(utf8.decoder).join();
  final stderrText = await proc.stderr.transform(utf8.decoder).join();
  final code = await proc.exitCode;
  if (code != 0) {
    throw StateError('psql query failed (exit $code): $stderrText');
  }
  final line = stdoutText
      .split(RegExp(r'\r?\n'))
      .map((s) => s.trim())
      .lastWhere((s) => s.startsWith('{'), orElse: () => '');
  if (line.isEmpty) {
    throw StateError('No JSON line returned by psql: $stdoutText');
  }
  return Map<String, dynamic>.from(jsonDecode(line) as Map);
}

void writeSanitizedJson(String path, Map<String, dynamic> data) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  file.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(data)}\n',
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('M11 Stage 2 — Isolated Local-QA Windows Invitation Walkthrough', (
    tester,
  ) async {
    expect(
      sha256Hex('abc'),
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
    );

    final env = Platform.environment;
    final walkDir = env['TS_WALK_DIR']!;
    final containerId = env['TS_CONTAINER_ID']!;
    final bizId = env['TS_BIZ_ID']!;
    final locId = env['TS_LOC_ID']!;
    final ownerEmail = env['TS_OWNER_EMAIL']!;
    final ownerPw = env['TS_OWNER_PW']!;
    final recipientEmail = env['TS_RECIPIENT_EMAIL']!;
    final recipientPw = env['TS_RECIPIENT_PW']!;
    final ownerUserId = env['TS_OWNER_ID']!;
    final recipientUserId = env['TS_RECIPIENT_ID']!;
    final cancelAEmail = env['TS_CANCEL_A_EMAIL']!;
    final cancelBEmail = env['TS_CANCEL_B_EMAIL']!;
    final cancelAId = env['TS_CANCEL_A_ID']!;
    final cancelBId = env['TS_CANCEL_B_ID']!;

    final rootKey = GlobalKey();
    final screenshotDir = Directory('$walkDir/screenshots');
    screenshotDir.createSync(recursive: true);

    Future<void> captureScreen(String filename) async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      await tester.pump();
      final boundary =
          rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      expect(
        boundary,
        isNotNull,
        reason: 'RenderRepaintBoundary required for $filename',
      );
      final image = await boundary!.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      expect(byteData, isNotNull);
      final file = File('${screenshotDir.path}/$filename');
      file.writeAsBytesSync(byteData!.buffer.asUint8List());
      debugPrint(
        '[SCREENSHOT] Saved $filename (${byteData.lengthInBytes} bytes)',
      );
    }

    Future<void> pumpUntilFound(
      Finder finder, {
      Duration timeout = const Duration(seconds: 20),
    }) async {
      final deadline = DateTime.now().add(timeout);
      while (DateTime.now().isBefore(deadline)) {
        await tester.pump(const Duration(milliseconds: 200));
        if (finder.evaluate().isNotEmpty) return;
      }
      throw TestFailure('Timed out waiting for finder: $finder');
    }

    tester.view.physicalSize = const Size(1500, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    // INIT: Verify loopback local-QA Supabase client
    await AppEnvironment.initializeSupabase();
    expect(AppEnvironment.supabaseUrl, 'http://127.0.0.1:55321');
    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
    debugPrint('[INIT] Connected to loopback ${AppEnvironment.supabaseUrl}');

    Future<void> signInOwnerAndHydrate() async {
      final res = await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: ownerPw,
      );
      expect(res.user?.id, ownerUserId);
      await CurrentBusinessService.instance.resolveCurrentBusinessId(
        forceRefresh: true,
      );
      CurrentBusinessService.instance.setCurrentBusinessId(bizId);
      await AuthorizationService.instance.refreshAuthorization(
        businessId: bizId,
      );
      expect(AuthorizationService.instance.can('team.manage'), isTrue);
    }

    // STEP 2 & 3A: Session 1 (Owner) — Create Location-Assigned Invitation,
    //              Copy Link & Verify Clipboard Hash, Check Resend Disabled,
    //              Attempt Duplicate Creation
    await signInOwnerAndHydrate();

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          key: rootKey,
          child: const Scaffold(body: TeamAccessView(key: ValueKey('s1_dir'))),
        ),
      ),
    );
    await pumpUntilFound(find.text(cancelAEmail));
    await pumpUntilFound(find.text(cancelBEmail));
    await tester.pumpAndSettle();
    await captureScreen('01_owner_session1_directory.png');

    await tester.tap(find.text('Invite Member').first);
    await tester.pumpAndSettle();

    final emailField = find.byWidgetPredicate(
      (w) =>
          w is TextField &&
          w.decoration?.hintText == 'colleague@threadstock.ai',
    );
    await tester.ensureVisible(emailField);
    await tester.enterText(emailField, recipientEmail);
    await tester.pumpAndSettle();

    final roleDropdown = find.byType(DropdownButtonFormField<String>).at(1);
    await tester.ensureVisible(roleDropdown);
    await tester.tap(roleDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cashier').last);
    await tester.pumpAndSettle();

    final locDropdown = find.byType(DropdownButtonFormField<String?>);
    await tester.ensureVisible(locDropdown);
    await tester.tap(locDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text('QA Cedar Flagship').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Send Invite'));
    await pumpUntilFound(find.text('Invitation created'));
    await tester.pumpAndSettle();
    await captureScreen('02_invitation_created_dialog.png');

    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Copy Invite Link'),
      ),
    );
    await pumpUntilFound(find.text('Invite link copied'));
    await tester.pumpAndSettle();

    final clipText = await readClipboardSafe();
    const prefix = 'https://app.threadstock.com/invite/accept?token=';
    expect(clipText.startsWith(prefix), isTrue);
    final rawToken = clipText.substring(prefix.length).trim();
    expect(RegExp(r'^[a-f0-9]{64}$').hasMatch(rawToken), isTrue);
    final clipboardTokenSha256 = sha256Hex(rawToken);

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await tester.tap(find.text(recipientEmail).first);
    await tester.pumpAndSettle();
    final resendBtnS1 = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Resend unavailable'),
    );
    expect(resendBtnS1.onPressed, isNull);
    final copyBtnS1 = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Copy Invite Link'),
    );
    expect(copyBtnS1.onPressed, isNotNull);

    // Duplicate attempt via UI
    await tester.tap(find.text('Invite Member').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(emailField);
    await tester.enterText(emailField, recipientEmail);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send Invite'));
    await pumpUntilFound(find.textContaining('already pending'));
    await tester.pumpAndSettle();
    expect(find.text('Invitation created'), findsNothing);
    await captureScreen('03_duplicate_rejected.png');

    await tester.tap(find.text('Cancel').first);
    await tester.pumpAndSettle();

    final afterCreate = await queryDbJsonAsync(containerId, """
SELECT json_build_object(
  'total_fixture_invitations', (SELECT count(*) FROM public.business_invitations WHERE business_id = '$bizId'),
  'recipient_invitations_count', (SELECT count(*) FROM public.business_invitations WHERE business_id = '$bizId' AND lower(email) = '$recipientEmail'),
  'recipient_invitation', (
    SELECT row_to_json(t) FROM (
      SELECT bi.id, bi.business_id, bi.email, bi.role_id, r.name AS role_name,
             bi.location_id, bi.location_was_assigned, bi.status, bi.invited_by,
             bi.expires_at, (bi.expires_at > now()) AS unexpired,
             bi.token_hash, bi.accepted_at, bi.accepted_by
      FROM public.business_invitations bi
      JOIN public.roles r ON r.id = bi.role_id
      WHERE bi.business_id = '$bizId' AND lower(bi.email) = '$recipientEmail'
      LIMIT 1
    ) t
  ),
  'recipient_memberships_count', (SELECT count(*) FROM public.memberships WHERE business_id = '$bizId' AND user_id = '$recipientUserId'),
  'recipient_team_members_count', (SELECT count(*) FROM public.team_members WHERE business_id = '$bizId' AND user_id = '$recipientUserId')
)::text;
""");
    expect(afterCreate['total_fixture_invitations'], 3);
    expect(afterCreate['recipient_invitations_count'], 1);
    expect(afterCreate['recipient_memberships_count'], 0);
    expect(afterCreate['recipient_team_members_count'], 0);
    final recInv = Map<String, dynamic>.from(
      afterCreate['recipient_invitation'] as Map,
    );
    expect(recInv['business_id'], bizId);
    expect(recInv['email'], recipientEmail);
    expect(recInv['role_name'], 'Cashier');
    expect(recInv['location_id'], locId);
    expect(recInv['location_was_assigned'], isTrue);
    expect(recInv['status'], 'pending');
    expect(recInv['invited_by'], ownerUserId);
    expect(recInv['unexpired'], isTrue);
    expect(recInv['token_hash'], clipboardTokenSha256);
    final createdInvitationId = recInv['id'] as String;
    final cashierRoleId = recInv['role_id'] as String;

    final sanitizedAfterCreate = Map<String, dynamic>.from(afterCreate);
    final sanitizedRecInv = Map<String, dynamic>.from(recInv)
      ..remove('token_hash')
      ..['clipboard_token_hash_matches_db'] = true;
    sanitizedAfterCreate['recipient_invitation'] = sanitizedRecInv;
    sanitizedAfterCreate['duplicate_attempt_rejected_in_ui'] = true;
    sanitizedAfterCreate['resend_disabled_in_ui'] = true;
    writeSanitizedJson(
      '$walkDir/logs/04_step2_3_after_create_and_dup.json',
      sanitizedAfterCreate,
    );
    debugPrint(
      '[STEP 2/3A] Creation, clipboard hash match, and duplicate guard PASSED',
    );

    // STEP 3B: Session 2 (Fresh Owner Sign-In) — Copy Disabled on Listed Row
    await AuthService.instance.signOut();
    CurrentBusinessService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();

    await signInOwnerAndHydrate();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: RepaintBoundary(
          key: rootKey,
          child: const Scaffold(
            body: TeamAccessView(key: ValueKey('s2_fresh_dir')),
          ),
        ),
      ),
    );
    await pumpUntilFound(find.text(recipientEmail));
    await tester.pumpAndSettle();

    await tester.tap(find.text(recipientEmail).first);
    await tester.pumpAndSettle();

    final copyBtnS2 = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Copy Invite Link'),
    );
    final resendBtnS2 = tester.widget<OutlinedButton>(
      find.widgetWithText(OutlinedButton, 'Resend unavailable'),
    );
    expect(copyBtnS2.onPressed, isNull);
    expect(resendBtnS2.onPressed, isNull);
    await captureScreen('04_owner_session2_copy_disabled.png');
    debugPrint('[STEP 3B] Fresh owner session Copy disabled PASSED');

    // STEP 4A: Acceptance Page — Wrong Recipient (Owner) Rejection
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        onGenerateRoute: (settings) {
          if (settings.name == AppRoutes.overview) {
            return MaterialPageRoute(
              settings: settings,
              builder: (_) => const Scaffold(
                body: Center(child: Text('WORKSPACE_OVERVIEW_REACHED')),
              ),
            );
          }
          return MaterialPageRoute(
            builder: (_) => const Scaffold(body: SizedBox.shrink()),
          );
        },
        home: RepaintBoundary(
          key: rootKey,
          child: AcceptInvitationPage(
            key: const ValueKey('accept_wrong_owner'),
            initialToken: rawToken,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invite_accept_button')));
    await pumpUntilFound(find.textContaining('does not match'));
    await tester.pumpAndSettle();

    final tokenFieldWrong = find.byType(TextField).first;
    await tester.enterText(tokenFieldWrong, '[TOKEN_REDACTED_AFTER_SUBMIT]');
    await tester.pumpAndSettle();
    await captureScreen('05_wrong_recipient_rejected.png');

    final afterWrongAccept = await queryDbJsonAsync(containerId, """
SELECT json_build_object(
  'invitation_status', (SELECT status FROM public.business_invitations WHERE id = '$createdInvitationId'),
  'accepted_at_is_null', (SELECT accepted_at IS NULL FROM public.business_invitations WHERE id = '$createdInvitationId'),
  'accepted_by_is_null', (SELECT accepted_by IS NULL FROM public.business_invitations WHERE id = '$createdInvitationId'),
  'recipient_memberships_count', (SELECT count(*) FROM public.memberships WHERE business_id = '$bizId' AND user_id = '$recipientUserId'),
  'recipient_team_members_count', (SELECT count(*) FROM public.team_members WHERE business_id = '$bizId' AND user_id = '$recipientUserId')
)::text;
""");
    expect(afterWrongAccept['invitation_status'], 'pending');
    expect(afterWrongAccept['accepted_at_is_null'], isTrue);
    expect(afterWrongAccept['accepted_by_is_null'], isTrue);
    expect(afterWrongAccept['recipient_memberships_count'], 0);
    expect(afterWrongAccept['recipient_team_members_count'], 0);
    writeSanitizedJson(
      '$walkDir/logs/05_step4a_after_wrong_recipient.json',
      afterWrongAccept,
    );
    debugPrint('[STEP 4A] Wrong-recipient acceptance rejection PASSED');

    // STEP 4B-PROBE: Check AppRouter.onGenerateRoute behavior for authenticated invitee
    await AuthService.instance.signOut();
    CurrentBusinessService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();

    final recAuth = await AuthService.instance.signInWithPassword(
      email: recipientEmail,
      password: recipientPw,
    );
    expect(recAuth.user?.id, recipientUserId);

    final probedRoute = AppRouter.onGenerateRoute(
      const RouteSettings(name: AppRoutes.acceptInvite),
    );
    String probedWidgetType = 'unknown';
    if (probedRoute is MaterialPageRoute) {
      final ctx = rootKey.currentContext!;
      if (ctx.mounted) {
        probedWidgetType = probedRoute.builder(ctx).runtimeType.toString();
      }
    }
    final routerBlocksAuthedAccept = probedWidgetType != 'AcceptInvitationPage';
    writeSanitizedJson(
      '$walkDir/logs/06a_step4b_router_accept_invite_finding.json',
      {
        'route_name': AppRoutes.acceptInvite,
        'is_authenticated': AuthService.instance.isAuthenticated,
        'resolved_widget_type': probedWidgetType,
        'router_blocks_authenticated_accept_invite': routerBlocksAuthedAccept,
        'note': routerBlocksAuthedAccept
            ? 'DEFECT: AppRouter.onGenerateRoute only handles AppRoutes.acceptInvite inside if (!isAuthed) (lines 158-166); authenticated invitees are routed to AppLoadingShell/onboarding instead of AcceptInvitationPage.'
            : 'AppRouter.onGenerateRoute renders AcceptInvitationPage for authenticated user.',
      },
    );
    debugPrint(
      '[STEP 4B-PROBE] AppRouter.onGenerateRoute(/invite/accept, authed=true) -> $probedWidgetType (defect=$routerBlocksAuthedAccept)',
    );

    // STEP 4B: Intended Recipient Acceptance via AcceptInvitationPage + Clipboard Clear + Navigation
    final navKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      RepaintBoundary(
        key: rootKey,
        child: MaterialApp(
          navigatorKey: navKey,
          debugShowCheckedModeBanner: false,
          onGenerateRoute: (settings) {
            if (settings.name == AppRoutes.acceptInvite) {
              final tok = settings.arguments is String
                  ? settings.arguments as String
                  : null;
              return MaterialPageRoute(
                settings: settings,
                builder: (_) => AcceptInvitationPage(initialToken: tok),
              );
            }
            if (settings.name == AppRoutes.overview) {
              return MaterialPageRoute(
                settings: settings,
                builder: (_) => Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('WORKSPACE_OVERVIEW_REACHED'),
                        Text(
                          'ACTIVE_BUSINESS=${CurrentBusinessService.instance.currentBusinessId}',
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }
            return MaterialPageRoute(
              builder: (_) => const Scaffold(body: SizedBox.shrink()),
            );
          },
          home: const Scaffold(body: Center(child: Text('AUTH_GATE'))),
        ),
      ),
    );
    await tester.pumpAndSettle();

    unawaited(navKey.currentState!.pushNamed(AppRoutes.acceptInvite, arguments: rawToken));
    await pumpUntilFound(find.byKey(const Key('invite_accept_button')));
    await tester.pumpAndSettle();

    await clearClipboardSafe();
    final clearedClipText = await readClipboardSafe();
    expect(clearedClipText.isEmpty, isTrue);

    await tester.tap(find.byKey(const Key('invite_accept_button')));
    await pumpUntilFound(
      find.text('WORKSPACE_OVERVIEW_REACHED'),
      timeout: const Duration(seconds: 25),
    );
    await tester.pumpAndSettle();
    expect(CurrentBusinessService.instance.currentBusinessId, bizId);
    await captureScreen('06_recipient_accepted_workspace.png');

    final afterAccept = await queryDbJsonAsync(containerId, """
SELECT json_build_object(
  'invitation', (
    SELECT row_to_json(t) FROM (
      SELECT id, status, accepted_at, accepted_by, role_id, location_id
      FROM public.business_invitations WHERE id = '$createdInvitationId'
    ) t
  ),
  'membership', (
    SELECT row_to_json(t) FROM (
      SELECT id, business_id, user_id, status, invited_by, updated_at
      FROM public.memberships WHERE business_id = '$bizId' AND user_id = '$recipientUserId'
    ) t
  ),
  'team_member', (
    SELECT row_to_json(t) FROM (
      SELECT id, business_id, user_id, role_id, location_id, status, invited_by, updated_at
      FROM public.team_members WHERE business_id = '$bizId' AND user_id = '$recipientUserId'
    ) t
  ),
  'membership_count', (SELECT count(*) FROM public.memberships WHERE business_id = '$bizId' AND user_id = '$recipientUserId'),
  'team_member_count', (SELECT count(*) FROM public.team_members WHERE business_id = '$bizId' AND user_id = '$recipientUserId'),
  'clipboard_cleared', true
)::text;
""");
    final invAfter = Map<String, dynamic>.from(
      afterAccept['invitation'] as Map,
    );
    final memAfter = Map<String, dynamic>.from(
      afterAccept['membership'] as Map,
    );
    final tmAfter = Map<String, dynamic>.from(
      afterAccept['team_member'] as Map,
    );
    expect(invAfter['status'], 'accepted');
    expect(invAfter['accepted_at'], isNotNull);
    expect(invAfter['accepted_by'], recipientUserId);
    expect(afterAccept['membership_count'], 1);
    expect(afterAccept['team_member_count'], 1);
    expect(memAfter['status'], 'active');
    expect(memAfter['invited_by'], ownerUserId);
    expect(tmAfter['status'], 'active');
    expect(tmAfter['role_id'], cashierRoleId);
    expect(tmAfter['location_id'], locId);
    writeSanitizedJson(
      '$walkDir/logs/06_step4b_after_recipient_accept.json',
      afterAccept,
    );
    debugPrint(
      '[STEP 4B] Intended recipient acceptance + workspace redirect PASSED',
    );

    // STEP 4C: Repeat Acceptance Rejection (Rows Unchanged)
    unawaited(navKey.currentState!.pushNamed(AppRoutes.acceptInvite, arguments: rawToken));
    await pumpUntilFound(find.byKey(const Key('invite_accept_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('invite_accept_button')));
    await pumpUntilFound(find.textContaining('already been accepted'));
    await tester.pumpAndSettle();

    final tokenFieldRepeat = find.byType(TextField).first;
    await tester.enterText(tokenFieldRepeat, '[TOKEN_REDACTED_AFTER_SUBMIT]');
    await tester.pumpAndSettle();
    await captureScreen('07_repeat_accept_rejected.png');

    final afterRepeat = await queryDbJsonAsync(containerId, """
SELECT json_build_object(
  'accepted_at', (SELECT accepted_at FROM public.business_invitations WHERE id = '$createdInvitationId'),
  'membership_updated_at', (SELECT updated_at FROM public.memberships WHERE business_id = '$bizId' AND user_id = '$recipientUserId'),
  'team_member_updated_at', (SELECT updated_at FROM public.team_members WHERE business_id = '$bizId' AND user_id = '$recipientUserId'),
  'membership_count', (SELECT count(*) FROM public.memberships WHERE business_id = '$bizId' AND user_id = '$recipientUserId'),
  'team_member_count', (SELECT count(*) FROM public.team_members WHERE business_id = '$bizId' AND user_id = '$recipientUserId')
)::text;
""");
    expect(afterRepeat['accepted_at'], invAfter['accepted_at']);
    expect(afterRepeat['membership_updated_at'], memAfter['updated_at']);
    expect(afterRepeat['team_member_updated_at'], tmAfter['updated_at']);
    expect(afterRepeat['membership_count'], 1);
    expect(afterRepeat['team_member_count'], 1);
    writeSanitizedJson(
      '$walkDir/logs/07_step4c_after_repeat_accept.json',
      afterRepeat,
    );
    debugPrint('[STEP 4C] Repeat acceptance rejection (rows unchanged) PASSED');

    await AuthService.instance.signOut();
    CurrentBusinessService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();

    // STEP 5: Two Isolated Owner Sessions — Stale Bulk Selection + Single Cancel
    await signInOwnerAndHydrate();

    final session2Client = SupabaseClient(
      AppEnvironment.supabaseUrl,
      AppEnvironment.supabasePublishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    final s2Auth = await session2Client.auth.signInWithPassword(
      email: ownerEmail,
      password: ownerPw,
    );
    expect(s2Auth.user?.id, ownerUserId);

    final activeTab = ValueNotifier<int>(0);
    await tester.pumpWidget(
      RepaintBoundary(
        key: rootKey,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder<int>(
            valueListenable: activeTab,
            builder: (_, idx, _) => IndexedStack(
              index: idx,
              textDirection: TextDirection.ltr,
              children: [
                MaterialApp(
                  debugShowCheckedModeBanner: false,
                  home: const Scaffold(
                    body: TeamAccessView(key: ValueKey('owner_session_1')),
                  ),
                ),
                MaterialApp(
                  debugShowCheckedModeBanner: false,
                  home: Scaffold(
                    body: TeamAccessView(
                      key: const ValueKey('owner_session_2'),
                      repository: TeamRolesRepository(client: session2Client),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    final s1Scope = find.byKey(const ValueKey('owner_session_1'));
    final s2Scope = find.byKey(const ValueKey('owner_session_2'));

    await pumpUntilFound(
      find.descendant(of: s1Scope, matching: find.text(cancelAEmail)),
    );
    await pumpUntilFound(
      find.descendant(of: s1Scope, matching: find.text(cancelBEmail)),
    );
    await tester.pumpAndSettle();

    Future<void> toggleRowCheckbox(Finder scope, String email) async {
      final emailFinder = find
          .descendant(of: scope, matching: find.text(email))
          .first;
      final rowFinder = find.ancestor(
        of: emailFinder,
        matching: find.byType(Row),
      );
      Finder? targetBox;
      for (var i = 0; i < rowFinder.evaluate().length; i++) {
        final candidate = find.descendant(
          of: rowFinder.at(i),
          matching: find.byIcon(Icons.check_box_outline_blank),
        );
        if (candidate.evaluate().length == 1) {
          targetBox = candidate;
          break;
        }
      }
      expect(targetBox, isNotNull, reason: 'Checkbox not found for $email');
      await tester.tap(targetBox!);
      await tester.pumpAndSettle();
    }

    await toggleRowCheckbox(s1Scope, cancelAEmail);
    await toggleRowCheckbox(s1Scope, cancelBEmail);

    await tester.tap(
      find.descendant(of: s1Scope, matching: find.text('Cancel Invitation')),
    );
    await pumpUntilFound(find.text('Cancel 2 pending invitations?'));
    await tester.pumpAndSettle();
    await captureScreen('08_session1_bulk_dialog_open.png');

    // Switch to Session 2 while Session 1's bulk dialog stays open
    activeTab.value = 1;
    await tester.pumpAndSettle();
    await pumpUntilFound(
      find.descendant(of: s2Scope, matching: find.text(cancelBEmail)),
    );

    await tester.tap(
      find.descendant(of: s2Scope, matching: find.text(cancelBEmail)).first,
    );
    await tester.pumpAndSettle();
    final cancelInviteBtnS2 = find.descendant(
      of: s2Scope,
      matching: find.text('Cancel Invite'),
    );
    await tester.ensureVisible(cancelInviteBtnS2);
    await tester.tap(cancelInviteBtnS2);
    await pumpUntilFound(find.text('Cancel invitation?'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(FilledButton, 'Cancel Invitation').last,
    );
    await pumpUntilFound(find.text('$cancelBEmail — Cancelled'));
    await tester.pumpAndSettle();
    await captureScreen('09_session2_single_cancel_b.png');

    final afterSingleCancel = await queryDbJsonAsync(containerId, """
SELECT json_build_object(
  'cancel_a', (SELECT row_to_json(t) FROM (SELECT id, email, status, updated_at FROM public.business_invitations WHERE id = '$cancelAId') t),
  'cancel_b', (SELECT row_to_json(t) FROM (SELECT id, email, status, updated_at FROM public.business_invitations WHERE id = '$cancelBId') t)
)::text;
""");
    final cbFirst = Map<String, dynamic>.from(
      afterSingleCancel['cancel_b'] as Map,
    );
    final caFirst = Map<String, dynamic>.from(
      afterSingleCancel['cancel_a'] as Map,
    );
    expect(cbFirst['status'], 'revoked');
    expect(caFirst['status'], 'pending');
    final cancelBUpdatedAtFirst = cbFirst['updated_at'] as String;
    writeSanitizedJson(
      '$walkDir/logs/08_step5a_after_session2_single_cancel_b.json',
      afterSingleCancel,
    );
    debugPrint('[STEP 5A] Session 2 single cancellation of cancel-b PASSED');

    // Switch back to Session 1 — bulk confirmation dialog is still open
    activeTab.value = 0;
    await tester.pumpAndSettle();
    expect(find.text('Cancel 2 pending invitations?'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Cancel Invitations'));
    await pumpUntilFound(find.text('Invitation cancellation results'));
    await tester.pumpAndSettle();
    expect(find.textContaining('$cancelAEmail — Cancelled'), findsOneWidget);
    expect(
      find.textContaining('$cancelBEmail — No longer pending'),
      findsOneWidget,
    );
    await captureScreen('10_session1_stale_bulk_results.png');

    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    final afterBulkCancel = await queryDbJsonAsync(containerId, """
SELECT json_build_object(
  'cancel_a', (SELECT row_to_json(t) FROM (SELECT id, email, status, updated_at FROM public.business_invitations WHERE id = '$cancelAId') t),
  'cancel_b', (SELECT row_to_json(t) FROM (SELECT id, email, status, updated_at FROM public.business_invitations WHERE id = '$cancelBId') t),
  'cancel_b_updated_at_unchanged', (
    (SELECT updated_at::text FROM public.business_invitations WHERE id = '$cancelBId') = '$cancelBUpdatedAtFirst'::timestamptz::text
  ),
  'cancelled_emails_memberships_count', (
    SELECT count(*) FROM public.memberships m
    JOIN auth.users u ON u.id = m.user_id
    WHERE lower(u.email) IN ('$cancelAEmail', '$cancelBEmail')
  ),
  'cancelled_emails_team_members_count', (
    SELECT count(*) FROM public.team_members tm
    JOIN auth.users u ON u.id = tm.user_id
    WHERE lower(u.email) IN ('$cancelAEmail', '$cancelBEmail')
  )
)::text;
""");
    final caFinal = Map<String, dynamic>.from(
      afterBulkCancel['cancel_a'] as Map,
    );
    final cbFinal = Map<String, dynamic>.from(
      afterBulkCancel['cancel_b'] as Map,
    );
    expect(caFinal['status'], 'revoked');
    expect(cbFinal['status'], 'revoked');
    expect(cbFinal['updated_at'], cancelBUpdatedAtFirst);
    expect(afterBulkCancel['cancelled_emails_memberships_count'], 0);
    expect(afterBulkCancel['cancelled_emails_team_members_count'], 0);
    writeSanitizedJson(
      '$walkDir/logs/09_step5b_after_session1_stale_bulk.json',
      afterBulkCancel,
    );
    debugPrint('[STEP 5B] Session 1 stale bulk cancellation PASSED');

    // STEP 6: Sign Out Both Owner Sessions
    await session2Client.auth.signOut();
    await session2Client.dispose();
    await AuthService.instance.signOut();
    CurrentBusinessService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
    expect(AuthService.instance.isAuthenticated, isFalse);
    debugPrint('[STEP 6] All fixture sessions signed out cleanly');
  });
}
