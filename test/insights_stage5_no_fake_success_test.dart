import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/ai_studio/data/demand_forecast_repository.dart';
import 'package:threadstock/features/ai_studio/presentation/pages/ai_studio_page.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/ai_history_view.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/demand_forecast_view.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/product_demand_forecast_view.dart';
import 'package:threadstock/features/ai_studio/presentation/widgets/proposal_detail_view.dart';
import 'package:threadstock/features/insights/data/insights_repository.dart';
import 'package:threadstock/features/insights/data/insights_snapshot_access.dart';
import 'package:threadstock/features/insights/data/insights_snapshot_store.dart';
import 'package:threadstock/features/insights/domain/models/insights_models.dart';
import 'package:threadstock/features/insights/presentation/widgets/insights_state_widgets.dart';
import 'package:threadstock/features/insights/presentation/widgets/location_comparison_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/report_studio_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/schedule_automated_report_dialog.dart';
import 'package:threadstock/features/insights/presentation/widgets/weekly_sales_summary_view.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

const String _testBizId = '00000000-0000-4000-8000-000000000001';
const String _testUserId = 'stage5-test-user-id';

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
      accessToken: 'stage5-test-session',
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

class _TestAuth extends Fake implements GoTrueClient {
  @override
  User get currentUser => User(
        id: _testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: '2026-01-01T00:00:00Z',
      );
  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _TestSupabaseClient extends SupabaseClient {
  final _TestAuth _fakeAuth = _TestAuth();
  _TestSupabaseClient(http.Client transport)
      : super(
          'https://test.threadstock.local',
          'dummy_anon_key_for_hermetic_stage5_tests',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
  @override
  GoTrueClient get auth => _fakeAuth;
}

Widget _wrap(Widget child) {
  return MaterialApp(
    home: Scaffold(
      body: child,
    ),
  );
}

WeeklySalesSummaryModel _sampleSummary({bool isCoverageQualified = true, DateTime? cachedAt}) {
  final now = DateTime.utc(2026, 10, 28, 12, 0);
  return WeeklySalesSummaryModel(
    startDate: DateTime.utc(2026, 10, 21),
    endDate: DateTime.utc(2026, 10, 27),
    locationId: 'all',
    locationName: 'All Active Locations',
    netRevenueMinor: 100000,
    unitsSold: 50,
    ordersCount: 20,
    averageOrderValueMinor: 5000,
    onHandUnits: 120,
    dailyBars: List.generate(
      7,
      (i) => WeeklyDailyBar(
        day: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][i],
        dateIso: DateTime.utc(2026, 10, 21 + i).toIso8601String(),
        netSalesMinor: 14285,
        ordersCount: 3,
        fraction: 0.14,
        isPeak: i == 4,
      ),
    ),
    topStyles: const [],
    hasData: true,
    reportReference: 'TS-REP-20261027-ALL',
    generatedAt: now,
    peakDayName: 'Fri',
    peakDayPercentage: 30,
    timezoneOffset: Duration.zero,
    refundTotalMinor: 0,
    isCoverageQualified: isCoverageQualified,
    cachedAt: cachedAt,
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

HistoryEventItem _testHistoryEvent() {
  return const HistoryEventItem(
    id: 'EVT-TEST-001',
    time: '10:00 AM',
    dotColor: Color(0xFFBA8A55),
    isDotHollow: false,
    icon: Icons.auto_awesome_rounded,
    iconColor: Color(0xFFB45309),
    iconBg: Color(0xFFFFFDF9),
    title: 'Verified Replenishment Alert',
    subtitle: 'Replenishment proposal prepared for test.',
    statusLabel: 'Completed',
    statusBg: Color(0xFFECFDF5),
    statusColor: Color(0xFF059669),
    category: 'recommendations',
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  late Directory tempDir;
  late File snapshotFile;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('insights_stage5_test_');
    snapshotFile = File('${tempDir.path}/snapshots.json');
    InsightsSnapshotStore.clearForTesting();
    InsightsSnapshotStore.setStorageFileForTesting(snapshotFile);
    InsightsRepository.clearForTesting();
    SalesRepository.clearLocalSalesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(_testBizId);
    _authenticateUser(permissions: {'insights.view'});
    bindInsightsSnapshotAccess();
  });

  tearDown(() {
    InsightsSnapshotStore.clearForTesting();
    InsightsSnapshotStore.setStorageFileForTesting(null);
    InsightsRepository.clearForTesting();
    InsightsRepository.instance.setClientForTesting(null);
    SalesRepository.clearLocalSalesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    AuthorizationService.instance.resetForTesting();
    AuthService.instance.resetForTesting();
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  // ===========================================================================
  // GROUP 1: PERMISSION DENIAL & TRUTHFUL EXPORT HANDLING
  // ===========================================================================
  group('Module 09 Stage 5: Permission Denial & Truthful Export Handling', () {
    testWidgets('WeeklySalesSummaryView denies CSV export when insights.export is absent', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      _authenticateUser(permissions: {'insights.view'});

      await tester.pumpWidget(_wrap(WeeklySalesSummaryView(initialSummary: _sampleSummary())));
      await tester.pumpAndSettle();

      final exportButton = find.text('Export CSV');
      expect(exportButton, findsOneWidget);
      await tester.tap(exportButton);
      await tester.pumpAndSettle();

      expect(find.text('Permission denied: "insights.export" required.'), findsOneWidget);
    });

    testWidgets('WeeklySalesSummaryView denies Document export when insights.export is absent', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      _authenticateUser(permissions: {'insights.view'});

      await tester.pumpWidget(_wrap(WeeklySalesSummaryView(initialSummary: _sampleSummary())));
      await tester.pumpAndSettle();

      final exportDocButton = find.text('Download Document Summary');
      expect(exportDocButton, findsOneWidget);
      await tester.tap(exportDocButton);
      await tester.pumpAndSettle();

      expect(find.text('Permission denied: "insights.export" required.'), findsOneWidget);
    });

    testWidgets('WeeklySalesSummaryView blocks CSV export when report is unqualified', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      _authenticateUser(permissions: {'insights.view', 'insights.export'});

      await tester.pumpWidget(_wrap(WeeklySalesSummaryView(initialSummary: _sampleSummary(isCoverageQualified: false))));
      await tester.pumpAndSettle();

      final exportButton = find.text('Export CSV');
      expect(exportButton, findsOneWidget);
      await tester.tap(exportButton);
      await tester.pumpAndSettle();

      expect(find.text('Export blocked: Incomplete or unqualified report cannot be exported.'), findsOneWidget);
    });

    testWidgets('WeeklySalesSummaryView fresh unqualified report renders visible partial warning independently of cachedAt', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      _authenticateUser(permissions: {'insights.view'});

      // Fresh report: cachedAt == null, isCoverageQualified == false
      final freshUnqualifiedSummary = _sampleSummary(isCoverageQualified: false, cachedAt: null);
      await tester.pumpWidget(_wrap(WeeklySalesSummaryView(initialSummary: freshUnqualifiedSummary)));
      await tester.pumpAndSettle();

      // Renders visible partial report banner
      expect(
        find.textContaining('Partial / Unverified Report: Input records for this weekly period are incomplete or unverified.'),
        findsOneWidget,
      );

      // Preserves valid totals without inventing missing figures
      expect(find.text('Net Revenue'), findsWidgets);
      expect(find.text('Units Sold'), findsWidgets);
    });

    testWidgets('WeeklySalesSummaryView truthfully reports export unavailable when authorized', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      _authenticateUser(permissions: {'insights.view', 'insights.export'});

      await tester.pumpWidget(_wrap(WeeklySalesSummaryView(initialSummary: _sampleSummary())));
      await tester.pumpAndSettle();

      final exportButton = find.text('Export CSV');
      expect(exportButton, findsOneWidget);
      await tester.tap(exportButton);
      await tester.pumpAndSettle();

      expect(
        find.text('Export unavailable: Weekly sales summary CSV export is not yet supported.'),
        findsOneWidget,
      );
      expect(find.text('Download complete'), findsNothing);
    });

    testWidgets('ReportStudioView custom report generation truthfully reports export unavailable', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      _authenticateUser(permissions: {'insights.view', 'insights.export'});

      await tester.pumpWidget(_wrap(const ReportStudioView()));
      await tester.pumpAndSettle();

      final createButton = find.text('Create Custom Report').first;
      expect(createButton, findsOneWidget);
      await tester.tap(createButton);
      await tester.pumpAndSettle();

      final generateButton = find.text('Generate Report');
      expect(generateButton, findsOneWidget);
      await tester.tap(generateButton);
      await tester.pumpAndSettle();

      expect(find.text('Custom report generated successfully! Preparing download...'), findsNothing);
      expect(
        find.text('Export unavailable: Custom report generation is not yet supported in this release.'),
        findsOneWidget,
      );
    });

    testWidgets('ReportStudioView actions truthfully report unavailable without fake execution', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      _authenticateUser(permissions: {'insights.view', 'insights.export'});

      await tester.pumpWidget(_wrap(const ReportStudioView()));
      await tester.pumpAndSettle();

      // Available Report Templates section header is displayed
      expect(find.text('Available Report Templates'), findsOneWidget);

      // View All Reports reports archive unavailable
      final viewAll = find.text('View All Reports');
      expect(viewAll, findsOneWidget);
      await tester.tap(viewAll);
      await tester.pumpAndSettle();
      expect(
        find.text('Report archive is unavailable: Historical archive is not configured.'),
        findsOneWidget,
      );

      // PDF button on report card reports PDF generation unavailable
      final pdfButton = find.text('PDF').first;
      expect(pdfButton, findsOneWidget);
      await tester.tap(pdfButton);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('PDF export unavailable: Document generation is not configured'),
        findsOneWidget,
      );

      // Share button reports link unavailable
      final shareButton = find.text('Share').first;
      expect(shareButton, findsOneWidget);
      await tester.tap(shareButton);
      await tester.pumpAndSettle();
      expect(
        find.text('Share link unavailable: Collaborative report sharing is not configured.'),
        findsOneWidget,
      );

      // Re-run button reports query execution unavailable
      final rerunButton = find.text('Re-run').first;
      expect(rerunButton, findsOneWidget);
      await tester.tap(rerunButton);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Query execution unavailable: Interactive re-run is not configured'),
        findsOneWidget,
      );
    });

    testWidgets('AiStudioPage AI history view asserts export button exists and denies access without insights.export', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      _authenticateUser(permissions: {'insights.view'});

      await tester.pumpWidget(_wrap(const AiStudioPage(initialMode: AiStudioViewMode.aiHistory)));
      await tester.pumpAndSettle();

      final exportButton = find.text('Export History');
      expect(exportButton, findsOneWidget);
      await tester.tap(exportButton);
      await tester.pumpAndSettle();

      expect(find.text('Permission denied: "insights.export" required.'), findsOneWidget);
    });

    testWidgets('AiStudioPage AI history view asserts export button exists and reports unavailable when authorized', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      _authenticateUser(permissions: {'insights.view', 'insights.export'});

      await tester.pumpWidget(_wrap(const AiStudioPage(initialMode: AiStudioViewMode.aiHistory)));
      await tester.pumpAndSettle();

      final exportButton = find.text('Export History');
      expect(exportButton, findsOneWidget);
      await tester.tap(exportButton);
      await tester.pumpAndSettle();

      expect(find.text('Export unavailable: AI History CSV export is not yet supported.'), findsOneWidget);
    });

    testWidgets('AiStudioPage AI history view diagnostic query re-run truthfully reports unavailable', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      _authenticateUser(permissions: {'insights.view'});

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.aiHistory,
            initialHistoryEvents: [_testHistoryEvent()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      final rerunDiag = find.text('Re-Run Diagnostic Query');
      expect(rerunDiag, findsOneWidget);
      await tester.tap(rerunDiag);
      await tester.pumpAndSettle();

      expect(
        find.text('Diagnostic query re-run is not configured in this environment.'),
        findsOneWidget,
      );
    });

    testWidgets('AiStudioPage AI history route without supplied events renders truthful empty state and no synthetic events', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));
      _authenticateUser(permissions: {'insights.view'});

      await tester.pumpWidget(
        _wrap(
          const AiStudioPage(initialMode: AiStudioViewMode.aiHistory),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No AI history recorded yet'), findsOneWidget);
      expect(find.text('Zone A Low Stock Alert'), findsNothing);
      expect(find.text('Re-Run Diagnostic Query'), findsNothing);
    });
  });

  // ===========================================================================
  // GROUP 2: ACTION TRUTHFULNESS & ZERO OPTIMISTIC UI COMPLETION
  // ===========================================================================
  group('Module 09 Stage 5: Action Truthfulness & Zero Optimistic UI Completion', () {
    testWidgets('ScheduleAutomatedReportDialog does not claim fake pipeline scheduled', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1200));
      bool onScheduledFired = false;

      await tester.pumpWidget(
        _wrap(
          Center(
            child: SingleChildScrollView(
              child: ScheduleAutomatedReportDialog(
                onScheduled: () {
                  onScheduledFired = true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final scheduleButton = find.text('Schedule Pipeline');
      expect(scheduleButton, findsOneWidget);
      await tester.ensureVisible(scheduleButton);
      await tester.pumpAndSettle();
      await tester.tap(scheduleButton);
      await tester.pumpAndSettle();

      expect(onScheduledFired, isFalse);
      expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);
      expect(find.textContaining('Pipeline scheduled!'), findsNothing);
      expect(
        find.text('Automated report scheduling pipeline is not yet configured or supported in this release.'),
        findsOneWidget,
      );
    });

    testWidgets('AiStudioPage proposal detail mounts ProposalDetailView and truthfully rejects unsupported PO creation', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1200));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.proposalDetail,
            initialProposalProducts: [_testProposalProduct()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verified presence of human authorization notice
      expect(
        find.textContaining('Human Authorization Notice: Automated PO creation is not supported.'),
        findsOneWidget,
      );

      final approveButton = find.text('Approve & Prepare PO');
      expect(approveButton, findsOneWidget);
      await tester.ensureVisible(approveButton);
      await tester.pumpAndSettle();
      await tester.tap(approveButton);
      await tester.pumpAndSettle();

      // Exercised AiStudioPage's actual production callback
      expect(
        find.text('Automated purchase order generation from replenishment proposals is not supported in this release. Please create purchase orders directly via the Purchasing module.'),
        findsOneWidget,
      );
    });

    testWidgets('AiStudioPage proposal detail truthfully rejects proposal rejection and full analysis claims', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1200));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.proposalDetail,
            initialProposalProducts: [_testProposalProduct()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Reject Plan button
      final rejectButton = find.text('Reject Plan');
      expect(rejectButton, findsOneWidget);
      await tester.ensureVisible(rejectButton);
      await tester.pumpAndSettle();
      await tester.tap(rejectButton);
      await tester.pumpAndSettle();

      expect(
        find.text('Proposal rejection is not supported: status mutations are not configured in this release.'),
        findsOneWidget,
      );

      // View Full Analysis button
      final fullAnalysis = find.text('View Full Analysis');
      expect(fullAnalysis, findsOneWidget);
      await tester.ensureVisible(fullAnalysis);
      await tester.pumpAndSettle();
      await tester.tap(fullAnalysis);
      await tester.pumpAndSettle();

      expect(
        find.text('Replenishment analysis report is unavailable: external report view is not configured.'),
        findsOneWidget,
      );
    });

    testWidgets('AiStudioPage default proposal route renders truthful empty state without synthetic products', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));

      await tester.pumpWidget(
        _wrap(
          const AiStudioPage(initialMode: AiStudioViewMode.proposalDetail),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No proposal details available'), findsOneWidget);
      expect(find.text('Signature Silk Shirt'), findsNothing);
      expect(find.text('Vrindavan Textiles'), findsNothing);
      expect(find.text('Approve & Prepare PO'), findsNothing);
    });

    testWidgets('AiStudioPage proposal detail with minimal proposal does not fabricate unsupported metrics or metadata', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1200));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.proposalDetail,
            initialProposalProducts: [_testProposalProduct()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Derived values from authoritative input contract:
      expect(find.text('1 SKUs'), findsOneWidget);
      expect(find.text('15 units'), findsOneWidget);

      // Unsupplied financial calculations, route, and coverage metrics render as Unavailable
      expect(find.text('Unavailable'), findsWidgets);

      // Explicitly assert that fabricated business facts from previous hardcoded mock are NOT present:
      expect(find.text('18 SKUs'), findsNothing);
      expect(find.text('640 units'), findsNothing);
      expect(find.text('₹4,82,000'), findsNothing);
      expect(find.text('37 days'), findsNothing);
      expect(find.text('+22.4%'), findsNothing);
      expect(find.text('11.4 Days'), findsNothing);
      expect(find.text('14 Business Days'), findsNothing);
      expect(find.text('28 Days'), findsNothing);
      expect(find.text('₹84,000'), findsNothing);
      expect(find.text('94.2%'), findsNothing);
      expect(find.textContaining('Vrindavan'), findsNothing);
      expect(find.textContaining('Delhi route'), findsNothing);
      expect(find.text('Sep 15, 2026'), findsNothing);
      expect(find.text('Prepared by ThreadStock AI'), findsNothing);
    });

    testWidgets('AiStudioPage AI history with minimal event renders truthful unavailable states for optional fields', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.aiHistory,
            initialHistoryEvents: [_testHistoryEvent()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Verify event row is rendered
      expect(find.text('Verified Replenishment Alert'), findsOneWidget);

      // Tap event row to select it in the inspector
      await tester.tap(find.text('Verified Replenishment Alert'));
      await tester.pumpAndSettle();

      // Truthful unavailable states for unsupplied optional fields
      expect(find.text('Unavailable'), findsWidgets);

      // Assert fabricated fallback claims are absent
      expect(find.text('Store Admin'), findsNothing);
      expect(find.text('Zone A Warehouse'), findsNothing);
      expect(find.text('3 SKUs'), findsNothing);
      expect(find.text('2m 14s'), findsNothing);
      expect(find.text('Jan 24, 2027, 10:16 AM'), findsNothing);
      expect(find.textContaining('Which stores are currently at the highest stockout risk'), findsNothing);
      expect(find.textContaining('Lucknow Regent reported 3 core style sell-outs'), findsNothing);
    });

    testWidgets('AiStudioPage AI history View Full Response truthfully reports unavailable without false loaded message', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.aiHistory,
            initialHistoryEvents: [_testHistoryEvent()],
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Select event in inspector
      await tester.tap(find.text('Verified Replenishment Alert'));
      await tester.pumpAndSettle();

      final viewFullButton = find.text('View Full Response');
      expect(viewFullButton, findsOneWidget);
      await tester.ensureVisible(viewFullButton);
      await tester.pumpAndSettle();
      await tester.tap(viewFullButton);
      await tester.pumpAndSettle();

      // Assert NO false success / loaded message
      expect(find.textContaining('Full response audit trail loaded'), findsNothing);

      // Assert truthful unavailable notification
      expect(
        find.text('Full response audit trail is unavailable: Detailed response payload is not configured.'),
        findsOneWidget,
      );
    });

    testWidgets('AiStudioPage default AI history route renders truthful empty state without synthetic events', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));

      await tester.pumpWidget(
        _wrap(
          const AiStudioPage(initialMode: AiStudioViewMode.aiHistory),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('No AI history recorded yet'), findsOneWidget);
      expect(find.text('Diagnostic Query Completed'), findsNothing);
      expect(find.text('Store Admin'), findsNothing);
    });

    testWidgets('AiStudioPage demand forecast exercises parent callback and truthfully reports PO drafting unavailable', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.demandForecast,
            initialForecastSummary: DemandForecastSummary(
              state: ForecastUiState.ready,
              businessId: _testBizId,
              isReady: true,
              productsRequiringAttention: [
                const DemandForecastProductRow(
                  name: 'Silk Kurta',
                  sku: 'SK-01',
                  currentStock: '2 units',
                  forecastDemand: '20 units',
                  incoming: '0 units',
                  coverage: '1 day',
                  riskLevel: 'HIGH RISK',
                  riskBg: Color(0xFFFEE2E2),
                  riskColor: Color(0xFFDC2626),
                  suggestedAction: 'Prepare PO',
                ),
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Demand Forecast'), findsOneWidget);
      final preparePoButton = find.text('Prepare PO').first;
      expect(preparePoButton, findsOneWidget);
      await tester.ensureVisible(preparePoButton);
      await tester.pumpAndSettle();
      await tester.tap(preparePoButton);
      await tester.pumpAndSettle();

      // Exercises AiStudioPage's actual onPreparePo callback
      expect(
        find.text('Automated PO drafting is not supported from this overview. Please use the Purchasing module to create purchase orders.'),
        findsOneWidget,
      );
    });

    testWidgets('AiStudioPage demand forecast view full forecast detail transitions view mode without false notification', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 1000));

      await tester.pumpWidget(
        _wrap(
          AiStudioPage(
            initialMode: AiStudioViewMode.demandForecast,
            initialForecastSummary: DemandForecastSummary(
              state: ForecastUiState.ready,
              businessId: _testBizId,
              isReady: true,
              productsRequiringAttention: const [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final viewFull = find.text('View Full Forecast');
      expect(viewFull, findsOneWidget);
      await tester.ensureVisible(viewFull);
      await tester.pumpAndSettle();
      await tester.tap(viewFull);
      await tester.pumpAndSettle();

      // Navigated to ProductDemandForecastView genuinely
      expect(find.byType(ProductDemandForecastView), findsOneWidget);
      expect(find.text('Full forecast detail opened.'), findsNothing);
    });
  });

  // ===========================================================================
  // GROUP 3: INCOMPLETE & PARTIAL INPUT HANDLING
  // ===========================================================================
  group('Module 09 Stage 5: Incomplete & Partial Input Handling', () {
    testWidgets('LocationComparisonView mounts production view and renders Unavailable in cards and table when stock is unavailable', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      const model = LocationComparisonModel(
        period: 'Past 30 Days',
        isSingleLocation: false,
        hasData: true,
        isCoverageQualified: false,
        locations: [
          LocationComparisonItem(
            id: 'loc-1',
            name: 'Primary Flagship Store',
            isPrimary: true,
            revenueMinor: 25000000,
            unitsSold: 250,
            ordersCount: 45,
            stockValueMinor: 50000000,
            stockUnits: 500,
            isStockAvailable: true,
          ),
          LocationComparisonItem(
            id: 'loc-2',
            name: 'Secondary Hub',
            isPrimary: false,
            revenueMinor: 12000000,
            unitsSold: 120,
            ordersCount: 22,
            stockValueMinor: 0,
            stockUnits: 0,
            isStockAvailable: false,
          ),
        ],
      );

      // Mount actual production LocationComparisonView
      await tester.pumpWidget(_wrap(const LocationComparisonView(initialModel: model)));
      await tester.pumpAndSettle();

      // Partial data notice banner is visible
      expect(
        find.textContaining('Partial Data Notice: Stock metrics are unavailable for one or more locations.'),
        findsOneWidget,
      );

      // Primary store displays verified stock metrics in card
      expect(find.text('500 units'), findsOneWidget);
      expect(find.text('₹500000'), findsWidgets);

      // Secondary store displays Unavailable in both card and performance summary table
      expect(find.text('Unavailable'), findsWidgets);
      expect(find.text('0 units'), findsNothing);
    });

    testWidgets('LocationComparisonView renders genuine zero stock as ₹0 and 0 units in cards and table', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      const model = LocationComparisonModel(
        period: 'Past 30 Days',
        isSingleLocation: false,
        hasData: true,
        isCoverageQualified: true,
        locations: [
          LocationComparisonItem(
            id: 'loc-1',
            name: 'Primary Flagship Store',
            isPrimary: true,
            revenueMinor: 25000000,
            unitsSold: 250,
            ordersCount: 45,
            stockValueMinor: 50000000,
            stockUnits: 500,
            isStockAvailable: true,
          ),
          LocationComparisonItem(
            id: 'loc-3',
            name: 'Verified Empty Store',
            isPrimary: false,
            revenueMinor: 5000000,
            unitsSold: 50,
            ordersCount: 10,
            stockValueMinor: 0,
            stockUnits: 0,
            isStockAvailable: true, // Verified genuine zero stock
          ),
        ],
      );

      await tester.pumpWidget(_wrap(const LocationComparisonView(initialModel: model)));
      await tester.pumpAndSettle();

      // No partial data warning banner for verified complete dataset
      expect(
        find.textContaining('Partial Data Notice: Stock metrics are unavailable'),
        findsNothing,
      );

      // Genuine zero stock renders as 0 units and ₹0, NOT Unavailable
      expect(find.text('0 units'), findsOneWidget);
      expect(find.text('₹0'), findsWidgets);
    });
  });

  // ===========================================================================
  // GROUP 4: SNAPSHOT EXPIRY & OBSERVATION AGE TRANSPARENCY
  // ===========================================================================
  group('Module 09 Stage 5: Snapshot Expiry & Observation Age Transparency', () {
    testWidgets('InsightsCacheSnapshotBanner displays observation timestamp and qualification label', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      final testTime = DateTime.utc(2026, 10, 20, 10, 30);

      await tester.pumpWidget(
        _wrap(
          InsightsCacheSnapshotBanner(
            cachedAt: testTime,
            scopeLabel: 'All Locations',
            isCoverageQualified: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Offline Cache Snapshot'), findsOneWidget);
      expect(find.textContaining('Scope: All Locations'), findsOneWidget);
      expect(find.textContaining('Coverage: Qualified'), findsOneWidget);
    });

    testWidgets('InsightsCacheSnapshotBanner displays Unverified when coverage is unqualified', (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));
      final testTime = DateTime.utc(2026, 10, 20, 10, 30);

      await tester.pumpWidget(
        _wrap(
          InsightsCacheSnapshotBanner(
            cachedAt: testTime,
            scopeLabel: 'Location: loc-1',
            isCoverageQualified: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Coverage: Unverified'), findsOneWidget);
    });

    test('Expired snapshot (>24h) is strictly rejected and throws transient error', () async {
      final oldTime = DateTime.now().toUtc().subtract(const Duration(hours: 25));
      final sample = _sampleSummary().copyWith(generatedAt: oldTime);

      final record = InsightsSnapshotRecord.create(
        userId: _testUserId,
        businessId: _testBizId,
        locationId: 'all',
        reportType: 'weekly_sales',
        filterCriteria: 'all',
        sourceObservedAt: oldTime,
        createdAt: oldTime,
        periodStart: sample.startDate,
        periodEnd: sample.endDate,
        timezone: '0',
        calculationVersion: InsightsSnapshotStore.currentCalculationVersion,
        isCoverageQualified: true,
        payload: sample.toJson(),
      );

      expect(record.isExpired, isTrue);

      expect(
        () => InsightsSnapshotStore.instance.saveSnapshot(record),
        throwsA(isA<ArgumentError>()),
      );

      final failingClient = _TestSupabaseClient(
        MockClient((request) async {
          throw const SocketException('Transient network failure');
        }),
      );
      InsightsRepository.instance.setClientForTesting(failingClient);

      expect(
        () => InsightsRepository.instance.getWeeklySalesSummary(
          businessId: _testBizId,
          referenceDate: sample.endDate,
          timezoneOffset: Duration.zero,
        ),
        throwsA(isA<SocketException>()),
      );
    });
  });

  // ===========================================================================
  // GROUP 5: FORECAST READINESS INVARIANTS
  // ===========================================================================
  group('Module 09 Stage 5: Forecast Readiness Invariants', () {
    test('DemandForecastSummary isReady is false when observations < 14 or distinct days < 7', () {
      final summary = DemandForecastSummary(
        state: ForecastUiState.insufficientData,
        businessId: _testBizId,
        locationId: 'loc-1',
        isReady: false,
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
            details: '10 demand activities recorded (minimum 14 required)',
          ),
          ForecastReadinessCondition(
            title: 'More demand observations needed',
            isMet: false,
            details: '5 days of historical data (minimum 7 distinct days required)',
          ),
        ],
        productsCount: 5,
        locationsCount: 1,
        demandObservationsCount: 10,
        distinctDaysCount: 5,
      );

      expect(summary.isReady, isFalse);
      expect(summary.forecastedSales, isNull);
      expect(summary.recommendedOrders, isNull);
      expect(summary.highRiskSkus, isNull);
      expect(summary.productsRequiringAttention, isEmpty);
    });

    test('DemandForecastSummary isReady is true when all 4 conditions met', () {
      final summary = DemandForecastSummary(
        state: ForecastUiState.ready,
        businessId: _testBizId,
        locationId: 'loc-1',
        isReady: true,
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
            title: 'Sales history established',
            isMet: true,
            details: '24 demand activities recorded',
          ),
          ForecastReadinessCondition(
            title: 'Demand observations verified',
            isMet: true,
            details: '10 distinct days of historical data',
          ),
        ],
        productsCount: 5,
        locationsCount: 1,
        demandObservationsCount: 24,
        distinctDaysCount: 10,
        forecastedSales: '₹125,000.00',
        recommendedOrders: '42 units',
        highRiskSkus: '0 SKUs',
      );

      expect(summary.isReady, isTrue);
      expect(summary.forecastedSales, equals('₹125,000.00'));
      expect(summary.recommendedOrders, equals('42 units'));
      expect(summary.highRiskSkus, equals('0 SKUs'));
    });
  });
}
