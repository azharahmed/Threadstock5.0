import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/widgets/terminal_lock_overlay.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/terminal_session_lock_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/config/app_runtime_storage.dart';
import 'package:threadstock/core/storage/signed_media_url_service.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';

class _CapturingSupabaseHttpClient extends http.BaseClient {
  final List<Uri> capturedUris = <Uri>[];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    capturedUris.add(request.url);
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode('[]')),
      200,
      headers: const {'content-type': 'application/json'},
    );
  }
}

User _fakeUser(String id, String email) => User(
      id: id,
      appMetadata: const <String, dynamic>{},
      userMetadata: const <String, dynamic>{},
      aud: 'authenticated',
      email: email,
      createdAt: DateTime.utc(2026, 1, 1).toIso8601String(),
    );

Session _fakeSession(User user) => Session(
      accessToken: 'test-access-token',
      tokenType: 'bearer',
      user: user,
    );

void main() {
  group('Section 6.1 Vulnerability Matrix Security Guards (SEC-1..SEC-9)', () {
    test('SEC-1 & SEC-6: Edge Functions enforce auth, CORS allowlist, timeouts, and DB rate limits', () {
      final taxMonitor =
          File('supabase/functions/tax-monitor/index.ts').readAsStringSync();
      expect(taxMonitor.contains('TAX_MONITOR_CRON_SECRET'), isTrue);
      expect(taxMonitor.contains('timingSafeEqualString'), isTrue);
      expect(taxMonitor.contains("'x-goog-api-key'"), isTrue);
      expect(taxMonitor.contains('?key='), isFalse);
      expect(taxMonitor.contains('AbortController'), isTrue);

      final placesSearch =
          File('supabase/functions/places-search/index.ts').readAsStringSync();
      expect(
        placesSearch.contains("'Access-Control-Allow-Origin': '*'"),
        isFalse,
        reason: 'places-search must never emit wildcard CORS',
      );
      expect(placesSearch.contains('PLACES_ALLOWED_ORIGINS'), isTrue);
      expect(placesSearch.contains('AbortController'), isTrue);
      expect(
        placesSearch.contains('check_and_increment_edge_rate_limit'),
        isTrue,
        reason: 'places-search must use PostgreSQL-backed rate limiting',
      );
      expect(placesSearch.contains("'Retry-After'"), isTrue);
    });

    test('SEC-2: Workspace contains no service_role key file and has pre-commit guard', () {
      expect(File('config/supabase.service.json').existsSync(), isFalse);
      final localCfg = File('config/supabase.local.json');
      if (localCfg.existsSync()) {
        final raw = localCfg.readAsStringSync().toLowerCase();
        expect(raw.contains('service_role'), isFalse);
      }
      final hook = File('.githooks/pre-commit').readAsStringSync();
      expect(hook.contains('supabase\\.service\\.json'), isTrue);
      expect(hook.contains('service_role'), isTrue);
    });

    test('SEC-3: DashboardRepository quotes location IDs before .or() interpolation', () {
      final dashboardRepo = File(
        'lib/features/overview/data/dashboard_repository.dart',
      ).readAsStringSync();
      expect(
        dashboardRepo.contains('PostgrestFilterSanitizer.quoteValue'),
        isTrue,
      );
    });

    test('SEC-6 & SEC-7: Migration 088 locks DB rate limits and private product-media upload limits', () {
      final mig088 = File(
        'supabase/migrations/20261209180000_088_edge_rate_limits_and_storage_limits.sql',
      ).readAsStringSync();
      expect(mig088.contains('CREATE TABLE IF NOT EXISTS public.edge_function_rate_limits'), isTrue);
      expect(mig088.contains('ENABLE ROW LEVEL SECURITY'), isTrue);
      expect(mig088.contains('check_and_increment_edge_rate_limit'), isTrue);
      expect(mig088.contains('SET search_path = pg_catalog, public'), isTrue);
      expect(mig088.contains('FROM PUBLIC, anon'), isTrue);
      expect(mig088.contains('public = false'), isTrue);
      expect(mig088.contains('file_size_limit = 10485760'), isTrue);
      expect(
        mig088.contains("ARRAY['image/jpeg', 'image/png', 'image/webp']"),
        isTrue,
      );
    });

    test('SEC-8: ProductRepository.findVariantBySkuOrBarcode enforces business_id scope', () async {
      final httpClient = _CapturingSupabaseHttpClient();
      final sb = SupabaseClient(
        'https://example.supabase.co',
        'publishable-key-placeholder',
        httpClient: httpClient,
      );
      final repo = ProductRepository(client: sb);
      CurrentBusinessService.instance.resetForTesting();
      addTearDown(() => CurrentBusinessService.instance.resetForTesting());

      await repo.findVariantBySkuOrBarcode(
        'SKU-100',
        businessId: '11111111-1111-4111-8111-111111111111',
      );
      expect(httpClient.capturedUris.length, 1);
      expect(
        httpClient.capturedUris.first.queryParameters['business_id'],
        'eq.11111111-1111-4111-8111-111111111111',
      );
    });

    test('SEC-9: AppRuntimeStorage.wipeAllRuntimeCaches removes all session/tenant cache files', () async {
      final tmpDir = Directory.systemTemp.createTempSync('ts_sec9_wipe_');
      AppRuntimeStorage.customDirectoryPathForTesting = tmpDir.path;
      addTearDown(() {
        AppRuntimeStorage.customDirectoryPathForTesting = null;
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });

      final cacheNames = <String>[
        'brands_cache.json',
        'attributes_cache.json',
        'onboarding_progress_biz1.json',
        'pending_sales_queue.json',
        'insights_snapshots.json',
        'active_sale_session.json',
      ];
      for (final name in cacheNames) {
        File('${tmpDir.path}${Platform.pathSeparator}$name')
            .writeAsStringSync('{"sensitive": true}');
      }
      final prefsFile = File(
        '${tmpDir.path}${Platform.pathSeparator}user_preferences.json',
      )..writeAsStringSync('{"terminalIdleTimeoutMinutes": 15}');

      final deleted = await AppRuntimeStorage.wipeAllRuntimeCaches();
      expect(deleted, cacheNames.length);
      for (final name in cacheNames) {
        expect(
          File('${tmpDir.path}${Platform.pathSeparator}$name').existsSync(),
          isFalse,
          reason: 'Expected $name to be wiped on sign-out',
        );
      }
      expect(prefsFile.existsSync(), isTrue);
    });

    test('SEC-9: AuthService.signOut wipes runtime caches and signed media URL cache', () async {
      final tmpDir = Directory.systemTemp.createTempSync('ts_sec9_signout_');
      AppRuntimeStorage.customDirectoryPathForTesting = tmpDir.path;
      AppPreferencesService.resetForTesting();
      final user = _fakeUser('user-sec9', 'cashier@threadstock.test');
      AuthService.instance.setAuthenticatedForTesting(
        user: user,
        session: _fakeSession(user),
      );
      SignedMediaUrlService.instance.cacheSignedUrl(
        storagePath: 'biz-a/prod-1/img.jpg',
        signedUrl: 'https://example.supabase.co/signed-token',
      );
      final cacheFile = File(
        '${tmpDir.path}${Platform.pathSeparator}collections_cache.json',
      )..writeAsStringSync('{"cached": true}');

      addTearDown(() {
        AppRuntimeStorage.customDirectoryPathForTesting = null;
        AuthService.instance.resetForTesting();
        TerminalSessionLockService.instance.resetForTesting();
        SignedMediaUrlService.instance.clearCache();
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });

      expect(cacheFile.existsSync(), isTrue);
      expect(
        SignedMediaUrlService.instance.getCachedUrl('biz-a/prod-1/img.jpg'),
        isNotNull,
      );

      await AuthService.instance.signOut();

      expect(cacheFile.existsSync(), isFalse);
      expect(
        SignedMediaUrlService.instance.getCachedUrl('biz-a/prod-1/img.jpg'),
        isNull,
      );
      expect(TerminalSessionLockService.instance.isLocked, isFalse);
    });

    test('SEC-9: TerminalSessionLockService enforces idle lock, password re-auth, 5-attempt lockout, and auto-sign-out', () async {
      AppPreferencesService.resetForTesting();
      final lockSvc = TerminalSessionLockService.instance;
      lockSvc.resetForTesting();

      final user = _fakeUser('user-pos-1', 'cashier@threadstock.test');
      AuthService.instance.setAuthenticatedForTesting(
        user: user,
        session: _fakeSession(user),
      );

      var signOutCalls = 0;
      lockSvc.enableIdleTimerInTests = true;
      lockSvc.idleTimeoutOverrideForTesting = const Duration(milliseconds: 40);
      lockSvc.signOutOverrideForTesting = () async {
        signOutCalls++;
        lockSvc.handleSignedOut();
      };
      lockSvc.reauthenticateOverrideForTesting = (email, password) async =>
          email == 'cashier@threadstock.test' && password == 'CorrectPass!123';

      addTearDown(() {
        lockSvc.detachShell();
        lockSvc.resetForTesting();
        AuthService.instance.resetForTesting();
        AppPreferencesService.resetForTesting();
      });

      // 1. Idle timeout triggers lock screen
      lockSvc.attachShell();
      expect(lockSvc.isLocked, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(lockSvc.isLocked, isTrue);

      // 2. Wrong password keeps terminal locked and decrements remaining attempts
      final badAttempt = await lockSvc.unlockWithPassword('wrong-password');
      expect(badAttempt.unlocked, isFalse);
      expect(badAttempt.forcedSignOut, isFalse);
      expect(badAttempt.remainingAttempts, 4);
      expect(lockSvc.isLocked, isTrue);

      // 3. Correct password unlocks terminal
      final goodAttempt = await lockSvc.unlockWithPassword('CorrectPass!123');
      expect(goodAttempt.unlocked, isTrue);
      expect(lockSvc.isLocked, isFalse);

      // 4. 5 consecutive wrong attempts force full sign-out
      lockSvc.lockNow(reason: 'Manual shift pause');
      for (var i = 0; i < 4; i++) {
        final r = await lockSvc.unlockWithPassword('bad-$i');
        expect(r.forcedSignOut, isFalse);
      }
      final fifth = await lockSvc.unlockWithPassword('bad-5');
      expect(fifth.unlocked, isFalse);
      expect(fifth.forcedSignOut, isTrue);
      expect(signOutCalls, 1);
      expect(lockSvc.isLocked, isFalse);

      // 5. Auto-sign-out on idle mode triggers signOut directly
      await lockSvc.setAutoSignOutOnIdle(true);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(signOutCalls, 2);
    });

    testWidgets('SEC-9: TerminalLockOverlay re-authenticates and supports Switch Cashier sign-out', (tester) async {
      AppPreferencesService.resetForTesting();
      final lockSvc = TerminalSessionLockService.instance;
      lockSvc.resetForTesting();

      final user = _fakeUser('user-pos-ui', 'frontdesk@threadstock.test');
      AuthService.instance.setAuthenticatedForTesting(
        user: user,
        session: _fakeSession(user),
      );

      var signOutTapped = false;
      lockSvc.reauthenticateOverrideForTesting = (email, password) async =>
          password == 'UnlockMe!9';
      lockSvc.signOutOverrideForTesting = () async {
        signOutTapped = true;
        lockSvc.handleSignedOut();
      };
      lockSvc.lockNow(reason: 'Locked after 15 minutes of inactivity');

      addTearDown(() {
        lockSvc.resetForTesting();
        AuthService.instance.resetForTesting();
        AppPreferencesService.resetForTesting();
      });

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: TerminalLockOverlay())),
      );

      expect(find.text('Terminal Locked'), findsOneWidget);
      expect(find.text('frontdesk@threadstock.test'), findsOneWidget);

      // Wrong password renders inline error
      await tester.enterText(
        find.byKey(const Key('terminal_lock_password_field')),
        'nope',
      );
      await tester.tap(find.byKey(const Key('terminal_lock_unlock_button')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Incorrect password'), findsOneWidget);
      expect(lockSvc.isLocked, isTrue);

      // Correct password unlocks
      await tester.enterText(
        find.byKey(const Key('terminal_lock_password_field')),
        'UnlockMe!9',
      );
      await tester.tap(find.byKey(const Key('terminal_lock_unlock_button')));
      await tester.pumpAndSettle();
      expect(lockSvc.isLocked, isFalse);

      // Switch Cashier triggers full sign-out
      lockSvc.lockNow();
      await tester.pump();
      await tester.tap(find.byKey(const Key('terminal_lock_sign_out_button')));
      await tester.pumpAndSettle();
      expect(signOutTapped, isTrue);
    });
  });
}
