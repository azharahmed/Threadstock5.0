import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/insights/presentation/pages/insights_page.dart';
import 'package:threadstock/features/insights/presentation/widgets/dead_stock_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/report_studio_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/restock_recommendation_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/schedule_automated_report_dialog.dart';
import 'package:threadstock/features/insights/presentation/widgets/weekly_sales_summary_view.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';

const String _testBizId = '00000000-0000-4000-8000-000000000001';
const String _testUserId = 'stage6-nav-repair-user-id';

class _OfflineTestHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw const SocketException(
      'Unexpected network call in isolated offline test environment',
    );
  }
}

class _FailingLocationRepository extends LocationRepository {
  bool invoked = false;

  @override
  List<StockLocation> getCachedLocations({
    String? businessId,
    bool onlyActive = true,
  }) {
    invoked = true;
    throw const FileSystemException('Deterministic repository failure simulation');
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
    permissions: permissions ??
        {
          'insights.view',
          'products.view',
          'inventory.view',
          'reports.view',
          'sales.view',
        },
  );
}

void main() {
  late Directory tempDir;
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
    tempDir = Directory.systemTemp.createTempSync('insights_tier_b_nav_test_');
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
    ]);

    CurrentBusinessService.instance.setCurrentBusinessId(_testBizId);
    _authenticateUser();
  });

  tearDown(() {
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

  group('Module 09 Stage 6 Tier B: Report Studio Navigation & Precedence Repairs', () {
    testWidgets(
      '1. Native Insights entry in AppShell mounts ReportStudioView by default at 800x600 compact tier',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AppShell(initialIndex: 6),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Must display Report Studio header and catalog view
        expect(find.byType(InsightsPage), findsOneWidget);
        expect(find.byType(ReportStudioView), findsOneWidget);
        expect(find.text('Report Studio'), findsWidgets);
        expect(find.text('Weekly Sales Summary'), findsWidgets);
        expect(find.text('Monthly Inventory Health'), findsWidgets);
        expect(find.text('Quarterly P&L Projections'), findsWidgets);

        // Schedule CTA button is present and visible
        expect(find.text('Schedule Report'), findsOneWidget);
      },
    );

    testWidgets(
      '2. AppShell switches to Weekly Sales Summary via Report Studio card selection and navigates back via breadcrumb',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AppShell(initialIndex: 6),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Click Weekly Sales Summary card inside ReportStudioView
        final weeklySalesCard = find.text('Weekly Sales Summary').first;
        await tester.tap(weeklySalesCard);
        await tester.pumpAndSettle();

        // Must navigate to WeeklySalesSummaryView
        expect(find.byType(WeeklySalesSummaryView), findsOneWidget);

        // Click Report Studio breadcrumb link in topbar
        final reportStudioBreadcrumb = find.byKey(
          const ValueKey('breadcrumb_insights_to_report_studio'),
        );
        expect(reportStudioBreadcrumb, findsOneWidget);
        await tester.tap(reportStudioBreadcrumb);
        await tester.pumpAndSettle();

        // Successfully returned to ReportStudioView
        expect(find.byType(ReportStudioView), findsOneWidget);
      },
    );

    testWidgets(
      '3. View selector dropdown in AppShell allows seamless navigation to Restock Recommendation and back to Report Studio',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AppShell(initialIndex: 6),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open topbar view selector dropdown via 'Views' button
        final viewsButton = find.text('Views');
        expect(viewsButton, findsOneWidget);
        await tester.ensureVisible(viewsButton);
        await tester.tap(viewsButton);
        await tester.pumpAndSettle();

        // Select Restock Recommendation from menu
        final restockItem = find.byKey(const ValueKey('insights_menu_restock'));
        expect(restockItem, findsOneWidget);
        await tester.tap(restockItem);
        await tester.pumpAndSettle();

        // Must display RestockRecommendationView
        expect(find.byType(RestockRecommendationView), findsOneWidget);

        // Click direct Report Studio breadcrumb on Restock Recommendation
        final toReportsBreadcrumb = find.byKey(
          const ValueKey('breadcrumb_restock_to_report_studio'),
        );
        expect(toReportsBreadcrumb, findsOneWidget);
        await tester.ensureVisible(toReportsBreadcrumb);
        await tester.tap(toReportsBreadcrumb);
        await tester.pumpAndSettle();

        // Returns to Report Studio
        expect(find.byType(ReportStudioView), findsOneWidget);
      },
    );

    testWidgets(
      '4. ScheduleAutomatedReportDialog opens from Report Studio CTA and renders all sections at 800x600 without overflow',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AppShell(initialIndex: 6),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap the Schedule CTA button on Report Studio
        final scheduleButton = find.text('Schedule Report');
        expect(scheduleButton, findsOneWidget);
        await tester.tap(scheduleButton);
        await tester.pumpAndSettle();

        // ScheduleAutomatedReportDialog must be open and rendered
        final dialogFinder = find.byType(ScheduleAutomatedReportDialog);
        expect(dialogFinder, findsOneWidget);
        expect(find.text('Schedule Automated Report'), findsOneWidget);
        expect(find.text('Report Template Type'), findsOneWidget);
        expect(
          find.descendant(of: dialogFinder, matching: find.text('Frequency')),
          findsOneWidget,
        );
        expect(find.text('Day & Time (IST)'), findsOneWidget);
        expect(find.text('Include AI Studio Commentary'), findsOneWidget);

        // Cancel / Dismiss dialog cleanly
        final cancelButton = find.text('Cancel');
        expect(cancelButton, findsOneWidget);
        await tester.tap(cancelButton);
        await tester.pumpAndSettle();

        expect(find.byType(ScheduleAutomatedReportDialog), findsNothing);
        expect(find.byType(ReportStudioView), findsOneWidget);
      },
    );

    testWidgets(
      '5. InsightsPage didUpdateWidget updates mode and fires onTitleChanged on parent rebuild',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        String? emittedTitle;

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return InsightsPage(
                    initialMode: InsightsViewMode.reportStudio,
                    onTitleChanged: (t) => emittedTitle = t,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(emittedTitle, 'Report Studio');
        expect(find.byType(ReportStudioView), findsOneWidget);

        // Rebuild with deadStock
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return InsightsPage(
                    initialMode: InsightsViewMode.deadStock,
                    onTitleChanged: (t) => emittedTitle = t,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(emittedTitle, 'Dead Stock Analysis');
        expect(find.byType(DeadStockView), findsOneWidget);
        expect(find.byType(ReportStudioView), findsNothing);
      },
    );

    testWidgets(
      '6. ScheduleAutomatedReportDialog starts with empty recipients list and truthful placeholder',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Must display truthful empty placeholder
        expect(find.text('No recipients added (start typing to add)'), findsOneWidget);
        // Must NOT contain fabricated default email addresses
        expect(find.text('alex@threadstock.com'), findsNothing);
        expect(find.text('sarah.admin@threadstock.com'), findsNothing);
      },
    );

    testWidgets(
      '7. ScheduleAutomatedReportDialog displays genuine cached locations when available, or explicit unconfigured state when unavailable',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // When locations are provided via testing / verified cache
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Must display Primary Flagship from genuine LocationRepository cache
        expect(find.text('Primary Flagship'), findsOneWidget);
        // Must NOT contain fictional hardcoded locations
        expect(find.text('Primary Flagship, Distribution Hub A'), findsNothing);
        expect(find.text('Distribution Hub A (Zone 1)'), findsNothing);
        expect(find.text('Mumbai Boutique (All Locations)'), findsNothing);

        // When no locations are available
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(
                availableLocations: [],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Locations unavailable / not configured'), findsOneWidget);
      },
    );

    testWidgets(
      '8. Add Recipient sub-dialog Cancel button receives visible focus highlight when focused',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap '+ Add Email' to open sub-dialog
        final addEmailButton = find.text('+ Add Email');
        expect(addEmailButton, findsOneWidget);
        await tester.tap(addEmailButton);
        await tester.pumpAndSettle();

        // Verify Add Recipient Email sub-dialog opened
        expect(find.text('Add Recipient Email'), findsOneWidget);

        // Focus TextField
        final emailField = find.byType(TextField);
        expect(emailField, findsOneWidget);
        await tester.tap(emailField);
        await tester.pumpAndSettle();

        // Send Tab to traverse focus to Cancel button
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pumpAndSettle();

        final primaryFocus = FocusManager.instance.primaryFocus;
        expect(primaryFocus, isNotNull);
        final focusedButton = primaryFocus?.context?.findAncestorWidgetOfExactType<TextButton>();
        expect(focusedButton, isNotNull);
        expect(focusedButton?.key, const ValueKey('add_recipient_cancel_button'));

        // Verify button style specifies focused border and highlight
        final style = focusedButton?.style;
        expect(style, isNotNull);
        final focusedSide = style?.side?.resolve({WidgetState.focused});
        expect(focusedSide, isNotNull);
        expect(focusedSide?.color, const Color(0xFF7A481B));
        expect(focusedSide?.width, 2.0);

        // Dismiss dialog via Cancel
        await tester.tap(find.byKey(const ValueKey('add_recipient_cancel_button')));
        await tester.pumpAndSettle();

        expect(find.text('Add Recipient Email'), findsNothing);
      },
    );

    testWidgets(
      '9. ScheduleAutomatedReportDialog resets locations and selection to empty on populated-to-empty update',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final loc1 = const StockLocation(
          id: 'loc-1',
          businessId: _testBizId,
          name: 'Flagship Store',
          locationType: 'store',
          status: 'active',
        );

        List<StockLocation>? dynamicLocations = [loc1];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: dynamicLocations,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Flagship Store'), findsOneWidget);

        // Update to empty
        dynamicLocations = [];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: dynamicLocations,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Locations unavailable / not configured'), findsOneWidget);
        expect(find.text('Flagship Store'), findsNothing);
      },
    );

    testWidgets(
      '10. ScheduleAutomatedReportDialog displays unconfigured state when business context is missing (null/empty)',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // Clear business ID
        CurrentBusinessService.instance.setCurrentBusinessId(null);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Locations unavailable / not configured'), findsOneWidget);
      },
    );

    testWidgets(
      '11. ScheduleAutomatedReportDialog handles repository disk-error fallback and catches direct repository exceptions gracefully',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        // Part A: Test repository disk-error fallback using corrupt JSON file inside tempDir
        final corruptFile = File('${tempDir.path}/corrupt_locations_cache.json');
        corruptFile.writeAsStringSync('{ invalid json content: ');
        addTearDown(() {
          try {
            if (corruptFile.existsSync()) corruptFile.deleteSync();
          } catch (_) {}
        });

        LocationRepository.customCacheFileForTesting = corruptFile;
        LocationRepository.clearTestingLocations();

        // Repository handles parse error internally and returns empty fallback without throwing
        final fallbackList = LocationRepository().getCachedLocations(businessId: _testBizId);
        expect(fallbackList, isEmpty);

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Locations unavailable / not configured'), findsOneWidget);

        // Reset cache file
        LocationRepository.customCacheFileForTesting = locationsCacheFile;
        LocationRepository.clearTestingLocations();

        // Part B: Test direct exception reaching the dialog via failing repository dependency
        final failingRepo = _FailingLocationRepository();
        expect(failingRepo.invoked, isFalse);

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(
                locationRepository: failingRepo,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Assert the failing dependency was invoked
        expect(failingRepo.invoked, isTrue);
        // Assert dialog caught exception gracefully and displayed truthful unconfigured state
        expect(find.text('Locations unavailable / not configured'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12a. Tenant switch dismisses Schedule dialog when schedule is open alone, preserving underlying page',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Underlying Insights Page'),
                    ElevatedButton(
                      onPressed: () => ScheduleAutomatedReportDialog.show(ctx),
                      child: const Text('Open Schedule'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Schedule dialog alone
        await tester.tap(find.text('Open Schedule'));
        await tester.pumpAndSettle();

        expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);

        // Switch authorized business context to Tenant B
        CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-4000-8000-000000000002');
        await tester.pumpAndSettle();

        // Assert schedule dialog is dismissed and underlying page survives without exceptions
        expect(find.byType(ScheduleAutomatedReportDialog), findsNothing);
        expect(find.text('Underlying Insights Page'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12b. Tenant switch dismisses both Add Recipient sub-dialog and Schedule dialog, preserving underlying page',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Underlying Insights Page'),
                    ElevatedButton(
                      onPressed: () => ScheduleAutomatedReportDialog.show(ctx),
                      child: const Text('Open Schedule'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Schedule dialog
        await tester.tap(find.text('Open Schedule'));
        await tester.pumpAndSettle();

        // Open Add Recipient sub-dialog
        await tester.tap(find.text('+ Add Email'));
        await tester.pumpAndSettle();

        expect(find.text('Add Recipient Email'), findsOneWidget);
        expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);

        // Switch authorized business context to Tenant B
        CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-4000-8000-000000000002');
        await tester.pumpAndSettle();

        // Assert BOTH Add Recipient and Schedule dialog are dismissed, and underlying page survives
        expect(find.text('Add Recipient Email'), findsNothing);
        expect(find.byType(ScheduleAutomatedReportDialog), findsNothing);
        expect(find.text('Underlying Insights Page'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12c. Tenant switch dismisses open popup menu and Schedule dialog, preserving underlying page',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Underlying Insights Page'),
                    ElevatedButton(
                      onPressed: () => ScheduleAutomatedReportDialog.show(ctx),
                      child: const Text('Open Schedule'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Schedule dialog
        await tester.tap(find.text('Open Schedule'));
        await tester.pumpAndSettle();

        // Open day/time popup menu
        await tester.tap(find.text('Monday at 8:00 AM'));
        await tester.pumpAndSettle();

        expect(find.text('Monday at 9:30 AM'), findsOneWidget);
        expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);

        // Switch authorized business context to Tenant B
        CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-4000-8000-000000000002');
        await tester.pumpAndSettle();

        // Assert popup menu and Schedule dialog are dismissed, and underlying page survives
        expect(find.text('Monday at 9:30 AM'), findsNothing);
        expect(find.byType(ScheduleAutomatedReportDialog), findsNothing);
        expect(find.text('Underlying Insights Page'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12d. Business context cleared (null) dismisses active schedule flow, preserving underlying page',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Underlying Insights Page'),
                    ElevatedButton(
                      onPressed: () => ScheduleAutomatedReportDialog.show(ctx),
                      child: const Text('Open Schedule'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Open Schedule dialog
        await tester.tap(find.text('Open Schedule'));
        await tester.pumpAndSettle();

        // Open Add Recipient sub-dialog
        await tester.tap(find.text('+ Add Email'));
        await tester.pumpAndSettle();

        expect(find.text('Add Recipient Email'), findsOneWidget);
        expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);

        // Clear business context (null)
        CurrentBusinessService.instance.setCurrentBusinessId(null);
        await tester.pumpAndSettle();

        // Assert all schedule overlays dismissed, underlying page survives without exceptions
        expect(find.text('Add Recipient Email'), findsNothing);
        expect(find.byType(ScheduleAutomatedReportDialog), findsNothing);
        expect(find.text('Underlying Insights Page'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12e. Unrelated route pushed above Schedule dialog survives tenant switching',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        late BuildContext rootCtx;
        bool scheduleCompleted = false;

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) {
                rootCtx = ctx;
                return Scaffold(
                  body: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Underlying Insights Page'),
                      ElevatedButton(
                        onPressed: () {
                          ScheduleAutomatedReportDialog.show(ctx).then((_) {
                            scheduleCompleted = true;
                          });
                        },
                        child: const Text('Open Schedule'),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Open Schedule dialog
        await tester.tap(find.text('Open Schedule'));
        await tester.pumpAndSettle();
        expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);

        // 2. Push an unrelated route on top of Schedule dialog
        unawaited(Navigator.of(rootCtx).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(
              body: Center(child: Text('Unrelated Toast / Route Above Schedule')),
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.text('Unrelated Toast / Route Above Schedule'), findsOneWidget);

        // 3. Switch authorized business context to Tenant B
        CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-4000-8000-000000000002');
        await tester.pumpAndSettle();

        // 4. Assert:
        // - ScheduleAutomatedReportDialog is cleanly dismissed (absent even offstage)
        // - Unrelated route above Schedule SURVIVES and remains visible
        // - No framework exceptions
        expect(find.byType(ScheduleAutomatedReportDialog, skipOffstage: false), findsNothing);
        expect(find.text('Unrelated Toast / Route Above Schedule'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 5. Pop the unrelated route to verify underlying page is right beneath it
        Navigator.of(rootCtx).pop();
        await tester.pumpAndSettle();

        // 6. Assert:
        // - ScheduleAutomatedReportDialog is still absent (skipOffstage: false)
        // - Underlying page survives
        // - Schedule Future has completed
        // - No framework exceptions
        expect(find.byType(ScheduleAutomatedReportDialog, skipOffstage: false), findsNothing);
        expect(find.text('Underlying Insights Page'), findsOneWidget);
        expect(scheduleCompleted, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12f. Embedded ScheduleAutomatedReportDialog on a pushed page does not pop that containing page on tenant switch',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Root Navigation Base'),
                    ElevatedButton(
                      onPressed: () {
                        // Push a secondary application page that embeds ScheduleAutomatedReportDialog
                        Navigator.of(ctx).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const Scaffold(
                              body: Column(
                                children: [
                                  Text('Pushed Insights Settings Page'),
                                  Expanded(child: ScheduleAutomatedReportDialog()),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                      child: const Text('Push Settings Page'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Push settings page containing embedded dialog
        await tester.tap(find.text('Push Settings Page'));
        await tester.pumpAndSettle();

        expect(find.text('Pushed Insights Settings Page'), findsOneWidget);
        expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);

        // 2. Switch business context to Tenant B
        CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-4000-8000-000000000002');
        await tester.pumpAndSettle();

        // 3. Assert:
        // - The pushed page SURVIVES and is NOT popped
        // - The embedded ScheduleAutomatedReportDialog remains mounted and refreshed
        // - No framework exceptions
        expect(find.text('Pushed Insights Settings Page'), findsOneWidget);
        expect(find.byType(ScheduleAutomatedReportDialog), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '12g. Embedded tenant switching clears stale locations and recipients without restoring old injected locations',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tenantALocation = const StockLocation(
          id: 'loc-tenant-a',
          businessId: _testBizId,
          name: 'Tenant A Boutique Flagship',
          locationType: 'store',
          status: 'active',
        );

        List<StockLocation>? dynamicLocations = [tenantALocation];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: dynamicLocations,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Verify Tenant A location rendered
        expect(find.text('Tenant A Boutique Flagship'), findsOneWidget);

        // 2. Add recipient under Tenant A
        await tester.tap(find.text('+ Add Email'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'manager@tenant-a.com');
        await tester.tap(find.text('Add'));
        await tester.pumpAndSettle();
        expect(find.text('manager@tenant-a.com'), findsOneWidget);

        // 3. Switch business context to Tenant B (which has no configured locations)
        CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-4000-8000-000000000002');
        await tester.pumpAndSettle();

        // 4. Assert:
        // - Stale recipient manager@tenant-a.com is CLEARED
        // - Stale location Tenant A Boutique Flagship is CLEARED
        // - Previous injected locations are NOT restored
        // - Shows truthful unconfigured / empty state
        expect(find.text('manager@tenant-a.com'), findsNothing);
        expect(find.text('Tenant A Boutique Flagship'), findsNothing);
        expect(find.text('No recipients added (start typing to add)'), findsOneWidget);
        expect(find.text('Locations unavailable / not configured'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 5. Parent rebuilds the SAME State with a newly allocated list containing Tenant A locations
        dynamicLocations = [
          const StockLocation(
            id: 'loc-tenant-a',
            businessId: _testBizId,
            name: 'Tenant A Boutique Flagship',
            locationType: 'store',
            status: 'active',
          ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: dynamicLocations,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Assert: Tenant A locations remain absent under Tenant B
        expect(find.text('Tenant A Boutique Flagship'), findsNothing);
        expect(find.text('Locations unavailable / not configured'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // 6. Parent rebuilds with valid Tenant B locations
        final tenantBLocation = const StockLocation(
          id: 'loc-tenant-b',
          businessId: '00000000-0000-4000-8000-000000000002',
          name: 'Tenant B Central Outlet',
          locationType: 'store',
          status: 'active',
        );
        dynamicLocations = [tenantBLocation];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: dynamicLocations,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Assert: Valid Tenant B location is accepted and displayed
        expect(find.text('Tenant B Central Outlet'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '13. ScheduleAutomatedReportDialog preserves valid location selection and resets invalid selection',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final loc1 = const StockLocation(
          id: 'loc-1',
          businessId: _testBizId,
          name: 'First Location',
          locationType: 'store',
          status: 'active',
        );
        final loc2 = const StockLocation(
          id: 'loc-2',
          businessId: _testBizId,
          name: 'Second Location',
          locationType: 'store',
          status: 'active',
        );
        final loc3 = const StockLocation(
          id: 'loc-3',
          businessId: _testBizId,
          name: 'Third Location',
          locationType: 'store',
          status: 'active',
        );

        List<StockLocation> currentList = [loc1, loc2, loc3];

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: currentList,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Initially defaults to first
        expect(find.text('First Location'), findsOneWidget);

        // 2. Select Second Location from popup menu
        final firstLocFinder = find.text('First Location');
        await tester.ensureVisible(firstLocFinder);
        await tester.tap(firstLocFinder);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Second Location').last);
        await tester.pumpAndSettle();
        expect(find.text('Second Location'), findsOneWidget);

        // 3. Replace list with [Location 3, Location 2]
        // Assert Location 2 remains selected even though Location 3 is at index 0
        currentList = [loc3, loc2];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: currentList,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Second Location'), findsOneWidget);
        expect(find.text('Third Location'), findsNothing);

        // 4. Remove Location 2 by replacing list with [Location 3] only
        // Assert selection resets correctly to the first available (Location 3)
        currentList = [loc3];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: currentList,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Third Location'), findsOneWidget);
        expect(find.text('Second Location'), findsNothing);

        // 5. Update to empty list -> asserts resets to unavailable placeholder
        currentList = [];
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StatefulBuilder(
                builder: (context, setState) {
                  return ScheduleAutomatedReportDialog(
                    availableLocations: currentList,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Locations unavailable / not configured'), findsOneWidget);
      },
    );

    testWidgets(
      '14. ScheduleAutomatedReportDialog displays truthful footer notice without fabricated modification promises',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Must display truthful disabled pipeline notification
        expect(
          find.text('Automated report delivery is currently unavailable in this release.'),
          findsOneWidget,
        );
        // Must NOT promise dynamic modification or pausing
        expect(
          find.text('This pipeline can be modified or paused anytime.'),
          findsNothing,
        );
      },
    );

    testWidgets(
      '15. ScheduleAutomatedReportDialog compact footer at 800x600 renders full notice without truncation and keeps action buttons accessible',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: ScheduleAutomatedReportDialog(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Locate notice text and inspect RenderParagraph layout
        final noticeFinder = find.text('Automated report delivery is currently unavailable in this release.');
        expect(noticeFinder, findsOneWidget);

        final renderParagraph = tester.renderObject<RenderParagraph>(noticeFinder);
        // Ensure the notice is not truncated by single-line ellipsis
        expect(renderParagraph.didExceedMaxLines, isFalse);

        // Verify action buttons are accessible, rendered, and clickable without overflow
        final cancelButton = find.text('Cancel');
        expect(cancelButton, findsOneWidget);

        final schedulePipelineButton = find.text('Schedule Pipeline');
        expect(schedulePipelineButton, findsOneWidget);

        // Tap Schedule Pipeline and verify unsupported notice snackbar appears
        await tester.tap(schedulePipelineButton);
        await tester.pumpAndSettle();

        expect(
          find.text('Automated report scheduling pipeline is not yet configured or supported in this release.'),
          findsOneWidget,
        );
      },
    );
  });
}
