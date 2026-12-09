import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/services/reporting_date_helper.dart';
import 'package:threadstock/features/ai_studio/data/demand_forecast_repository.dart';
import 'package:threadstock/features/ai_studio/presentation/pages/ai_studio_page.dart';
import 'package:threadstock/features/insights/data/insights_repository.dart';
import 'package:threadstock/features/insights/domain/models/insights_models.dart';
import 'package:threadstock/features/insights/presentation/widgets/weekly_sales_summary_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/profitability_analysis_view.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';

// -----------------------------------------------------------------------------
// TEST CONSTANTS & HELPERS
// -----------------------------------------------------------------------------
const String testBizId = '00000000-0000-0000-0000-000000000001';
const String testBizIdAlt = '00000000-0000-0000-0000-000000000002';
const String testLocId = '11111111-1111-1111-1111-111111111111';
const String testLocIdAlt = '22222222-2222-2222-2222-222222222222';
const String testUserId = '99999999-9999-9999-9999-999999999999';

Map<String, dynamic> _mockLocation({
  required String id,
  required String name,
  String businessId = testBizId,
  String status = 'active',
  String timezone = 'Asia/Kolkata',
}) {
  return {
    'id': id,
    'business_id': businessId,
    'name': name,
    'location_type': 'store',
    'status': status,
    'timezone': timezone,
  };
}

class _TestAuthAuthenticated extends Fake implements GoTrueClient {
  _TestAuthAuthenticated({this.userId = testUserId});
  final String userId;

  @override
  User? get currentUser => User(
        id: userId,
        appMetadata: {},
        userMetadata: {'full_name': 'Test QA Operator'},
        aud: 'authenticated',
        createdAt: '2026-10-18T00:00:00Z',
      );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _InjectedSupabaseClient extends SupabaseClient {
  _InjectedSupabaseClient({required http.Client transport, String userId = testUserId})
      : _mockAuth = _TestAuthAuthenticated(userId: userId),
        super(
          'https://placeholder-insights-stage1.supabase.co',
          'anon-key-placeholder',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );

  final GoTrueClient _mockAuth;

  @override
  GoTrueClient get auth => _mockAuth;
}

http.Response _mockJson(dynamic body, int status, [http.BaseRequest? req]) {
  var data = body;
  if (body is List && req != null) {
    int? rangeStart;
    int? rangeEnd;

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

    if (rangeStart != null) {
      final end = rangeEnd ?? (body.length - 1);
      if (rangeStart < body.length) {
        data = body.sublist(rangeStart, (end + 1).clamp(0, body.length));
      } else {
        data = [];
      }
    }
  }
  final count = body is List ? body.length : 1;
  return http.Response(
    jsonEncode(data),
    status,
    headers: {
      'content-type': 'application/json; charset=utf-8',
      'content-range': body is List ? '0-${count - 1}/$count' : '0-1/1',
    },
    request: req,
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    CurrentBusinessService.instance.setCurrentLocationId(testLocId);
    AuthorizationService.instance.resetForTesting();
    SalesRepository.clearLocalRecordsForTesting();
    LocationRepository.clearTestingLocations();
  });

  tearDown(() {
    InsightsRepository.clearForTesting();
    SalesRepository.clearLocalRecordsForTesting();
    LocationRepository.clearTestingLocations();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    CurrentBusinessService.instance.setCurrentLocationId(null);
  });

  // ===========================================================================
  // GROUP 1: EXACT METRIC ARITHMETIC & DEFECT REPAIRS
  // ===========================================================================
  group('Module 09 Stage 1: Exact Metric Arithmetic & Defect Repairs', () {
    test(
      'unitsSold must sum actual item quantities across sales, not ordersCount',
      () async {
        final now = DateTime.now().toUtc();
        final currentSales = [
          {
            'id': 'sale-001',
            'business_id': testBizId,
            'location_id': testLocId,
            'status': 'completed',
            'total_amount_minor': 100000,
            'refunded_amount_minor': 10000,
            'completed_at': now.subtract(const Duration(days: 1)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 1)).toIso8601String(),
            'sale_items': [
              {
                'id': 'item-001',
                'sale_id': 'sale-001',
                'product_id': 'prod-001',
                'product_name_snapshot': 'Silk Kurta',
                'quantity': 4,
                'unit_price_minor': 15000,
                'taxable_amount_minor': 60000,
                'line_total_minor': 60000,
              },
              {
                'id': 'item-002',
                'sale_id': 'sale-001',
                'product_id': 'prod-002',
                'product_name_snapshot': 'Linen Trousers',
                'quantity': 3,
                'unit_price_minor': 13333,
                'taxable_amount_minor': 40000,
                'line_total_minor': 40000,
              },
            ],
          },
          {
            'id': 'sale-002',
            'business_id': testBizId,
            'location_id': testLocId,
            'status': 'completed',
            'total_amount_minor': 50000,
            'refunded_amount_minor': 0,
            'completed_at': now.subtract(const Duration(days: 2)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 2)).toIso8601String(),
            'sale_items': [
              {
                'id': 'item-003',
                'sale_id': 'sale-002',
                'product_id': 'prod-001',
                'product_name_snapshot': 'Silk Kurta',
                'quantity': 5,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 50000,
                'line_total_minor': 50000,
              },
            ],
          },
          // Voided sale: must be strictly excluded from units and revenue
          {
            'id': 'sale-003-voided',
            'business_id': testBizId,
            'location_id': testLocId,
            'status': 'voided',
            'total_amount_minor': 999999,
            'refunded_amount_minor': 0,
            'completed_at': now.subtract(const Duration(days: 3)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 3)).toIso8601String(),
            'sale_items': [
              {
                'id': 'item-voided',
                'sale_id': 'sale-003-voided',
                'product_id': 'prod-ghost',
                'product_name_snapshot': 'Ghost Product',
                'quantity': 99,
                'unit_price_minor': 10101,
                'taxable_amount_minor': 999999,
                'line_total_minor': 999999,
              },
            ],
          },
        ];

        final transport = MockClient((request) async {
          if (request.url.path.contains('sales')) {
            return _mockJson(currentSales, 200, request);
          }
          if (request.url.path.contains('locations')) {
            return _mockJson([_mockLocation(id: testLocId, name: 'Flagship Store')], 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        final summary = await InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: testLocId,
        );

        // Verification of defect repair:
        // 1. unitsSold = 4 + 3 + 5 = 12 pcs. (Previously ordersCount: 2 or truncated top 5)
        expect(summary.unitsSold, equals(12));
        expect(summary.topStyles, isNotEmpty);
        expect(summary.topStyles.first.name, equals('Silk Kurta'));
        expect(summary.topStyles.first.unitsSold, equals(9)); // 4 + 5 units of Silk Kurta

        // 2. Voided sale excluded completely
        expect(summary.unitsSold, isNot(equals(111)));
      },
    );

    test(
      'LocationComparisonItem unitsSold uses actual item quantities, not orders count',
      () async {
        final now = DateTime.now().toUtc();
        final salesRows = [
          {
            'id': 's-flagship-1',
            'business_id': testBizId,
            'location_id': testLocId,
            'status': 'completed',
            'total_amount_minor': 80000,
            'refunded_amount_minor': 0,
            'completed_at': now.subtract(const Duration(days: 2)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 2)).toIso8601String(),
            'sale_items': [
              {
                'id': 'item-f1',
                'product_id': 'p-f1',
                'quantity': 6,
                'unit_price_minor': 13333,
                'taxable_amount_minor': 80000,
                'line_total_minor': 80000,
              },
            ],
          },
          {
            'id': 's-flagship-2',
            'business_id': testBizId,
            'location_id': testLocId,
            'status': 'completed',
            'total_amount_minor': 40000,
            'refunded_amount_minor': 0,
            'completed_at': now.subtract(const Duration(days: 3)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 3)).toIso8601String(),
            'sale_items': [
              {
                'id': 'item-f2',
                'product_id': 'p-f2',
                'quantity': 4,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 40000,
                'line_total_minor': 40000,
              },
            ],
          },
          {
            'id': 's-boutique-1',
            'business_id': testBizId,
            'location_id': testLocIdAlt,
            'status': 'completed',
            'total_amount_minor': 30000,
            'refunded_amount_minor': 0,
            'completed_at': now.subtract(const Duration(days: 1)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 1)).toIso8601String(),
            'sale_items': [
              {
                'id': 'item-b1',
                'product_id': 'p-b1',
                'quantity': 2,
                'unit_price_minor': 15000,
                'taxable_amount_minor': 30000,
                'line_total_minor': 30000,
              },
            ],
          },
        ];

        final locationRows = [
          _mockLocation(id: testLocId, name: 'Flagship Store'),
          _mockLocation(id: testLocIdAlt, name: 'Boutique Store'),
        ];

        final transport = MockClient((request) async {
          if (request.url.path.contains('locations')) {
            return _mockJson(locationRows, 200, request);
          }
          if (request.url.path.contains('sales')) {
            if (request.url.query.contains('location_id=eq.$testLocId')) {
              return _mockJson(
                salesRows.where((s) => s['location_id'] == testLocId).toList(),
                200,
                request,
              );
            }
            if (request.url.query.contains('location_id=eq.$testLocIdAlt')) {
              return _mockJson(
                salesRows.where((s) => s['location_id'] == testLocIdAlt).toList(),
                200,
                request,
              );
            }
            return _mockJson(salesRows, 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        final comparisons = await InsightsRepository.instance.getLocationComparison(
          businessId: testBizId,
          period: 'Past 7 Days: Recent',
        );

        expect(comparisons.locations.length, equals(2));

        final flagship = comparisons.locations.firstWhere((c) => c.id == testLocId);
        final boutique = comparisons.locations.firstWhere((c) => c.id == testLocIdAlt);

        // Flagship: 6 + 4 = 10 units sold
        expect(flagship.unitsSold, equals(10), reason: 'Must sum item quantities, not equal ordersCount');

        // Boutique: 2 units sold
        expect(boutique.unitsSold, equals(2));
      },
    );

    test(
      'ProfitabilityAnalysis preserves integer arithmetic and truthful missing-cost states',
      () async {
        final now = DateTime.now().toUtc();
        final salesWithItems = [
          {
            'id': 'sale-profit-1',
            'business_id': testBizId,
            'location_id': testLocId,
            'status': 'completed',
            'total_amount_minor': 400000,
            'refunded_amount_minor': 0,
            'completed_at': now.subtract(const Duration(days: 3)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 3)).toIso8601String(),
            'sale_items': [
              // Known cost item: 3 units @ ₹1000 each (rev 300000 minor), cost ₹600 each (60000 minor each)
              {
                'id': 'item-10',
                'sale_id': 'sale-profit-1',
                'product_id': 'prod-blazer-01',
                'variant_id': 'var-blazer-01',
                'sku_snapshot': 'SKU-KNOWN-COST',
                'product_name_snapshot': 'Wool Blazer',
                'quantity': 3,
                'unit_price_minor': 100000,
                'unit_cost_minor': 60000,
                'taxable_amount_minor': 300000,
                'line_total_minor': 300000,
              },
              // Missing cost item: 2 units @ ₹500 each (rev 100000 minor), cost is 0 / unrecorded
              {
                'id': 'item-20',
                'sale_id': 'sale-profit-1',
                'product_id': 'prod-scarf-02',
                'variant_id': 'var-scarf-02',
                'sku_snapshot': 'SKU-MISSING-COST',
                'product_name_snapshot': 'Custom Scarf',
                'quantity': 2,
                'unit_price_minor': 50000,
                'unit_cost_minor': 0,
                'taxable_amount_minor': 100000,
                'line_total_minor': 100000,
              },
            ],
          },
        ];

        final transport = MockClient((request) async {
          if (request.url.path.contains('sales')) {
            return _mockJson(salesWithItems, 200, request);
          }
          if (request.url.path.contains('locations')) {
            return _mockJson([_mockLocation(id: testLocId, name: 'Main Store')], 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
          businessId: testBizId,
          period: 'Past 30 Days: Oct 1 - Oct 31',
        );

        // Revenue: 300000 + 100000 = 400000 minor
        expect(analysis.netRevenueMinor, equals(400000));
        // COGS only from SKU-KNOWN-COST: 3 * 60000 = 180000 minor
        expect(analysis.cogsMinor, equals(180000));
        // Truthful incomplete-cost tracking: 2 items had missing unit cost
        expect(analysis.unrecordedCostItemsCount, equals(2));
        expect(analysis.hasMissingCostData, isTrue);
        // Gross Profit is truthfully null when costs are missing (not fabricated)
        expect(analysis.grossProfitMinor, isNull);
        expect(analysis.marginPercentage, isNull);
      },
    );
  });

  // ===========================================================================
  // GROUP 2: ZERO-DATA AND INSUFFICIENT-DATA TRUTHFUL STATES
  // ===========================================================================
  group('Module 09 Stage 1: Zero-Data & Insufficient-Data States', () {
    test(
      'Empty sales response returns truthful zero metrics without dummy products',
      () async {
        final transport = MockClient((request) async {
          if (request.url.path.contains('locations')) {
            return _mockJson([_mockLocation(id: testLocId, name: 'Empty Store')], 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        final summary = await InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: testLocId,
        );

        expect(summary.netRevenueMinor, equals(0));
        expect(summary.unitsSold, equals(0));
        expect(summary.ordersCount, equals(0));
        expect(summary.topStyles, isEmpty);

        // Verify no placeholder or hardcoded demo styles exist
        expect(
          summary.topStyles.any((s) => s.name.contains('Linen') || s.name.contains('Denim')),
          isFalse,
        );
      },
    );

    test(
      'Location comparison with zero sales returns 0 orders and 0 units',
      () async {
        final locationRows = [
          _mockLocation(id: testLocId, name: 'Main Branch'),
        ];

        final transport = MockClient((request) async {
          if (request.url.path.contains('locations')) {
            return _mockJson(locationRows, 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        final comparisons = await InsightsRepository.instance.getLocationComparison(
          businessId: testBizId,
          period: 'Past 7 Days: Recent',
        );

        expect(comparisons.locations.length, equals(1));
        expect(comparisons.locations.first.ordersCount, equals(0));
        expect(comparisons.locations.first.unitsSold, equals(0));
        expect(comparisons.locations.first.revenueMinor, equals(0));
      },
    );
  });

  // ===========================================================================
  // GROUP 3: TENANT & LOCATION SCOPE ON OUTGOING HTTP REQUESTS
  // ===========================================================================
  group('Module 09 Stage 1: Outgoing Request Scoping (Mock Transport)', () {
    test(
      'getWeeklySalesSummary strictly transmits business_id and location_id',
      () async {
        final capturedRequests = <http.BaseRequest>[];

        final transport = MockClient((request) async {
          capturedRequests.add(request);
          if (request.url.path.contains('locations')) {
            return _mockJson([_mockLocation(id: testLocId, name: 'Isolated Store')], 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        await InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: testLocId,
        );

        expect(capturedRequests, isNotEmpty);

        // Filter to REST queries for the sales table (excluding RPCs)
        final salesQueries = capturedRequests
            .where((r) => r.method == 'GET' && r.url.path.endsWith('/sales'))
            .toList();
        expect(salesQueries, isNotEmpty);

        for (final req in salesQueries) {
          final query = req.url.query;
          expect(
            query.contains('business_id=eq.$testBizId'),
            isTrue,
            reason: 'Sales query missing business_id filter: $query',
          );
          expect(
            query.contains('location_id=eq.$testLocId'),
            isTrue,
            reason: 'Sales query missing location_id filter: $query',
          );
          // Ensure no cross-tenant parameters leaked
          expect(query.contains(testBizIdAlt), isFalse);
          expect(query.contains(testLocIdAlt), isFalse);
        }
      },
    );

    test(
      'getWeeklySalesSummary with null locationId queries across all tenant locations',
      () async {
        final capturedRequests = <http.BaseRequest>[];

        final transport = MockClient((request) async {
          capturedRequests.add(request);
          if (request.url.path.contains('locations')) {
            return _mockJson([_mockLocation(id: testLocId, name: 'All Locations')], 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        await InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: null,
        );

        final salesQueries = capturedRequests
            .where((r) => r.method == 'GET' && r.url.path.endsWith('/sales'))
            .toList();
        expect(salesQueries, isNotEmpty);

        for (final req in salesQueries) {
          final query = req.url.query;
          expect(query.contains('business_id=eq.$testBizId'), isTrue);
          // When querying all locations, location_id=eq filter must NOT be present on sales
          expect(query.contains('location_id=eq.'), isFalse);
        }
      },
    );
  });

  // ===========================================================================
  // GROUP 4: TRUTHFUL TREND CALCULATIONS & VISUAL INDICATORS
  // ===========================================================================
  group('Module 09 Stage 1: Truthful Trend Calculations & Models', () {
    test(
      'Derives positive, negative, flat and unavailable trends against prior period',
      () async {
        final now = DateTime.now().toUtc();

        // Combined historical sales: includes current 7-day period and prior 7-day period
        final combinedSales = [
          // Current period: 2 days ago
          {
            'id': 'curr-1',
            'business_id': testBizId,
            'location_id': testLocId,
            'status': 'completed',
            'total_amount_minor': 330000,
            'refunded_amount_minor': 0,
            'completed_at': now.subtract(const Duration(days: 2)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 2)).toIso8601String(),
            'sale_items': [
              // Style 1: 15 units sold current window (prior was 5) -> Trend UP (true)
              {
                'id': 'ci-1',
                'product_id': 'p-up',
                'product_name_snapshot': 'Trending Up Kurta',
                'quantity': 15,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 150000,
                'line_total_minor': 150000,
              },
              // Style 2: 4 units sold current window (prior was 10) -> Trend DOWN (false)
              {
                'id': 'ci-2',
                'product_id': 'p-down',
                'product_name_snapshot': 'Trending Down Shirt',
                'quantity': 4,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 40000,
                'line_total_minor': 40000,
              },
              // Style 3: 8 units sold current window (prior was 8) -> Trend FLAT (null)
              {
                'id': 'ci-3',
                'product_id': 'p-flat',
                'product_name_snapshot': 'Flat Demand Trouser',
                'quantity': 8,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 80000,
                'line_total_minor': 80000,
              },
              // Style 4: 6 units sold current window (no prior sales) -> Trend UNAVAILABLE (null)
              {
                'id': 'ci-4',
                'product_id': 'p-new',
                'product_name_snapshot': 'Brand New Style',
                'quantity': 6,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 60000,
                'line_total_minor': 60000,
              },
            ],
          },
          // Prior period: 8 days ago
          {
            'id': 'prior-1',
            'business_id': testBizId,
            'location_id': testLocId,
            'status': 'completed',
            'total_amount_minor': 230000,
            'refunded_amount_minor': 0,
            'completed_at': now.subtract(const Duration(days: 8)).toIso8601String(),
            'created_at': now.subtract(const Duration(days: 8)).toIso8601String(),
            'sale_items': [
              {
                'id': 'pi-1',
                'product_id': 'p-up',
                'product_name_snapshot': 'Trending Up Kurta',
                'quantity': 5,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 50000,
                'line_total_minor': 50000,
              },
              {
                'id': 'pi-2',
                'product_id': 'p-down',
                'product_name_snapshot': 'Trending Down Shirt',
                'quantity': 10,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 100000,
                'line_total_minor': 100000,
              },
              {
                'id': 'pi-3',
                'product_id': 'p-flat',
                'product_name_snapshot': 'Flat Demand Trouser',
                'quantity': 8,
                'unit_price_minor': 10000,
                'taxable_amount_minor': 80000,
                'line_total_minor': 80000,
              },
            ],
          },
        ];

        final transport = MockClient((request) async {
          if (request.url.path.contains('sales')) {
            return _mockJson(combinedSales, 200, request);
          }
          if (request.url.path.contains('locations')) {
            return _mockJson([_mockLocation(id: testLocId, name: 'Trend Test Store')], 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        final summary = await InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: testLocId,
        );

        final styles = summary.topStyles;
        expect(styles.length, equals(4));

        final upKurta = styles.firstWhere((s) => s.name == 'Trending Up Kurta');
        final downShirt = styles.firstWhere((s) => s.name == 'Trending Down Shirt');
        final flatTrouser = styles.firstWhere((s) => s.name == 'Flat Demand Trouser');
        final newStyle = styles.firstWhere((s) => s.name == 'Brand New Style');

        // Up: 15 vs 5 -> StyleTrend.up, isTrendUp == true
        expect(upKurta.trend, equals(StyleTrend.up));
        expect(upKurta.isTrendUp, isTrue);

        // Down: 4 vs 10 -> StyleTrend.down, isTrendUp == false
        expect(downShirt.trend, equals(StyleTrend.down));
        expect(downShirt.isTrendUp, isFalse);

        // Flat: 8 vs 8 -> StyleTrend.unchanged, isTrendUp == null
        expect(flatTrouser.trend, equals(StyleTrend.unchanged));
        expect(flatTrouser.isTrendUp, isNull);

        // Brand New (no prior baseline): StyleTrend.unavailable, isTrendUp == null
        expect(newStyle.trend, equals(StyleTrend.unavailable));
        expect(newStyle.isTrendUp, isNull);
      },
    );
  });

  // ===========================================================================
  // GROUP 5: UNAUTHORIZED EXPORT ATTEMPTS & TRUTHFUL UNAVAILABLE STATE
  // ===========================================================================
  group('Module 09 Stage 1: Export Authorization & Zero Side Effects', () {
    testWidgets(
      'WeeklySalesSummaryView blocks unauthorized export and shows truthful unavailable state when authorized',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));

        final transport = MockClient((request) async {
          if (request.url.path.contains('locations')) {
            return _mockJson([_mockLocation(id: testLocId, name: 'Test Store')], 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _InjectedSupabaseClient(transport: transport);
        InsightsRepository.instance.setClientForTesting(client);
        SalesRepository.instance.setClientForTesting(client);

        // 1. Unauthorized attempt (no insights.export permission)
        AuthorizationService.instance.setPermissionsForTesting(
          isOwner: false,
          permissions: <String>{'sales.view', 'inventory.view'},
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: WeeklySalesSummaryView(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final exportCsvFinder = find.text('Export CSV');
        expect(exportCsvFinder, findsOneWidget);

        // Tap unauthorized export
        await tester.tap(exportCsvFinder);
        await tester.pumpAndSettle();

        // Verify permission denied snackbar and zero operations
        expect(
          find.text('Permission denied: "insights.export" required.'),
          findsOneWidget,
        );

        // Clear SnackBars before next interaction
        ScaffoldMessenger.of(tester.element(find.byType(WeeklySalesSummaryView))).clearSnackBars();
        await tester.pumpAndSettle();

        final downloadDocFinder = find.text('Download Document Summary');
        expect(downloadDocFinder, findsOneWidget);

        await tester.tap(downloadDocFinder);
        await tester.pumpAndSettle();

        expect(
          find.text('Permission denied: "insights.export" required.'),
          findsOneWidget,
        );

        ScaffoldMessenger.of(tester.element(find.byType(WeeklySalesSummaryView))).clearSnackBars();
        await tester.pumpAndSettle();

        // 2. Authorized attempt (has insights.export permission)
        AuthorizationService.instance.setPermissionsForTesting(
          isOwner: false,
          permissions: <String>{'insights.export'},
        );

        await tester.tap(exportCsvFinder);
        await tester.pumpAndSettle();

        expect(
          find.text('Export unavailable: Weekly sales summary CSV export is not yet supported.'),
          findsOneWidget,
        );

        ScaffoldMessenger.of(tester.element(find.byType(WeeklySalesSummaryView))).clearSnackBars();
        await tester.pumpAndSettle();

        await tester.tap(downloadDocFinder);
        await tester.pumpAndSettle();

        expect(
          find.text('Export unavailable: Weekly sales summary document export is not yet supported.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'AiStudioPage AI History export enforces insights.export and truthful unavailable state',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));

        // 1. Unauthorized state
        AuthorizationService.instance.setPermissionsForTesting(
          isOwner: false,
          permissions: <String>{'inventory.view'},
        );

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AiStudioPage(
                initialMode: AiStudioViewMode.aiHistory,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final exportHistoryFinder = find.text('Export History');
        expect(exportHistoryFinder, findsOneWidget);

        await tester.tap(exportHistoryFinder);
        await tester.pumpAndSettle();

        expect(
          find.text('Permission denied: "insights.export" required.'),
          findsOneWidget,
        );

        ScaffoldMessenger.of(tester.element(find.byType(AiStudioPage))).clearSnackBars();
        await tester.pumpAndSettle();

        // 2. Authorized state
        AuthorizationService.instance.setPermissionsForTesting(
          isOwner: false,
          permissions: <String>{'insights.export'},
        );

        await tester.tap(exportHistoryFinder);
        await tester.pumpAndSettle();

        expect(
          find.text('Export unavailable: AI History CSV export is not yet supported.'),
          findsOneWidget,
        );
      },
    );
  });

  // ===========================================================================
  // GROUP 6: EXISTING DEMAND-FORECAST READINESS INVARIANTS
  // ===========================================================================
  group('Module 09 Stage 1: Demand Forecast Readiness Invariants', () {
    test(
      'DemandForecastSummary preserves insufficient-data guard when observation thresholds not met',
      () {
        final summary = DemandForecastSummary(
          state: ForecastUiState.insufficientData,
          businessId: testBizId,
          locationId: testLocId,
          readinessConditions: const [
            ForecastReadinessCondition(
              title: 'Product catalog created',
              isMet: true,
              details: '5 products registered',
            ),
            ForecastReadinessCondition(
              title: 'Inventory tracking started',
              isMet: true,
              details: '5 stock balances tracked',
            ),
            ForecastReadinessCondition(
              title: 'More sales history needed',
              isMet: false,
              details: '2 demand activities recorded (minimum 14 required)',
            ),
            ForecastReadinessCondition(
              title: 'More demand observations needed',
              isMet: false,
              details: '2 days of historical data (minimum 7 distinct days required)',
            ),
          ],
          productsCount: 5,
          locationsCount: 1,
          demandObservationsCount: 2,
          distinctDaysCount: 2,
        );

        expect(summary.isReady, isFalse);
        expect(summary.forecastedSales, isNull);
        expect(summary.recommendedOrders, isNull);
        expect(summary.highRiskSkus, isNull);
        expect(summary.productsRequiringAttention, isEmpty);
      },
    );
  });

  // ===========================================================================
  // GROUP 7: TARGETED BOUNDARY, DATE, STATUS & REFUND REGRESSIONS
  // ===========================================================================
  group('Module 09 Stage 1: Targeted Boundary, Date, Status & Refund Regressions', () {
    // 7.1: Transactions exactly at each period boundary and just outside
    test('Half-open reporting interval enforces startInclusive <= t < endExclusive', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final period = InsightsReportingPeriod.forDays(7, refDate);
      final priorPeriod = period.previousPeriod;

      // Assert period boundaries
      expect(period.startInclusive, equals(DateTime.utc(2026, 10, 20)));
      expect(period.endExclusive, equals(DateTime.utc(2026, 10, 27)));
      expect(priorPeriod.startInclusive, equals(DateTime.utc(2026, 10, 13)));
      expect(priorPeriod.endExclusive, equals(DateTime.utc(2026, 10, 20)));

      // Boundary transactions
      final boundarySales = [
        // Exact start of current period (inclusive): must be in current, NOT in previous
        {
          'id': 'sale-start-inclusive',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 10000,
          'completed_at': '2026-10-20T00:00:00.000Z',
          'sale_items': [
            {'product_id': 'p1', 'product_name_snapshot': 'Style A', 'quantity': 10, 'line_total_minor': 10000, 'taxable_amount_minor': 10000}
          ],
        },
        // Just inside current period end: must be in current
        {
          'id': 'sale-just-inside-end',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 10000,
          'completed_at': '2026-10-26T23:59:59.999Z',
          'sale_items': [
            {'product_id': 'p1', 'product_name_snapshot': 'Style A', 'quantity': 5, 'line_total_minor': 10000, 'taxable_amount_minor': 10000}
          ],
        },
        // Exactly at endExclusive: must be EXCLUDED from current period
        {
          'id': 'sale-exact-end-exclusive',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 99999,
          'completed_at': '2026-10-27T00:00:00.000Z',
          'sale_items': [
            {'product_id': 'p-ghost', 'product_name_snapshot': 'Ghost Item', 'quantity': 99, 'line_total_minor': 99999, 'taxable_amount_minor': 99999}
          ],
        },
        // Just outside endExclusive: must be EXCLUDED from current period
        {
          'id': 'sale-just-outside-end',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 88888,
          'completed_at': '2026-10-27T00:00:01.000Z',
          'sale_items': [
            {'product_id': 'p-ghost2', 'product_name_snapshot': 'Ghost Item 2', 'quantity': 88, 'line_total_minor': 88888, 'taxable_amount_minor': 88888}
          ],
        },
        // Exactly at prior startInclusive: must be INCLUDED in prior period
        {
          'id': 'sale-prior-start-inclusive',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 10000,
          'completed_at': '2026-10-13T00:00:00.000Z',
          'sale_items': [
            {'product_id': 'p1', 'product_name_snapshot': 'Style A', 'quantity': 15, 'line_total_minor': 10000, 'taxable_amount_minor': 10000}
          ],
        },
        // Just outside prior start: must be EXCLUDED from prior period
        {
          'id': 'sale-prior-just-outside-start',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 77777,
          'completed_at': '2026-10-12T23:59:59.999Z',
          'sale_items': [
            {'product_id': 'p1', 'product_name_snapshot': 'Style A', 'quantity': 77, 'line_total_minor': 77777, 'taxable_amount_minor': 77777}
          ],
        },
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(boundarySales, 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Boundary Store', timezone: 'UTC')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: refDate,
      );

      // Current units: 10 (at 2026-10-20T00:00:00Z) + 5 (at 2026-10-26T23:59:59.999Z) = 15 pcs.
      // Ghost items at 10-27T00:00:00Z (99) and 10-27T00:00:01Z (88) strictly excluded!
      expect(summary.unitsSold, equals(15));

      // Style A trend: Current = 15 units. Prior = 15 units (at 2026-10-13T00:00:00Z; 77 excluded).
      // 15 vs 15 -> StyleTrend.unchanged!
      expect(summary.topStyles, isNotEmpty);
      final styleA = summary.topStyles.firstWhere((s) => s.name == 'Style A');
      expect(styleA.unitsSold, equals(15));
      expect(styleA.trend, equals(StyleTrend.unchanged));
      expect(styleA.isTrendUp, isNull);
    });

    // 7.2: Voided and cancelled sales in the previous period do not corrupt prior baseline
    test('Prior-period status filtering strictly excludes voided and cancelled sales', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final sales = [
        // Current period: 5 units of Style B completed
        {
          'id': 'curr-style-b',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 50000,
          'completed_at': '2026-10-22T10:00:00Z',
          'sale_items': [
            {'product_id': 'p-b', 'product_name_snapshot': 'Style B', 'quantity': 5, 'line_total_minor': 50000, 'taxable_amount_minor': 50000}
          ],
        },
        // Prior period: 5 units completed
        {
          'id': 'prior-style-b-completed',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 50000,
          'completed_at': '2026-10-15T10:00:00Z',
          'sale_items': [
            {'product_id': 'p-b', 'product_name_snapshot': 'Style B', 'quantity': 5, 'line_total_minor': 50000, 'taxable_amount_minor': 50000}
          ],
        },
        // Prior period: 100 units VOIDED (must be ignored)
        {
          'id': 'prior-style-b-voided',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'voided',
          'total_amount_minor': 1000000,
          'completed_at': '2026-10-16T10:00:00Z',
          'sale_items': [
            {'product_id': 'p-b', 'product_name_snapshot': 'Style B', 'quantity': 100, 'line_total_minor': 1000000, 'taxable_amount_minor': 1000000}
          ],
        },
        // Prior period: 50 units CANCELLED (must be ignored)
        {
          'id': 'prior-style-b-cancelled',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'cancelled',
          'total_amount_minor': 500000,
          'completed_at': '2026-10-17T10:00:00Z',
          'sale_items': [
            {'product_id': 'p-b', 'product_name_snapshot': 'Style B', 'quantity': 50, 'line_total_minor': 500000, 'taxable_amount_minor': 500000}
          ],
        },
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Status Filter Store')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: refDate,
      );

      final styleB = summary.topStyles.firstWhere((s) => s.name == 'Style B');
      // If voided/cancelled were wrongly included, priorUnits would be 155, making trend Down!
      // Since they are properly excluded, priorUnits is 5, making trend Unchanged (5 vs 5).
      expect(styleB.trend, equals(StyleTrend.unchanged));
      expect(styleB.isTrendUp, isNull);
    });

    // 7.3: Missing timestamps must not be silently counted in dated reports
    test('Sales with null completedAt and null createdAt are explicitly skipped', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final sales = [
        // Dated sale: 3 units
        {
          'id': 'dated-sale',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 30000,
          'completed_at': '2026-10-22T10:00:00Z',
          'created_at': '2026-10-22T09:55:00Z',
          'sale_items': [
            {'product_id': 'p-dated', 'product_name_snapshot': 'Dated Item', 'quantity': 3, 'line_total_minor': 30000, 'taxable_amount_minor': 30000}
          ],
        },
        // Undated sale: both completed_at and created_at are null (999 ghost units)
        {
          'id': 'undated-sale',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 9990000,
          'completed_at': null,
          'created_at': null,
          'sale_items': [
            {'product_id': 'p-undated', 'product_name_snapshot': 'Undated Item', 'quantity': 999, 'line_total_minor': 9990000, 'taxable_amount_minor': 9990000}
          ],
        },
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Date Check Store')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: refDate,
      );

      // Must strictly be 3 units; undated sale (999 units) must NOT be counted
      expect(summary.unitsSold, equals(3));
      expect(summary.topStyles.any((s) => s.name == 'Undated Item'), isFalse);
    });

    // 7.4: Flat versus unavailable trend visual indicators
    testWidgets('WeeklySalesSummaryView renders distinct visual icons for unchanged vs unavailable demand', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      final sales = [
        // Current window
        {
          'id': 'curr-visual',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 200000,
          'completed_at': DateTime.now().toUtc().subtract(const Duration(days: 2)).toIso8601String(),
          'created_at': DateTime.now().toUtc().subtract(const Duration(days: 2)).toIso8601String(),
          'sale_items': [
            // Equal demand: 8 units current, 8 units prior -> StyleTrend.unchanged
            {'product_id': 'p-equal', 'product_name_snapshot': 'Equal Demand Kurta', 'quantity': 8, 'line_total_minor': 100000, 'taxable_amount_minor': 100000},
            // Brand new style: 6 units current, 0 prior -> StyleTrend.unavailable
            {'product_id': 'p-brand-new', 'product_name_snapshot': 'Brand New Scarf', 'quantity': 6, 'line_total_minor': 100000, 'taxable_amount_minor': 100000},
          ],
        },
        // Prior window
        {
          'id': 'prior-visual',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 100000,
          'completed_at': DateTime.now().toUtc().subtract(const Duration(days: 9)).toIso8601String(),
          'created_at': DateTime.now().toUtc().subtract(const Duration(days: 9)).toIso8601String(),
          'sale_items': [
            {'product_id': 'p-equal', 'product_name_snapshot': 'Equal Demand Kurta', 'quantity': 8, 'line_total_minor': 100000, 'taxable_amount_minor': 100000},
          ],
        },
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Visual Icon Store')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: WeeklySalesSummaryView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify Equal Demand Kurta has Icons.trending_flat_rounded
      expect(find.byIcon(Icons.trending_flat_rounded), findsOneWidget);

      // Verify Brand New Scarf has Icons.remove_rounded (horizontal dash)
      expect(find.byIcon(Icons.remove_rounded), findsOneWidget);
    });

    // 7.5: Explicit gross vs net units treatment for partial and full refunds
    test('Verifies gross units for sales summary and net units for profitability analysis under refunds', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final sales = [
        // 1. Fully completed sale: 10 units
        {
          'id': 'sale-completed',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 100000,
          'refunded_amount_minor': 0,
          'completed_at': '2026-10-22T10:00:00Z',
          'sale_items': [
            {'product_id': 'p10', 'product_name_snapshot': 'Tunic', 'quantity': 10, 'unit_price_minor': 10000, 'unit_cost_minor': 5000, 'line_total_minor': 100000, 'taxable_amount_minor': 100000}
          ],
        },
        // 2. Partially refunded sale: 6 units sold originally
        {
          'id': 'sale-partial',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'partially_refunded',
          'total_amount_minor': 60000,
          'refunded_amount_minor': 20000,
          'completed_at': '2026-10-23T10:00:00Z',
          'sale_items': [
            {'product_id': 'p20', 'product_name_snapshot': 'Sari', 'quantity': 6, 'unit_price_minor': 10000, 'unit_cost_minor': 4000, 'line_total_minor': 60000, 'taxable_amount_minor': 60000}
          ],
        },
        // 3. Fully refunded sale: 4 units sold originally
        {
          'id': 'sale-full-refund',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'refunded',
          'total_amount_minor': 40000,
          'refunded_amount_minor': 40000,
          'completed_at': '2026-10-24T10:00:00Z',
          'sale_items': [
            {'product_id': 'p30', 'product_name_snapshot': 'Shawl', 'quantity': 4, 'unit_price_minor': 10000, 'unit_cost_minor': 3000, 'line_total_minor': 40000, 'taxable_amount_minor': 40000}
          ],
        },
        // 4. Voided sale: 99 units (must be excluded)
        {
          'id': 'sale-voided',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'voided',
          'total_amount_minor': 990000,
          'refunded_amount_minor': 0,
          'completed_at': '2026-10-25T10:00:00Z',
          'sale_items': [
            {'product_id': 'p-void', 'product_name_snapshot': 'Void Item', 'quantity': 99, 'unit_price_minor': 10000, 'line_total_minor': 990000, 'taxable_amount_minor': 990000}
          ],
        },
      ];

      // A return record reversing 2 units of Sari
      final returns = [
        SaleReturn(
          id: 'ret-01',
          saleId: 'sale-partial',
          number: 'RET-001',
          saleNumber: 'SALE-001',
          customer: 'Walk-in Customer',
          location: 'Refund Store',
          locationId: testLocId,
          status: 'completed',
          reason: 'Size Exchange',
          currencyCode: 'INR',
          totalMinor: 20000,
          subtotalMinor: 20000,
          taxMinor: 0,
          createdAt: DateTime.parse('2026-10-24T12:00:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'item-p20',
              quantity: 2,
              restockCondition: 'available',
              totalMinor: 20000,
              taxMinor: 0,
              originalItem: const SaleItem(
                id: 'item-p20',
                saleId: 'sale-partial',
                productId: 'p20',
                productNameSnapshot: 'Sari',
                skuSnapshot: 'SKU-SARI',
                quantity: 6,
                unitPriceMinor: 10000,
                unitCostMinor: 4000,
                taxableAmountMinor: 60000,
                lineTotalMinor: 60000,
              ),
            ),
          ],
        ),
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Refund Store')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);
      InsightsRepository.setLocalReturnsForTesting(testBizId, returns);

      // 1. Weekly Sales Summary tracks gross units dispatched on eligible sales:
      // 10 + 6 + 4 = 20 gross units (voided 99 excluded)
      final weeklySummary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: refDate,
      );
      expect(weeklySummary.unitsSold, equals(20));

      // 2. Profitability Analysis tracks net units accounting for processed returns:
      // Sari originally 6 units sold, minus 2 returned = 4 net units sold!
      final profitability = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: refDate,
      );
      final sariItem = profitability.productBreakdown.firstWhere((p) => p.name == 'Sari');
      expect(sariItem.unitsSold, equals(4), reason: 'Net units must deduct returned quantity');
    });
  });

  group('Module 09 Stage 1: Bounded Pagination, Error Propagation & Signed Refund Regressions', () {
    // 8.1: More than 200 eligible sales (pagination without silent truncation)
    test('Fetches more than 200 eligible sales using bounded pagination without truncation', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final manySales = List.generate(250, (index) {
        return {
          'id': 'sale-page-$index',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 10000,
          'refunded_amount_minor': 0,
          'completed_at': '2026-10-25T10:00:00Z',
          'created_at': '2026-10-25T10:00:00Z',
          'sale_items': [
            {
              'id': 'item-$index',
              'sale_id': 'sale-page-$index',
              'product_id': 'prod-cotton-shirt',
              'product_name_snapshot': 'Cotton Shirt',
              'sku_snapshot': 'SKU-CS-01',
              'quantity': 1,
              'unit_price_minor': 10000,
              'unit_cost_minor': 5000,
              'taxable_amount_minor': 10000,
              'line_total_minor': 10000,
            }
          ],
        };
      });

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(manySales, 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Main Store')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: refDate,
      );

      // Verifies all 250 sales are fetched across pages (not capped at 200)
      expect(summary.unitsSold, equals(250));
      expect(summary.topStyles.first.unitsSold, equals(250));
    });

    // 8.2: Complete current and previous reporting windows
    test('Aggregates full current and previous reporting windows for authoritative trends', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final sales = [
        // Current window: 5 units of Silk Dupatta on 2026-10-24
        {
          'id': 'curr-sale',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 50000,
          'completed_at': '2026-10-24T10:00:00Z',
          'created_at': '2026-10-24T10:00:00Z',
          'sale_items': [
            {
              'product_id': 'p-dupatta',
              'product_name_snapshot': 'Silk Dupatta',
              'sku_snapshot': 'SKU-DUP',
              'quantity': 5,
              'unit_price_minor': 10000,
              'unit_cost_minor': 5000,
              'taxable_amount_minor': 50000,
              'line_total_minor': 50000,
            }
          ],
        },
        // Previous window: 3 units of Silk Dupatta on 2026-10-16
        {
          'id': 'prev-sale',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 30000,
          'completed_at': '2026-10-16T10:00:00Z',
          'created_at': '2026-10-16T10:00:00Z',
          'sale_items': [
            {
              'product_id': 'p-dupatta',
              'product_name_snapshot': 'Silk Dupatta',
              'sku_snapshot': 'SKU-DUP',
              'quantity': 3,
              'unit_price_minor': 10000,
              'unit_cost_minor': 5000,
              'taxable_amount_minor': 30000,
              'line_total_minor': 30000,
            }
          ],
        },
        // Outside both windows (> 14 days ago): 99 units on 2026-10-05
        {
          'id': 'ancient-sale',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 990000,
          'completed_at': '2026-10-05T10:00:00Z',
          'created_at': '2026-10-05T10:00:00Z',
          'sale_items': [
            {
              'product_id': 'p-dupatta',
              'product_name_snapshot': 'Silk Dupatta',
              'sku_snapshot': 'SKU-DUP',
              'quantity': 99,
              'unit_price_minor': 10000,
              'unit_cost_minor': 5000,
              'taxable_amount_minor': 990000,
              'line_total_minor': 990000,
            }
          ],
        },
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Main Store')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: refDate,
      );

      // Current period units must strictly be 5 (not 5 + 3, not 5 + 3 + 99)
      expect(summary.unitsSold, equals(5));
      final dupatta = summary.topStyles.firstWhere((s) => s.name == 'Silk Dupatta');
      expect(dupatta.unitsSold, equals(5));
      // Trend must be up: 5 in current > 3 in prior period
      expect(dupatta.trend, equals(StyleTrend.up));
    });

    // 8.3: Sales transport failures propagate and do not produce false zero reports
    test('Sales transport failure propagates distinguishable error rather than zero report', () async {
      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return http.Response('Internal Server Error', 500);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      expect(
        () => InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: testLocId,
        ),
        throwsA(anything),
      );
    });

    // 8.4: Returns transport failures propagate and do not produce false zero returns calculation
    test('Returns transport failure propagates distinguishable error rather than zero returns report', () async {
      final transport = MockClient((request) async {
        if (request.url.path.contains('sale_returns')) {
          return http.Response('Service Unavailable', 503);
        }
        if (request.url.path.contains('sales')) {
          return _mockJson([], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);

      expect(
        () => InsightsRepository.instance.getProfitabilityAnalysis(
          businessId: testBizId,
          locationId: testLocId,
        ),
        throwsA(anything),
      );
    });

    // 8.5: A return-only reporting period against an older sale
    test('Return-only reporting period against older sale yields signed negative revenue and cost reversal', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);

      // Older sale outside the 7-day period (20 days ago)
      final sales = [
        {
          'id': 'sale-old',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 10000,
          'completed_at': '2026-10-06T10:00:00Z',
          'created_at': '2026-10-06T10:00:00Z',
          'sale_items': [
            {
              'product_id': 'p-old',
              'product_name_snapshot': 'Vintage Jacket',
              'sku_snapshot': 'SKU-VJ',
              'quantity': 1,
              'unit_price_minor': 10000,
              'unit_cost_minor': 4000,
              'taxable_amount_minor': 10000,
              'line_total_minor': 10000,
            }
          ],
        },
      ];

      // Return processed within current period (2 days ago)
      final returns = [
        SaleReturn(
          id: 'ret-standalone',
          saleId: 'sale-old',
          number: 'RET-OLD-01',
          saleNumber: 'SALE-OLD-01',
          customer: 'Return Customer',
          location: 'Main Store',
          locationId: testLocId,
          status: 'completed',
          reason: 'Defective Stitching',
          currencyCode: 'INR',
          totalMinor: 10000,
          subtotalMinor: 10000,
          taxMinor: 0,
          createdAt: DateTime.parse('2026-10-24T12:00:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'item-old-01',
              quantity: 1,
              restockCondition: 'damaged',
              totalMinor: 10000,
              taxMinor: 0,
              originalItem: const SaleItem(
                id: 'item-old-01',
                saleId: 'sale-old',
                productId: 'p-old',
                productNameSnapshot: 'Vintage Jacket',
                skuSnapshot: 'SKU-VJ',
                quantity: 1,
                unitPriceMinor: 10000,
                unitCostMinor: 4000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 10000,
              ),
            ),
          ],
        ),
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);
      InsightsRepository.setLocalReturnsForTesting(testBizId, returns);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
      );

      // Signed net revenue must be -10000 minor
      expect(analysis.netRevenueMinor, equals(-10000));
      // Cost reversal must yield -4000 minor COGS
      expect(analysis.cogsMinor, equals(-4000));
      expect(analysis.grossProfitMinor, equals(-6000));
      // Product must appear in breakdown with signed negative units and revenue
      expect(analysis.productBreakdown, isNotEmpty);
      final item = analysis.productBreakdown.firstWhere((p) => p.name == 'Vintage Jacket');
      expect(item.unitsSold, equals(-1));
      expect(item.revenueMinor, equals(-10000));
      expect(item.costMinor, equals(-4000));
      expect(analysis.hasData, isTrue);
    });

    // 8.6: Full refunds producing zero net revenue
    test('Full refund produces exact zero net revenue without substituting overview metrics', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);

      final sales = [
        {
          'id': 'sale-refunded-full',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'refunded',
          'total_amount_minor': 15000,
          'completed_at': '2026-10-23T10:00:00Z',
          'created_at': '2026-10-23T10:00:00Z',
          'sale_items': [
            {
              'product_id': 'p-full-ref',
              'product_name_snapshot': 'Summer Hat',
              'sku_snapshot': 'SKU-HAT',
              'quantity': 1,
              'unit_price_minor': 15000,
              'unit_cost_minor': 6000,
              'taxable_amount_minor': 15000,
              'line_total_minor': 15000,
            }
          ],
        },
      ];

      final returns = [
        SaleReturn(
          id: 'ret-full',
          saleId: 'sale-refunded-full',
          number: 'RET-FULL-01',
          saleNumber: 'SALE-FULL-01',
          customer: 'Return Customer',
          location: 'Main Store',
          locationId: testLocId,
          status: 'completed',
          reason: 'Customer Changed Mind',
          currencyCode: 'INR',
          totalMinor: 15000,
          subtotalMinor: 15000,
          taxMinor: 0,
          createdAt: DateTime.parse('2026-10-24T12:00:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'item-hat-01',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 15000,
              taxMinor: 0,
              originalItem: const SaleItem(
                id: 'item-hat-01',
                saleId: 'sale-refunded-full',
                productId: 'p-full-ref',
                productNameSnapshot: 'Summer Hat',
                skuSnapshot: 'SKU-HAT',
                quantity: 1,
                unitPriceMinor: 15000,
                unitCostMinor: 6000,
                taxableAmountMinor: 15000,
                lineTotalMinor: 15000,
              ),
            ),
          ],
        ),
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);
      InsightsRepository.setLocalReturnsForTesting(testBizId, returns);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
      );

      // Exact zero net revenue must be preserved
      expect(analysis.netRevenueMinor, equals(0));
      expect(analysis.cogsMinor, equals(0));
      expect(analysis.grossProfitMinor, equals(0));
      final item = analysis.productBreakdown.firstWhere((p) => p.name == 'Summer Hat');
      expect(item.unitsSold, equals(0));
      expect(item.revenueMinor, equals(0));
      expect(item.costMinor, equals(0));
    });

    // 8.7: Refunds exceeding current-period revenue
    test('Refunds exceeding current revenue yield signed negative revenue', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);

      // Current sale: 10000 minor
      final sales = [
        {
          'id': 'sale-curr',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 10000,
          'completed_at': '2026-10-23T10:00:00Z',
          'created_at': '2026-10-23T10:00:00Z',
          'sale_items': [
            {
              'product_id': 'p-cap',
              'product_name_snapshot': 'Baseball Cap',
              'sku_snapshot': 'SKU-CAP',
              'quantity': 1,
              'unit_price_minor': 10000,
              'unit_cost_minor': 4000,
              'taxable_amount_minor': 10000,
              'line_total_minor': 10000,
            }
          ],
        },
      ];

      // Returns in period: 25000 minor (10000 for current + 15000 for older sale)
      final returns = [
        SaleReturn(
          id: 'ret-exceed-1',
          saleId: 'sale-curr',
          number: 'RET-EX-01',
          saleNumber: 'SALE-CURR',
          customer: 'Customer A',
          location: 'Main Store',
          locationId: testLocId,
          status: 'completed',
          reason: 'Defective',
          currencyCode: 'INR',
          totalMinor: 10000,
          subtotalMinor: 10000,
          taxMinor: 0,
          createdAt: DateTime.parse('2026-10-24T12:00:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'item-cap-01',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 10000,
              taxMinor: 0,
              originalItem: const SaleItem(
                id: 'item-cap-01',
                saleId: 'sale-curr',
                productId: 'p-cap',
                productNameSnapshot: 'Baseball Cap',
                skuSnapshot: 'SKU-CAP',
                quantity: 1,
                unitPriceMinor: 10000,
                unitCostMinor: 4000,
                taxableAmountMinor: 10000,
                lineTotalMinor: 10000,
              ),
            ),
          ],
        ),
        SaleReturn(
          id: 'ret-exceed-2',
          saleId: 'sale-old-exceed',
          number: 'RET-EX-02',
          saleNumber: 'SALE-OLD-EX',
          customer: 'Customer B',
          location: 'Main Store',
          locationId: testLocId,
          status: 'completed',
          reason: 'Return Old Item',
          currencyCode: 'INR',
          totalMinor: 15000,
          subtotalMinor: 15000,
          taxMinor: 0,
          createdAt: DateTime.parse('2026-10-25T12:00:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'item-old-ex-01',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 15000,
              taxMinor: 0,
              originalItem: const SaleItem(
                id: 'item-old-ex-01',
                saleId: 'sale-old-exceed',
                productId: 'p-tote',
                productNameSnapshot: 'Canvas Tote',
                skuSnapshot: 'SKU-TOTE',
                quantity: 1,
                unitPriceMinor: 15000,
                unitCostMinor: 6000,
                taxableAmountMinor: 15000,
                lineTotalMinor: 15000,
              ),
            ),
          ],
        ),
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);
      InsightsRepository.setLocalReturnsForTesting(testBizId, returns);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
      );

      // 10000 sales - 25000 refunds = -15000 signed net revenue
      expect(analysis.netRevenueMinor, equals(-15000));
      // 4000 cost - 10000 cost reversals = -6000 signed COGS
      expect(analysis.cogsMinor, equals(-6000));
      expect(analysis.grossProfitMinor, equals(-9000));
    });

    // 8.8: Unprocessed/cancelled returns being excluded
    test('Unprocessed and cancelled returns are strictly excluded from profitability calculations', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);

      final sales = [
        {
          'id': 'sale-valid',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 50000,
          'completed_at': '2026-10-23T10:00:00Z',
          'created_at': '2026-10-23T10:00:00Z',
          'sale_items': [
            {
              'product_id': 'p-shirt',
              'product_name_snapshot': 'Linen Shirt',
              'sku_snapshot': 'SKU-LS',
              'quantity': 2,
              'unit_price_minor': 25000,
              'unit_cost_minor': 10000,
              'taxable_amount_minor': 50000,
              'line_total_minor': 50000,
            }
          ],
        },
      ];

      final returns = [
        // 1. Processed completed return: 1 unit refunded (10000 minor)
        SaleReturn(
          id: 'ret-completed',
          saleId: 'sale-valid',
          number: 'RET-C-01',
          saleNumber: 'SALE-V-01',
          customer: 'Customer C',
          location: 'Main Store',
          locationId: testLocId,
          status: 'completed',
          reason: 'Size exchange',
          currencyCode: 'INR',
          totalMinor: 10000,
          subtotalMinor: 10000,
          taxMinor: 0,
          createdAt: DateTime.parse('2026-10-24T12:00:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'item-shirt-01',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 10000,
              taxMinor: 0,
              originalItem: const SaleItem(
                id: 'item-shirt-01',
                saleId: 'sale-valid',
                productId: 'p-shirt',
                productNameSnapshot: 'Linen Shirt',
                skuSnapshot: 'SKU-LS',
                quantity: 2,
                unitPriceMinor: 25000,
                unitCostMinor: 10000,
                taxableAmountMinor: 50000,
                lineTotalMinor: 50000,
              ),
            ),
          ],
        ),
        // 2. Draft/unprocessed return: 20000 minor (must be excluded)
        SaleReturn(
          id: 'ret-draft',
          saleId: 'sale-valid',
          number: 'RET-DRAFT-01',
          saleNumber: 'SALE-V-01',
          customer: 'Customer C',
          location: 'Main Store',
          locationId: testLocId,
          status: 'draft',
          reason: 'Pending Inspection',
          currencyCode: 'INR',
          totalMinor: 20000,
          subtotalMinor: 20000,
          taxMinor: 0,
          createdAt: DateTime.parse('2026-10-24T13:00:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'item-shirt-01',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 20000,
              taxMinor: 0,
              originalItem: const SaleItem(
                id: 'item-shirt-01',
                saleId: 'sale-valid',
                productId: 'p-shirt',
                productNameSnapshot: 'Linen Shirt',
                skuSnapshot: 'SKU-LS',
                quantity: 2,
                unitPriceMinor: 25000,
                unitCostMinor: 10000,
                taxableAmountMinor: 50000,
                lineTotalMinor: 50000,
              ),
            ),
          ],
        ),
        // 3. Cancelled return: 20000 minor (must be excluded)
        SaleReturn(
          id: 'ret-cancelled',
          saleId: 'sale-valid',
          number: 'RET-CANC-01',
          saleNumber: 'SALE-V-01',
          customer: 'Customer C',
          location: 'Main Store',
          locationId: testLocId,
          status: 'cancelled',
          reason: 'Voided by manager',
          currencyCode: 'INR',
          totalMinor: 20000,
          subtotalMinor: 20000,
          taxMinor: 0,
          createdAt: DateTime.parse('2026-10-24T14:00:00Z'),
          lines: [
            SaleReturnLine(
              saleItemId: 'item-shirt-01',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 20000,
              taxMinor: 0,
              originalItem: const SaleItem(
                id: 'item-shirt-01',
                saleId: 'sale-valid',
                productId: 'p-shirt',
                productNameSnapshot: 'Linen Shirt',
                skuSnapshot: 'SKU-LS',
                quantity: 2,
                unitPriceMinor: 25000,
                unitCostMinor: 10000,
                taxableAmountMinor: 50000,
                lineTotalMinor: 50000,
              ),
            ),
          ],
        ),
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);
      InsightsRepository.setLocalReturnsForTesting(testBizId, returns);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
      );

      // Only the completed return (10000 minor) is deducted: 50000 - 10000 = 40000
      expect(analysis.netRevenueMinor, equals(40000));
    });
  });

  // ===========================================================================
  // GROUP 9: DEFECT REPAIRS REGRESSION SUITE
  // ===========================================================================
  group('Module 09 Stage 1: Defect Repairs & Bounded Safety Regressions', () {
    // 9.1 Pagination cap exhaustion reports incomplete data (throws StateError)
    test('9.1 Pagination safety cap exhaustion throws StateError rather than returning partial data', () async {
      final hugeSalesList = List.generate(
        10200,
        (i) => {
          'id': 'sale-$i',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 1000,
          'completed_at': '2026-10-25T10:00:00Z',
          'created_at': '2026-10-25T10:00:00Z',
          'sale_items': [],
        },
      );

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(hugeSalesList, 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);

      expect(
        () => InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: testLocId,
          referenceDate: DateTime.parse('2026-10-26T12:00:00Z'),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Pagination safety cap reached'),
        )),
      );
    });

    // 9.2 Tied timestamps deterministic ordering
    test('9.2 Sales query includes secondary unique id tie-breaker ordering', () async {
      final requestedUrls = <String>[];
      final transport = MockClient((request) async {
        requestedUrls.add(request.url.toString());
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);

      await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: DateTime.parse('2026-10-26T12:00:00Z'),
      );

      final salesUrl = requestedUrls.firstWhere((u) => u.contains('sales'));
      expect(salesUrl, contains('completed_at.desc'));
      expect(salesUrl, contains('id.desc'));
    });

    // 9.3 Product with mixed known and missing unit costs suppresses cost and margin
    test('9.3 Product with mixed known and missing costs suppresses costMinor and marginPercentage', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final mixedSales = [
        Sale(
          id: 'sale-mixed',
          saleNumber: 'REC-MIXED',
          businessId: testBizId,
          locationId: testLocId,
          currencyCode: 'INR',
          subtotalMinor: 50000,
          taxMinor: 0,
          totalMinor: 50000,
          status: 'completed',
          completedAt: DateTime.utc(2026, 10, 25, 10, 0, 0),
          items: [
            // Unit 1: known cost 10000
            SaleItem(
              id: 'item-known',
              saleId: 'sale-mixed',
              productId: 'p-mixed',
              skuSnapshot: 'SKU-MIXED',
              productNameSnapshot: 'Mixed Cost Saree',
              quantity: 1,
              unitPriceMinor: 25000,
              unitCostMinor: 10000,
              taxableAmountMinor: 25000,
              lineTotalMinor: 25000,
            ),
            // Unit 2: unrecorded cost (0)
            SaleItem(
              id: 'item-missing',
              saleId: 'sale-mixed',
              productId: 'p-mixed',
              skuSnapshot: 'SKU-MIXED',
              productNameSnapshot: 'Mixed Cost Saree',
              quantity: 1,
              unitPriceMinor: 25000,
              unitCostMinor: 0,
              taxableAmountMinor: 25000,
              lineTotalMinor: 25000,
            ),
          ],
        ),
      ];

      InsightsRepository.setLocalSalesForTesting(testBizId, mixedSales);
      InsightsRepository.setLocalReturnsForTesting(testBizId, []);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
      );

      expect(analysis.productBreakdown.length, equals(1));
      final p = analysis.productBreakdown.first;
      expect(p.unitsSold, equals(2));
      expect(p.revenueMinor, equals(50000));
      expect(p.costMinor, isNull);
      expect(p.marginPercentage, isNull);
      expect(analysis.hasMissingCostData, isTrue);
      expect(analysis.unrecordedCostItemsCount, equals(1));
      expect(analysis.cogsMinor, equals(10000));
      expect(analysis.grossProfitMinor, isNull);
      expect(analysis.marginPercentage, isNull);
    });

    // 9.4 Return with missing cost suppresses product cost and margin
    test('9.4 Returned item with unrecorded cost marks product cost and margin as null', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final sale = Sale(
        id: 'sale-full-cost',
        saleNumber: 'REC-FC',
        businessId: testBizId,
        locationId: testLocId,
        currencyCode: 'INR',
        subtotalMinor: 50000,
        taxMinor: 0,
        totalMinor: 50000,
        status: 'completed',
        completedAt: DateTime.utc(2026, 10, 24, 10, 0, 0),
        items: [
          SaleItem(
            id: 'item-fc',
            saleId: 'sale-full-cost',
            productId: 'p-return-missing',
            skuSnapshot: 'SKU-KURTI',
            productNameSnapshot: 'Kurti Set',
            quantity: 2,
            unitPriceMinor: 25000,
            unitCostMinor: 10000,
            taxableAmountMinor: 50000,
            lineTotalMinor: 50000,
          ),
        ],
      );

      final retWithMissingCost = SaleReturn(
        id: 'ret-missing-cost',
        saleId: 'sale-full-cost',
        number: 'RET-MC-01',
        saleNumber: 'REC-FC',
        customer: 'Walk-in',
        location: testLocId,
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 25, 10, 0, 0),
        status: 'completed',
        reason: 'Exchange',
        currencyCode: 'INR',
        totalMinor: 25000,
        subtotalMinor: 25000,
        taxMinor: 0,
        lines: [
          SaleReturnLine(
            saleItemId: 'item-fc',
            quantity: 1,
            restockCondition: 'available',
            totalMinor: 25000,
            taxMinor: 0,
            originalItem: const SaleItem(
              id: 'item-fc',
              saleId: 'sale-full-cost',
              productId: 'p-return-missing',
              skuSnapshot: 'SKU-KURTI',
              productNameSnapshot: 'Kurti Set',
              quantity: 1,
              unitPriceMinor: 25000,
              unitCostMinor: 0,
              taxableAmountMinor: 25000,
              lineTotalMinor: 25000,
            ),
          ),
        ],
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, [sale]);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [retWithMissingCost]);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
      );

      expect(analysis.productBreakdown.length, equals(1));
      final p = analysis.productBreakdown.first;
      expect(p.unitsSold, equals(1));
      expect(p.costMinor, isNull);
      expect(p.marginPercentage, isNull);
      expect(analysis.hasMissingCostData, isTrue);
    });

    // 9.5 Remote and local date parity
    test('9.5 Remote query URL encodes fallback to created_at when completed_at is null', () async {
      final requestedUrls = <String>[];
      final transport = MockClient((request) async {
        requestedUrls.add(request.url.toString());
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);

      await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: DateTime.parse('2026-10-26T12:00:00Z'),
      );

      final salesUrl = requestedUrls.firstWhere((u) => u.contains('sales'));
      expect(salesUrl, contains('completed_at'));
      expect(salesUrl, contains('created_at'));
    });

    // 9.6 Cached returns location-isolation regressions
    // 9.6.1: Matching location ID includes return record
    test('9.6.1 Matching location ID includes return record', () async {
      final ret = SaleReturn(
        id: 'ret-match',
        saleId: 'sale-1',
        number: 'RET-01',
        saleNumber: 'REC-01',
        customer: 'Walk-in',
        location: 'Store Alpha',
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 24, 10, 0, 0),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 5000,
        subtotalMinor: 5000,
        taxMinor: 0,
        lines: [],
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, []);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [ret]);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
      );
      expect(analysis.netRevenueMinor, equals(-5000));
    });

    // 9.6.2: Different location ID excludes return record
    test('9.6.2 Different location ID excludes return record', () async {
      final retOther = SaleReturn(
        id: 'ret-other',
        saleId: 'sale-2',
        number: 'RET-02',
        saleNumber: 'REC-02',
        customer: 'Walk-in',
        location: 'Store Beta',
        locationId: testLocIdAlt,
        createdAt: DateTime.utc(2026, 10, 24, 10, 0, 0),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 8000,
        subtotalMinor: 8000,
        taxMinor: 0,
        lines: [],
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, []);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [retOther]);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
      );
      expect(analysis.netRevenueMinor, equals(0));
    });

    // 9.6.3: Another store ordinary display name without ID reports explicit error
    test('9.6.3 Another store ordinary display name without ID reports explicit error', () async {
      final retDisplayOnly = SaleReturn(
        id: 'ret-display-only',
        saleId: 'sale-3',
        number: 'RET-03',
        saleNumber: 'REC-03',
        customer: 'Walk-in',
        location: 'Downtown Store',
        locationId: null,
        createdAt: DateTime.utc(2026, 10, 24, 10, 0, 0),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 3000,
        subtotalMinor: 3000,
        taxMinor: 0,
        lines: [],
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, []);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [retDisplayOnly]);

      expect(
        () => InsightsRepository.instance.getProfitabilityAnalysis(
          businessId: testBizId,
          locationId: testLocId,
          period: 'Past 7 Days: Recent',
          referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('lacks reliable location identity'),
        )),
      );
    });

    // 9.6.4: Duplicate location names with different IDs isolate strictly by ID
    test('9.6.4 Duplicate location names with different IDs isolate strictly by ID', () async {
      final retStoreA = SaleReturn(
        id: 'ret-dup-a',
        saleId: 'sale-4a',
        number: 'RET-4A',
        saleNumber: 'REC-4A',
        customer: 'Customer A',
        location: 'Flagship Store',
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 24, 10, 0, 0),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 4000,
        subtotalMinor: 4000,
        taxMinor: 0,
        lines: [],
      );

      final retStoreB = SaleReturn(
        id: 'ret-dup-b',
        saleId: 'sale-4b',
        number: 'RET-4B',
        saleNumber: 'REC-4B',
        customer: 'Customer B',
        location: 'Flagship Store', // Identical display name!
        locationId: testLocIdAlt, // Different location ID!
        createdAt: DateTime.utc(2026, 10, 24, 10, 0, 0),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 9000,
        subtotalMinor: 9000,
        taxMinor: 0,
        lines: [],
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, []);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [retStoreA, retStoreB]);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
      );
      // Strictly includes retStoreA (-4000) and excludes retStoreB despite duplicate display name
      expect(analysis.netRevenueMinor, equals(-4000));
    });

    // 9.6.5: Missing identity reports explicit unavailable error
    test('9.6.5 Missing identity reports explicit unavailable error', () async {
      final retMissing = SaleReturn(
        id: 'ret-missing-id',
        saleId: 'sale-5',
        number: 'RET-05',
        saleNumber: 'REC-05',
        customer: 'Walk-in',
        location: '',
        locationId: null,
        createdAt: DateTime.utc(2026, 10, 24, 10, 0, 0),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 1000,
        subtotalMinor: 1000,
        taxMinor: 0,
        lines: [],
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, []);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [retMissing]);

      expect(
        () => InsightsRepository.instance.getProfitabilityAnalysis(
          businessId: testBizId,
          locationId: testLocId,
          period: 'Past 7 Days: Recent',
          referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('lacks reliable location identity'),
        )),
      );
    });

    // 9.6.6: Date-boundary filtering within selected location enforces half-open interval
    test('9.6.6 Date-boundary filtering within selected location enforces half-open interval', () async {
      final refDate = DateTime.utc(2026, 10, 26, 0, 0, 0); // Window: [2026-10-20T00:00:00Z, 2026-10-27T00:00:00Z)

      final retStartBound = SaleReturn(
        id: 'ret-start',
        saleId: 'sale-s',
        number: 'RET-S',
        saleNumber: 'REC-S',
        customer: 'Customer S',
        location: 'Store Alpha',
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 20, 0, 0, 0), // Exactly on startInclusive -> INCLUDED
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 2000,
        subtotalMinor: 2000,
        taxMinor: 0,
        lines: [],
      );

      final retInside = SaleReturn(
        id: 'ret-mid',
        saleId: 'sale-m',
        number: 'RET-M',
        saleNumber: 'REC-M',
        customer: 'Customer M',
        location: 'Store Alpha',
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 23, 12, 0, 0), // Inside -> INCLUDED
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 3000,
        subtotalMinor: 3000,
        taxMinor: 0,
        lines: [],
      );

      final retBeforeStart = SaleReturn(
        id: 'ret-before',
        saleId: 'sale-b',
        number: 'RET-B',
        saleNumber: 'REC-B',
        customer: 'Customer B',
        location: 'Store Alpha',
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 19, 23, 59, 59), // Before -> EXCLUDED
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 7000,
        subtotalMinor: 7000,
        taxMinor: 0,
        lines: [],
      );

      final retAtEndBound = SaleReturn(
        id: 'ret-end',
        saleId: 'sale-e',
        number: 'RET-E',
        saleNumber: 'REC-E',
        customer: 'Customer E',
        location: 'Store Alpha',
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 27, 0, 0, 0), // Exactly on endExclusive -> EXCLUDED
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 11000,
        subtotalMinor: 11000,
        taxMinor: 0,
        lines: [],
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, []);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [
        retStartBound,
        retInside,
        retBeforeStart,
        retAtEndBound,
      ]);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
      );
      // Strictly includes retStartBound (2000) + retInside (3000) = 5000 refund -> netRevenue -5000
      expect(analysis.netRevenueMinor, equals(-5000));
    });

    // 9.8 Header-only return with known merchandise subtotal but unknown cost
    test('9.8 Header-only return with known merchandise subtotal but unknown cost suppresses profit and margin', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final sale = Sale(
        id: 'sale-known-cogs',
        saleNumber: 'REC-COGS',
        businessId: testBizId,
        locationId: testLocId,
        currencyCode: 'INR',
        subtotalMinor: 50000,
        taxMinor: 0,
        totalMinor: 50000,
        status: 'completed',
        completedAt: DateTime.utc(2026, 10, 25, 10, 0, 0),
        items: [
          const SaleItem(
            id: 'item-cogs',
            saleId: 'sale-known-cogs',
            productId: 'p-cogs',
            skuSnapshot: 'SKU-COGS',
            productNameSnapshot: 'Anarkali Dress',
            quantity: 1,
            unitPriceMinor: 50000,
            unitCostMinor: 20000,
            taxableAmountMinor: 50000,
            lineTotalMinor: 50000,
          ),
        ],
      );

      final headerOnlyReturn = SaleReturn(
        id: 'ret-header-only',
        saleId: 'sale-known-cogs',
        number: 'RET-HO-01',
        saleNumber: 'REC-COGS',
        customer: 'Walk-in',
        location: testLocId,
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 25, 12, 0, 0),
        status: 'completed',
        reason: 'Store Credit Refund',
        currencyCode: 'INR',
        totalMinor: 10000,
        subtotalMinor: 10000, // Known merchandise subtotal
        taxMinor: 0,
        lines: [], // Header-only: no item lines!
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, [sale]);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [headerOnlyReturn]);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
      );

      // Net revenue correctly deducts taxable refund: 50000 - 10000 = 40000
      expect(analysis.netRevenueMinor, equals(40000));
      // Missing accounting detail on returned item cost is explicitly represented
      expect(analysis.hasMissingCostData, isTrue);
      // Authoritative whole-tenant profit and margin must NOT be claimed
      expect(analysis.grossProfitMinor, isNull);
      expect(analysis.marginPercentage, isNull);

      // Edge case 1: Product margins must NOT falsely report complete margin when refund allocation cannot be established
      expect(analysis.isProductBreakdownAvailable, isFalse);
      expect(analysis.productBreakdown.isNotEmpty, isTrue);
      final affectedItem = analysis.productBreakdown.firstWhere((p) => p.id == 'p-cogs');
      expect(affectedItem.isAvailable, isFalse);
      expect(affectedItem.costMinor, isNull);
      expect(affectedItem.marginPercentage, isNull);
    });

    // 9.9 Return with neither subtotal nor tax available
    test('9.9 Return with neither subtotal nor tax available throws StateError via canonical refund resolver', () async {
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);
      final indeterminateReturn = SaleReturn(
        id: 'ret-indeterminate',
        saleId: 'sale-indet',
        number: 'RET-INDET',
        saleNumber: 'REC-INDET',
        customer: 'Walk-in',
        location: testLocId,
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 25, 12, 0, 0),
        status: 'completed',
        reason: 'Refund',
        currencyCode: 'INR',
        totalMinor: 5000,
        subtotalMinor: null, // Unknown!
        taxMinor: null, // Unknown!
        lines: [], // No lines!
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, []);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [indeterminateReturn]);

      expect(
        () => InsightsRepository.instance.getProfitabilityAnalysis(
          businessId: testBizId,
          locationId: testLocId,
          period: 'Past 7 Days: Recent',
          referenceDate: refDate,
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Cannot resolve merchandise refund subtotal'),
        )),
      );
    });

    // 9.10 Business timezone differing from device timezone at midnight
    test('9.10 Business timezone differing from device timezone at midnight enforces business boundaries', () async {
      // Business in UTC+05:30 (India Standard Time).
      // Event timestamp: 2026-10-26 18:45:00 UTC.
      // In device/UTC time: 2026-10-26 (evening).
      // In business time (+05:30): 2026-10-27 00:15:00 (after midnight, i.e. 2026-10-27!).
      const bizTzOffset = Duration(hours: 5, minutes: 30);
      ReportingDateHelper.testTzOffsetOverride = bizTzOffset;

      final refDate = DateTime.utc(2026, 10, 27, 2, 0, 0); // Morning of Oct 27 in UTC (7:30 AM IST)
      final period = InsightsReportingPeriod.forDays(7, refDate, bizTzOffset);

      // Business day for 2026-10-27 runs from 2026-10-26 18:30:00 UTC to 2026-10-27 18:30:00 UTC
      expect(period.endExclusive, equals(DateTime.utc(2026, 10, 27, 18, 30, 0)));
      expect(period.startInclusive, equals(DateTime.utc(2026, 10, 20, 18, 30, 0)));

      // Sale at 2026-10-26 18:45:00 UTC falls inside the business reporting window [startInclusive, endExclusive)
      final lateNightUtcSale = Sale(
        id: 'sale-tz-boundary',
        saleNumber: 'REC-TZ-01',
        businessId: testBizId,
        locationId: testLocId,
        currencyCode: 'INR',
        subtotalMinor: 15000,
        taxMinor: 0,
        totalMinor: 15000,
        status: 'completed',
        completedAt: DateTime.utc(2026, 10, 26, 18, 45, 0),
        items: [
          const SaleItem(
            id: 'item-tz',
            saleId: 'sale-tz-boundary',
            productId: 'p-tz',
            skuSnapshot: 'SKU-TZ',
            productNameSnapshot: 'Chanderi Saree',
            quantity: 1,
            unitPriceMinor: 15000,
            unitCostMinor: 8000,
            taxableAmountMinor: 15000,
            lineTotalMinor: 15000,
          ),
        ],
      );

      InsightsRepository.setLocalSalesForTesting(testBizId, [lateNightUtcSale]);
      InsightsRepository.setLocalReturnsForTesting(testBizId, []);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: refDate,
        timezoneOffset: bizTzOffset,
      );

      // The sale is included under business midnight
      expect(analysis.netRevenueMinor, equals(15000));
      expect(period.contains(lateNightUtcSale.completedAt!), isTrue);

      ReportingDateHelper.testTzOffsetOverride = null;
      InsightsRepository.clearForTesting();
      SalesRepository.clearLocalSalesForTesting();
    });

    // 9.11 One cached sale alongside additional remote sales in the same period
    test('9.11 One cached sale alongside additional remote sales in the same period merges without loss', () async {
      // Local cached sale in SalesRepository
      final cachedSale = Sale(
        id: 'sale-cached-01',
        saleNumber: 'REC-C-01',
        businessId: testBizId,
        locationId: testLocId,
        currencyCode: 'INR',
        subtotalMinor: 10000,
        taxMinor: 0,
        totalMinor: 10000,
        status: 'completed',
        completedAt: DateTime.utc(2026, 10, 25, 10, 0, 0),
        items: [
          const SaleItem(
            id: 'item-c1',
            saleId: 'sale-cached-01',
            productId: 'p-c1',
            skuSnapshot: 'SKU-C1',
            productNameSnapshot: 'Cached Cotton Shirt',
            quantity: 1,
            unitPriceMinor: 10000,
            unitCostMinor: 5000,
            taxableAmountMinor: 10000,
            lineTotalMinor: 10000,
          ),
        ],
      );
      SalesRepository.addLocalSaleForTesting(cachedSale);

      // Remote Supabase returns 2 remote sales
      final remoteSales = [
        {
          'id': 'sale-remote-01',
          'business_id': testBizId,
          'location_id': testLocId,
          'sale_number': 'REC-R-01',
          'currency_code': 'INR',
          'subtotal_amount_minor': 20000,
          'tax_amount_minor': 0,
          'total_amount_minor': 20000,
          'status': 'completed',
          'completed_at': '2026-10-25T11:00:00Z',
          'sale_items': [
            {
              'id': 'item-r1',
              'sale_id': 'sale-remote-01',
              'product_id': 'p-r1',
              'product_name_snapshot': 'Remote Linen Shirt',
              'quantity': 1,
              'unit_price_minor': 20000,
              'unit_cost_minor': 10000,
              'taxable_amount_minor': 20000,
              'line_total_minor': 20000,
            },
          ],
        },
        {
          'id': 'sale-remote-02',
          'business_id': testBizId,
          'location_id': testLocId,
          'sale_number': 'REC-R-02',
          'currency_code': 'INR',
          'subtotal_amount_minor': 30000,
          'tax_amount_minor': 0,
          'total_amount_minor': 30000,
          'status': 'completed',
          'completed_at': '2026-10-25T12:00:00Z',
          'sale_items': [
            {
              'id': 'item-r2',
              'sale_id': 'sale-remote-02',
              'product_id': 'p-r2',
              'product_name_snapshot': 'Remote Wool Blazer',
              'quantity': 1,
              'unit_price_minor': 30000,
              'unit_cost_minor': 15000,
              'taxable_amount_minor': 30000,
              'line_total_minor': 30000,
            },
          ],
        },
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('sales')) {
          return _mockJson(remoteSales, 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
      );

      // Merges 1 cached sale (10000) + 2 remote sales (20000 + 30000) = 60000 total revenue
      expect(analysis.netRevenueMinor, equals(60000));
      expect(analysis.productBreakdown.length, equals(3));
    });

    // 9.12 Offline coverage must distinguish unknown coverage from verified empty reporting period
    test('9.12 Offline coverage must distinguish unknown coverage from verified empty reporting period', () async {
      InsightsRepository.clearForTesting();
      SalesRepository.clearLocalSalesForTesting();
      // Disconnect remote client (offline)
      InsightsRepository.instance.setClientForTesting(null);
      InsightsRepository.clearOfflineCacheCompletenessForTesting();

      // Operational local sale exists in SalesRepository
      final partialSale = Sale(
        id: 'sale-partial-op',
        saleNumber: 'REC-PARTIAL',
        businessId: testBizId,
        locationId: testLocId,
        currencyCode: 'INR',
        subtotalMinor: 10000,
        taxMinor: 0,
        totalMinor: 10000,
        status: 'completed',
        completedAt: DateTime.utc(2026, 10, 25, 10, 0, 0),
        items: [],
      );
      SalesRepository.addLocalSaleForTesting(partialSale);

      // Case A: Partial cache without verified coverage must throw StateError
      await expectLater(
        InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: testLocId,
          referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Offline sales cache coverage is unknown or unverified'),
        )),
      );

      // Case B: Empty cache without verified coverage must NOT masquerade as complete zero activity
      SalesRepository.clearLocalSalesForTesting();
      await expectLater(
        InsightsRepository.instance.getWeeklySalesSummary(
          businessId: testBizId,
          locationId: testLocId,
          referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Offline sales cache coverage is unknown or unverified'),
        )),
      );

      // Case C: Empty cache with verified production coverage returns verified empty reporting period
      InsightsRepository.recordOfflineCoverage(testBizId, isVerified: true);

      final verifiedEmptySummary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
      );
      expect(verifiedEmptySummary.hasData, isFalse);
      expect(verifiedEmptySummary.ordersCount, equals(0));
      expect(verifiedEmptySummary.netRevenueMinor, equals(0));

      // Case D: With verified coverage and cached sales, query returns complete data
      SalesRepository.addLocalSaleForTesting(partialSale);
      final verifiedPopulatedSummary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
      );
      expect(verifiedPopulatedSummary.hasData, isTrue);
      expect(verifiedPopulatedSummary.ordersCount, equals(1));
      expect(verifiedPopulatedSummary.netRevenueMinor, equals(10000));

      InsightsRepository.clearOfflineCacheCompletenessForTesting();
    });

    // 9.7 Daily chart negative day rendering
    testWidgets('9.7 Daily chart renders truthful negative net sales with readable signed tooltip', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      final now = DateTime.now();
      final dayKey = now.subtract(const Duration(days: 1)).toUtc().toIso8601String();

      final sales = [
        {
          'id': 'sale-small',
          'business_id': testBizId,
          'location_id': testLocId,
          'status': 'completed',
          'total_amount_minor': 5000,
          'subtotal_minor': 5000,
          'tax_minor': 0,
          'completed_at': dayKey,
          'created_at': dayKey,
          'sale_items': [
            {'product_id': 'p1', 'product_name_snapshot': 'Item 1', 'quantity': 1, 'line_total_minor': 5000, 'taxable_amount_minor': 5000}
          ],
        },
      ];

      final returns = [
        SaleReturn(
          id: 'ret-large',
          saleId: 'sale-past',
          number: 'RET-L-01',
          saleNumber: 'REC-P-01',
          customer: 'Walk-in',
          location: testLocId,
          locationId: testLocId,
          createdAt: DateTime.parse(dayKey),
          status: 'completed',
          reason: 'Bulk Refund',
          currencyCode: 'INR',
          totalMinor: 20000,
          subtotalMinor: 20000,
          taxMinor: 0,
          lines: [],
        ),
      ];

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/')) {
          return http.Response('RPC fallback', 404, request: request);
        }
        if (request.url.path.contains('sale_returns')) {
          return _mockJson([
            {
              'id': 'ret-large',
              'sale_id': 'sale-past',
              'return_number': 'RET-L-01',
              'location_id': testLocId,
              'status': 'completed',
              'refund_total_minor': 20000,
              'refund_subtotal_minor': 20000,
              'refund_tax_minor': 0,
              'created_at': dayKey,
              'sales': {'sale_number': 'REC-P-01'},
              'locations': {'name': 'Main Store'},
              'sale_return_items': [],
            }
          ], 200, request);
        }
        if (request.url.path.contains('sales')) {
          return _mockJson(sales, 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Main Store')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);
      InsightsRepository.setLocalReturnsForTesting(testBizId, returns);

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: WeeklySalesSummaryView(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final tooltipFinder = find.byType(Tooltip);
      expect(tooltipFinder, findsWidgets);

      bool foundNegativeTooltip = false;
      for (final element in tooltipFinder.evaluate()) {
        final widget = element.widget as Tooltip;
        if (widget.message?.contains('-₹150') == true) {
          foundNegativeTooltip = true;
          break;
        }
      }
      expect(foundNegativeTooltip, isTrue, reason: 'Negative day should display readable signed tooltip message');
    });

    // 9.13 Header-only refund marks product margins unavailable in model and renders Unavailable in ProfitabilityAnalysisView
    testWidgets('9.13 Header-only refund marks product margins unavailable in model and renders Unavailable in ProfitabilityAnalysisView', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      final sale = Sale(
        id: 'sale-item-cogs',
        saleNumber: 'REC-HO-SALE',
        businessId: testBizId,
        locationId: testLocId,
        currencyCode: 'INR',
        subtotalMinor: 50000,
        taxMinor: 0,
        totalMinor: 50000,
        status: 'completed',
        completedAt: DateTime.utc(2026, 10, 25, 10, 0, 0),
        items: [
          const SaleItem(
            id: 'item-ho',
            saleId: 'sale-item-cogs',
            productId: 'p-ho',
            skuSnapshot: 'SKU-HO',
            productNameSnapshot: 'Chanderi Silk Kurta',
            quantity: 1,
            unitPriceMinor: 50000,
            unitCostMinor: 25000,
            taxableAmountMinor: 50000,
            lineTotalMinor: 50000,
          ),
        ],
      );

      final headerOnlyReturn = SaleReturn(
        id: 'ret-ho-view',
        saleId: 'sale-item-cogs',
        number: 'RET-HO-VIEW',
        saleNumber: 'REC-HO-SALE',
        customer: 'Walk-in',
        location: testLocId,
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 25, 12, 0, 0),
        status: 'completed',
        reason: 'Store Credit Refund',
        currencyCode: 'INR',
        totalMinor: 10000,
        subtotalMinor: 10000,
        taxMinor: 0,
        lines: [],
      );

      InsightsRepository.clearForTesting();
      SalesRepository.clearLocalSalesForTesting();
      InsightsRepository.setLocalSalesForTesting(testBizId, [sale]);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [headerOnlyReturn]);

      final analysis = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: testBizId,
        locationId: testLocId,
        period: 'Past 7 Days: Recent',
        referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
      );

      expect(analysis.isProductBreakdownAvailable, isFalse);
      expect(analysis.productBreakdown.first.isAvailable, isFalse);
      expect(analysis.productBreakdown.first.costMinor, isNull);
      expect(analysis.productBreakdown.first.marginPercentage, isNull);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProfitabilityAnalysisView(initialModel: analysis),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Product Profitability Breakdown'), findsOneWidget);
      expect(find.text('Chanderi Silk Kurta'), findsOneWidget);
      expect(find.text('Unavailable'), findsWidgets);

      InsightsRepository.clearForTesting();
      SalesRepository.clearLocalSalesForTesting();
    });

    // 9.14 Report date labels and reference codes format in resolved reporting timezone
    testWidgets('9.14 Report date labels and reference codes format in resolved reporting timezone', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      const bizTzOffset = Duration(hours: 5, minutes: 30);
      ReportingDateHelper.testTzOffsetOverride = bizTzOffset;

      // In IST (+05:30), 2026-10-26 12:00:00 UTC is Oct 26 17:30 IST.
      // The 7-day reporting period runs Oct 20 to Oct 26 local calendar days
      // (query UTC boundary starts 2026-10-19 18:30:00 UTC).
      final refDate = DateTime.utc(2026, 10, 26, 12, 0, 0);

      final sale = Sale(
        id: 'sale-tz-report',
        saleNumber: 'REC-TZ-01',
        businessId: testBizId,
        locationId: testLocId,
        currencyCode: 'INR',
        subtotalMinor: 20000,
        taxMinor: 0,
        totalMinor: 20000,
        status: 'completed',
        completedAt: DateTime.utc(2026, 10, 25, 10, 0, 0),
        items: [
          const SaleItem(
            id: 'item-tz-1',
            saleId: 'sale-tz-report',
            productId: 'p-tz-1',
            skuSnapshot: 'SKU-TZ-1',
            productNameSnapshot: 'Banarasi Dupatta',
            quantity: 1,
            unitPriceMinor: 20000,
            unitCostMinor: 10000,
            taxableAmountMinor: 20000,
            lineTotalMinor: 20000,
          ),
        ],
      );

      InsightsRepository.clearForTesting();
      SalesRepository.clearLocalSalesForTesting();
      InsightsRepository.setLocalSalesForTesting(testBizId, [sale]);
      InsightsRepository.setLocalReturnsForTesting(testBizId, []);

      final summaryModel = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: refDate,
        timezoneOffset: bizTzOffset,
      );

      // Verify reference code formats date in resolved timezone (2026-10-26, not UTC date)
      expect(summaryModel.reportReference, contains('TS-REP-20261026-'));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeeklySalesSummaryView(initialSummary: summaryModel),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Formatted header must show 'Oct 20 - Oct 26, 2026' in IST, NOT 'Oct 19' (the UTC query boundary)
      expect(find.textContaining('Oct 20 - Oct 26, 2026'), findsOneWidget);
      expect(find.textContaining('Oct 19'), findsNothing);

      ReportingDateHelper.testTzOffsetOverride = null;
      InsightsRepository.clearForTesting();
      SalesRepository.clearLocalSalesForTesting();
    });

    // 9.15 Return-only weekly report preserves visible refund activity, signed totals, and does not show empty content
    testWidgets('9.15 Return-only weekly report preserves visible refund activity and signed totals in WeeklySalesSummaryView', (WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));

      final returnOnly = SaleReturn(
        id: 'ret-only-01',
        saleId: 'sale-past-01',
        number: 'RET-ONLY-01',
        saleNumber: 'REC-P-01',
        customer: 'Walk-in',
        location: testLocId,
        locationId: testLocId,
        createdAt: DateTime.utc(2026, 10, 25, 11, 0, 0),
        status: 'completed',
        reason: 'Customer Return',
        currencyCode: 'INR',
        totalMinor: 10000,
        subtotalMinor: 10000,
        taxMinor: 0,
        lines: [],
      );

      final transport = MockClient((request) async {
        if (request.url.path.contains('rpc/')) {
          return http.Response('RPC fallback', 404, request: request);
        }
        if (request.url.path.contains('sale_returns')) {
          return _mockJson([
            {
              'id': 'ret-only-01',
              'sale_id': 'sale-past-01',
              'return_number': 'RET-ONLY-01',
              'location_id': testLocId,
              'status': 'completed',
              'refund_total_minor': 10000,
              'refund_subtotal_minor': 10000,
              'refund_tax_minor': 0,
              'created_at': '2026-10-25T11:00:00Z',
              'sales': {'sale_number': 'REC-P-01'},
              'locations': {'name': 'Main Store'},
              'sale_return_items': [],
            }
          ], 200, request);
        }
        if (request.url.path.contains('sales')) {
          return _mockJson([], 200, request);
        }
        if (request.url.path.contains('locations')) {
          return _mockJson([_mockLocation(id: testLocId, name: 'Main Store')], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _InjectedSupabaseClient(transport: transport);
      InsightsRepository.instance.setClientForTesting(client);
      SalesRepository.instance.setClientForTesting(client);
      InsightsRepository.setLocalReturnsForTesting(testBizId, [returnOnly]);

      final summary = await InsightsRepository.instance.getWeeklySalesSummary(
        businessId: testBizId,
        locationId: testLocId,
        referenceDate: DateTime.utc(2026, 10, 26, 12, 0, 0),
      );

      // Model must have hasData = true, ordersCount = 0, and netRevenueMinor = -10000
      expect(summary.hasData, isTrue);
      expect(summary.ordersCount, equals(0));
      expect(summary.netRevenueMinor, equals(-10000));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WeeklySalesSummaryView(initialSummary: summary),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Must NOT show empty placeholder
      expect(find.text('No completed sales were recorded during this 7-day reporting cycle. Current inventory on-hand stands at '), findsNothing);
      expect(find.text('No Sales'), findsNothing);

      // Must show signed revenue and refund trend badge
      expect(find.text('-₹100'), findsWidgets);
      expect(find.text('Refunds'), findsOneWidget);
      expect(find.text('Refund Reconciliation'), findsOneWidget);

      InsightsRepository.clearForTesting();
      SalesRepository.clearLocalSalesForTesting();
    });
  });
}
