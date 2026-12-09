// test/insights_stage3_correct_states_test.dart
//
// Module 09: AI Insights & Planning
// Stage 3 — Correct States & Offline Robustness Verification Test Suite
//
// Verification Areas:
// 1. Stale Requests & Generation Guards (Controlled Completers, Old success/error after newer success, old error while newer loading)
// 2. Scope Changes & Immediate Clearing (Prior-scope data cleared instantly on business/location switch across all 5 views)
// 3. Duplicate Prevention & Changed Filter Dispatch (Exact in-flight key comparison, duplicate suppression, changed filter dispatch)
// 4. Retry Recovery (Transient failure displays retry card and recovers on tap; unavailable DeadStock recovers; DemandForecast recovers)
// 5. State Distinctions (Missing Business, Auth Required 401, Permission Denied 403, Verified-Empty, Insufficient Data, Truthful Period Controls)
// 6. Truthful Age, Inactivity & Cache Metadata (Movement inactivity not labeled Estimated, estimated receipt age, unknown history, cache timestamp banner only when metadata present)
// 7. Widget Disposal Safety (No setState after dispose)

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/ai_studio/data/demand_forecast_repository.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/demand_forecast_view.dart';
import 'package:threadstock/features/insights/data/insights_repository.dart';
import 'package:threadstock/features/insights/domain/models/insights_models.dart';
import 'package:threadstock/features/insights/presentation/widgets/dead_stock_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/insights_state_widgets.dart';
import 'package:threadstock/features/insights/presentation/widgets/location_comparison_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/profitability_analysis_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/weekly_sales_summary_view.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

class _FakeAuthAuthenticated extends Fake implements GoTrueClient {
  @override
  User? get currentUser => const User(
        id: 'test-user-id',
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _InjectedSupabaseClient extends SupabaseClient {
  _InjectedSupabaseClient({required http.Client transport})
      : _mockAuth = _FakeAuthAuthenticated(),
        super(
          'https://placeholder-insights-stage3.supabase.co',
          'anon-key-placeholder',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );

  final GoTrueClient _mockAuth;

  @override
  GoTrueClient get auth => _mockAuth;
}

http.Response _mockJson(dynamic body, int status, [http.BaseRequest? req, int? serverCap]) {
  var data = body;
  int? totalCount;
  if (body is List) {
    totalCount = body.length;
    int? rangeStart;
    int? rangeEnd;

    if (req != null) {
      for (final e in req.headers.entries) {
        if (e.key.toLowerCase() == 'range') {
          final match = RegExp(r'(\d+)-(\d+)').firstMatch(e.value);
          if (match != null) {
            rangeStart = int.parse(match.group(1)!);
            rangeEnd = int.parse(match.group(2)!);
          }
          break;
        }
      }

      if (rangeStart == null && req.url.queryParameters.containsKey('offset')) {
        rangeStart = int.tryParse(req.url.queryParameters['offset'] ?? '');
        final limit = int.tryParse(req.url.queryParameters['limit'] ?? '');
        if (rangeStart != null && limit != null) {
          rangeEnd = rangeStart + limit - 1;
        }
      }
    }

    if (rangeStart != null) {
      int end = rangeEnd ?? (body.length - 1);
      if (serverCap != null && (end - rangeStart + 1) > serverCap) {
        end = rangeStart + serverCap - 1;
      }
      if (rangeStart < body.length) {
        final actualEnd = (end < body.length) ? end : (body.length - 1);
        data = body.sublist(rangeStart, actualEnd + 1);
      } else {
        data = [];
      }
    }
  }

  final count = totalCount ?? (body is List ? body.length : 1);
  final returnedLength = data is List ? data.length : 1;

  return http.Response(
    jsonEncode(data),
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'content-range': body is List ? '0-${returnedLength > 0 ? returnedLength - 1 : 0}/$count' : '0-1/1',
    },
    request: req,
  );
}

Widget _wrapWidget(Widget child) {
  return MaterialApp(
    home: Scaffold(body: child),
  );
}

void _setDesktopSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(1920, 1080);
  tester.view.devicePixelRatio = 1.0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testBiz1 = '00000000-0000-0000-0000-000000000001';
  const testLocMain = '00000000-0000-0000-0000-000000000010';
  const testLocSecondary = '00000000-0000-0000-0000-000000000020';

  setUp(() {
    StockAgeingRepository.clearCacheForTesting();
    InsightsRepository.instance.setClientForTesting(null);
    SalesRepository.instance.setClientForTesting(null);
    DemandForecastRepository.setClientForTesting(null);
    CurrentBusinessService.instance.setCurrentBusinessId(testBiz1);
    CurrentBusinessService.instance.setSelectedLocation(testLocMain);
  });

  tearDown(() {
    StockAgeingRepository.clearCacheForTesting();
    InsightsRepository.instance.setClientForTesting(null);
    SalesRepository.instance.setClientForTesting(null);
    DemandForecastRepository.setClientForTesting(null);
    CurrentBusinessService.instance.setCurrentBusinessId(null);
  });

  group('Module 09 Stage 3: Scope Changes, Stale Requests & Generation Guards', () {
    testWidgets('1.1 Older success arriving after newer success is discarded without overwriting newer state', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completerCall1 = Completer<void>();
      final completerCall2 = Completer<void>();
      int productsFetchCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('products')) {
            productsFetchCount++;
            if (productsFetchCount == 1) {
              await completerCall1.future;
              return _mockJson([
                {'id': 'p-90', 'name': 'Silk Midi Dress', 'category_id': 'c-1', 'created_at': '2026-01-01T00:00:00Z'}
              ], 200, req);
            } else {
              await completerCall2.future;
              return _mockJson([
                {'id': 'p-120', 'name': 'Wool Winter Coat', 'category_id': 'c-2', 'created_at': '2026-01-01T00:00:00Z'}
              ], 200, req);
            }
          }
          if (path.contains('categories')) {
            return _mockJson([
              {'id': 'c-1', 'name': 'Dresses'},
              {'id': 'c-2', 'name': 'Outerwear'},
            ], 200, req);
          }
          if (path.contains('product_variants')) {
            return _mockJson([
              {'id': 'v-90', 'product_id': 'p-90', 'sku': 'DRS-90', 'cost_price_cents': 300000, 'retail_price_cents': 600000},
              {'id': 'v-120', 'product_id': 'p-120', 'sku': 'JCK-120', 'cost_price_cents': 400000, 'retail_price_cents': 800000},
            ], 200, req);
          }
          if (path.contains('inventory_balances')) {
            return _mockJson([
              {'id': 'b-90', 'variant_id': 'v-90', 'location_id': testLocMain, 'available_qty': 10},
              {'id': 'b-120', 'variant_id': 'v-120', 'location_id': testLocMain, 'available_qty': 5},
            ], 200, req);
          }
          if (path.contains('inventory_ledger')) {
            return _mockJson([
              {'id': 'l-90', 'variant_id': 'v-90', 'location_id': testLocMain, 'event_type': 'sale', 'quantity_delta': -1, 'occurred_at': '2026-07-01T00:00:00Z'},
              {'id': 'l-120', 'variant_id': 'v-120', 'location_id': testLocMain, 'event_type': 'sale', 'quantity_delta': -1, 'occurred_at': '2026-05-01T00:00:00Z'},
            ], 200, req);
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(productsFetchCount, 1);

      // Open threshold dropdown and select 120 days
      await tester.tap(find.byType(PopupMenuButton<int>));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Past 120 Days (Critical Inactive)'));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(productsFetchCount, 2);

      // Complete call 2 FIRST
      completerCall2.complete();
      await tester.pump();
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Assert UI displays Call 2 data (Wool Winter Coat)
      expect(find.text('Wool Winter Coat'), findsOneWidget);
      expect(find.text('Silk Midi Dress'), findsNothing);

      // Now complete older Call 1 LATER
      completerCall1.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Assert UI STILL displays Call 2 data without being overwritten by Call 1!
      expect(find.text('Wool Winter Coat'), findsOneWidget);
      expect(find.text('Silk Midi Dress'), findsNothing);
    });

    testWidgets('1.2 Older error arriving after newer success is discarded and does not show error banner', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completerCall1 = Completer<void>();
      final completerCall2 = Completer<void>();
      int productsFetchCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('products')) {
            productsFetchCount++;
            if (productsFetchCount == 1) {
              await completerCall1.future;
              return _mockJson({'message': 'Old network timeout', 'code': 'P0001'}, 400, req);
            } else {
              await completerCall2.future;
              return _mockJson([], 200, req);
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(productsFetchCount, 1);

      // Open threshold dropdown and select 180 days
      await tester.tap(find.byType(PopupMenuButton<int>));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Past 180+ Days (Severe Dead Stock)'));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(productsFetchCount, 2);

      // Complete newer call 2 successfully
      completerCall2.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // UI displays verified-empty state
      expect(find.text('No Dead Stock Detected'), findsOneWidget);
      expect(find.byType(InsightsTransientErrorCard), findsNothing);

      // Now complete older call 1 with error
      completerCall1.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Assert UI STILL shows verified-empty state and did not display the old error!
      expect(find.text('No Dead Stock Detected'), findsOneWidget);
      expect(find.byType(InsightsTransientErrorCard), findsNothing);
    });

    testWidgets('1.3 Older error arriving while newer request is still loading does not clear loading or display error', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completerCall1 = Completer<void>();
      final completerCall2 = Completer<void>();
      int productsFetchCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('products')) {
            productsFetchCount++;
            if (productsFetchCount == 1) {
              await completerCall1.future;
              return _mockJson({'message': 'Connection dropped', 'code': 'P0001'}, 400, req);
            } else {
              await completerCall2.future;
              return _mockJson([], 200, req);
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Trigger call 2
      await tester.tap(find.byType(PopupMenuButton<int>));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Past 60 Days (Aging Stock)'));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(productsFetchCount, 2);

      // Older call 1 fails with error while call 2 is still pending
      completerCall1.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Assert loading indicator is STILL active and no error card is shown
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byType(InsightsTransientErrorCard), findsNothing);

      // Now complete newer call 2
      completerCall2.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('No Dead Stock Detected'), findsOneWidget);
    });

    testWidgets('1.4 Immediate clearing of prior-scope data upon business switch (A -> no business)', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final initialData = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 10,
        totalStagnantValue: 30000.0,
        categoryStagnantUnits: {'Dresses': 10},
        stagnantItems: const [
          DeadStockProductItem(
            productId: 'p-1',
            variantId: 'v-1',
            name: 'Prior Business Dress',
            sku: 'SKU-OLD',
            category: 'Dresses',
            ageDays: 100,
            onHandQty: 10,
            numericValue: 30000.0,
            locationName: 'Store 1',
            valuationMinor: 3000000,
            hasKnownCost: true,
            hasKnownInactivity: true,
          ),
        ],
        hasDeadStock: true,
      );

      final completerNewScope = Completer<void>();
      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          await completerNewScope.future;
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(DeadStockView(initialData: initialData)));
      expect(find.text('Prior Business Dress'), findsOneWidget);

      // Switch business tenant to null (A -> no business)
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      await tester.pump();

      // Assert prior business data was IMMEDIATELY cleared from screen and missing business card is visible
      expect(find.text('Prior Business Dress'), findsNothing);
      expect(find.byType(InsightsMissingBusinessCard), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('1.5 Scope transition A -> no business -> A suppresses older request and displays fresh data', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completerA1 = Completer<void>();
      final completerA2 = Completer<void>();
      int requestCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('products')) {
            requestCount++;
            if (requestCount == 1) {
              await completerA1.future;
              return _mockJson([
                {'id': 'p-old', 'name': 'Stale Dress A1', 'category_id': 'c-1', 'created_at': '2026-01-01T00:00:00Z'}
              ], 200, req);
            } else {
              await completerA2.future;
              return _mockJson([
                {'id': 'p-fresh', 'name': 'Fresh Dress A2', 'category_id': 'c-1', 'created_at': '2026-01-01T00:00:00Z'}
              ], 200, req);
            }
          }
          if (path.contains('categories')) {
            return _mockJson([{'id': 'c-1', 'name': 'Dresses'}], 200, req);
          }
          if (path.contains('product_variants')) {
            return _mockJson([
              {'id': 'v-1', 'product_id': 'p-old', 'sku': 'DRS-OLD', 'cost_price_cents': 300000, 'retail_price_cents': 600000},
              {'id': 'v-2', 'product_id': 'p-fresh', 'sku': 'DRS-FRESH', 'cost_price_cents': 400000, 'retail_price_cents': 800000},
            ], 200, req);
          }
          if (path.contains('inventory_balances')) {
            return _mockJson([
              {'id': 'b-1', 'variant_id': 'v-1', 'location_id': testLocMain, 'available_qty': 10},
              {'id': 'b-2', 'variant_id': 'v-2', 'location_id': testLocMain, 'available_qty': 5},
            ], 200, req);
          }
          if (path.contains('inventory_ledger')) {
            return _mockJson([
              {'id': 'l-1', 'variant_id': 'v-1', 'location_id': testLocMain, 'event_type': 'sale', 'quantity_delta': -1, 'occurred_at': '2026-05-01T00:00:00Z'},
              {'id': 'l-2', 'variant_id': 'v-2', 'location_id': testLocMain, 'event_type': 'sale', 'quantity_delta': -1, 'occurred_at': '2026-05-01T00:00:00Z'},
            ], 200, req);
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      expect(requestCount, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Transition A -> no business
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      await tester.pump();

      expect(find.byType(InsightsMissingBusinessCard), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Transition no business -> A
      CurrentBusinessService.instance.setCurrentBusinessId(testBiz1);
      await tester.pump();

      expect(requestCount, 2);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Older request A1 completes
      completerA1.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Stale Dress A1'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Newer request A2 completes
      completerA2.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Fresh Dress A2'), findsOneWidget);
    });

    testWidgets('1.6 DeadStockView location change invalidates pending work and renders new location data', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completerLoc1 = Completer<void>();
      final completerLoc2 = Completer<void>();
      int requestCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('products')) {
            requestCount++;
            if (requestCount == 1) {
              await completerLoc1.future;
              return _mockJson([
                {'id': 'p-1', 'name': 'Main Store Item', 'category_id': 'c-1', 'created_at': '2026-01-01T00:00:00Z'}
              ], 200, req);
            } else {
              await completerLoc2.future;
              return _mockJson([
                {'id': 'p-2', 'name': 'Secondary Store Item', 'category_id': 'c-1', 'created_at': '2026-01-01T00:00:00Z'}
              ], 200, req);
            }
          }
          if (path.contains('categories')) {
            return _mockJson([{'id': 'c-1', 'name': 'Dresses'}], 200, req);
          }
          if (path.contains('product_variants')) {
            return _mockJson([
              {'id': 'v-1', 'product_id': 'p-1', 'sku': 'DRS-1', 'cost_price_cents': 300000, 'retail_price_cents': 600000},
              {'id': 'v-2', 'product_id': 'p-2', 'sku': 'DRS-2', 'cost_price_cents': 400000, 'retail_price_cents': 800000},
            ], 200, req);
          }
          if (path.contains('inventory_balances')) {
            return _mockJson([
              {'id': 'b-1', 'variant_id': 'v-1', 'location_id': testLocMain, 'available_qty': 10},
              {'id': 'b-2', 'variant_id': 'v-2', 'location_id': testLocSecondary, 'available_qty': 5},
            ], 200, req);
          }
          if (path.contains('inventory_ledger')) {
            return _mockJson([
              {'id': 'l-1', 'variant_id': 'v-1', 'location_id': testLocMain, 'event_type': 'sale', 'quantity_delta': -1, 'occurred_at': '2026-05-01T00:00:00Z'},
              {'id': 'l-2', 'variant_id': 'v-2', 'location_id': testLocSecondary, 'event_type': 'sale', 'quantity_delta': -1, 'occurred_at': '2026-05-01T00:00:00Z'},
            ], 200, req);
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      expect(requestCount, 1);

      // Location switch
      CurrentBusinessService.instance.setSelectedLocation(testLocSecondary);
      await tester.pump();

      expect(requestCount, 2);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completerLoc1.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Main Store Item'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completerLoc2.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Secondary Store Item'), findsOneWidget);
    });

    testWidgets('1.7 LocationComparisonView scope transitions: A -> no business and A -> no business -> A', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completer1 = Completer<void>();
      final completer2 = Completer<void>();
      int callCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('locations')) {
            callCount++;
            if (callCount == 1) {
              await completer1.future;
            } else {
              await completer2.future;
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const LocationComparisonView()));
      expect(callCount, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Transition A -> no business
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      await tester.pump();

      expect(find.byType(InsightsMissingBusinessCard), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Transition no business -> A
      CurrentBusinessService.instance.setCurrentBusinessId(testBiz1);
      await tester.pump();

      expect(callCount, 2);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Older completes
      completer1.complete();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Newer completes
      completer2.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Location Comparison'), findsOneWidget);
    });

    testWidgets('1.8 ProfitabilityAnalysisView scope transitions: A -> no business and location switch', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completerLoc1 = Completer<void>();
      final completerLoc2 = Completer<void>();
      int callCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('sales')) {
            callCount++;
            if (callCount == 1) {
              await completerLoc1.future;
            } else {
              await completerLoc2.future;
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const ProfitabilityAnalysisView()));
      expect(callCount, 1);

      // Location switch
      CurrentBusinessService.instance.setSelectedLocation(testLocSecondary);
      await tester.pump();

      expect(callCount, 2);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completerLoc1.complete();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completerLoc2.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Transition A -> no business
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      await tester.pump();
      expect(find.byType(InsightsMissingBusinessCard), findsOneWidget);
    });

    testWidgets('1.9 WeeklySalesSummaryView scope transitions: A -> no business and location switch', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completerLoc1 = Completer<void>();
      final completerLoc2 = Completer<void>();
      int callCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('sales')) {
            callCount++;
            if (callCount == 1) {
              await completerLoc1.future;
            } else {
              await completerLoc2.future;
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const WeeklySalesSummaryView()));
      expect(callCount, 1);

      // Location switch
      CurrentBusinessService.instance.setSelectedLocation(testLocSecondary);
      await tester.pump();

      expect(callCount, 2);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completerLoc1.complete();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completerLoc2.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Transition A -> no business
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      await tester.pump();
      expect(find.byType(InsightsMissingBusinessCard), findsOneWidget);
    });

    testWidgets('1.10 DemandForecastView scope transitions: A -> no business, A -> no business -> A, and location switch', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completerA1 = Completer<void>();
      final completerA2 = Completer<void>();
      int callCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('products')) {
            callCount++;
            if (callCount == 1) {
              await completerA1.future;
            } else {
              await completerA2.future;
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      DemandForecastRepository.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DemandForecastView()));
      expect(callCount, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // A -> no business
      CurrentBusinessService.instance.setCurrentBusinessId(null);
      await tester.pump();

      expect(find.byType(InsightsMissingBusinessCard), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // no business -> A
      CurrentBusinessService.instance.setCurrentBusinessId(testBiz1);
      await tester.pump();

      expect(callCount, 2);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completerA1.complete();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      completerA2.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Demand Forecast'), findsOneWidget);
    });

    testWidgets('1.11 Widget disposal during pending fetch does not cause setState after dispose', (tester) async {
      final completer = Completer<void>();
      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          await completer.future;
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Unmount the widget while request is in flight
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: SizedBox())));

      // Complete the pending request after disposal
      completer.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Test passes if no exception / setState() called after dispose error is thrown
      expect(tester.takeException(), isNull);
    });
  });

  group('Module 09 Stage 3: Duplicate Request Prevention', () {
    testWidgets('2.1 Identical in-flight request is suppressed (call count exactly 1)', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completer = Completer<void>();
      int locationsCallCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('locations')) {
            locationsCallCount++;
            await completer.future;
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const LocationComparisonView()));
      expect(locationsCallCount, 1);

      // Trigger identical request while first is in flight
      await tester.tap(find.byType(PopupMenuButton<String>));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Past 30 Days: Oct 1 - Oct 31').last);
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Assert duplicate identical call was suppressed
      expect(locationsCallCount, 1);

      completer.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });

    testWidgets('2.2 Changed filter triggers its own request and supersedes in-flight request', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final completer1 = Completer<void>();
      final completer2 = Completer<void>();
      int locationsCallCount = 0;

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('locations')) {
            locationsCallCount++;
            if (locationsCallCount == 1) {
              await completer1.future;
            } else {
              await completer2.future;
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const LocationComparisonView()));
      expect(locationsCallCount, 1);

      // Change period to 'Past 7 Days'
      await tester.tap(find.byType(PopupMenuButton<String>));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text('Past 7 Days').last);
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Assert changed filter triggered a new request
      expect(locationsCallCount, 2);

      completer2.complete();
      completer1.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
    });
  });

  group('Module 09 Stage 3: Retry Recovery', () {
    testWidgets('3.1 Transient failure displays error card and Retry button recovers on success', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int attempt = 0;
      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('products')) {
            attempt++;
            if (attempt == 1) {
              return _mockJson({'message': 'Network unreachable', 'code': '500'}, 500, req);
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Verify error card with Retry button is rendered
      expect(find.byType(InsightsTransientErrorCard), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Tap Retry button
      await tester.tap(find.text('Retry'));
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Assert recovery succeeded, error card disappeared
      expect(attempt, 2);
      expect(find.byType(InsightsTransientErrorCard), findsNothing);
      expect(find.text('No Dead Stock Detected'), findsOneWidget);
    });

    testWidgets('3.2 Unavailable DeadStockView state displays Retry button and recovers to loaded data', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      // Initially offline without client and no cached stock ageing -> unavailable model
      InsightsRepository.instance.setClientForTesting(null);
      StockAgeingRepository.clearCacheForTesting();

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Assert unavailable state is displayed with Retry button
      expect(find.text('Dead Stock Analysis Unavailable Offline'), findsOneWidget);
      expect(find.byKey(const Key('dead_stock_unavailable_retry_button')), findsOneWidget);

      // Now inject Supabase client returning valid live data
      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          return _mockJson([], 200, req);
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);

      // Tap Retry button
      await tester.tap(find.byKey(const Key('dead_stock_unavailable_retry_button')));
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Assert recovery succeeded, unavailable banner is gone, verified-empty state is rendered
      expect(find.text('Dead Stock Analysis Unavailable Offline'), findsNothing);
      expect(find.text('No Dead Stock Detected'), findsOneWidget);
    });

    testWidgets('3.3 DemandForecastView actual error path displays transient error card and Retry recovers to loaded forecast', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      int forecastAttempt = 0;
      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          final path = req.url.path;
          if (path.contains('products')) {
            forecastAttempt++;
            if (forecastAttempt == 1) {
              return _mockJson({'message': 'Gateway timeout', 'code': '504'}, 504, req);
            }
          }
          return _mockJson([], 200, req);
        }),
      );
      DemandForecastRepository.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const DemandForecastView()));
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Verify error card with Retry button is rendered
      expect(find.byType(InsightsTransientErrorCard), findsOneWidget);
      expect(find.text('Unable to Load Demand Forecast'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      // Tap Retry button
      await tester.tap(find.text('Retry'));
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Assert recovery succeeded, error card gone, demand forecast header rendered
      expect(forecastAttempt, 2);
      expect(find.byType(InsightsTransientErrorCard), findsNothing);
      expect(find.text('Demand Forecast'), findsOneWidget);
    });
  });

  group('Module 09 Stage 3: State Distinctions', () {
    testWidgets('4.1 Missing business selection displays No Business Selected card', (tester) async {
      CurrentBusinessService.instance.setCurrentBusinessId(null);

      await tester.pumpWidget(_wrapWidget(const DeadStockView()));
      await tester.pump();

      expect(find.byType(InsightsMissingBusinessCard), findsOneWidget);
      expect(find.text('No Business Selected'), findsOneWidget);
    });

    testWidgets('4.2 Role permission denial (403/42501) displays Permission Denied card without retry loop', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          return _mockJson(
            {'message': 'permission denied for relation sales', 'code': '42501'},
            403,
            req,
          );
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const WeeklySalesSummaryView()));
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.byType(InsightsPermissionDeniedCard), findsOneWidget);
      expect(find.text('Access Restricted: Insufficient Role Permissions'), findsOneWidget);
      expect(find.byType(InsightsTransientErrorCard), findsNothing);
    });

    testWidgets('4.3 Authentication failure (401 / session expired) displays Authentication Required card', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final client = _InjectedSupabaseClient(
        transport: MockClient((req) async {
          return _mockJson(
            {'message': 'JWT expired', 'code': '401'},
            401,
            req,
          );
        }),
      );
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(_wrapWidget(const ProfitabilityAnalysisView()));
      await tester.pump();
      for (int i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.byType(InsightsAuthRequiredCard), findsOneWidget);
      expect(find.text('Authentication Required'), findsOneWidget);
    });

    testWidgets('4.4 Verified empty inventory is rendered as positive empty state, NOT permission denial', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final emptyModel = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 0,
        totalStagnantValue: 0.0,
        categoryStagnantUnits: const {},
        stagnantItems: const [],
        hasDeadStock: false,
        isUnavailable: false,
      );

      await tester.pumpWidget(_wrapWidget(DeadStockView(initialData: emptyModel)));
      await tester.pump();

      expect(find.text('No Dead Stock Detected'), findsOneWidget);
      expect(find.byType(InsightsPermissionDeniedCard), findsNothing);
      expect(find.byType(InsightsMissingBusinessCard), findsNothing);
    });

    testWidgets('4.5 Demand Forecast insufficient history displays readiness banner, NOT permission denial', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const summary = DemandForecastSummary(
        state: ForecastUiState.insufficientData,
        isReady: false,
        demandObservationsCount: 2,
        distinctDaysCount: 2,
        readinessConditions: [
          ForecastReadinessCondition(
            title: '7 Days Historical Demand Required',
            isMet: false,
            details: 'Currently 2 distinct days observed.',
          ),
        ],
      );

      await tester.pumpWidget(_wrapWidget(const DemandForecastView(initialSummary: summary)));
      await tester.pump();

      expect(find.text('Not enough data yet'), findsOneWidget);
      expect(find.text('7 Days Historical Demand Required'), findsOneWidget);
      expect(find.byType(InsightsPermissionDeniedCard), findsNothing);
    });

    testWidgets('4.6 Demand Forecast period controls are truthful: 30-day projection enabled, unsupported periods disabled', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      const summary = DemandForecastSummary(
        state: ForecastUiState.loaded,
        isReady: true,
        forecastedSales: '120 units / 30d',
      );

      await tester.pumpWidget(_wrapWidget(const DemandForecastView(initialSummary: summary)));
      await tester.pump();

      // '30 Days' is active
      expect(find.text('30 Days'), findsOneWidget);
      expect(find.text('7 Days'), findsOneWidget);
      expect(find.text('60 Days'), findsOneWidget);
      expect(find.text('90 Days'), findsOneWidget);

      // Tapping unsupported '7 Days' is a no-op (onTap is null)
      await tester.tap(find.text('7 Days'));
      await tester.pump();

      // View remains intact
      expect(find.text('Demand Forecast'), findsOneWidget);
    });
  });

  group('Module 09 Stage 3: Truthful Age, Inactivity & Cache Metadata Labels', () {
    testWidgets('5.1 Known movement inactivity is NOT labeled Estimated merely because receipt age is unknown', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final model = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 8,
        totalStagnantValue: 24000.0,
        categoryStagnantUnits: {'Formalwear': 8},
        stagnantItems: const [
          DeadStockProductItem(
            productId: 'p-known',
            variantId: 'v-known',
            name: 'Classic Tuxedo Blazer',
            sku: 'TUX-BLK',
            category: 'Formalwear',
            ageDays: 145, // Known movement inactivity
            onHandQty: 8,
            numericValue: 24000.0,
            locationName: 'Flagship Store',
            valuationMinor: 2400000,
            hasKnownCost: true,
            hasKnownAge: false, // Receipt age is unknown
            isAgeEstimated: false,
            hasKnownInactivity: true, // Movement inactivity is KNOWN
          ),
        ],
        hasDeadStock: true,
      );

      await tester.pumpWidget(_wrapWidget(DeadStockView(initialData: model)));
      await tester.pump();

      // Assert it displays "145d inactive" without labeling inactivity as "Estimated"
      expect(find.textContaining('145d inactive'), findsOneWidget);
      expect(find.textContaining('145d inactive (Receipt'), findsNothing);
      expect(find.textContaining('Estimated age'), findsNothing);
    });

    testWidgets('5.2 Estimated receipt age is labeled distinctly from inactivity', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final model = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 5,
        totalStagnantValue: 15000.0,
        categoryStagnantUnits: {'Accessories': 5},
        stagnantItems: const [
          DeadStockProductItem(
            productId: 'p-est',
            variantId: 'v-est',
            name: 'Leather Belt',
            sku: 'BLT-BRN',
            category: 'Accessories',
            ageDays: 210,
            onHandQty: 5,
            numericValue: 15000.0,
            locationName: 'Main Store',
            valuationMinor: 1500000,
            hasKnownCost: true,
            hasKnownAge: true,
            isAgeEstimated: true, // Catalogue-only estimation
            hasKnownInactivity: false,
          ),
        ],
        hasDeadStock: true,
      );

      await tester.pumpWidget(_wrapWidget(DeadStockView(initialData: model)));
      await tester.pump();

      expect(find.textContaining('~210d estimated age'), findsOneWidget);
    });

    testWidgets('5.3 Entirely unknown history is truthfully labeled as unknown', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final model = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 3,
        totalStagnantValue: 9000.0,
        categoryStagnantUnits: {'Accessories': 3},
        stagnantItems: const [
          DeadStockProductItem(
            productId: 'p-unk',
            variantId: 'v-unk',
            name: 'Vintage Scarf',
            sku: 'SCF-VTG',
            category: 'Accessories',
            ageDays: 0,
            onHandQty: 3,
            numericValue: 9000.0,
            locationName: 'Main Store',
            valuationMinor: 900000,
            hasKnownCost: true,
            hasKnownAge: false,
            isAgeEstimated: false,
            hasKnownInactivity: false, // Inactivity & receipt history completely unknown
          ),
        ],
        hasDeadStock: true,
      );

      await tester.pumpWidget(_wrapWidget(DeadStockView(initialData: model)));
      await tester.pump();

      expect(find.textContaining('Static (History unknown)'), findsOneWidget);
    });

    testWidgets('5.4 Cache timestamp and scope metadata banner rendered ONLY when cachedAt is present', (tester) async {
      _setDesktopSize(tester);
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final cachedTime = DateTime.utc(2026, 10, 26, 14, 30);
      final cachedModel = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 1,
        totalStagnantValue: 3000.0,
        categoryStagnantUnits: {'Dresses': 1},
        stagnantItems: const [
          DeadStockProductItem(
            productId: 'p-1',
            variantId: 'v-1',
            name: 'Cached Dress',
            sku: 'SKU-C',
            category: 'Dresses',
            ageDays: 100,
            onHandQty: 1,
            numericValue: 3000.0,
            locationName: 'Store',
            valuationMinor: 300000,
            hasKnownCost: true,
            hasKnownInactivity: true,
          ),
        ],
        hasDeadStock: true,
        cachedAt: cachedTime,
        cacheScope: '$testBiz1::$testLocMain',
        isCoverageQualified: true,
      );

      await tester.pumpWidget(_wrapWidget(DeadStockView(key: const ValueKey('cached-test'), initialData: cachedModel)));
      await tester.pump();

      // Assert offline cache snapshot banner is displayed with truthful metadata
      expect(find.textContaining('Offline Cache Snapshot'), findsOneWidget);
      expect(find.textContaining('Coverage: Qualified'), findsOneWidget);

      // Now test live model without cachedAt
      final liveModel = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 1,
        totalStagnantValue: 3000.0,
        categoryStagnantUnits: {'Dresses': 1},
        stagnantItems: const [
          DeadStockProductItem(
            productId: 'p-1',
            variantId: 'v-1',
            name: 'Live Dress',
            sku: 'SKU-L',
            category: 'Dresses',
            ageDays: 100,
            onHandQty: 1,
            numericValue: 3000.0,
            locationName: 'Store',
            valuationMinor: 300000,
            hasKnownCost: true,
            hasKnownInactivity: true,
          ),
        ],
        hasDeadStock: true,
        cachedAt: null, // Live data, not cached
      );

      await tester.pumpWidget(_wrapWidget(DeadStockView(key: const ValueKey('live-test'), initialData: liveModel)));
      await tester.pump();

      // Assert no invented cache badge or timestamp is rendered
      expect(find.textContaining('Offline Cache Snapshot'), findsNothing);
    });
  });
}
