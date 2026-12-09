// test/insights_stage2_real_actions_test.dart
//
// Module 09: AI Insights & Planning
// Stage 2 — Real Actions Offline Verification Test Suite
//
// Coverage:
// 1. Location Comparison (Scoping, Aggregations, Single/Empty fallbacks, Widget)
// 2. Dead Stock & Aging (Inactivity resets, missing history, cost contract, minor units, Widget)
// 3. Demand Forecasting (Readiness, observation window, returns netting, runout math, honest labeling, Widget)
// 4. Edge Cases & Regressions

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:threadstock/features/ai_studio/data/demand_forecast_repository.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/demand_forecast_view.dart';
import 'package:threadstock/features/insights/data/insights_repository.dart';
import 'package:threadstock/features/insights/domain/models/insights_models.dart';
import 'package:threadstock/features/insights/presentation/widgets/dead_stock_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/location_comparison_view.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';

class _TestAuthAuthenticated extends Fake implements GoTrueClient {
  _TestAuthAuthenticated({required this.userId});
  final String userId;

  @override
  User? get currentUser => User(
        id: userId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _InjectedSupabaseClient extends SupabaseClient {
  _InjectedSupabaseClient({required http.Client transport, String userId = 'test-user-id'})
      : _mockAuth = _TestAuthAuthenticated(userId: userId),
        super(
          'https://placeholder-insights-stage2.supabase.co',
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
        data = body.sublist(rangeStart, (end + 1).clamp(0, body.length));
      } else {
        data = [];
      }
    } else if (serverCap != null && body.length > serverCap) {
      data = body.sublist(0, serverCap);
    }
  }

  final count = totalCount ?? (body is List ? body.length : 1);
  final returnedLength = data is List ? data.length : 1;
  return http.Response(
    jsonEncode(data),
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'content-range': body is List ? '0-${returnedLength - 1}/$count' : '0-1/1',
    },
    request: req,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // =========================================================================
  // Group 1: Location Comparison (Boundary 1)
  // =========================================================================
  group('Module 09 Stage 2: Location Comparison Scoping & Math', () {
    test('1.1 LocationComparisonItem and Model correctly encapsulate multi-location data', () {
      final items = [
        const LocationComparisonItem(
          id: 'loc-1',
          name: 'Flagship Store',
          isPrimary: true,
          revenueMinor: 1500000, // ₹15,000.00
          unitsSold: 30,
          ordersCount: 15,
          stockValueMinor: 5000000,
          stockUnits: 100,
        ),
        const LocationComparisonItem(
          id: 'loc-2',
          name: 'Boutique West',
          isPrimary: false,
          revenueMinor: 750000, // ₹7,500.00
          unitsSold: 12,
          ordersCount: 6,
          stockValueMinor: 2500000,
          stockUnits: 45,
        ),
      ];

      final model = LocationComparisonModel(
        period: 'Past 30 Days',
        locations: items,
        isSingleLocation: false,
        hasData: true,
      );

      expect(model.isSingleLocation, isFalse);
      expect(model.hasData, isTrue);
      expect(model.locations.length, equals(2));
      expect(model.locations.first.name, equals('Flagship Store'));
      expect(model.locations.first.revenueMinor, equals(1500000));
      expect(model.locations.last.unitsSold, equals(12));
      // Verify gross margin is NOT fabricated or claimed
      expect(model.locations.first.avgMarginPercentage, isNull);
    });

    test('1.2 Single location fallback correctly flags isSingleLocation', () {
      final singleLocItems = [
        const LocationComparisonItem(
          id: 'loc-only',
          name: 'Solo Boutique',
          isPrimary: true,
          revenueMinor: 50000,
          unitsSold: 2,
          ordersCount: 1,
          stockValueMinor: 100000,
          stockUnits: 10,
        ),
      ];

      final model = LocationComparisonModel(
        period: 'Past 30 Days',
        locations: singleLocItems,
        isSingleLocation: true,
        hasData: true,
      );

      expect(model.isSingleLocation, isTrue);
      expect(model.locations.length, equals(1));
    });

    test('1.3 Empty locations report accurate zero data without fabricating activity', () {
      final emptyModel = LocationComparisonModel(
        period: 'Past 30 Days',
        locations: [],
        isSingleLocation: true,
        hasData: false,
      );

      expect(emptyModel.hasData, isFalse);
      expect(emptyModel.locations, isEmpty);
    });

    testWidgets('1.4 LocationComparisonView renders provided initialModel offline without network calls', (tester) async {
      final initialModel = LocationComparisonModel(
        period: 'Past 30 Days',
        locations: [
          const LocationComparisonItem(
            id: 'loc-alpha',
            name: 'Koramangala Hub',
            isPrimary: true,
            revenueMinor: 2400000, // ₹24,000.00
            unitsSold: 48,
            ordersCount: 20,
            stockValueMinor: 8000000,
            stockUnits: 160,
          ),
          const LocationComparisonItem(
            id: 'loc-beta',
            name: 'Indiranagar Outlet',
            isPrimary: false,
            revenueMinor: 1200000, // ₹12,000.00
            unitsSold: 24,
            ordersCount: 10,
            stockValueMinor: 4000000,
            stockUnits: 80,
          ),
        ],
        isSingleLocation: false,
        hasData: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocationComparisonView(initialModel: initialModel),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Koramangala Hub'), findsWidgets);
      expect(find.text('Indiranagar Outlet'), findsWidgets);
      expect(find.textContaining('₹24000'), findsWidgets);
      expect(find.textContaining('₹12000'), findsWidgets);
    });
  });

  // =========================================================================
  // Group 2: Dead Stock & Aging (Boundary 2)
  // =========================================================================
  group('Module 09 Stage 2: Dead Stock Inactivity, Cost Contract & Minor Units', () {
    test('2.1 Any recent ledger movement resets inactivity (not just stock receipt)', () {
      final now = DateTime(2026, 10, 27, 12, 0, 0);
      final receiptDate = now.subtract(const Duration(days: 150));
      final recentSaleDate = now.subtract(const Duration(days: 12));

      // Item received 150 days ago, but sold 12 days ago
      final itemWithRecentSale = StockAgeingItem(
        productId: 'prod-1',
        variantId: 'var-1',
        name: 'Linen Shirt Blue',
        sku: 'LS-BLU-M',
        category: 'Shirts',
        ageDays: 12, // Inactivity reset to 12 days by recent sale
        qty: 5,
        numericValue: 4500.0,
        valueFormatted: '₹4,500.00',
        location: 'Main Store',
        riskLevel: 'Fresh',
        riskBg: const Color(0xFFE6F4EA),
        riskColor: const Color(0xFF137333),
        monthlyCarryingCost: '₹90.00',
        aiSuggestion: 'Active velocity',
        stockInDate: receiptDate,
        lastMovementDate: recentSaleDate,
        hasKnownAge: true,
        costPriceCents: 90000,
        hasCostPrice: true,
      );

      final summary = StockAgeingSummary(
        items: [itemWithRecentSale],
        totalValue: 4500.0,
        totalUnits: 5,
        trackedSkus: 1,
        bucket0to30Value: 4500.0,
        bucket31to90Value: 0.0,
        bucket91to180Value: 0.0,
        bucket180PlusValue: 0.0,
        categoryDistribution: {'Shirts': 4500.0},
        categories: ['Shirts'],
      );

      // Dead stock threshold of 90 days: item with 12 days inactivity must NOT be dead stock
      final deadStock = InsightsRepository.instance.getDeadStockAnalysis(
        businessId: 'biz-1',
        thresholdDays: 90,
        preloadedSummary: summary,
      );

      expect(deadStock, completion(isA<DeadStockAnalysisModel>()));
      deadStock.then((result) {
        expect(result.stagnantItems, isEmpty);
        expect(result.hasDeadStock, isFalse);
        expect(result.totalStagnantUnits, equals(0));
      });
    });

    test('2.2 Missing cost remains unknown and integer minor units are preserved', () async {
      final summary = StockAgeingSummary(
        items: [
          // Item 1: Known cost 50000 paise (₹500.00)
          const StockAgeingItem(
            productId: 'prod-a',
            variantId: 'var-a',
            name: 'Silk Scarf Red',
            sku: 'SS-RED-OS',
            category: 'Accessories',
            ageDays: 130,
            qty: 10,
            numericValue: 5000.0,
            valueFormatted: '₹5,000.00',
            location: 'Main Store',
            riskLevel: 'Dead Stock',
            riskBg: Color(0xFFFCE8E6),
            riskColor: Color(0xFFC5221F),
            monthlyCarryingCost: '₹100.00',
            aiSuggestion: 'Promotional markdown',
            costPriceCents: 50000, // ₹500.00
            hasCostPrice: true,
            hasKnownAge: true,
          ),
          // Item 2: Unknown cost (costPriceCents is null; retailPriceCents must NOT be substituted)
          const StockAgeingItem(
            productId: 'prod-b',
            variantId: 'var-b',
            name: 'Custom Velvet Jacket',
            sku: 'CVJ-BLK-L',
            category: 'Outerwear',
            ageDays: 140,
            qty: 4,
            numericValue: 0.0,
            valueFormatted: '₹0.00',
            location: 'Main Store',
            riskLevel: 'Dead Stock',
            riskBg: Color(0xFFFCE8E6),
            riskColor: Color(0xFFC5221F),
            monthlyCarryingCost: '₹0.00',
            aiSuggestion: 'Clearance',
            costPriceCents: null, // UNRECORDED COST
            retailPriceCents: 120000, // Retail price ₹1200.00
            isRetailPriceFallback: true, // Retail fallback must NOT be treated as known cost
            hasCostPrice: false,
            hasKnownAge: false, // Unknown age history
          ),
        ],
        totalValue: 5000.0,
        totalUnits: 14,
        trackedSkus: 2,
        bucket0to30Value: 0.0,
        bucket31to90Value: 0.0,
        bucket91to180Value: 5000.0,
        bucket180PlusValue: 0.0,
        categoryDistribution: {},
        categories: ['Accessories', 'Outerwear'],
      );

      final analysis = await InsightsRepository.instance.getDeadStockAnalysis(
        businessId: 'biz-test',
        thresholdDays: 90,
        preloadedSummary: summary,
      );

      expect(analysis.stagnantItems.length, equals(2));
      expect(analysis.totalStagnantUnits, equals(14));

      final itemA = analysis.stagnantItems.firstWhere((i) => i.sku == 'SS-RED-OS');
      expect(itemA.hasKnownCost, isTrue);
      expect(itemA.unitCostMinor, equals(50000));
      expect(itemA.valuationMinor, equals(500000)); // 10 units * 50000 paise = 500000 paise (₹5,000.00)
      expect(itemA.hasKnownAge, isTrue);

      final itemB = analysis.stagnantItems.firstWhere((i) => i.sku == 'CVJ-BLK-L');
      expect(itemB.hasKnownCost, isFalse);
      expect(itemB.unitCostMinor, isNull);
      expect(itemB.valuationMinor, isNull);
      expect(itemB.hasKnownAge, isFalse);

      // Total valuation reflects only KNOWN costs
      expect(analysis.totalKnownValuationMinor, equals(500000));
      expect(analysis.itemsMissingCostCount, equals(1));
      expect(analysis.hasUnrecordedCosts, isTrue);
    });

    testWidgets('2.3 DeadStockView renders Unrecorded for items missing cost and displays partial basis note', (tester) async {
      final mockData = DeadStockAnalysisModel(
        period: 'Past 90 Days (Stagnant)',
        thresholdDays: 90,
        totalStagnantUnits: 6,
        totalStagnantValue: 2500.0,
        totalKnownValuationMinor: 250000,
        itemsMissingCostCount: 1,
        hasUnrecordedCosts: true,
        categoryStagnantUnits: {'Dresses': 6},
        stagnantItems: const [
          DeadStockProductItem(
            productId: 'p-1',
            variantId: 'v-1',
            name: 'Vintage Cocktail Dress',
            sku: 'VCD-RED-S',
            category: 'Dresses',
            ageDays: 135,
            onHandQty: 4,
            numericValue: 2500.0,
            locationName: 'Flagship Store',
            unitCostMinor: 62500,
            valuationMinor: 250000,
            hasKnownCost: true,
            hasKnownAge: true,
          ),
          DeadStockProductItem(
            productId: 'p-2',
            variantId: 'v-2',
            name: 'Handmade Silk Kimono',
            sku: 'HSK-GLD-OS',
            category: 'Dresses',
            ageDays: 145,
            onHandQty: 2,
            numericValue: 0.0,
            locationName: 'Flagship Store',
            unitCostMinor: null, // Unrecorded cost
            valuationMinor: null,
            hasKnownCost: false,
            hasKnownAge: false, // Unrecorded age
          ),
        ],
        hasDeadStock: true,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DeadStockView(initialData: mockData),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vintage Cocktail Dress'), findsOneWidget);
      expect(find.text('Handmade Silk Kimono'), findsOneWidget);

      // Verify that unrecorded cost displays 'Unrecorded' in UI rather than ₹0.00
      expect(find.textContaining('Unrecorded'), findsWidgets);
      // Verify partial valuation basis subtitle in KPI card
      expect(find.textContaining('Known basis (1 unrecorded)'), findsOneWidget);
    });
  });

  // =========================================================================
  // Group 3: Demand Forecasting & Runout Estimation (Boundary 3)
  // =========================================================================
  group('Module 09 Stage 2: Deterministic Demand Forecast & Runout Estimation', () {
    test('3.1 Readiness check properly gates incomplete historical data', () {
      final repo = DemandForecastRepository();
      // Not enough observations or days
      final summary = repo.buildDeterministicForecast(
        businessId: 'biz-1',
        locationId: 'loc-1',
        productsList: [
          {'id': 'p1', 'name': 'P1'},
          {'id': 'p2', 'name': 'P2'},
          {'id': 'p3', 'name': 'P3'},
        ],
        variantsList: [
          {'id': 'v1', 'product_id': 'p1', 'sku': 'SKU1'},
        ],
        balancesList: [
          {'variant_id': 'v1', 'available_qty': 10},
        ],
        ledgerList: [],
        demandObservationsCount: 0,
        distinctDaysCount: 0,
      );

      // When ledger has no observations, demand is 0 and coverage is "No active demand"
      expect(summary.productsRequiringAttention.length, equals(1));
      final row = summary.productsRequiringAttention.first;
      expect(row.coverage, equals('No active demand'));
      expect(row.riskLevel, equals('Low Velocity'));
      expect(row.suggestedAction, equals('Monitor movement'));
    });

    test('3.2 Elapsed calendar days window W includes zero-sale days and nets returns', () {
      final repo = DemandForecastRepository();
      final refNow = DateTime(2026, 10, 27, 12, 0, 0);

      // 14 calendar days span: earliest Oct 14, latest Oct 27
      // Sales on Oct 14, Oct 20, Oct 27 (only 3 active days, but W = 14 elapsed calendar days)
      final ledger = [
        {'variant_id': 'v1', 'event_type': 'sale', 'quantity_delta': -10, 'occurred_at': '2026-10-14T10:00:00Z'},
        {'variant_id': 'v1', 'event_type': 'sale', 'quantity_delta': -15, 'occurred_at': '2026-10-20T10:00:00Z'},
        {'variant_id': 'v1', 'event_type': 'return', 'quantity_delta': 5, 'occurred_at': '2026-10-22T10:00:00Z'}, // 5 returned
        {'variant_id': 'v1', 'event_type': 'sale', 'quantity_delta': -14, 'occurred_at': '2026-10-27T10:00:00Z'},
      ];

      // Total sold: 10 + 15 + 14 = 39 units. Returned: 5 units.
      // Net demand: 39 - 5 = 34 units.
      // Window W: Oct 14 to Oct 27 = 14 elapsed calendar days.
      // Daily run-rate R_v: 34 / 14 = 2.42857 units/day.
      // Stock on hand: 12 units.
      // Runout days T_v: floor(12 / 2.42857) = floor(4.94) = 4 days.
      // 4 days <= 7 days -> Risk: "Critical", Action: "Reorder immediately".

      final summary = repo.buildDeterministicForecast(
        businessId: 'biz-1',
        locationId: 'loc-1',
        productsList: [
          {'id': 'p1', 'name': 'Classic White Oxford'},
        ],
        variantsList: [
          {'id': 'v1', 'product_id': 'p1', 'sku': 'CWO-WHT-L'},
        ],
        balancesList: [
          {'variant_id': 'v1', 'available_qty': 12},
        ],
        ledgerList: ledger,
        demandObservationsCount: 14,
        distinctDaysCount: 7,
        referenceNow: refNow,
      );

      expect(summary.isReady, isTrue);
      expect(summary.state, equals(ForecastUiState.loaded));
      expect(summary.productsRequiringAttention.length, equals(1));

      final row = summary.productsRequiringAttention.first;
      expect(row.sku, equals('CWO-WHT-L'));
      expect(row.currentStock, equals('12 units'));
      expect(row.coverage, equals('4 days'));
      expect(row.riskLevel, equals('Critical'));
      expect(row.suggestedAction, equals('Reorder immediately'));

      // Check honest labeling
      expect(summary.aiInsight, contains('Deterministic run-rate calculation'));
      expect(summary.aiInsight, contains('Not a statistical, machine-learning, or predictive AI model'));
    });

    test('3.3 Stockout (zero on-hand) triggers immediate Critical reorder', () {
      final repo = DemandForecastRepository();
      final refNow = DateTime(2026, 10, 27, 12, 0, 0);

      final ledger = [
        {'variant_id': 'v-stockout', 'event_type': 'sale', 'quantity_delta': -20, 'occurred_at': '2026-10-20T10:00:00Z'},
        {'variant_id': 'v-stockout', 'event_type': 'sale', 'quantity_delta': -10, 'occurred_at': '2026-10-27T10:00:00Z'},
      ];

      final summary = repo.buildDeterministicForecast(
        businessId: 'biz-1',
        locationId: 'loc-1',
        productsList: [
          {'id': 'p-out', 'name': 'Sold Out Blazer'},
        ],
        variantsList: [
          {'id': 'v-stockout', 'product_id': 'p-out', 'sku': 'SOB-BLK-40'},
        ],
        balancesList: [
          {'variant_id': 'v-stockout', 'available_qty': 0}, // 0 stock on hand
        ],
        ledgerList: ledger,
        demandObservationsCount: 14,
        distinctDaysCount: 7,
        referenceNow: refNow,
      );

      final row = summary.productsRequiringAttention.first;
      expect(row.coverage, equals('0 days (Stockout)'));
      expect(row.riskLevel, equals('Critical'));
      expect(row.suggestedAction, equals('Reorder immediately'));
    });

    test('3.4 Excess returns over sales safely clamps net demand to zero', () {
      final repo = DemandForecastRepository();
      final refNow = DateTime(2026, 10, 27, 12, 0, 0);

      final ledger = [
        {'variant_id': 'v-ret', 'event_type': 'sale', 'quantity_delta': -5, 'occurred_at': '2026-10-20T10:00:00Z'},
        {'variant_id': 'v-ret', 'event_type': 'return', 'quantity_delta': 10, 'occurred_at': '2026-10-25T10:00:00Z'}, // 10 returned
      ];

      final summary = repo.buildDeterministicForecast(
        businessId: 'biz-1',
        locationId: 'loc-1',
        productsList: [
          {'id': 'p-ret', 'name': 'Returned Floral Dress'},
        ],
        variantsList: [
          {'id': 'v-ret', 'product_id': 'p-ret', 'sku': 'RFD-PNK-S'},
        ],
        balancesList: [
          {'variant_id': 'v-ret', 'available_qty': 15},
        ],
        ledgerList: ledger,
        demandObservationsCount: 14,
        distinctDaysCount: 7,
        referenceNow: refNow,
      );

      final row = summary.productsRequiringAttention.first;
      // Net demand is clamped to 0, run-rate is 0, so coverage is "No active demand"
      expect(row.coverage, equals('No active demand'));
      expect(row.riskLevel, equals('Low Velocity'));
      expect(row.suggestedAction, equals('Monitor movement'));
    });

    testWidgets('3.5 DemandForecastView renders deterministic attention table offline', (tester) async {
      final initialSummary = DemandForecastSummary(
        state: ForecastUiState.loaded,
        businessId: 'biz-1',
        locationId: 'loc-1',
        productsCount: 3,
        variantsCount: 3,
        locationsCount: 1,
        inventoryBalancesCount: 3,
        ledgerRowsCount: 20,
        demandObservationsCount: 15,
        distinctDaysCount: 8,
        isReady: true,
        forecastedSales: '120 units / 30d',
        recommendedOrders: '2 styles',
        highRiskSkus: '1 styles',
        productsRequiringAttention: const [
          DemandForecastProductRow(
            name: 'Cashmere Cardigan Grey',
            sku: 'CCG-GRY-M',
            currentStock: '4 units',
            forecastDemand: '30 units / 30d',
            incoming: '—',
            coverage: '4 days',
            riskLevel: 'Critical',
            riskBg: Color(0xFFFEE2E2),
            riskColor: Color(0xFFDC2626),
            suggestedAction: 'Reorder immediately',
          ),
          DemandForecastProductRow(
            name: 'Slim Chino Navy',
            sku: 'SCN-NVY-32',
            currentStock: '20 units',
            forecastDemand: '40 units / 30d',
            incoming: '—',
            coverage: '15 days',
            riskLevel: 'Moderate',
            riskBg: Color(0xFFFEF3C7),
            riskColor: Color(0xFFD97706),
            suggestedAction: 'Review replenishment reorder',
          ),
        ],
        aiInsight: 'Deterministic run-rate calculation based on 14 elapsed calendar days of historical movement.',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DemandForecastView(initialSummary: initialSummary),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Products Requiring Attention'), findsOneWidget);
      expect(find.text('Cashmere Cardigan Grey'), findsOneWidget);
      expect(find.text('Slim Chino Navy'), findsOneWidget);
      expect(find.text('Critical'), findsOneWidget);
      expect(find.text('Moderate'), findsOneWidget);
      expect(find.text('Reorder immediately'), findsOneWidget);
      expect(find.text('Review replenishment reorder'), findsOneWidget);
    });
  });

  // =========================================================================
  // Group 4: Edge Cases & Regressions
  // =========================================================================
  group('Module 09 Stage 2: Edge Cases & Regressions', () {
    test('4.1 Multi-item runout ranking correctly sorts Critical ahead of Moderate and Adequate', () {
      final repo = DemandForecastRepository();
      final refNow = DateTime(2026, 10, 27, 12, 0, 0);

      // Ledger: 30 days window from Oct 1 to Oct 27 (27 days)
      final ledger = [
        // v-crit: sold 27 units in 27 days = 1 unit/day. Stock = 3. Runout = 3 days (Critical)
        {'variant_id': 'v-crit', 'event_type': 'sale', 'quantity_delta': -27, 'occurred_at': '2026-10-01T10:00:00Z'},
        // v-mod: sold 27 units in 27 days = 1 unit/day. Stock = 15. Runout = 15 days (Moderate)
        {'variant_id': 'v-mod', 'event_type': 'sale', 'quantity_delta': -27, 'occurred_at': '2026-10-01T10:00:00Z'},
        // v-adq: sold 27 units in 27 days = 1 unit/day. Stock = 60. Runout = 60 days (Adequate)
        {'variant_id': 'v-adq', 'event_type': 'sale', 'quantity_delta': -27, 'occurred_at': '2026-10-01T10:00:00Z'},
        // v-zero: 0 sales. Stock = 10. Runout = null (Low Velocity)
      ];

      final summary = repo.buildDeterministicForecast(
        businessId: 'biz-1',
        locationId: 'loc-1',
        productsList: [
          {'id': 'p-crit', 'name': 'Critical Item'},
          {'id': 'p-mod', 'name': 'Moderate Item'},
          {'id': 'p-adq', 'name': 'Adequate Item'},
          {'id': 'p-zero', 'name': 'Zero Demand Item'},
        ],
        variantsList: [
          {'id': 'v-crit', 'product_id': 'p-crit', 'sku': 'SKU-CRIT'},
          {'id': 'v-mod', 'product_id': 'p-mod', 'sku': 'SKU-MOD'},
          {'id': 'v-adq', 'product_id': 'p-adq', 'sku': 'SKU-ADQ'},
          {'id': 'v-zero', 'product_id': 'p-zero', 'sku': 'SKU-ZERO'},
        ],
        balancesList: [
          {'variant_id': 'v-crit', 'available_qty': 3},
          {'variant_id': 'v-mod', 'available_qty': 15},
          {'variant_id': 'v-adq', 'available_qty': 60},
          {'variant_id': 'v-zero', 'available_qty': 10},
        ],
        ledgerList: ledger,
        demandObservationsCount: 14,
        distinctDaysCount: 7,
        referenceNow: refNow,
      );

      final rows = summary.productsRequiringAttention;
      expect(rows.length, equals(4));
      // First must be Critical
      expect(rows[0].sku, equals('SKU-CRIT'));
      expect(rows[0].riskLevel, equals('Critical'));
      // Second must be Moderate
      expect(rows[1].sku, equals('SKU-MOD'));
      expect(rows[1].riskLevel, equals('Moderate'));
      // Third must be Adequate
      expect(rows[2].sku, equals('SKU-ADQ'));
      expect(rows[2].riskLevel, equals('Adequate'));
      // Fourth must be Low Velocity
      expect(rows[3].sku, equals('SKU-ZERO'));
      expect(rows[3].riskLevel, equals('Low Velocity'));
    });
  });

  // =========================================================================
  // Group 5: Mock-Transport & Actual Repository Loaders (Offline Verification)
  // =========================================================================
  group('Module 09 Stage 2: Mock-Transport & Actual Repository Loaders', () {
    test('5.1 Cross-location isolation: movement at Location B does not reset inactivity at Location A', () async {
      final now = DateTime.now();
      final stockInDateNorth = now.subtract(const Duration(days: 150)).toIso8601String();
      final recentSaleDateSouth = now.subtract(const Duration(days: 1)).toIso8601String();

      final productsData = [
        {'id': 'p1', 'name': 'Linen Tunic', 'category_id': 'c1', 'created_at': stockInDateNorth},
      ];
      final categoriesData = [
        {'id': 'c1', 'name': 'Apparel'},
      ];
      final locationsData = [
        {'id': 'loc-north', 'name': 'North Store'},
        {'id': 'loc-south', 'name': 'South Store'},
      ];
      final variantsData = [
        {
          'id': 'v1',
          'product_id': 'p1',
          'sku': 'LT-WHT-M',
          'cost_price_cents': 40000,
          'retail_price_cents': 80000,
          'created_at': stockInDateNorth,
        },
      ];
      final balancesData = [
        {'id': 'b1', 'location_id': 'loc-north', 'variant_id': 'v1', 'available_qty': 10},
        {'id': 'b2', 'location_id': 'loc-south', 'variant_id': 'v1', 'available_qty': 5},
      ];
      final ledgerData = [
        // Location North: initial receipt 150 days ago, zero movements since
        {
          'id': 'l1',
          'variant_id': 'v1',
          'location_id': 'loc-north',
          'event_type': 'purchase',
          'quantity_delta': 10,
          'occurred_at': stockInDateNorth,
        },
        // Location South: active sale yesterday
        {
          'id': 'l2',
          'variant_id': 'v1',
          'location_id': 'loc-south',
          'event_type': 'sale',
          'quantity_delta': -2,
          'occurred_at': recentSaleDateSouth,
        },
      ];

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/categories')) return _mockJson(categoriesData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/inventory_balances')) {
          final loc = req.url.queryParameters['location_id'];
          if (loc != null && loc.startsWith('eq.')) {
            final locId = loc.substring(3);
            return _mockJson(balancesData.where((b) => b['location_id'] == locId).toList(), 200, req);
          }
          return _mockJson(balancesData, 200, req);
        }
        if (path.endsWith('/inventory_ledger')) {
          final loc = req.url.queryParameters['location_id'];
          if (loc != null && loc.startsWith('eq.')) {
            final locId = loc.substring(3);
            return _mockJson(ledgerData.where((l) => l['location_id'] == locId).toList(), 200, req);
          }
          return _mockJson(ledgerData, 200, req);
        }
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockAgeingRepository(client: client, businessId: 'biz-test');

      // 1. Scoped query for loc-north
      final summaryNorth = await repo.loadStockAgeing(locationId: 'loc-north');
      expect(summaryNorth.items.length, equals(1));
      final itemNorth = summaryNorth.items.first;
      expect(itemNorth.location, equals('North Store'));
      // Inactivity must reflect 150 days elapsed, NOT 1 day from South!
      expect(itemNorth.inactivityDays! >= 149, isTrue);

      // Verify dead stock analysis accurately flags loc-north as stagnant (>90 days)
      final deadStockNorth = await InsightsRepository(client: client).getDeadStockAnalysis(
        businessId: 'biz-test',
        locationId: 'loc-north',
        thresholdDays: 90,
      );
      expect(deadStockNorth.stagnantItems.length, equals(1));
      expect(deadStockNorth.stagnantItems.first.ageDays >= 149, isTrue);

      // 2. Scoped query for loc-south
      final summarySouth = await repo.loadStockAgeing(locationId: 'loc-south');
      expect(summarySouth.items.length, equals(1));
      final itemSouth = summarySouth.items.first;
      expect(itemSouth.location, equals('South Store'));
      // Inactivity must reflect 1 day elapsed
      expect(itemSouth.inactivityDays! <= 2, isTrue);

      // Verify dead stock analysis rejects loc-south (inactivity < 90 days)
      final deadStockSouth = await InsightsRepository(client: client).getDeadStockAnalysis(
        businessId: 'biz-test',
        locationId: 'loc-south',
        thresholdDays: 90,
      );
      expect(deadStockSouth.stagnantItems, isEmpty);
      expect(deadStockSouth.hasDeadStock, isFalse);

      // 3. All-locations query: both items maintain distinct inactivity
      final summaryAll = await repo.loadStockAgeing();
      expect(summaryAll.items.length, equals(2));
      final allNorth = summaryAll.items.firstWhere((i) => i.location == 'North Store');
      final allSouth = summaryAll.items.firstWhere((i) => i.location == 'South Store');
      expect(allNorth.inactivityDays! >= 149, isTrue);
      expect(allSouth.inactivityDays! <= 2, isTrue);
    });

    test('5.2 Pagination beyond one server page retrieves all records deterministically', () async {
      // Create 1050 products to trigger 2 pages (page 1: 1000, page 2: 50)
      final productsData = List.generate(
        1050,
        (i) => {
          'id': 'p-$i',
          'name': 'Product $i',
          'category_id': 'c1',
          'status': 'active',
          'created_at': '2026-01-01T00:00:00Z',
        },
      );
      final categoriesData = [
        {'id': 'c1', 'name': 'Apparel'},
      ];
      final locationsData = [
        {'id': 'loc-1', 'name': 'Main Hub'},
      ];

      int productsPageRequests = 0;
      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) {
          productsPageRequests++;
          return _mockJson(productsData, 200, req);
        }
        if (path.endsWith('/categories')) return _mockJson(categoriesData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson([], 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson([], 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson([], 200, req);
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockAgeingRepository(client: client, businessId: 'biz-test');

      final summary = await repo.loadStockAgeing();
      // Verified that loader made at least 2 paged requests to fetch 1050 products
      expect(productsPageRequests, greaterThanOrEqualTo(2));
      // Empty variants gracefully yields empty summary without error
      expect(summary.items, isEmpty);
    });

    test('5.3 Incomplete fetch failure triggers clean error and forbids partial reports', () async {
      final productsData = List.generate(
        1050,
        (i) => {'id': 'p-$i', 'name': 'Product $i', 'status': 'active'},
      );

      int requestCount = 0;
      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) {
          requestCount++;
          if (requestCount == 1) {
            // Page 1 succeeds
            return _mockJson(productsData, 200, req);
          } else {
            // Page 2 fails with 500 Internal Server Error
            return http.Response('Internal Database Error', 500);
          }
        }
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);

      // StockAgeingRepository must throw and not return partial data
      final ageingRepo = StockAgeingRepository(client: client, businessId: 'biz-test');
      expect(
        () async => await ageingRepo.loadStockAgeing(),
        throwsA(anything),
      );

      // DemandForecastRepository must catch and return ForecastUiState.error
      final forecastRepo = DemandForecastRepository(client: client);
      final forecastSummary = await forecastRepo.loadDemandForecast(businessId: 'biz-test');
      expect(forecastSummary.state, equals(ForecastUiState.error));
      expect(forecastSummary.isReady, isFalse);
      expect(forecastSummary.productsRequiringAttention, isEmpty);
      expect(forecastSummary.errorMessage, contains('Unable to query forecast parameters'));
    });

    test('5.4 Idle-tail days: trailing zero-sale days dilute run-rate and non-demand events are excluded', () async {
      final refDate = DateTime(2026, 10, 31, 12, 0, 0);

      final productsData = [
        {'id': 'p1', 'name': 'Silk Shirt', 'status': 'active'},
        {'id': 'p2', 'name': 'Linen Pant', 'status': 'active'},
        {'id': 'p3', 'name': 'Cotton Tee', 'status': 'active'},
      ];
      final variantsData = [
        {'id': 'v1', 'product_id': 'p1', 'sku': 'SS-01', 'retail_price_cents': 500000},
        {'id': 'v2', 'product_id': 'p2', 'sku': 'LP-01', 'retail_price_cents': 400000},
        {'id': 'v3', 'product_id': 'p3', 'sku': 'CT-01', 'retail_price_cents': 200000},
      ];
      final locationsData = [
        {'id': 'loc-1', 'name': 'Flagship'},
      ];
      final balancesData = [
        {'id': 'b1', 'location_id': 'loc-1', 'variant_id': 'v1', 'available_qty': 10},
        {'id': 'b2', 'location_id': 'loc-1', 'variant_id': 'v2', 'available_qty': 10},
        {'id': 'b3', 'location_id': 'loc-1', 'variant_id': 'v3', 'available_qty': 10},
      ];

      // Earliest sale was Oct 1. Last sale was Oct 11. RefDate is Oct 31.
      // Trailing zero-sale days: Oct 12 to Oct 31 (20 days of zero sales).
      // Window W = Oct 1 to Oct 31 = 31 elapsed calendar days.
      // In addition, an unrelated purchase on Sep 1 must NOT change the window start from Oct 1 to Sep 1!
      final ledgerData = [
        // Non-demand purchase 60 days ago
        {'id': 'l0', 'variant_id': 'v1', 'event_type': 'purchase', 'quantity_delta': 100, 'occurred_at': '2026-09-01T10:00:00Z'},
        // 14 demand observations on Oct 1 through Oct 11
        for (int i = 1; i <= 14; i++)
          {
            'id': 'l-$i',
            'variant_id': 'v1',
            'event_type': 'sale',
            'quantity_delta': -2, // total 28 units sold across 14 events
            'occurred_at': '2026-10-${(i % 10 + 1).toString().padLeft(2, '0')}T10:00:00Z',
          },
        // Future event (Nov 5) which must be strictly excluded
        {'id': 'l-future', 'variant_id': 'v1', 'event_type': 'sale', 'quantity_delta': -50, 'occurred_at': '2026-11-05T10:00:00Z'},
      ];

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/categories')) return _mockJson([], 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson(ledgerData, 200, req);
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = DemandForecastRepository(client: client);

      final summary = await repo.loadDemandForecast(
        businessId: 'biz-test',
        referenceDate: refDate,
      );

      expect(summary.isReady, isTrue);
      expect(summary.state, equals(ForecastUiState.loaded));

      // Window should be Oct 1 to Oct 31 = 31 days (including the 20 idle trailing days)
      expect(summary.aiInsight, contains('31 elapsed calendar days'));

      final row = summary.productsRequiringAttention.firstWhere((r) => r.sku == 'SS-01');
      // 28 units / 31 days = 0.903 units/day.
      // Stock = 10 units. Runout = floor(10 / 0.903) = 11 days (Moderate risk).
      expect(row.coverage, equals('11 days'));
      expect(row.riskLevel, equals('Moderate'));
    });

    test('5.5 Truthful missing history handling without synthetic fallback', () async {
      final productsData = [
        {'id': 'p-orphan', 'name': 'Unrecorded Item', 'category_id': 'c1', 'created_at': null},
      ];
      final categoriesData = [
        {'id': 'c1', 'name': 'General'},
      ];
      final locationsData = [
        {'id': 'loc-1', 'name': 'Warehouse 1'},
      ];
      final variantsData = [
        {
          'id': 'v-orphan',
          'product_id': 'p-orphan',
          'sku': 'SKU-ORPHAN',
          'cost_price_cents': null, // Missing cost
          'retail_price_cents': null, // Missing retail
          'created_at': null, // Missing catalog date
        },
      ];
      final balancesData = [
        {'id': 'b1', 'location_id': 'loc-1', 'variant_id': 'v-orphan', 'available_qty': 7},
      ];

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/categories')) return _mockJson(categoriesData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson([], 200, req); // Zero ledger movements
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockAgeingRepository(client: client, businessId: 'biz-test');

      final summary = await repo.loadStockAgeing();
      expect(summary.items.length, equals(1));
      final item = summary.items.first;

      // History is truthful: unknown age & inactivity
      expect(item.hasKnownAge, isFalse);
      expect(item.hasKnownInactivity, isFalse);
      expect(item.hasCostPrice, isFalse);
      expect(item.valueFormatted, equals('₹0'));
      expect(item.getFormattedValueForBasis('Cost Basis'), equals('₹0 (Unrecorded)'));

      // Dead stock analysis refuses to confirm items with unknown movement inactivity
      final deadStockUnknown = await InsightsRepository(client: client).getDeadStockAnalysis(
        businessId: 'biz-test',
        thresholdDays: 0,
      );
      expect(deadStockUnknown.stagnantItems, isEmpty);
      expect(deadStockUnknown.hasDeadStock, isFalse);

      // When confirmed receipt exists with missing cost:
      final confirmedItem = StockAgeingItem(
        productId: 'p-orphan',
        variantId: 'v-orphan',
        name: 'Confirmed Orphan',
        sku: 'SKU-ORPHAN',
        category: 'Uncategorized',
        ageDays: 100,
        receiptAgeDays: 100,
        inactivityDays: 100,
        hasKnownAge: true,
        hasKnownInactivity: true,
        qty: 7,
        numericValue: 0.0,
        valueFormatted: '₹0',
        location: 'Warehouse 1',
        riskLevel: 'Aging',
        riskBg: const Color(0xFFFFEDD5),
        riskColor: const Color(0xFFC2410C),
        monthlyCarryingCost: '—',
        aiSuggestion: 'Review',
        costPriceCents: null,
        retailPriceCents: null,
        hasCostPrice: false,
      );
      final confirmedSummary = StockAgeingSummary(
        items: [confirmedItem],
        totalValue: 0,
        totalUnits: 7,
        trackedSkus: 1,
        bucket0to30Value: 0,
        bucket31to90Value: 0,
        bucket91to180Value: 0,
        bucket180PlusValue: 0,
        categoryDistribution: const {},
        categories: const ['All Categories'],
        itemsMissingCost: 1,
      );

      final deadStockConfirmed = await InsightsRepository(client: client).getDeadStockAnalysis(
        businessId: 'biz-test',
        thresholdDays: 90,
        preloadedSummary: confirmedSummary,
      );
      expect(deadStockConfirmed.stagnantItems.length, equals(1));
      final deadItem = deadStockConfirmed.stagnantItems.first;
      expect(deadItem.hasKnownCost, isFalse);
      expect(deadItem.unitCostMinor, isNull);
      expect(deadItem.valuationMinor, isNull);
      expect(deadStockConfirmed.hasUnrecordedCosts, isTrue);
    });

    test('5.6 Inactive products excluded from forecast readiness and attention table', () async {
      // 2 active products + 2 draft products = 4 total, but active < 3
      final productsDataUnderThreshold = [
        {'id': 'p1', 'name': 'Active 1', 'status': 'active'},
        {'id': 'p2', 'name': 'Active 2', 'status': 'active'},
        {'id': 'p3', 'name': 'Draft 3', 'status': 'draft'},
        {'id': 'p4', 'name': 'Draft 4', 'status': 'draft'},
      ];
      final variantsData = [
        {'id': 'v1', 'product_id': 'p1', 'sku': 'SKU-1', 'retail_price_cents': 10000},
        {'id': 'v2', 'product_id': 'p2', 'sku': 'SKU-2', 'retail_price_cents': 10000},
        {'id': 'v3', 'product_id': 'p3', 'sku': 'SKU-3', 'retail_price_cents': 10000},
      ];
      final locationsData = [
        {'id': 'loc-1', 'name': 'Store'},
      ];
      final balancesData = [
        {'id': 'b1', 'location_id': 'loc-1', 'variant_id': 'v1', 'available_qty': 10},
        {'id': 'b2', 'location_id': 'loc-1', 'variant_id': 'v2', 'available_qty': 10},
        {'id': 'b3', 'location_id': 'loc-1', 'variant_id': 'v3', 'available_qty': 10},
      ];
      final ledgerData = [
        for (int i = 1; i <= 14; i++)
          {
            'id': 'l-$i',
            'variant_id': 'v1',
            'event_type': 'sale',
            'quantity_delta': -1,
            'occurred_at': '2026-10-${(i % 10 + 1).toString().padLeft(2, '0')}T10:00:00Z',
          },
      ];

      final transportUnder = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsDataUnderThreshold, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson(ledgerData, 200, req);
        return http.Response('Not found', 404);
      });

      final clientUnder = _InjectedSupabaseClient(transport: transportUnder);
      final repoUnder = DemandForecastRepository(client: clientUnder);

      final summaryUnder = await repoUnder.loadDemandForecast(businessId: 'biz-test');
      // Under threshold: catalogReady is false because active products < 3
      expect(summaryUnder.isReady, isFalse);
      expect(summaryUnder.state, equals(ForecastUiState.insufficientData));
      final catalogCondition = summaryUnder.readinessConditions.firstWhere((c) => c.title == 'Product catalog created');
      expect(catalogCondition.isMet, isFalse);

      // Now add 3rd active product: active products = 3
      final productsDataMet = [
        ...productsDataUnderThreshold.sublist(0, 2),
        {'id': 'p-new', 'name': 'Active 3', 'status': 'active'},
        productsDataUnderThreshold[2], // draft
      ];
      final variantsDataMet = [
        ...variantsData,
        {'id': 'v-new', 'product_id': 'p-new', 'sku': 'SKU-NEW', 'retail_price_cents': 10000},
      ];
      final balancesDataMet = [
        ...balancesData,
        {'id': 'b-new', 'location_id': 'loc-1', 'variant_id': 'v-new', 'available_qty': 5},
      ];

      final transportMet = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsDataMet, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsDataMet, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesDataMet, 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson(ledgerData, 200, req);
        return http.Response('Not found', 404);
      });

      final clientMet = _InjectedSupabaseClient(transport: transportMet);
      final repoMet = DemandForecastRepository(client: clientMet);

      final summaryMet = await repoMet.loadDemandForecast(businessId: 'biz-test');
      expect(summaryMet.isReady, isTrue);
      expect(summaryMet.state, equals(ForecastUiState.loaded));

      // In attention table: draft product variant (SKU-3) must be EXCLUDED
      final skus = summaryMet.productsRequiringAttention.map((r) => r.sku).toList();
      expect(skus.contains('SKU-1'), isTrue);
      expect(skus.contains('SKU-2'), isTrue);
      expect(skus.contains('SKU-NEW'), isTrue);
      expect(skus.contains('SKU-3'), isFalse); // Draft product variant strictly excluded!
    });

    test('5.7 Truthful offline fallback behavior without client returns empty or verified cache', () async {
      StockAgeingRepository.clearCacheForTesting();
      final repoNoClient = StockAgeingRepository();

      // 1. Without connection, without local cache and with business scope
      final summaryEmpty = await repoNoClient.loadStockAgeing(businessId: 'biz-test');
      expect(summaryEmpty.items, isEmpty);
      expect(summaryEmpty.totalValue, equals(0));
      expect(summaryEmpty.totalUnits, equals(0));
      expect(summaryEmpty.isUnavailable, isTrue);
      expect(summaryEmpty.isVerifiedEmpty, isFalse);

      final cachedItem = const StockAgeingItem(
        productId: 'p-cached',
        variantId: 'v-cached',
        name: 'Cached Oxford',
        sku: 'CO-01',
        category: 'Shirts',
        ageDays: 60,
        qty: 15,
        numericValue: 3000.0,
        valueFormatted: '₹3,000',
        location: 'Local Boutique',
        riskLevel: 'Active',
        riskBg: Color(0xFFFEF3C7),
        riskColor: Color(0xFFB45309),
        monthlyCarryingCost: '₹54 / mo',
        aiSuggestion: 'Monitor weekly',
      );

      // Populate valid test cache
      StockAgeingRepository.setLocalStockForTesting(
        'biz-test::loc-cached',
        [cachedItem],
        businessId: 'biz-test',
        locationId: 'loc-cached',
        isCoverageQualified: true,
      );

      // 2. Negative test: Missing effective business ID before reading cache
      // Calling without businessId (null or empty) must return unavailable without reading cached stock
      final summaryNoBiz = await repoNoClient.loadStockAgeing(locationId: 'loc-cached');
      expect(summaryNoBiz.isUnavailable, isTrue);
      expect(summaryNoBiz.items, isEmpty);

      final summaryEmptyBiz = await repoNoClient.loadStockAgeing(businessId: '', locationId: 'loc-cached');
      expect(summaryEmptyBiz.isUnavailable, isTrue);
      expect(summaryEmptyBiz.items, isEmpty);

      final summaryWhitespaceBiz = await repoNoClient.loadStockAgeing(businessId: '   ', locationId: 'loc-cached');
      expect(summaryWhitespaceBiz.isUnavailable, isTrue);
      expect(summaryWhitespaceBiz.items, isEmpty);

      // 3. Negative test: Missing cached business metadata
      StockAgeingRepository.setLocalStockForTesting(
        'biz-test::loc-no-biz',
        [cachedItem],
        businessId: '',
        locationId: 'loc-no-biz',
        isCoverageQualified: true,
      );
      final summaryMissingBizMeta = await repoNoClient.loadStockAgeing(
        businessId: 'biz-test',
        locationId: 'loc-no-biz',
      );
      expect(summaryMissingBizMeta.isUnavailable, isTrue);
      expect(summaryMissingBizMeta.items, isEmpty);

      // 4. Negative test: Missing cached location metadata
      StockAgeingRepository.setLocalStockForTesting(
        'biz-test::missing-loc',
        [cachedItem],
        businessId: 'biz-test',
        locationId: null,
        isCoverageQualified: true,
      );
      final summaryMissingLocMeta = await repoNoClient.loadStockAgeing(
        businessId: 'biz-test',
        locationId: 'missing-loc',
      );
      expect(summaryMissingLocMeta.isUnavailable, isTrue);
      expect(summaryMissingLocMeta.items, isEmpty);

      StockAgeingRepository.setLocalStockForTesting(
        'biz-test::empty-loc',
        [cachedItem],
        businessId: 'biz-test',
        locationId: '',
        isCoverageQualified: true,
      );
      final summaryEmptyLocMeta = await repoNoClient.loadStockAgeing(
        businessId: 'biz-test',
        locationId: 'empty-loc',
      );
      expect(summaryEmptyLocMeta.isUnavailable, isTrue);
      expect(summaryEmptyLocMeta.items, isEmpty);

      // 5. Positive test: With exact business and normalized location matches
      final summaryCached = await repoNoClient.loadStockAgeing(
        businessId: 'biz-test',
        locationId: 'loc-cached',
      );
      expect(summaryCached.items.length, equals(1));
      expect(summaryCached.items.first.sku, equals('CO-01'));
      expect(summaryCached.totalUnits, equals(15));
      expect(summaryCached.totalValue, equals(3000.0));
      expect(summaryCached.isUnavailable, isFalse);
      expect(summaryCached.isCoverageQualified, isTrue);
      expect(summaryCached.cacheScope, equals('biz-test::loc-cached'));

      // Normalized location query with surrounding whitespace matches
      final summaryTrimmed = await repoNoClient.loadStockAgeing(
        businessId: 'biz-test',
        locationId: '  loc-cached  ',
      );
      expect(summaryTrimmed.isUnavailable, isFalse);
      expect(summaryTrimmed.items.length, equals(1));

      // Normalized all-locations cache
      StockAgeingRepository.setLocalStockForTesting(
        'biz-test::all',
        [cachedItem],
        businessId: 'biz-test',
        locationId: 'all',
        isCoverageQualified: true,
      );
      final summaryAll = await repoNoClient.loadStockAgeing(
        businessId: 'biz-test',
        locationId: 'all',
      );
      expect(summaryAll.isUnavailable, isFalse);
      expect(summaryAll.items.length, equals(1));
    });

    test('5.8 Later-page ledger movements correctly reset inactivity across pagination', () async {
      final now = DateTime.now();
      final oldStockIn = now.subtract(const Duration(days: 120)).toIso8601String();
      final recentSale = now.subtract(const Duration(days: 2)).toIso8601String();

      final productsData = [
        {'id': 'p1', 'name': 'Paged Linen', 'category_id': 'c1', 'created_at': oldStockIn},
      ];
      final categoriesData = [{'id': 'c1', 'name': 'Apparel'}];
      final locationsData = [{'id': 'loc-north', 'name': 'North Store'}];
      final variantsData = [
        {'id': 'v1', 'product_id': 'p1', 'sku': 'PL-01', 'cost_price_cents': 50000, 'retail_price_cents': 90000, 'created_at': oldStockIn, 'status': 'active'},
      ];
      final balancesData = [
        {'id': 'b1', 'location_id': 'loc-north', 'variant_id': 'v1', 'available_qty': 10},
      ];

      // Ledger has 15 older entries on page 1, and the recent sale on page 2 (with serverCap = 10)
      final List<Map<String, dynamic>> ledgerData = [];
      for (int i = 0; i < 15; i++) {
        ledgerData.add({
          'id': 'l-old-$i',
          'variant_id': 'v1',
          'location_id': 'loc-north',
          'event_type': 'adjustment',
          'quantity_delta': 1,
          'occurred_at': now.subtract(Duration(days: 120 - i)).toIso8601String(),
        });
      }
      ledgerData.add({
        'id': 'l-recent',
        'variant_id': 'v1',
        'location_id': 'loc-north',
        'event_type': 'sale',
        'quantity_delta': -1,
        'occurred_at': recentSale,
      });

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/categories')) return _mockJson(categoriesData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) {
          return _mockJson(ledgerData, 200, req, 10);
        }
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockAgeingRepository(client: client, businessId: 'biz-test');
      final summary = await repo.loadStockAgeing(locationId: 'loc-north');

      expect(summary.items.length, equals(1));
      final item = summary.items.first;
      expect(item.receiptAgeDays, greaterThanOrEqualTo(119));
      expect(item.inactivityDays, lessThanOrEqualTo(3));
      expect(item.hasKnownInactivity, isTrue);
    });

    test('5.9 Server cap below requested size is detected and paginated to completeness', () async {
      final List<Map<String, dynamic>> productsData = List.generate(
        25,
        (i) => {'id': 'p$i', 'name': 'Item $i', 'category_id': 'c1', 'created_at': '2026-01-01T00:00:00Z'},
      );
      final categoriesData = [{'id': 'c1', 'name': 'Apparel'}];
      final locationsData = [{'id': 'loc-1', 'name': 'Store 1'}];
      final List<Map<String, dynamic>> variantsData = List.generate(
        25,
        (i) => {'id': 'v$i', 'product_id': 'p$i', 'sku': 'SKU-$i', 'cost_price_cents': 10000, 'retail_price_cents': 20000, 'status': 'active'},
      );
      final List<Map<String, dynamic>> balancesData = List.generate(
        25,
        (i) => {'id': 'b$i', 'location_id': 'loc-1', 'variant_id': 'v$i', 'available_qty': 5},
      );

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req, 10);
        if (path.endsWith('/categories')) return _mockJson(categoriesData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req, 10);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req, 10);
        if (path.endsWith('/inventory_ledger')) return _mockJson([], 200, req);
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockAgeingRepository(client: client, businessId: 'biz-test');
      final summary = await repo.loadStockAgeing();

      expect(summary.items.length, equals(25));
      expect(summary.totalUnits, equals(125));
    });

    test('5.10 Cap exhaustion triggers fail-closed StateError rather than partial report', () async {
      final endlessProducts = List.generate(
        600,
        (i) => {'id': 'p$i', 'name': 'Endless Item $i', 'category_id': 'c1', 'created_at': '2026-01-01T00:00:00Z'},
      );

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) {
          return _mockJson(endlessProducts, 200, req, 10);
        }
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockAgeingRepository(client: client, businessId: 'biz-test');

      expect(
        () async => await repo.loadStockAgeing(),
        throwsA(isA<StateError>()),
      );
    });

    test('5.11 Independent second-page failure in StockAgeingRepository fails closed', () async {
      int productPageCount = 0;
      final products = List.generate(
        20,
        (i) => {'id': 'p$i', 'name': 'Item $i', 'category_id': 'c1', 'created_at': '2026-01-01T00:00:00Z'},
      );

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) {
          productPageCount++;
          if (productPageCount == 1) {
            return _mockJson(products, 200, req, 10);
          } else {
            return http.Response('Internal Error on Page 2', 500);
          }
        }
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = StockAgeingRepository(client: client, businessId: 'biz-test');

      expect(
        () async => await repo.loadStockAgeing(),
        throwsA(anything),
      );
    });

    test('5.12 Independent second-page failure in DemandForecastRepository fails closed', () async {
      final productsData = [
        {'id': 'p1', 'name': 'P1', 'status': 'active'},
        {'id': 'p2', 'name': 'P2', 'status': 'active'},
        {'id': 'p3', 'name': 'P3', 'status': 'active'},
      ];
      final variantsData = [
        {'id': 'v1', 'product_id': 'p1', 'sku': 'S1', 'retail_price_cents': 1000, 'status': 'active'},
        {'id': 'v2', 'product_id': 'p2', 'sku': 'S2', 'retail_price_cents': 1000, 'status': 'active'},
        {'id': 'v3', 'product_id': 'p3', 'sku': 'S3', 'retail_price_cents': 1000, 'status': 'active'},
      ];
      final locationsData = [{'id': 'loc-1', 'name': 'Store 1'}];
      final balancesData = [{'id': 'b1', 'location_id': 'loc-1', 'variant_id': 'v1', 'available_qty': 10}];

      final ledgerEntries = List.generate(
        20,
        (i) => {
          'id': 'l$i',
          'variant_id': 'v1',
          'location_id': 'loc-1',
          'event_type': 'sale',
          'quantity_delta': -1,
          'occurred_at': '2026-10-${(i % 25 + 1).toString().padLeft(2, '0')}T10:00:00Z',
        },
      );

      int ledgerPage = 0;
      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) {
          ledgerPage++;
          if (ledgerPage == 1) {
            return _mockJson(ledgerEntries, 200, req, 10);
          } else {
            return http.Response('Ledger Page 2 Error', 500);
          }
        }
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = DemandForecastRepository(client: client);
      final summary = await repo.loadDemandForecast(businessId: 'biz-test');

      expect(summary.state, equals(ForecastUiState.error));
      expect(summary.isReady, isFalse);
      expect(summary.productsRequiringAttention, isEmpty);
    });

    test('5.13 Catalogue-created age is explicitly estimated and does NOT establish confirmed dead stock', () async {
      final now = DateTime.now();
      final createdOld = now.subtract(const Duration(days: 150)).toIso8601String();

      final productsData = [
        {'id': 'p-unmoved', 'name': 'Catalog Item Only', 'category_id': 'c1', 'created_at': createdOld},
      ];
      final categoriesData = [{'id': 'c1', 'name': 'Apparel'}];
      final locationsData = [{'id': 'loc-1', 'name': 'Main'}];
      final variantsData = [
        {'id': 'v-unmoved', 'product_id': 'p-unmoved', 'sku': 'UNMOVED-01', 'cost_price_cents': 20000, 'retail_price_cents': 40000, 'created_at': createdOld},
      ];
      final balancesData = [
        {'id': 'b-unmoved', 'location_id': 'loc-1', 'variant_id': 'v-unmoved', 'available_qty': 8},
      ];
      final ledgerData = <Map<String, dynamic>>[];

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/categories')) return _mockJson(categoriesData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson(ledgerData, 200, req);
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final stockRepo = StockAgeingRepository(client: client, businessId: 'biz-test');
      final stockSummary = await stockRepo.loadStockAgeing();

      expect(stockSummary.items.length, equals(1));
      final item = stockSummary.items.first;
      expect(item.isAgeEstimated, isTrue);
      expect(item.hasKnownAge, isFalse);
      expect(item.hasKnownInactivity, isFalse);

      final insightsRepo = InsightsRepository(client: client);
      final deadStock = await insightsRepo.getDeadStockAnalysis(
        businessId: 'biz-test',
        thresholdDays: 90,
        preloadedSummary: stockSummary,
      );
      expect(deadStock.stagnantItems, isEmpty);
      expect(deadStock.hasDeadStock, isFalse);
    });

    test('5.14 Scoped cache with metadata and strict rejection of unscoped all fallback', () async {
      final repoNoClient = StockAgeingRepository();

      final cachedItemNorth = const StockAgeingItem(
        productId: 'p-north',
        variantId: 'v-north',
        name: 'North Stock',
        sku: 'NS-01',
        category: 'Suits',
        ageDays: 45,
        qty: 10,
        numericValue: 5000.0,
        valueFormatted: '₹5,000',
        location: 'North Boutique',
        riskLevel: 'Active',
        riskBg: Color(0xFFFEF3C7),
        riskColor: Color(0xFFB45309),
        monthlyCarryingCost: '₹90 / mo',
        aiSuggestion: 'Monitor',
      );

      StockAgeingRepository.setLocalStockForTesting(
        'biz-1::loc-north',
        [cachedItemNorth],
        businessId: 'biz-1',
        locationId: 'loc-north',
        isCoverageQualified: true,
      );

      // Querying loc-north returns qualified scoped cache
      final summaryNorth = await repoNoClient.loadStockAgeing(
        businessId: 'biz-1',
        locationId: 'loc-north',
      );
      expect(summaryNorth.items.length, equals(1));
      expect(summaryNorth.isUnavailable, isFalse);
      expect(summaryNorth.isCoverageQualified, isTrue);
      expect(summaryNorth.cacheScope, equals('biz-1::loc-north'));

      // Querying loc-south without cache must NOT fall back to unscoped 'all' or loc-north
      final summarySouth = await repoNoClient.loadStockAgeing(
        businessId: 'biz-1',
        locationId: 'loc-south',
      );
      expect(summarySouth.isUnavailable, isTrue);
      expect(summarySouth.isCoverageQualified, isFalse);
      expect(summarySouth.items, isEmpty);
    });

    test('5.15 Forecast history filtered to eligible active variants before readiness and demand totals', () async {
      final productsData = [
        {'id': 'p1', 'name': 'Active Silk Shirt', 'status': 'active'},
        {'id': 'p2', 'name': 'Active Linen Pant', 'status': 'active'},
        {'id': 'p3', 'name': 'Inactive Winter Coat', 'status': 'inactive'},
      ];
      final variantsData = [
        {'id': 'v1', 'product_id': 'p1', 'sku': 'ACT-1', 'retail_price_cents': 2000, 'status': 'active'},
        {'id': 'v2', 'product_id': 'p2', 'sku': 'ACT-2', 'retail_price_cents': 2000, 'status': 'active'},
        {'id': 'v3', 'product_id': 'p3', 'sku': 'INACT-3', 'retail_price_cents': 5000, 'status': 'inactive'},
      ];
      final locationsData = [{'id': 'loc-1', 'name': 'Store 1'}];
      final balancesData = [
        {'id': 'b1', 'location_id': 'loc-1', 'variant_id': 'v1', 'available_qty': 10},
        {'id': 'b2', 'location_id': 'loc-1', 'variant_id': 'v2', 'available_qty': 10},
      ];

      final List<Map<String, dynamic>> ledgerData = [];
      for (int i = 0; i < 30; i++) {
        ledgerData.add({
          'id': 'l-inact-$i',
          'variant_id': 'v3',
          'location_id': 'loc-1',
          'event_type': 'sale',
          'quantity_delta': -1,
          'occurred_at': '2026-10-${(i % 25 + 1).toString().padLeft(2, '0')}T10:00:00Z',
        });
      }
      ledgerData.add({
        'id': 'l-act-1',
        'variant_id': 'v1',
        'location_id': 'loc-1',
        'event_type': 'sale',
        'quantity_delta': -1,
        'occurred_at': '2026-10-20T10:00:00Z',
      });
      ledgerData.add({
        'id': 'l-act-2',
        'variant_id': 'v1',
        'location_id': 'loc-1',
        'event_type': 'sale',
        'quantity_delta': -1,
        'occurred_at': '2026-10-21T10:00:00Z',
      });

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson(ledgerData, 200, req);
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = DemandForecastRepository(client: client);
      final summary = await repo.loadDemandForecast(businessId: 'biz-test');

      expect(summary.isReady, isFalse);
      expect(summary.demandObservationsCount, equals(2));
      expect(summary.productsCount, equals(2));
      expect(summary.productsRequiringAttention, isEmpty);
    });

    test('5.16 Inactive variant under an active product is consistently excluded from forecast rows and totals', () async {
      // 3 active products
      final productsData = [
        {'id': 'p1', 'name': 'Linen Shirt', 'status': 'active'},
        {'id': 'p2', 'name': 'Silk Trousers', 'status': 'active'},
        {'id': 'p3', 'name': 'Wool Blazer', 'status': 'active'},
      ];
      // Product 1 has both an active and an inactive variant!
      final variantsData = [
        {'id': 'v1-active', 'product_id': 'p1', 'sku': 'SHIRT-ACT', 'retail_price_cents': 200000, 'status': 'active'},
        {'id': 'v1-inactive', 'product_id': 'p1', 'sku': 'SHIRT-INACT', 'retail_price_cents': 200000, 'status': 'inactive'},
        {'id': 'v2', 'product_id': 'p2', 'sku': 'TROUSER-01', 'retail_price_cents': 350000, 'status': 'active'},
        {'id': 'v3', 'product_id': 'p3', 'sku': 'BLAZER-01', 'retail_price_cents': 500000, 'status': 'active'},
      ];
      final locationsData = [{'id': 'loc-main', 'name': 'Main Boutique'}];
      final balancesData = [
        {'id': 'b1', 'location_id': 'loc-main', 'variant_id': 'v1-active', 'available_qty': 10},
        {'id': 'b1-inact', 'location_id': 'loc-main', 'variant_id': 'v1-inactive', 'available_qty': 0},
        {'id': 'b2', 'location_id': 'loc-main', 'variant_id': 'v2', 'available_qty': 8},
        {'id': 'b3', 'location_id': 'loc-main', 'variant_id': 'v3', 'available_qty': 5},
      ];

      // 15 sales spanning 8 distinct days for active variants, plus 10 sales for inactive variant
      final List<Map<String, dynamic>> ledgerData = [];
      for (int day = 1; day <= 8; day++) {
        ledgerData.add({
          'id': 'l-v1-$day',
          'variant_id': 'v1-active',
          'location_id': 'loc-main',
          'event_type': 'sale',
          'quantity_delta': -2,
          'occurred_at': '2026-10-${day.toString().padLeft(2, '0')}T12:00:00Z',
        });
        ledgerData.add({
          'id': 'l-v2-$day',
          'variant_id': 'v2',
          'location_id': 'loc-main',
          'event_type': 'sale',
          'quantity_delta': -1,
          'occurred_at': '2026-10-${day.toString().padLeft(2, '0')}T13:00:00Z',
        });
        ledgerData.add({
          'id': 'l-inact-$day',
          'variant_id': 'v1-inactive',
          'location_id': 'loc-main',
          'event_type': 'sale',
          'quantity_delta': -5,
          'occurred_at': '2026-10-${day.toString().padLeft(2, '0')}T14:00:00Z',
        });
      }

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson(ledgerData, 200, req);
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final repo = DemandForecastRepository(client: client);
      final summary = await repo.loadDemandForecast(
        businessId: 'biz-test',
        referenceDate: DateTime.utc(2026, 10, 20),
      );

      // Forecast is fully ready
      expect(summary.isReady, isTrue);
      expect(summary.productsCount, equals(3));
      // Only the 3 active variants are counted, NOT the inactive variant
      expect(summary.variantsCount, equals(3));
      expect(summary.inventoryBalancesCount, equals(3));

      // Verify the inactive variant is absent from attention table rows
      final attentionSkus = summary.productsRequiringAttention.map((r) => r.sku).toList();
      expect(attentionSkus, contains('SHIRT-ACT'));
      expect(attentionSkus, contains('TROUSER-01'));
      expect(attentionSkus, contains('BLAZER-01'));
      expect(attentionSkus, isNot(contains('SHIRT-INACT')));

      // Also verify buildDeterministicForecast directly when given raw unfiltered variantsList & balancesList
      final directForecast = repo.buildDeterministicForecast(
        businessId: 'biz-test',
        locationId: 'loc-main',
        productsList: productsData,
        variantsList: variantsData,
        balancesList: balancesData,
        ledgerList: ledgerData,
        demandObservationsCount: 16,
        distinctDaysCount: 8,
        referenceNow: DateTime.utc(2026, 10, 20),
      );
      expect(directForecast.variantsCount, equals(3));
      expect(directForecast.inventoryBalancesCount, equals(3));
      expect(directForecast.productsRequiringAttention.any((r) => r.sku == 'SHIRT-INACT'), isFalse);
    });

    test('5.17 Offline cache validates business/location scope, coverage completeness, and freshness policy', () async {
      StockAgeingRepository.clearCacheForTesting();
      final repoNoClient = StockAgeingRepository();

      const cachedItem = StockAgeingItem(
        productId: 'p-c',
        variantId: 'v-c',
        name: 'Cache Test Item',
        sku: 'CACHE-01',
        category: 'Apparel',
        ageDays: 30,
        qty: 10,
        numericValue: 2000.0,
        valueFormatted: '₹2,000',
        location: 'Store A',
        riskLevel: 'Active',
        riskBg: Color(0xFFFEF3C7),
        riskColor: Color(0xFFB45309),
        monthlyCarryingCost: '₹36 / mo',
        aiSuggestion: 'Monitor',
        hasCostPrice: true,
        costPriceCents: 20000,
      );

      // 1. Negative test: Legacy unscoped entry (raw cache without scoped metadata) is rejected as unavailable
      StockAgeingRepository.setLegacyUnscopedStockForTesting('legacy-loc', [cachedItem]);
      final summaryLegacy = await repoNoClient.loadStockAgeing(businessId: 'biz-test', locationId: 'legacy-loc');
      expect(summaryLegacy.isUnavailable, isTrue);
      expect(summaryLegacy.items, isEmpty);

      // Unscoped 'all' query is rejected as unavailable
      final summaryUnscopedAll = await repoNoClient.loadStockAgeing(businessId: 'biz-test', locationId: 'all');
      expect(summaryUnscopedAll.isUnavailable, isTrue);

      // 2. Negative test: Incomplete coverage (isCoverageQualified == false) is rejected as unavailable
      StockAgeingRepository.setLocalStockForTesting(
        'biz-cov::loc-cov',
        [cachedItem],
        businessId: 'biz-cov',
        locationId: 'loc-cov',
        isCoverageQualified: false,
      );
      final summaryIncomplete = await repoNoClient.loadStockAgeing(
        businessId: 'biz-cov',
        locationId: 'loc-cov',
      );
      expect(summaryIncomplete.isUnavailable, isTrue);
      expect(summaryIncomplete.items, isEmpty);

      // 3. Negative test: Expired coverage (cachedAt older than 24h defaultCacheTtl) is rejected as unavailable
      final expiredTime = DateTime.now().subtract(const Duration(hours: 25));
      StockAgeingRepository.setLocalStockForTesting(
        'biz-exp::loc-exp',
        [cachedItem],
        businessId: 'biz-exp',
        locationId: 'loc-exp',
        cachedAt: expiredTime,
        isCoverageQualified: true,
      );
      final summaryExpired = await repoNoClient.loadStockAgeing(
        businessId: 'biz-exp',
        locationId: 'loc-exp',
      );
      expect(summaryExpired.isUnavailable, isTrue);
      expect(summaryExpired.items, isEmpty);

      // 4. Negative test: Mismatched scope is rejected as unavailable
      StockAgeingRepository.setLocalStockForTesting(
        'biz-a::loc-a',
        [cachedItem],
        businessId: 'biz-a',
        locationId: 'loc-a',
        isCoverageQualified: true,
      );
      // Querying with wrong business
      final summaryWrongBiz = await repoNoClient.loadStockAgeing(
        businessId: 'biz-b',
        locationId: 'loc-a',
      );
      expect(summaryWrongBiz.isUnavailable, isTrue);

      // Querying with wrong location
      final summaryWrongLoc = await repoNoClient.loadStockAgeing(
        businessId: 'biz-a',
        locationId: 'loc-b',
      );
      expect(summaryWrongLoc.isUnavailable, isTrue);

      // 5. Positive test: Fresh, qualified, properly scoped cache is returned successfully
      final summaryValid = await repoNoClient.loadStockAgeing(
        businessId: 'biz-a',
        locationId: 'loc-a',
      );
      expect(summaryValid.isUnavailable, isFalse);
      expect(summaryValid.items.length, equals(1));
      expect(summaryValid.items.first.sku, equals('CACHE-01'));
      expect(summaryValid.isCoverageQualified, isTrue);
    });

    test('5.18 Confirmed inactivity is based on genuine movement evidence independently of receipt-age estimation', () async {
      final now = DateTime.now();
      final catalogueCreated = now.subtract(const Duration(days: 150)).toIso8601String();
      final oldSaleDate = now.subtract(const Duration(days: 120)).toIso8601String();

      // Two items:
      // Item 1: Catalogue-only (created 150 days ago, ZERO ledger movements)
      // Item 2: Old genuine movement without receipt (created 150 days ago, sold 120 days ago, zero receipt records)
      final productsData = [
        {'id': 'p-cat', 'name': 'Catalogue Only Silk', 'category_id': 'c1', 'created_at': catalogueCreated},
        {'id': 'p-mov', 'name': 'Old Movement Wool', 'category_id': 'c1', 'created_at': catalogueCreated},
      ];
      final categoriesData = [{'id': 'c1', 'name': 'Apparel'}];
      final locationsData = [{'id': 'loc-store', 'name': 'Downtown Store'}];
      final variantsData = [
        {
          'id': 'v-cat',
          'product_id': 'p-cat',
          'sku': 'SKU-CAT-ONLY',
          'cost_price_cents': 150000,
          'retail_price_cents': 250000,
          'created_at': catalogueCreated,
        },
        {
          'id': 'v-mov',
          'product_id': 'p-mov',
          'sku': 'SKU-OLD-MOVE',
          'cost_price_cents': 300000,
          'retail_price_cents': 450000,
          'created_at': catalogueCreated,
        },
      ];
      final balancesData = [
        {'id': 'b-cat', 'location_id': 'loc-store', 'variant_id': 'v-cat', 'available_qty': 5},
        {'id': 'b-mov', 'location_id': 'loc-store', 'variant_id': 'v-mov', 'available_qty': 8},
      ];

      // Ledger: Zero movements for v-cat. One genuine sale movement 120 days ago for v-mov (NO receipt/stock_in record!).
      final ledgerData = [
        {
          'id': 'l-mov-1',
          'variant_id': 'v-mov',
          'location_id': 'loc-store',
          'event_type': 'sale',
          'quantity_delta': -1,
          'occurred_at': oldSaleDate,
        },
      ];

      final transport = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/products')) return _mockJson(productsData, 200, req);
        if (path.endsWith('/categories')) return _mockJson(categoriesData, 200, req);
        if (path.endsWith('/locations')) return _mockJson(locationsData, 200, req);
        if (path.endsWith('/product_variants')) return _mockJson(variantsData, 200, req);
        if (path.endsWith('/inventory_balances')) return _mockJson(balancesData, 200, req);
        if (path.endsWith('/inventory_ledger')) return _mockJson(ledgerData, 200, req);
        return http.Response('Not found', 404);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      final ageingRepo = StockAgeingRepository(client: client, businessId: 'biz-test');
      final insightsRepo = InsightsRepository(client: client);

      final ageingSummary = await ageingRepo.loadStockAgeing();
      expect(ageingSummary.items.length, equals(2));

      final catItem = ageingSummary.items.firstWhere((i) => i.sku == 'SKU-CAT-ONLY');
      final movItem = ageingSummary.items.firstWhere((i) => i.sku == 'SKU-OLD-MOVE');

      // Catalogue-only item: receipt age is estimated, NO genuine movement evidence
      expect(catItem.hasKnownAge, isFalse);
      expect(catItem.isAgeEstimated, isTrue);
      expect(catItem.hasKnownInactivity, isFalse);
      expect(catItem.lastMovementDate, isNull);

      // Old movement item: receipt age is estimated (no stock_in), BUT has genuine movement evidence
      expect(movItem.hasKnownAge, isFalse);
      expect(movItem.isAgeEstimated, isTrue);
      expect(movItem.hasKnownInactivity, isTrue);
      expect(movItem.lastMovementDate, isNotNull);
      expect(movItem.inactivityDays, greaterThanOrEqualTo(119));

      // Run dead stock analysis with 90-day threshold
      final deadStock = await insightsRepo.getDeadStockAnalysis(
        businessId: 'biz-test',
        thresholdDays: 90,
        preloadedSummary: ageingSummary,
      );

      // Dead stock confirms old genuine movement, but strictly excludes catalogue-only item
      expect(deadStock.stagnantItems.length, equals(1));
      final confirmedStagnant = deadStock.stagnantItems.first;
      expect(confirmedStagnant.sku, equals('SKU-OLD-MOVE'));
      expect(confirmedStagnant.ageDays, greaterThanOrEqualTo(119));
      expect(confirmedStagnant.hasKnownAge, isFalse); // receipt age is not known
      expect(confirmedStagnant.hasKnownCost, isTrue);
      expect(deadStock.hasDeadStock, isTrue);
      expect(deadStock.totalStagnantUnits, equals(8));

      // Catalogue-only item is strictly absent from dead stock
      expect(deadStock.stagnantItems.any((i) => i.sku == 'SKU-CAT-ONLY'), isFalse);
    });
  });
}
