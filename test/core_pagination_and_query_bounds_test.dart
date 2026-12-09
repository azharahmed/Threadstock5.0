import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';

void main() {
  setUp(AppLogger.clearForTesting);
  tearDown(AppLogger.clearForTesting);

  group('SupabasePagination.fetchAllPaged', () {
    test('fetches multiple full pages and terminates on short final page', () async {
      final totalRows = List.generate(
        12,
        (i) => <String, dynamic>{'id': 'row-$i', 'qty': i},
      );
      final requestedRanges = <(int, int)>[];

      final rows = await SupabasePagination.fetchAllPaged(
        (from, to) async {
          requestedRanges.add((from, to));
          if (from >= totalRows.length) return <Map<String, dynamic>>[];
          final end = (to + 1).clamp(0, totalRows.length);
          return totalRows.sublist(from, end);
        },
        tag: 'PaginationTest',
        entity: 'test_rows',
        pageSize: 5,
      );

      expect(rows.length, 12);
      expect(requestedRanges, equals([(0, 4), (5, 9), (10, 14)]));
      expect(rows.first['id'], 'row-0');
      expect(rows.last['id'], 'row-11');
    });

    test('logs warning when maxPages safety ceiling is reached', () async {
      final rows = await SupabasePagination.fetchAllPaged(
        (from, to) async => List.generate(
          5,
          (i) => <String, dynamic>{'id': 'row-${from + i}'},
        ),
        tag: 'PaginationTest',
        entity: 'capped_rows',
        pageSize: 5,
        maxPages: 3,
      );

      expect(rows.length, 15);
      expect(
        AppLogger.recentRecords.any(
          (r) =>
              r.level == AppLogLevel.warn &&
              r.message.contains('Pagination safety ceiling reached'),
        ),
        isTrue,
      );
    });

    test('guard: zero unbounded .select() scans remain on all 12 high-volume tables', () {
      const highVolumeTables = [
        'sales',
        'sale_items',
        'inventory_balances',
        'product_variants',
        'inventory_ledger',
        'sale_returns',
        'products',
        'product_media',
        'purchase_orders',
        'stock_transfers',
        'customers',
        'suppliers',
      ];
      final boundPattern = RegExp(
        r'\.(limit|range|single|maybeSingle|insert|update|upsert|delete)\(|fetchAllPaged\(|count\(CountOption',
      );
      final offending = <String>[];

      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final lines = entity.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          for (final table in highVolumeTables) {
            if (!lines[i].contains(".from('$table')")) continue;
            final start = (i - 8).clamp(0, lines.length);
            final end = (i + 65).clamp(0, lines.length);
            final window = lines.sublist(start, end).join('\n');
            if (!boundPattern.hasMatch(window)) {
              offending.add('${entity.path}:${i + 1} ($table)');
            }
          }
        }
      }

      expect(
        offending,
        isEmpty,
        reason: 'Unbounded high-volume table scans found:\n${offending.join('\n')}',
      );
    });
  });
}
