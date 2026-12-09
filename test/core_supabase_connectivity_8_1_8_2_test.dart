import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';

class _SessionRpcMockHttpClient extends http.BaseClient {
  final List<({Uri uri, String method, String body})> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bodyStr = request is http.Request ? request.body : '';
    requests.add((uri: request.url, method: request.method, body: bodyStr));

    if (request.url.path.endsWith('/rest/v1/rpc/get_user_sessions')) {
      final now = DateTime.now().toUtc();
      final rows = [
        {
          'id': '11111111-1111-4111-8111-111111111111',
          'user_id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
          'created_at': now.subtract(const Duration(hours: 1)).toIso8601String(),
          'updated_at': now.subtract(const Duration(minutes: 2)).toIso8601String(),
          'refreshed_at': now.subtract(const Duration(minutes: 1)).toIso8601String(),
          'not_after': now.add(const Duration(days: 7)).toIso8601String(),
          'user_agent': 'Mozilla/5.0 (Windows NT 10.0) Chrome/131.0',
          'ip': '203.0.113.10',
        },
        {
          'id': '22222222-2222-4222-8222-222222222222',
          'user_id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
          'created_at': now.subtract(const Duration(hours: 5)).toIso8601String(),
          'updated_at': now.subtract(const Duration(hours: 3)).toIso8601String(),
          'refreshed_at': now.subtract(const Duration(hours: 3)).toIso8601String(),
          'not_after': now.add(const Duration(days: 7)).toIso8601String(),
          'user_agent': 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0) Safari/604.1',
          'ip': '203.0.113.20',
        },
      ];
      return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode(jsonEncode(rows))),
        200,
        request: request,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (request.url.path.endsWith('/rest/v1/rpc/revoke_user_session')) {
      return http.StreamedResponse(
        Stream<List<int>>.value(utf8.encode('true')),
        200,
        request: request,
        headers: const {'content-type': 'application/json; charset=utf-8'},
      );
    }

    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode('[]')),
      200,
      request: request,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

void main() {
  group('Section 8.1 & 8.2 Supabase Connectivity & All-Tables Guards', () {
    late String allMigrationSql;
    late Set<String> migrationTables;
    late Set<String> migrationViews;
    late Set<String> migrationFunctions;

    setUpAll(() {
      final migFiles = Directory('supabase/migrations')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.sql'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      allMigrationSql = migFiles.map((f) => f.readAsStringSync()).join('\n');

      migrationTables = RegExp(
        r'CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:"?public"?\.)?"?([a-zA-Z0-9_]+)"?\s*\(',
        caseSensitive: false,
      )
          .allMatches(allMigrationSql)
          .map((m) => m.group(1)!.toLowerCase())
          .where((t) => !t.startsWith('_'))
          .toSet();

      migrationViews = RegExp(
        r'CREATE\s+(?:OR\s+REPLACE\s+)?VIEW\s+(?:"?public"?\.)?"?([a-zA-Z0-9_]+)"?\s+AS',
        caseSensitive: false,
      )
          .allMatches(allMigrationSql)
          .map((m) => m.group(1)!.toLowerCase())
          .toSet();

      migrationFunctions = RegExp(
        r'CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:"?public"?\.)?"?([a-zA-Z0-9_]+)"?\s*\(',
        caseSensitive: false,
      )
          .allMatches(allMigrationSql)
          .map((m) => m.group(1)!.toLowerCase())
          .toSet();
    });

    test('8.1 & 8.2: Every app-called table exists in migrations, views are never queried directly, and 100% of tables enable RLS', () {
      final fromPattern = RegExp(r"(?<!storage)\.from\(\s*'([a-z0-9_]+)'\s*\)");
      final appTables = <String>{};

      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        for (final m in fromPattern.allMatches(text)) {
          appTables.add(m.group(1)!.toLowerCase());
        }
      }

      expect(migrationTables.length, greaterThanOrEqualTo(57));
      expect(
        appTables.where(
          (t) => !migrationTables.contains(t) && !migrationViews.contains(t),
        ),
        isEmpty,
        reason: 'Every table queried by lib/ must exist in supabase/migrations/',
      );
      expect(
        appTables.where(migrationViews.contains),
        isEmpty,
        reason: 'Restricted reporting views must only be accessed via RPCs',
      );
      expect(
        migrationViews,
        containsAll(const [
          'sale_reporting_events',
          'sale_reporting_transactions',
        ]),
      );

      // Every public migration table must have ENABLE ROW LEVEL SECURITY
      final missingRls = <String>[];
      for (final tbl in migrationTables) {
        final rlsPattern = RegExp(
          'ALTER\\s+TABLE\\s+(?:ONLY\\s+)?(?:"?public"?\\.)?"?${RegExp.escape(tbl)}"?\\s+ENABLE\\s+ROW\\s+LEVEL\\s+SECURITY',
          caseSensitive: false,
        );
        if (!rlsPattern.hasMatch(allMigrationSql)) {
          missingRls.add(tbl);
        }
      }
      expect(
        missingRls,
        isEmpty,
        reason: 'Public tables missing ENABLE ROW LEVEL SECURITY: $missingRls',
      );
    });

    test('8.2: Zero unbounded .select() queries remain across ALL app-queried tables in lib/', () {
      final fromPattern = RegExp(r"(?<!storage)\.from\(\s*'([a-z0-9_]+)'\s*\)");
      final boundPattern = RegExp(
        r'\.(limit|range|single|maybeSingle|insert|update|upsert|delete)\(|count\(CountOption',
      );
      final varDeclPattern = RegExp(r'\b(?:var|final)\s+([A-Za-z_][A-Za-z0-9_]*)\s*=');

      final offending = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final m = fromPattern.firstMatch(lines[i]);
          if (m == null) continue;
          final tbl = m.group(1)!;
          final preStart = (i - 8).clamp(0, lines.length);
          final pre = lines.sublist(preStart, i + 1).join('\n');
          if (pre.contains('fetchAllPaged(') || pre.contains('_fetchAllPages(')) {
            continue;
          }
          final stmtLines = <String>[];
          for (var j = i; j < lines.length && j < i + 45; j++) {
            stmtLines.add(lines[j]);
            if (lines[j].contains(';')) break;
          }
          final stmt = stmtLines.join('\n');
          if (boundPattern.hasMatch(stmt)) continue;

          final preVarStart = (i - 2).clamp(0, lines.length);
          final varMatch = varDeclPattern.firstMatch(
            lines.sublist(preVarStart, i + 1).join('\n'),
          );
          if (varMatch != null) {
            final v = RegExp.escape(varMatch.group(1)!);
            final afterStart = (i + stmtLines.length).clamp(0, lines.length);
            final afterEnd = (afterStart + 30).clamp(0, lines.length);
            final after = lines.sublist(afterStart, afterEnd).join('\n');
            if (RegExp(
              '\\b$v\\b[^;]*\\.(limit|range|single|maybeSingle|count)\\(',
            ).hasMatch(after)) {
              continue;
            }
          }
          offending.add('${entity.path}:${i + 1} ($tbl)');
        }
      }

      expect(
        offending,
        isEmpty,
        reason: 'Unbounded .select() calls found across lib/:\n${offending.join('\n')}',
      );
    });

    test('8.1 & 8.3: 100% of app-called RPCs exist in supabase/migrations/ (including session & scale RPCs)', () {
      final rpcPattern = RegExp(r"(?:\.rpc|callRpc)\(\s*'([a-z0-9_]+)'");
      final appRpcs = <String>{};

      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        for (final m in rpcPattern.allMatches(text)) {
          appRpcs.add(m.group(1)!.toLowerCase());
        }
      }

      expect(appRpcs, contains('get_user_sessions'));
      expect(appRpcs, contains('revoke_user_session'));
      expect(appRpcs, contains('get_location_inventory_totals'));
      expect(appRpcs, contains('get_inventory_product_aggregates'));
      expect(appRpcs, contains('get_stock_ageing_ledger_anchors'));

      final missingRpcs =
          appRpcs.where((r) => !migrationFunctions.contains(r)).toList()
            ..sort();
      expect(
        missingRpcs,
        isEmpty,
        reason: 'App calls RPCs missing from migrations: $missingRpcs',
      );
    });

    test('8.1: Storage buckets, Edge Functions, and Realtime publication match app contracts', () {
      // Storage bucket references in lib/
      final bucketPattern = RegExp(r"\.storage\.from\(\s*'([a-z0-9_-]+)'\s*\)");
      final appBuckets = <String>{};
      final edgePattern = RegExp(r"functions\s*\.\s*invoke\(\s*'([a-z0-9_-]+)'");
      final appEdgeFns = <String>{};

      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final text = entity.readAsStringSync();
        for (final m in bucketPattern.allMatches(text)) {
          appBuckets.add(m.group(1)!);
        }
        for (final m in edgePattern.allMatches(text)) {
          appEdgeFns.add(m.group(1)!);
        }
      }

      expect(appBuckets, equals({'product-media'}));
      expect(appEdgeFns, equals({'places-search'}));
      for (final fn in appEdgeFns) {
        expect(
          File('supabase/functions/$fn/index.ts').existsSync(),
          isTrue,
          reason: 'Missing Edge Function implementation for $fn',
        );
      }

      // RealtimeSyncService subscribes to all 3 published tables
      final realtimeService = File(
        'lib/core/network/realtime_sync_service.dart',
      ).readAsStringSync();
      for (final tbl in const [
        "table: 'inventory_balances'",
        "table: 'sales'",
        "table: 'stock_transfers'",
      ]) {
        expect(realtimeService.contains(tbl), isTrue);
      }

      // Migration 085 enables REPLICA IDENTITY FULL & supabase_realtime for all 3 tables
      final mig085 = File(
        'supabase/migrations/20261209120000_085_p2_scale_rpcs_indexes_and_realtime.sql',
      ).readAsStringSync();
      for (final tbl in const [
        'inventory_balances',
        'sales',
        'stock_transfers',
      ]) {
        expect(
          mig085.contains('ALTER TABLE public.$tbl REPLICA IDENTITY FULL'),
          isTrue,
        );
      }
      expect(mig085.contains('supabase_realtime'), isTrue);
    });

    test('8.3: All 37 original + new app-called RPCs exist in migrations and UserSessionService executes get_user_sessions & revoke_user_session end-to-end', () async {
      // Verify all 37 Section 8.3 audited RPCs exist in supabase/migrations/
      const audited37Rpcs = <String>[
        'accept_team_invitation',
        'adjust_stock',
        'cancel_stock_count',
        'complete_sale',
        'complete_stock_count',
        'create_purchase_order',
        'create_team_invitation',
        'delete_my_account',
        'discard_held_sale',
        'execute_automation_rule',
        'get_customer_reporting_metrics',
        'get_most_used_product_tags',
        'get_sales_overview_metrics',
        'get_sales_transactions',
        'get_user_sessions',
        'hold_sale',
        'list_authorization_audit_events',
        'list_held_sales',
        'list_sale_returns',
        'list_team_invitations',
        'list_team_members',
        'process_inventory_import',
        'process_sale_return',
        'process_supplier_return',
        'quote_sale_return',
        'quote_sale_tax_and_total',
        'receive_purchase_order_lines',
        'record_damaged_stock',
        'resume_held_sale',
        'revoke_team_invitation',
        'revoke_user_session',
        'save_low_stock_thresholds',
        'save_or_publish_product',
        'save_product_media',
        'start_stock_count',
        'submit_stock_count',
        'test_run_automation_rule',
      ];
      for (final rpc in audited37Rpcs) {
        expect(
          migrationFunctions.contains(rpc),
          isTrue,
          reason: 'Section 8.3 RPC "$rpc" must exist in supabase/migrations/',
        );
      }

      // Verify Migration 086 revokes PUBLIC/anon on both session RPCs
      final mig086 = File(
        'supabase/migrations/20261209150000_086_session_rpcs_and_storage_hardening.sql',
      ).readAsStringSync();
      expect(
        mig086.contains('REVOKE ALL ON FUNCTION public.get_user_sessions() FROM PUBLIC, anon;'),
        isTrue,
      );
      expect(
        mig086.contains('REVOKE ALL ON FUNCTION public.revoke_user_session(uuid) FROM PUBLIC, anon;'),
        isTrue,
      );

      // End-to-end HTTP wire test for UserSessionService -> get_user_sessions & revoke_user_session
      final httpClient = _SessionRpcMockHttpClient();
      final sb = SupabaseClient(
        'https://example.supabase.co',
        'publishable-key-placeholder',
        httpClient: httpClient,
      );
      final user = User(
        id: 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
        appMetadata: const <String, dynamic>{},
        userMetadata: const <String, dynamic>{},
        aud: 'authenticated',
        email: 'owner@threadstock.test',
        createdAt: DateTime.utc(2026, 1, 1).toIso8601String(),
      );
      final payloadB64 = base64Url
          .encode(
            utf8.encode(
              jsonEncode({
                'sub': user.id,
                'session_id': '11111111-1111-4111-8111-111111111111',
              }),
            ),
          )
          .replaceAll('=', '');
      final fakeJwt = 'eyJhbGciOiJIUzI1NiJ9.$payloadB64.sig';
      final session = Session(
        accessToken: fakeJwt,
        tokenType: 'bearer',
        user: user,
      );

      AuthService.instance.setAuthenticatedForTesting(user: user, session: session);
      UserSessionService.resetForTesting();
      addTearDown(() {
        AuthService.instance.resetForTesting();
        UserSessionService.resetForTesting();
      });

      AppLogger.clearForTesting();
      final svc = UserSessionService(client: sb);
      final active = await svc.getActiveSessions();
      expect(
        active.length,
        2,
        reason:
            'requests=${httpClient.requests.map((r) => '${r.method} ${r.uri}').toList()} logs=${AppLogger.recentRecords.map((r) => '${r.message} ${r.error}').toList()}',
      );
      expect(active.first.isCurrentSession, isTrue);
      expect(active.last.isCurrentSession, isFalse);
      expect(active.first.ipAddress, '203.0.113.10');

      await svc.signOutSession('22222222-2222-4222-8222-222222222222');
      final revokeReq = httpClient.requests.last;
      expect(revokeReq.uri.path, '/rest/v1/rpc/revoke_user_session');
      expect(
        jsonDecode(revokeReq.body),
        equals({'session_id': '22222222-2222-4222-8222-222222222222'}),
      );
    });
  });
}
