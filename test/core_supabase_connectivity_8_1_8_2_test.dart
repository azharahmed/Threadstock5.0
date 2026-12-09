import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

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
  });
}
