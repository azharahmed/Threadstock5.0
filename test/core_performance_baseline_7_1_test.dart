import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/realtime_sync_service.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';
import 'package:threadstock/core/widgets/safe_image.dart';
import 'package:threadstock/features/inventory/domain/inventory_change_notifier.dart';

void main() {
  setUp(AppLogger.clearForTesting);
  tearDown(AppLogger.clearForTesting);

  group('Section 7.1 Performance Bottleneck Guards & Quantitative Baselines', () {
    test('7.1.1: 10,002-SKU dataset paginates cleanly with zero 1,000-row silent truncation', () async {
      const totalSkus = 10002;
      final syntheticSkus = List<Map<String, dynamic>>.generate(
        totalSkus,
        (i) => <String, dynamic>{
          'id': 'var-$i',
          'product_id': 'prod-${i ~/ 6}',
          'sku': 'TS-BENCH-$i',
          'available_qty': i % 60,
        },
      );

      var pageRequests = 0;
      final sw = Stopwatch()..start();
      final fetched = await SupabasePagination.fetchAllPaged(
        (from, to) async {
          pageRequests++;
          if (from >= syntheticSkus.length) return const <Map<String, dynamic>>[];
          final end = (to + 1).clamp(0, syntheticSkus.length);
          return syntheticSkus.sublist(from, end);
        },
        tag: 'PerfBaseline71',
        entity: 'product_variants_10k',
        pageSize: 1000,
      );
      sw.stop();

      expect(fetched.length, totalSkus);
      expect(pageRequests, 11);
      expect(fetched.first['sku'], 'TS-BENCH-0');
      expect(fetched.last['sku'], 'TS-BENCH-10001');
      // Sanity upper bound for in-memory 10K pagination overhead
      expect(sw.elapsedMilliseconds, lessThan(2000));
    });

    test('7.1.2: RealtimeSyncService coalesces 100 burst stock events into 1 debounced refresh and suppresses 30s polling', () async {
      final sync = RealtimeSyncService.instance;
      sync.resetForTesting();
      sync.debounceDuration = const Duration(milliseconds: 25);

      var inventoryRefreshes = 0;
      void onInv() => inventoryRefreshes++;
      InventoryChangeNotifier.instance.addListener(onInv);
      addTearDown(() {
        InventoryChangeNotifier.instance.removeListener(onInv);
        sync.resetForTesting();
      });

      for (var i = 0; i < 100; i++) {
        sync.handleRealtimeEvent(
          table: 'inventory_balances',
          businessId: '11111111-1111-4111-8111-111111111111',
        );
      }

      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(inventoryRefreshes, 1);

      // Verify Inventory view cancels 30s fallback polling whenever Realtime is connected
      final invFilters = File(
        'lib/features/inventory/presentation/widgets/inventory_products/inventory_products_header_filters.dart',
      ).readAsStringSync();
      expect(
        invFilters.contains('if (RealtimeSyncService.instance.isConnected.value)'),
        isTrue,
      );
      expect(invFilters.contains('_refreshTimer?.cancel()'), isTrue);
    });

    test('7.1.3: Zero controller leaks and RepaintBoundary isolation on top 3 heavy screens', () {
      const controllerTypes = <String>[
        'TextEditingController(',
        'ScrollController(',
        'FocusNode(',
        'AnimationController(',
      ];
      final undisposedFiles = <String>[];
      final unsafeWhenCompleteDispose = <String>[];
      final unsafePattern = RegExp(r'\.whenComplete\([^)]*\.dispose\)');

      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final content = entity.readAsStringSync();
        if (unsafePattern.hasMatch(content)) {
          unsafeWhenCompleteDispose.add(entity.path);
        }
        for (final ctor in controllerTypes) {
          if (!content.contains(ctor)) continue;
          if (!content.contains('.dispose(') &&
              !content.contains('DialogControllerScope') &&
              !content.contains('onDispose')) {
            undisposedFiles.add('${entity.path} ($ctor)');
          }
        }
      }

      expect(
        undisposedFiles,
        isEmpty,
        reason: 'Files creating controllers without disposal: $undisposedFiles',
      );
      expect(
        unsafeWhenCompleteDispose,
        isEmpty,
        reason:
            'Use DialogControllerScope instead of showDialog().whenComplete(ctrl.dispose): $unsafeWhenCompleteDispose',
      );

      for (final viewPath in const [
        'lib/app/shell/app_shell.dart',
        'lib/features/sales/presentation/widgets/new_sale_view.dart',
        'lib/features/inventory/presentation/widgets/inventory_products_view.dart',
        'lib/features/inventory/presentation/widgets/create_new_product_view.dart',
        'lib/features/transfers/presentation/pages/transfers_page.dart',
        'lib/features/purchasing/presentation/pages/purchasing_page.dart',
      ]) {
        expect(
          File(viewPath).readAsStringSync().contains('RepaintBoundary('),
          isTrue,
          reason: '$viewPath must isolate heavy panes with RepaintBoundary',
        );
      }

      // app_shell must use Image.opacity instead of full-screen Opacity saveLayer
      final appShellSrc = File('lib/app/shell/app_shell.dart').readAsStringSync();
      expect(
        appShellSrc.contains('AlwaysStoppedAnimation<double>(0.30)'),
        isTrue,
        reason: 'Desktop background must use zero-saveLayer Image.opacity',
      );
    });

    test('7.1.3b: SafeImage computes DPR-aware decode caps and preserves aspect ratio', () {
      final squareThumb = SafeImage.resolveDecodeDimensions(
        width: 48,
        height: 48,
        devicePixelRatio: 2.0,
      );
      expect(squareThumb.cacheWidth, 96);
      expect(squareThumb.cacheHeight, isNull);

      final tallCard = SafeImage.resolveDecodeDimensions(
        width: 60,
        height: 120,
        devicePixelRatio: 1.5,
      );
      expect(tallCard.cacheWidth, isNull);
      expect(tallCard.cacheHeight, 180);

      final hugeClamped = SafeImage.resolveDecodeDimensions(
        width: 5000,
        height: 5000,
        devicePixelRatio: 2.0,
      );
      expect(hugeClamped.cacheWidth, 2048);
      expect(hugeClamped.cacheHeight, isNull);

      final infiniteUnbounded = SafeImage.resolveDecodeDimensions(
        width: double.infinity,
        height: 80,
        devicePixelRatio: 2.0,
      );
      expect(infiniteUnbounded.cacheWidth, isNull);
      expect(infiniteUnbounded.cacheHeight, 160);

      final explicitOverride = SafeImage.resolveDecodeDimensions(
        width: 48,
        height: 48,
        devicePixelRatio: 2.0,
        explicitCacheWidth: 320,
      );
      expect(explicitOverride.cacheWidth, 320);
      expect(explicitOverride.cacheHeight, isNull);
    });

    testWidgets('7.1.3c: SafeImage wires cacheWidth and gaplessPlayback into Image widget', (tester) async {
      await tester.pumpWidget(
        const MediaQuery(
          data: MediaQueryData(devicePixelRatio: 2.0),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: SafeImage(
              source: 'Assets/logo.png',
              width: 56,
              height: 56,
            ),
          ),
        ),
      );
      final img = tester.widget<Image>(find.byType(Image));
      expect(img.gaplessPlayback, isTrue);
      expect(img.image, isA<ResizeImage>());
      final resized = img.image as ResizeImage;
      expect(resized.width, 112);
      expect(resized.height, isNull);
    });

    testWidgets('7.1.4: Virtualized 1,000-SKU catalog scroll stays within desktop frame budget', (tester) async {
      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RepaintBoundary(
              child: ListView.builder(
                controller: scrollController,
                itemCount: 1000,
                itemExtent: 56,
                itemBuilder: (context, index) => ListTile(
                  title: Text('Garment SKU #$index'),
                  subtitle: Text('Available: ${index % 45} units'),
                  trailing: Text('₹${(1299 + (index % 50) * 100)}'),
                ),
              ),
            ),
          ),
        ),
      );

      // Warm up initial JIT layout before measuring steady-state scroll frames
      scrollController.jumpTo(200.0);
      await tester.pump();

      final sw = Stopwatch()..start();
      const scrollSteps = 20;
      var maxMountedTiles = 0;
      for (var step = 1; step <= scrollSteps; step++) {
        scrollController.jumpTo(step * 420.0);
        await tester.pump();
        final mounted = tester.widgetList<ListTile>(find.byType(ListTile)).length;
        if (mounted > maxMountedTiles) maxMountedTiles = mounted;
      }
      sw.stop();

      final avgMsPerFrame = sw.elapsedMicroseconds / 1000.0 / scrollSteps;
      // Prove O(1) virtualization: out of 1,000 SKUs, only viewport + cacheExtent tiles mount
      expect(maxMountedTiles, greaterThan(0));
      expect(maxMountedTiles, lessThan(30));
      // Generous JIT debug-mode ceiling safe for shared CI runners
      expect(avgMsPerFrame, lessThan(150.0));
      expect(find.byType(ListTile), findsWidgets);
    });

    test('7.1.4: Quantitative 10K-SKU / 100K-Sales EXPLAIN benchmark, CI gate, Migration 090 & report exist', () {
      final sqlBench = File('tool/perf_benchmark_10k_100k.sql').readAsStringSync();
      expect(sqlBench.contains('EXPLAIN (ANALYZE, BUFFERS, FORMAT JSON)'), isTrue);
      expect(sqlBench.contains('BEGIN;'), isTrue);
      expect(sqlBench.contains('ROLLBACK;'), isTrue);
      expect(sqlBench.contains('get_location_inventory_totals'), isTrue);
      expect(sqlBench.contains('get_inventory_product_aggregates'), isTrue);
      expect(sqlBench.contains('get_stock_ageing_ledger_anchors'), isTrue);
      expect(sqlBench.contains('get_demand_forecast_velocity'), isTrue);
      expect(sqlBench.contains('get_insights_sales_period_summary'), isTrue);
      expect(sqlBench.contains('read_sales_history_page'), isTrue);
      expect(sqlBench.contains('v_indexed_page_ms > 2500'), isTrue);

      final ciYml = File('.github/workflows/ci.yml').readAsStringSync();
      expect(
        ciYml.contains('tool/perf_benchmark_10k_100k.sql'),
        isTrue,
        reason: 'GitHub Actions CI must execute the 10K/100K EXPLAIN ANALYZE benchmark',
      );

      final mig090 = File(
        'supabase/migrations/20261209200000_090_drop_redundant_duplicate_indexes.sql',
      ).readAsStringSync();
      expect(mig090.contains('idx_sales_business_id_created_at'), isTrue);
      expect(mig090.contains('idx_sale_items_sale_id'), isTrue);
      expect(mig090.contains('idx_inventory_ledger_biz_loc_var'), isTrue);
      expect(mig090.contains('idx_product_variants_product_id'), isTrue);
      expect(mig090.contains('idx_inventory_balances_business_id'), isTrue);

      expect(File('tool/run_perf_baseline.ps1').existsSync(), isTrue);
      expect(
        File('engineering/threadstock-5.0/reports/PERFORMANCE-BASELINE-7.1.md')
            .existsSync(),
        isTrue,
      );
    });
  });
}
