import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/ai_studio/data/demand_forecast_repository.dart';
import 'package:threadstock/features/ai_studio/presentation/pages/ai_studio_page.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/ai_actions_view.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/ai_history_view.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/demand_forecast_view.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/product_demand_forecast_view.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/proposal_detail_view.dart';
import 'package:threadstock/features/insights/data/insights_repository.dart';
import 'package:threadstock/features/insights/data/insights_snapshot_access.dart';
import 'package:threadstock/features/insights/data/insights_snapshot_store.dart';
import 'package:threadstock/features/insights/domain/models/insights_models.dart';
import 'package:threadstock/features/insights/presentation/pages/insights_page.dart';
import 'package:threadstock/features/insights/presentation/widgets/dead_stock_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/insights_state_widgets.dart';
import 'package:threadstock/features/insights/presentation/widgets/location_comparison_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/report_studio_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/schedule_automated_report_dialog.dart';
import 'package:threadstock/features/insights/presentation/widgets/weekly_sales_summary_view.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

const String _testBizId = '00000000-0000-4000-8000-000000000001';
const String _testUserId = 'stage6-test-user-id';

class _OfflineTestHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw const SocketException(
      'Unexpected network call in isolated offline test environment',
    );
  }
}

void _authenticateUser({
  bool isOwner = false,
  Set<String>? permissions,
  String locationScope = 'all',
}) {
  final user = User(
    id: _testUserId,
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  );
  AuthService.instance.setAuthenticatedForTesting(
    user: user,
    session: Session(
      accessToken: 'stage6-test-session',
      tokenType: 'bearer',
      user: user,
      expiresIn: 3600,
    ),
  );
  AuthorizationService.instance.setPermissionsForTesting(
    isOwner: isOwner,
    userId: _testUserId,
    businessId: _testBizId,
    locationScope: locationScope,
    permissions: permissions ?? {'insights.view'},
  );
}

class _PermissionDeniedInsightsRepository extends Fake implements InsightsRepository {
  @override
  Future<WeeklySalesSummaryModel> getWeeklySalesSummary({
    required String businessId,
    String? locationId,
    DateTime? referenceDate,
    Duration? timezoneOffset,
  }) async {
    throw const PostgrestException(
      message: 'permission denied for table sales',
      code: '42501',
    );
  }
}

class _ControlledPendingInsightsRepository extends Fake implements InsightsRepository {
  final Completer<WeeklySalesSummaryModel> completer;
  _ControlledPendingInsightsRepository(this.completer);

  @override
  Future<WeeklySalesSummaryModel> getWeeklySalesSummary({
    required String businessId,
    String? locationId,
    DateTime? referenceDate,
    Duration? timezoneOffset,
  }) {
    return completer.future;
  }
}

class _RetryableInsightsRepository extends Fake implements InsightsRepository {
  int attempts = 0;
  final WeeklySalesSummaryModel successData;
  _RetryableInsightsRepository(this.successData);

  @override
  Future<WeeklySalesSummaryModel> getWeeklySalesSummary({
    required String businessId,
    String? locationId,
    DateTime? referenceDate,
    Duration? timezoneOffset,
  }) async {
    attempts++;
    if (attempts == 1) {
      throw http.ClientException('Transient network error');
    }
    return successData;
  }
}

class _AuthRequiredInsightsRepository extends Fake implements InsightsRepository {
  @override
  Future<WeeklySalesSummaryModel> getWeeklySalesSummary({
    required String businessId,
    String? locationId,
    DateTime? referenceDate,
    Duration? timezoneOffset,
  }) async {
    throw const PostgrestException(
      message: 'JWT expired or user unauthenticated',
      code: '401',
    );
  }
}

Widget _wrap(Widget child, {Size? size}) {
  return MaterialApp(
    home: Scaffold(
      body: SizedBox(
        width: size?.width,
        height: size?.height,
        child: child,
      ),
    ),
  );
}

WeeklySalesSummaryModel _sampleSummary({
  bool isCoverageQualified = true,
  DateTime? cachedAt,
  bool hasData = true,
}) {
  final now = DateTime.utc(2026, 10, 28, 12, 0);
  return WeeklySalesSummaryModel(
    startDate: DateTime.utc(2026, 10, 21),
    endDate: DateTime.utc(2026, 10, 27),
    locationId: 'all',
    locationName: 'All Active Locations',
    netRevenueMinor: hasData ? 12500000 : 0,
    unitsSold: hasData ? 150 : 0,
    ordersCount: hasData ? 45 : 0,
    averageOrderValueMinor: hasData ? 277777 : 0,
    onHandUnits: 420,
    dailyBars: List.generate(
      7,
      (i) => WeeklyDailyBar(
        day: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i],
        dateIso: DateTime.utc(2026, 10, 21 + i).toIso8601String(),
        netSalesMinor: hasData ? (1500000 + i * 100000) : 0,
        ordersCount: hasData ? (5 + i) : 0,
        fraction: hasData ? (0.10 + i * 0.02) : 0,
        isPeak: i == 4,
      ),
    ),
    topStyles: const [],
    hasData: hasData,
    reportReference: 'TS-REP-20261027-ALL',
    generatedAt: now,
    peakDayName: 'Fri',
    peakDayPercentage: 25,
    timezoneOffset: Duration.zero,
    refundTotalMinor: 0,
    isCoverageQualified: isCoverageQualified,
    cachedAt: cachedAt,
  );
}

LocationComparisonModel _sampleLocationComparisonModel() {
  return const LocationComparisonModel(
    period: 'Past 30 Days: Oct 1 - Oct 31',
    isSingleLocation: false,
    hasData: true,
    isCoverageQualified: true,
    locations: [
      LocationComparisonItem(
        id: 'loc-flagship',
        name: 'Primary Flagship',
        isPrimary: true,
        revenueMinor: 51200000,
        unitsSold: 280,
        ordersCount: 95,
        stockValueMinor: 125000000,
        stockUnits: 1450,
        isStockAvailable: true,
        avgMarginPercentage: 42.5,
      ),
      LocationComparisonItem(
        id: 'loc-hub-a',
        name: 'Distribution Hub A',
        isPrimary: false,
        revenueMinor: 36500000,
        unitsSold: 195,
        ordersCount: 60,
        stockValueMinor: 180000000,
        stockUnits: 2100,
        isStockAvailable: true,
        avgMarginPercentage: 38.0,
      ),
    ],
  );
}

DeadStockAnalysisModel _sampleDeadStockData() {
  return const DeadStockAnalysisModel(
    period: 'Past 90 Days (Stagnant Stock)',
    thresholdDays: 90,
    totalStagnantUnits: 320,
    totalStagnantValue: 200000.0,
    totalKnownValuationMinor: 20000000,
    itemsMissingCostCount: 0,
    hasUnrecordedCosts: false,
    categoryStagnantUnits: {'Dresses': 45, 'Jackets': 55},
    stagnantItems: [
      DeadStockProductItem(
        productId: 'prod-ds-1',
        variantId: 'var-ds-1',
        name: 'Raw Silk Evening Gown',
        sku: 'DS-SLK-01',
        category: 'Dresses',
        ageDays: 114,
        onHandQty: 45,
        numericValue: 99000.0,
        locationName: 'Primary Flagship',
        unitCostMinor: 220000,
        valuationMinor: 9900000,
        inactivityDays: 114,
      ),
      DeadStockProductItem(
        productId: 'prod-ds-2',
        variantId: 'var-ds-2',
        name: 'Linen Casual Blazer',
        sku: 'DS-LNN-02',
        category: 'Jackets',
        ageDays: 98,
        onHandQty: 55,
        numericValue: 85500.0,
        locationName: 'Distribution Hub A',
        unitCostMinor: 155454,
        valuationMinor: 8550000,
        inactivityDays: 98,
      ),
    ],
    hasDeadStock: true,
    isUnavailable: false,
    isCoverageQualified: true,
  );
}

DemandForecastSummary _sampleForecastSummary({bool isReady = true}) {
  return DemandForecastSummary(
    state: isReady ? ForecastUiState.ready : ForecastUiState.insufficientData,
    businessId: _testBizId,
    locationId: 'all',
    productsCount: 12,
    variantsCount: 36,
    locationsCount: 2,
    inventoryBalancesCount: 48,
    ledgerRowsCount: 120,
    demandObservationsCount: 34,
    distinctDaysCount: 14,
    isReady: isReady,
    forecastedSales: isReady ? '₹3,45,000' : null,
    recommendedOrders: isReady ? '180 units' : null,
    highRiskSkus: isReady ? '3 SKUs' : null,
    readinessConditions: const [
      ForecastReadinessCondition(
        title: 'Product catalog created',
        isMet: true,
        details: '12 active products registered (minimum 3 required)',
      ),
      ForecastReadinessCondition(
        title: 'Inventory tracking started',
        isMet: true,
        details: '48 stock balances tracked across 2 locations',
      ),
      ForecastReadinessCondition(
        title: 'More sales history needed',
        isMet: true,
        details: '34 demand activities recorded (minimum 14 required)',
      ),
      ForecastReadinessCondition(
        title: 'More demand observations needed',
        isMet: true,
        details: '14 distinct days recorded (minimum 7 required)',
      ),
    ],
    productsRequiringAttention: isReady
        ? const [
            DemandForecastProductRow(
              name: 'Raw Denim Jacket',
              sku: 'RDJ-01',
              currentStock: '4',
              forecastDemand: '25',
              incoming: '0',
              coverage: '5 days',
              riskLevel: 'Critical',
              riskBg: Color(0xFFFEE2E2),
              riskColor: Color(0xFFDC2626),
              suggestedAction: 'Prepare PO',
            ),
          ]
        : const [],
  );
}

ProposalProductItem _testProposalProduct() {
  return ProposalProductItem(
    name: 'Verified Test Shirt',
    sku: 'TS-01',
    location: 'Flagship Store',
    available: 5,
    forecast: 20,
    recommended: 15,
    supplier: 'Authorized Vendor',
    unitCost: '₹1,200',
    totalCost: '₹18,000',
    imageAsset: '',
  );
}

HistoryEventItem _testHistoryEvent({String? fullResponse}) {
  return HistoryEventItem(
    id: 'EVT-TEST-001',
    time: '10:00 AM',
    dotColor: const Color(0xFFBA8A55),
    isDotHollow: false,
    icon: Icons.auto_awesome_rounded,
    iconColor: const Color(0xFFB45309),
    iconBg: const Color(0xFFFFFDF9),
    title: 'Verified Replenishment Alert',
    subtitle: 'Replenishment proposal prepared for test.',
    statusLabel: 'Completed',
    statusBg: const Color(0xFFECFDF5),
    statusColor: const Color(0xFF059669),
    category: 'recommendations',
    fullResponse: fullResponse,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late Directory tempDir;
  late File snapshotFile;
  late File prefsFile;
  late File locationsCacheFile;

  setUpAll(() {
    HttpOverrides.global = _OfflineTestHttpOverrides();
  });

  tearDownAll(() {
    HttpOverrides.global = null;
    AppPreferencesService.customPrefsFilePathForTesting = null;
    LocationRepository.customCacheFileForTesting = null;
    LocationRepository.clearTestingLocations();
  });

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('insights_stage6_tier_a_test_');
    snapshotFile = File('${tempDir.path}/snapshots.json');
    prefsFile = File('${tempDir.path}/user_preferences.json');
    locationsCacheFile = File('${tempDir.path}/locations_cache.json');

    AppPreferencesService.customPrefsFilePathForTesting = prefsFile.path;
    AppPreferencesService.resetForTesting(seen: true, businessId: _testBizId);

    LocationRepository.customCacheFileForTesting = locationsCacheFile;
    LocationRepository.clearTestingLocations();
    LocationRepository.setLocationsForTesting(_testBizId, [
      const StockLocation(
        id: 'loc-flagship',
        businessId: _testBizId,
        name: 'Primary Flagship',
        locationType: 'store',
        status: 'active',
      ),
      const StockLocation(
        id: 'loc-hub-a',
        businessId: _testBizId,
        name: 'Distribution Hub A',
        locationType: 'warehouse',
        status: 'active',
      ),
    ]);

    InsightsSnapshotStore.clearForTesting();
    InsightsSnapshotStore.setStorageFileForTesting(snapshotFile);
    InsightsRepository.clearForTesting();
    SalesRepository.clearLocalSalesForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(_testBizId);
    _authenticateUser(permissions: {'insights.view'});
    bindInsightsSnapshotAccess();
  });

  tearDown(() {
    InsightsSnapshotStore.clearForTesting();
    InsightsSnapshotStore.setStorageFileForTesting(null);
    InsightsRepository.clearForTesting();
    InsightsRepository.instance.setClientForTesting(null);
    DemandForecastRepository.setClientForTesting(null);
    SalesRepository.clearLocalSalesForTesting();
    LocationRepository.clearTestingLocations();
    LocationRepository.customCacheFileForTesting = null;
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    AuthorizationService.instance.resetForTesting();
    AuthService.instance.resetForTesting();
    AppPreferencesService.resetForTesting();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  group('Group 1: Supported Parent Navigation & Title Changes', () {
    testWidgets('InsightsPage emits initial title via PostFrameCallback and navigates to WeeklySalesSummary', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final titles = <String>[];
      await tester.pumpWidget(
        _wrap(
          InsightsPage(
            initialMode: InsightsViewMode.reportStudio,
            onTitleChanged: (t) => titles.add(t),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(titles, contains('Report Studio'));

      // Navigate to WeeklySalesSummary
      final weeklyTile = find.text('Weekly Sales Summary');
      expect(weeklyTile, findsOneWidget);
      await tester.tap(weeklyTile);
      await tester.pumpAndSettle();

      expect(find.byType(WeeklySalesSummaryView), findsOneWidget);
      expect(titles.last, 'Weekly Sales Summary');
    });

    testWidgets('InsightsPage emits proper initial titles for analytical sub-sections', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final expectations = {
        InsightsViewMode.weeklySalesSummary: 'Weekly Sales Summary',
        InsightsViewMode.locationComparison: 'Location Comparison',
        InsightsViewMode.deadStock: 'Dead Stock Analysis',
        InsightsViewMode.profitabilityAnalysis: 'Profitability Analysis',
        InsightsViewMode.reportStudio: 'Report Studio',
      };

      for (final entry in expectations.entries) {
        String? reportedTitle;
        await tester.pumpWidget(
          _wrap(
            InsightsPage(
              key: ValueKey(entry.key),
              initialMode: entry.key,
              onTitleChanged: (t) => reportedTitle = t,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          reportedTitle,
          entry.value,
          reason: 'Initial title for ${entry.key} must be emitted',
        );
      }
    });

    testWidgets('AiStudioPage transitions view mode and emits titles on explicit navigation', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final titles = <String>[];
      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.demandForecast,
            initialForecastSummary: _sampleForecastSummary(isReady: true),
            onTitleChanged: (t) => titles.add(t),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(DemandForecastView), findsOneWidget);

      // Navigate to Forecast Detail via header button
      final fullForecastBtn = find.text('View Full Forecast');
      expect(fullForecastBtn, findsOneWidget);
      await tester.ensureVisible(fullForecastBtn);
      await tester.tap(fullForecastBtn);
      await tester.pumpAndSettle();

      expect(find.byType(ProductDemandForecastView), findsOneWidget);
      expect(titles, contains('Forecast Detail'));
    });

    testWidgets('AiStudioPage history and proposal views navigate to AiActionsView', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Proposal Detail breadcrumb navigation to AiActions
      await tester.pumpWidget(
        _wrap(
          const AiStudioPage(
            initialMode: AiStudioViewMode.proposalDetail,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ProposalDetailView), findsOneWidget);
      final actionsBreadcrumb = find.text('AI Actions');
      expect(actionsBreadcrumb, findsOneWidget);
      await tester.tap(actionsBreadcrumb);
      await tester.pumpAndSettle();

      expect(find.byType(AiActionsView), findsOneWidget);

      // 2. History view related actions navigation
      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            key: const ValueKey('ai-history-nav-test'),
            initialMode: AiStudioViewMode.aiHistory,
            initialHistoryEvents: [_testHistoryEvent()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AiHistoryView), findsOneWidget);
      final relatedActionsBtn = find.text('View Related Actions');
      expect(relatedActionsBtn, findsOneWidget);
      await tester.tap(relatedActionsBtn);
      await tester.pumpAndSettle();

      expect(find.byType(AiActionsView), findsOneWidget);
    });
  });

  group('Group 2: Responsive Layout Adaptability & Overflow Verification (1280×800, 800×600, 400×800)', () {
    const viewports = {
      'Desktop (1280.0x800.0)': Size(1280, 800),
      'Tablet (800.0x600.0)': Size(800, 600),
      'Mobile (400.0x800.0)': Size(400, 800),
    };

    for (final vp in viewports.entries) {
      testWidgets('WeeklySalesSummaryView renders without overflow at ${vp.key}', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(vp.value);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(WeeklySalesSummaryView(initialSummary: _sampleSummary()), size: vp.value),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(WeeklySalesSummaryView), findsOneWidget);
      });

      testWidgets('ReportStudioView renders without overflow at ${vp.key}', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(vp.value);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(_wrap(const ReportStudioView(), size: vp.value));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(ReportStudioView), findsOneWidget);
      });

      testWidgets('LocationComparisonView renders populated data without overflow at ${vp.key}', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(vp.value);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            LocationComparisonView(initialModel: _sampleLocationComparisonModel()),
            size: vp.value,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(LocationComparisonView), findsOneWidget);
        expect(find.byType(InsightsTransientErrorCard), findsNothing);
        expect(find.byType(InsightsMissingBusinessCard), findsNothing);
        expect(find.text('Primary Flagship'), findsAtLeastNWidgets(1));
        expect(find.text('Distribution Hub A'), findsAtLeastNWidgets(1));
        expect(find.text('₹512000'), findsAtLeastNWidgets(1));
      });

      testWidgets('DeadStockView renders populated data without overflow at ${vp.key}', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(vp.value);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            DeadStockView(initialData: _sampleDeadStockData()),
            size: vp.value,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(DeadStockView), findsOneWidget);
        expect(find.byType(InsightsTransientErrorCard), findsNothing);
        expect(find.byType(InsightsMissingBusinessCard), findsNothing);
        expect(find.text('Raw Silk Evening Gown'), findsOneWidget);
        expect(find.text('320 Units'), findsOneWidget);
        expect(find.text('₹2.00L'), findsAtLeastNWidgets(1));
      });

      testWidgets('DemandForecastView renders without overflow at ${vp.key}', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(vp.value);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            DemandForecastView(initialSummary: _sampleForecastSummary(isReady: true)),
            size: vp.value,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(DemandForecastView), findsOneWidget);
      });

      testWidgets('ProposalDetailView renders without overflow at ${vp.key}', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(vp.value);
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          _wrap(
            ProposalDetailView(initialProducts: [_testProposalProduct()]),
            size: vp.value,
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(ProposalDetailView), findsOneWidget);
      });
    }

    testWidgets('DemandForecastView horizontal scroll exposes action controls and columns at 400x800', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          DemandForecastView(initialSummary: _sampleForecastSummary(isReady: true)),
          size: const Size(400, 800),
        ),
      );
      await tester.pumpAndSettle();

      // Find horizontal SingleChildScrollView
      final horizontalScroll = find.byWidgetPredicate(
        (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      );
      expect(horizontalScroll, findsAtLeastNWidgets(1));

      // Ensure table is visible in viewport before scrolling horizontally
      await tester.ensureVisible(horizontalScroll.last);
      await tester.pumpAndSettle();

      final scrollableFinder = find.descendant(of: horizontalScroll.last, matching: find.byType(Scrollable));
      final scrollableState = tester.state<ScrollableState>(scrollableFinder);
      expect(scrollableState.position.pixels, 0.0);

      // Drag left to reveal right-hand action column without suppressing missed-drag warnings
      await tester.drag(horizontalScroll.last, const Offset(-350, 0));
      await tester.pumpAndSettle();

      // Verify horizontal offset actually changed
      expect(scrollableState.position.pixels, greaterThan(0.0));

      // Scope assertion specifically to the table row action, not the inspector CTA
      final tableRowAction = find.descendant(
        of: horizontalScroll.last,
        matching: find.text('Prepare PO'),
      );
      expect(tableRowAction, findsOneWidget);
      expect(tableRowAction.hitTestable(), findsOneWidget);
    });

    testWidgets('ProposalDetailView horizontal scroll exposes table columns at 400x800', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(400, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          ProposalDetailView(initialProducts: [_testProposalProduct()]),
          size: const Size(400, 800),
        ),
      );
      await tester.pumpAndSettle();

      final horizontalScroll = find.byWidgetPredicate(
        (w) => w is SingleChildScrollView && w.scrollDirection == Axis.horizontal,
      );
      expect(horizontalScroll, findsAtLeastNWidgets(1));

      // Scroll table vertically into view first so it is within hit-testable bounds
      await tester.ensureVisible(horizontalScroll.last);
      await tester.pumpAndSettle();

      final scrollableFinder = find.descendant(of: horizontalScroll.last, matching: find.byType(Scrollable));
      final scrollableState = tester.state<ScrollableState>(scrollableFinder);
      expect(scrollableState.position.pixels, 0.0);

      // Drag left to expose right-hand cost and action columns without suppressing warnings
      await tester.drag(horizontalScroll.last, const Offset(-480, 0));
      await tester.pumpAndSettle();

      // Verify horizontal scroll offset actually changed
      expect(scrollableState.position.pixels, greaterThan(0.0));

      // Assert requested columns lie within the table's visible clip
      final tableClipRect = tester.getRect(horizontalScroll.last);

      final vendorFinder = find.text('Authorized Vendor');
      expect(vendorFinder, findsOneWidget);
      final vendorRect = tester.getRect(vendorFinder);
      expect(vendorRect.left, greaterThanOrEqualTo(tableClipRect.left - 1.0));
      expect(vendorRect.right, lessThanOrEqualTo(tableClipRect.right + 1.0));

      final costFinder = find.text('₹18,000');
      expect(costFinder, findsOneWidget);
      final costRect = tester.getRect(costFinder);
      expect(costRect.left, greaterThanOrEqualTo(tableClipRect.left - 1.0));
      expect(costRect.right, lessThanOrEqualTo(tableClipRect.right + 1.0));
    });

    testWidgets('AiHistoryView asserts relative geometry between timeline and inspector across breakpoints', (
      WidgetTester tester,
    ) async {
      // 1. Wide Desktop (1280x800 >= 1060px) -> side-by-side split layout (horizontal geometry)
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          AiHistoryView(initialEvents: [_testHistoryEvent()]),
          size: const Size(1280, 800),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final wideTimelineRect = tester.getRect(find.text('AI History'));
      final wideInspectorRect = tester.getRect(find.text('Activity Inspector'));
      expect(wideTimelineRect.right, lessThan(wideInspectorRect.left));

      // 2. Compact Tablet (800x600 < 1060px) -> stacked vertical layout (vertical geometry)
      await tester.binding.setSurfaceSize(const Size(800, 600));
      await tester.pumpWidget(
        _wrap(
          AiHistoryView(initialEvents: [_testHistoryEvent()]),
          size: const Size(800, 600),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      final narrowTimelineRect = tester.getRect(find.text('AI History'));
      final narrowInspectorRect = tester.getRect(find.text('Activity Inspector'));
      expect(narrowTimelineRect.bottom, lessThan(narrowInspectorRect.top));
    });
  });

  group('Group 3: Interactive Control Hit-Testing & Scroll-Into-View', () {
    testWidgets('Interactive controls in ReportStudioView and WeeklySalesSummaryView are hit-testable', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          ReportStudioView(
            onSelectReport: (_) {},
            onManageAutomations: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Hit-test Schedule button in header
      final scheduleBtn = find.text('Schedule Report');
      expect(scheduleBtn, findsOneWidget);
      await tester.ensureVisible(scheduleBtn);
      expect(scheduleBtn.hitTestable(), findsOneWidget);
      await tester.tap(scheduleBtn);
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);

      // Close dialog via Cancel
      final cancelBtn = find.text('Cancel');
      expect(cancelBtn, findsOneWidget);
      await tester.ensureVisible(cancelBtn);
      expect(cancelBtn.hitTestable(), findsOneWidget);
      await tester.tap(cancelBtn);
      await tester.pumpAndSettle();
      expect(find.byType(ScheduleAutomatedReportDialog), findsNothing);
    });

    testWidgets('DeadStockView inactivity threshold options are hit-testable and update state', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_wrap(DeadStockView(initialData: _sampleDeadStockData())));
      await tester.pumpAndSettle();

      // Find threshold popup selector
      final dropdown = find.byTooltip('Select Inactivity Threshold');
      expect(dropdown, findsOneWidget);
      await tester.ensureVisible(dropdown);
      expect(dropdown.hitTestable(), findsOneWidget);

      await tester.tap(dropdown);
      await tester.pumpAndSettle();

      // Inactivity threshold options: 60, 90, 120, 180+
      expect(find.text('Past 60 Days (Aging Stock)').last, findsOneWidget);
      expect(find.text('Past 90 Days (Stagnant Stock)').last, findsOneWidget);
      expect(find.text('Past 120 Days (Critical Inactive)').last, findsOneWidget);
      expect(find.text('Past 180+ Days (Severe Dead Stock)').last, findsOneWidget);

      // Select 120 days
      await tester.tap(find.text('Past 120 Days (Critical Inactive)').last);
      await tester.pumpAndSettle();

      expect(find.text('Past 120 Days (Critical Inactive)'), findsOneWidget);
    });

    testWidgets('ProposalDetailView Approve & Prepare PO button is hit-testable and emits truthful rejection', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.proposalDetail,
            initialProposalProducts: [_testProposalProduct()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final approveBtn = find.text('Approve & Prepare PO');
      expect(approveBtn, findsOneWidget);
      await tester.ensureVisible(approveBtn);
      expect(approveBtn.hitTestable(), findsOneWidget);

      await tester.tap(approveBtn);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Automated purchase order generation from replenishment proposals is not supported in this release. Please create purchase orders directly via the Purchasing module.',
        ),
        findsOneWidget,
      );
    });
  });

  group('Group 4: Readable, Contained Text, Tables, Charts and Banners', () {
    testWidgets('WeeklySalesSummaryView KPI stat cards and daily bars render within readable bounds', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(WeeklySalesSummaryView(initialSummary: _sampleSummary())),
      );
      await tester.pumpAndSettle();

      // KPI stat cards
      expect(find.text('Net Revenue'), findsAtLeastNWidgets(1));
      expect(find.text('Units Sold'), findsAtLeastNWidgets(1));
      expect(find.text('Avg. Order Value'), findsOneWidget);
      expect(find.text('Stock On-Hand'), findsOneWidget);

      // Verify viewport containment for actual KPI values
      final viewportRect = tester.getRect(find.byType(WeeklySalesSummaryView));
      for (final valueText in ['₹125000', '150', '420']) {
        final valRect = tester.getRect(find.text(valueText));
        expect(viewportRect.contains(valRect.topLeft), isTrue, reason: '$valueText top left must be contained within viewport');
        expect(viewportRect.contains(valRect.bottomRight), isTrue, reason: '$valueText bottom right must be contained within viewport');
      }

      // Scroll down to the revenue velocity chart and assert viewport containment
      final chartHeader = find.text('2. REVENUE & VELOCITY OVERVIEW');
      await tester.scrollUntilVisible(chartHeader, 150, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();

      final chartRect = tester.getRect(chartHeader);
      expect(viewportRect.contains(chartRect.center), isTrue, reason: 'Chart header must be contained within viewport after scroll');

      final fridayBar = find.text('Fri');
      expect(fridayBar, findsOneWidget);
      final barRect = tester.getRect(fridayBar);
      expect(viewportRect.contains(barRect.center), isTrue, reason: 'Daily bar chart must be contained within viewport after scroll');

      expect(find.text('3. TOP PERFORMING STYLES'), findsOneWidget);
    });

    testWidgets('WeeklySalesSummaryView renders cached observation timestamp and coverage qualified in production view', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final fixedCachedAt = DateTime(2026, 10, 24, 8, 45);
      final expectedFormattedTime = DateFormat.yMMMd().add_jm().format(fixedCachedAt);

      await tester.pumpWidget(
        _wrap(
          WeeklySalesSummaryView(
            initialSummary: _sampleSummary(cachedAt: fixedCachedAt, isCoverageQualified: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InsightsCacheSnapshotBanner), findsOneWidget);
      expect(find.textContaining('Coverage: Qualified'), findsOneWidget);
      expect(find.textContaining('Snapshot'), findsWidgets);
      expect(find.textContaining(expectedFormattedTime), findsOneWidget);
      expect(
        find.text(
          'Offline Cache Snapshot · Cached $expectedFormattedTime · Scope: Scoped Snapshot · Coverage: Qualified',
        ),
        findsOneWidget,
      );
      expect(find.text('Verified Snapshot'), findsNothing);
    });

    testWidgets('WeeklySalesSummaryView renders fresh partial-report warning and unverified label when coverage is unqualified', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          WeeklySalesSummaryView(
            initialSummary: _sampleSummary(cachedAt: null, isCoverageQualified: false),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InsightsCacheSnapshotBanner), findsNothing);
      expect(find.textContaining('Offline Cache Snapshot'), findsNothing);
      expect(
        find.textContaining('Partial / Unverified Report: Input records for this weekly period are incomplete or unverified'),
        findsOneWidget,
      );
    });
  });

  group('Group 5: Target-Specific Keyboard Focus, Tab Traversal and Escape Dismissal', () {
    testWidgets('ScheduleAutomatedReportDialog dismisses on Escape key press', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => ScheduleAutomatedReportDialog.show(ctx),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);

      // Send Escape key
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();

      expect(find.byType(ScheduleAutomatedReportDialog), findsNothing);
    });

    testWidgets('ScheduleAutomatedReportDialog Add Recipient sub-dialog focuses TextField, traverses via Tab and Shift+Tab, and adds email', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => ScheduleAutomatedReportDialog.show(ctx),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Tap Add recipient button
      final addRecipientBtn = find.text('+ Add Email');
      expect(addRecipientBtn, findsOneWidget);
      await tester.ensureVisible(addRecipientBtn);
      await tester.tap(addRecipientBtn);
      await tester.pumpAndSettle();

      expect(find.text('Add Recipient Email'), findsOneWidget);
      final emailField = find.byType(TextField);
      expect(emailField, findsOneWidget);

      // Tap to focus TextField
      await tester.tap(emailField);
      await tester.pumpAndSettle();
      final recipientFocusNode = FocusManager.instance.primaryFocus;
      expect(recipientFocusNode, isNotNull);
      expect(
        recipientFocusNode?.context?.findAncestorWidgetOfExactType<EditableText>(),
        isNotNull,
      );

      // Send Tab key: moves focus away from TextField to dialog action button (Cancel TextButton)
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final focusedAfterTab = FocusManager.instance.primaryFocus;
      expect(focusedAfterTab, isNotNull);
      expect(focusedAfterTab != recipientFocusNode, isTrue);
      // Identify the actual focused control as the Cancel TextButton
      final focusedTextButton = focusedAfterTab?.context?.findAncestorWidgetOfExactType<TextButton>();
      expect(focusedTextButton, isNotNull);
      expect(
        find.descendant(of: find.byWidget(focusedTextButton!), matching: find.text('Cancel')),
        findsOneWidget,
      );

      // Send Shift+Tab key: moves focus back to the exact same recipient input
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      expect(FocusManager.instance.primaryFocus, equals(recipientFocusNode));
      expect(
        FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>(),
        isNotNull,
      );

      // Enter text and submit
      await tester.enterText(emailField, 'finance.lead@threadstock.com');
      await tester.pumpAndSettle();

      final submitBtn = find.widgetWithText(ElevatedButton, 'Add');
      await tester.tap(submitBtn);
      await tester.pumpAndSettle();

      expect(find.text('Add Recipient Email'), findsNothing);
      expect(find.text('finance.lead@threadstock.com'), findsOneWidget);
    });

    testWidgets('AiStudioPage AI prompt input receives keyboard focus and handles enter key', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      _authenticateUser(permissions: {'insights.view'});
      await tester.pumpWidget(
        _wrap(const AiStudioPage(initialMode: AiStudioViewMode.assistantWorkspace)),
      );
      await tester.pumpAndSettle();

      final promptField = find.byType(TextField);
      expect(promptField, findsOneWidget);

      await tester.tap(promptField);
      await tester.enterText(promptField, 'Check replenishment status for flagship');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      expect(
        find.text('AI models will become active once operational data requirements are satisfied.'),
        findsOneWidget,
      );
    });
  });

  group('Group 6: Truthful Visual States (Loading, Auth, Business, Permission, Error, Empty, Cached)', () {
    testWidgets('WeeklySalesSummaryView shows loading indicator and disabled/empty state during pending async load', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final completer = Completer<WeeklySalesSummaryModel>();
      final repo = _ControlledPendingInsightsRepository(completer);

      await tester.pumpWidget(
        _wrap(WeeklySalesSummaryView(repository: repo)),
      );
      await tester.pump();

      // In loading state: spinner displayed, document canvas not yet rendered
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Net Revenue'), findsNothing);

      // Complete async request
      completer.complete(_sampleSummary());
      await tester.pumpAndSettle();

      // Populated state displayed
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Net Revenue'), findsAtLeastNWidgets(1));
    });

    testWidgets('WeeklySalesSummaryView exercises Retry button after transient error and transitions to populated state', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final repo = _RetryableInsightsRepository(_sampleSummary());

      await tester.pumpWidget(
        _wrap(WeeklySalesSummaryView(repository: repo)),
      );
      await tester.pumpAndSettle();

      // Error state displayed
      expect(find.byType(InsightsTransientErrorCard), findsOneWidget);
      expect(find.text('Failed to load Weekly Sales Summary'), findsOneWidget);
      final retryBtn = find.text('Retry');
      expect(retryBtn, findsOneWidget);

      // Tap Retry: repo succeeds on attempt 2
      await tester.tap(retryBtn);
      await tester.pumpAndSettle();

      expect(find.byType(InsightsTransientErrorCard), findsNothing);
      expect(find.text('Net Revenue'), findsAtLeastNWidgets(1));
    });

    testWidgets('WeeklySalesSummaryView renders InsightsMissingBusinessCard in production view when business is unselected', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      CurrentBusinessService.instance.setCurrentBusinessId(null);

      await tester.pumpWidget(
        _wrap(const WeeklySalesSummaryView()),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InsightsMissingBusinessCard), findsOneWidget);
      expect(find.text('No Business Selected'), findsOneWidget);
      expect(find.textContaining('Please select or register an active business tenant'), findsOneWidget);
    });

    testWidgets('WeeklySalesSummaryView renders InsightsAuthRequiredCard in production view when authentication is missing', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      CurrentBusinessService.instance.setCurrentBusinessId(_testBizId);

      await tester.pumpWidget(
        _wrap(WeeklySalesSummaryView(repository: _AuthRequiredInsightsRepository())),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InsightsAuthRequiredCard), findsOneWidget);
      expect(find.text('Authentication Required'), findsOneWidget);
    });

    testWidgets('AppShell enforces insights.view permission denial at shell level for Index 6 and 7', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // Authenticate WITHOUT 'insights.view' permission
      _authenticateUser(permissions: {'products.view'});

      // Test Index 6 (Insights)
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AppShell(initialIndex: 6))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Access Restricted'), findsOneWidget);
      expect(find.text("You don't have permission to view Insights."), findsOneWidget);
      expect(find.byType(InsightsPage), findsNothing);

      // Test Index 7 (AI Studio)
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: AppShell(initialIndex: 7))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Access Restricted'), findsOneWidget);
      expect(find.text("You don't have permission to view AI Studio."), findsOneWidget);
      expect(find.byType(AiStudioPage), findsNothing);
    });

    testWidgets('WeeklySalesSummaryView renders InsightsPermissionDeniedCard when repository denies access', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(WeeklySalesSummaryView(repository: _PermissionDeniedInsightsRepository())),
      );
      await tester.pumpAndSettle();

      expect(find.byType(InsightsPermissionDeniedCard), findsOneWidget);
      expect(find.text('Access Restricted: Insufficient Role Permissions'), findsOneWidget);
    });

    testWidgets('Views render truthful empty states when data is absent', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Weekly Sales Summary with no sales activity
      await tester.pumpWidget(
        _wrap(WeeklySalesSummaryView(initialSummary: _sampleSummary(hasData: false))),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w is RichText && w.text.toPlainText().contains('No completed sales were recorded'),
        ),
        findsOneWidget,
      );
      expect(find.text('No Sales'), findsOneWidget);

      // 2. Demand Forecast with insufficient data
      await tester.pumpWidget(
        _wrap(DemandForecastView(initialSummary: _sampleForecastSummary(isReady: false))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Not enough data yet'), findsOneWidget);
      expect(find.text('Product catalog created'), findsOneWidget);

      // 3. AI Actions view with 0 actions
      await tester.pumpWidget(_wrap(const AiActionsView()));
      await tester.pumpAndSettle();

      expect(find.text('No AI actions pending'), findsOneWidget);
    });
  });

  group('Group 7: Explicitly Injected Populated Fixtures vs. Default Empty Routes', () {
    testWidgets('ProposalDetailView defaults to truthful empty state when no fixtures are supplied', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(const ProposalDetailView()),
      );
      await tester.pumpAndSettle();

      expect(find.text('No proposal details available'), findsOneWidget);
      expect(find.text('Active replenishment proposals and item breakdowns will appear here for review once generated.'), findsOneWidget);
      expect(find.text('18 SKUs'), findsNothing);
      expect(find.text('640 units'), findsNothing);
    });

    testWidgets('ProposalDetailView renders populated fixture without fabricated facts', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(ProposalDetailView(initialProducts: [_testProposalProduct()])),
      );
      await tester.pumpAndSettle();

      expect(find.text('1 SKUs'), findsOneWidget);
      expect(find.text('15 units'), findsOneWidget);
      expect(find.text('Verified Test Shirt'), findsOneWidget);
      expect(find.text('TS-01'), findsOneWidget);

      // Metrics with unconfigured calculation contracts must show 'Unavailable'
      expect(find.text('Unavailable'), findsWidgets);
      expect(find.text('₹4,82,000'), findsNothing);
      expect(find.text('37 days'), findsNothing);
      expect(find.text('94.2%'), findsNothing);
      expect(find.text('₹84,000'), findsNothing);
    });

    testWidgets('AiHistoryView defaults to truthful empty state when no fixtures are supplied', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(_wrap(const AiHistoryView()));
      await tester.pumpAndSettle();

      expect(find.text('No AI history recorded yet'), findsOneWidget);
      expect(find.text('Store Admin'), findsNothing);
      expect(find.text('Zone A Warehouse'), findsNothing);
    });

    testWidgets('AiHistoryView renders populated fixture with truthful unavailable fields', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(AiHistoryView(initialEvents: [_testHistoryEvent()])),
      );
      await tester.pumpAndSettle();

      expect(find.text('Verified Replenishment Alert'), findsOneWidget);
      expect(find.text('Replenishment proposal prepared for test.'), findsOneWidget);
      expect(find.text('Unavailable'), findsWidgets);
      expect(find.text('Store Admin'), findsNothing);
      expect(find.text('Zone A Warehouse'), findsNothing);
    });
  });

  group('Group 8: Truthful Unavailable Actions Without False Success', () {
    testWidgets('AiStudioPage demand forecast row action triggers production callback and feedback', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.demandForecast,
            initialForecastSummary: _sampleForecastSummary(isReady: true),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final preparePoBtn = find.text('Prepare PO').first;
      expect(preparePoBtn, findsOneWidget);
      await tester.ensureVisible(preparePoBtn);
      await tester.tap(preparePoBtn);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Automated PO drafting is not supported from this overview. Please use the Purchasing module to create purchase orders.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('successfully created'), findsNothing);
    });

    testWidgets('DemandForecastView dispatches onCreatePoForRow when provided, otherwise falls back to onPreparePo', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. When onCreatePoForRow is provided: called with row
      DemandForecastProductRow? receivedRow;
      await tester.pumpWidget(
        _wrap(
          DemandForecastView(
            initialSummary: _sampleForecastSummary(isReady: true),
            onCreatePoForRow: (row) => receivedRow = row,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final preparePoBtn = find.text('Prepare PO').first;
      await tester.ensureVisible(preparePoBtn);
      await tester.tap(preparePoBtn);
      await tester.pumpAndSettle();

      expect(receivedRow, isNotNull);
      expect(receivedRow!.sku, 'RDJ-01');

      // 2. When onCreatePoForRow is null and onPreparePo is provided: falls back to onPreparePo with sku
      String? receivedSku;
      await tester.pumpWidget(
        _wrap(
          DemandForecastView(
            initialSummary: _sampleForecastSummary(isReady: true),
            onCreatePoForRow: null,
            onPreparePo: (sku) => receivedSku = sku,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(preparePoBtn);
      await tester.pumpAndSettle();

      expect(receivedSku, 'RDJ-01');
    });

    testWidgets('AiHistoryView Export History checks insights.export permission and reports unavailable', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Without insights.export
      _authenticateUser(permissions: {'insights.view'});
      await tester.pumpWidget(
        _wrap(AiStudioPage(initialMode: AiStudioViewMode.aiHistory, initialHistoryEvents: [_testHistoryEvent()])),
      );
      await tester.pumpAndSettle();

      final exportBtn = find.text('Export History');
      expect(exportBtn, findsOneWidget);
      await tester.ensureVisible(exportBtn);
      await tester.tap(exportBtn);
      await tester.pumpAndSettle();

      expect(find.text('Permission denied: "insights.export" required.'), findsOneWidget);

      // 2. With insights.export
      _authenticateUser(permissions: {'insights.view', 'insights.export'});
      await tester.pumpWidget(
        _wrap(AiStudioPage(initialMode: AiStudioViewMode.aiHistory, initialHistoryEvents: [_testHistoryEvent()])),
      );
      await tester.pumpAndSettle();

      await tester.tap(exportBtn);
      await tester.pumpAndSettle();

      expect(
        find.text('Export unavailable: AI History CSV export is not yet supported.'),
        findsOneWidget,
      );
      expect(find.textContaining('Exported'), findsNothing);
    });

    testWidgets('ScheduleAutomatedReportDialog Schedule Pipeline truthfully reports unavailable', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () => ScheduleAutomatedReportDialog.show(ctx),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final schedulePipelineBtn = find.text('Schedule Pipeline');
      expect(schedulePipelineBtn, findsOneWidget);
      await tester.ensureVisible(schedulePipelineBtn);
      await tester.tap(schedulePipelineBtn);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Automated report scheduling pipeline is not yet configured or supported in this release.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('AiHistoryView View Full Response without payload truthfully reports unavailable', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        _wrap(AiHistoryView(initialEvents: [_testHistoryEvent(fullResponse: null)])),
      );
      await tester.pumpAndSettle();

      final fullResponseBtn = find.text('View Full Response');
      expect(fullResponseBtn, findsOneWidget);
      await tester.ensureVisible(fullResponseBtn);
      await tester.tap(fullResponseBtn);
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Full response audit trail is unavailable: Detailed response payload is not configured.',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Full response audit trail loaded'), findsNothing);
    });
  });
}
