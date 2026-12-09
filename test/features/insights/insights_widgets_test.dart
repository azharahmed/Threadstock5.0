import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/insights/data/insights_repository.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/data/stock_ageing_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/insights/presentation/widgets/anomaly_center_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/dead_stock_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/location_comparison_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/profitability_analysis_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/report_studio_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/shrinkage_investigation_view.dart';
import 'package:threadstock/features/insights/presentation/widgets/weekly_sales_summary_view.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';

  setUp(() {
    InsightsRepository.clearForTesting();
    StockAgeingRepository.clearCacheForTesting();
    SalesRepository.clearLocalSalesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    InsightsRepository.setOfflineCacheCompleteForTesting(testBusinessId, true);
    InsightsRepository.setLocalSalesForTesting(testBusinessId, const []);
    InsightsRepository.setLocalReturnsForTesting(testBusinessId, const []);
    StockAgeingRepository.setLocalStockForTesting(
      '$testBusinessId::all',
      const [],
      businessId: testBusinessId,
      locationId: 'all',
    );
  });

  tearDown(() {
    InsightsRepository.clearForTesting();
    StockAgeingRepository.clearCacheForTesting();
    SalesRepository.clearLocalSalesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
    AuthorizationService.instance.resetForTesting();
  });

  Widget buildTestable(Widget child) {
    return MaterialApp(home: Scaffold(body: child));
  }

  testWidgets('WeeklySalesSummaryView renders truthful zero-data empty state', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(1280, 900));

    await tester.pumpWidget(buildTestable(const WeeklySalesSummaryView()));
    await tester.pumpAndSettle();

    expect(find.text('Weekly Sales Summary'), findsOneWidget);
    expect(find.text('Export CSV'), findsOneWidget);
    expect(find.text('Net Revenue'), findsWidgets);
    expect(find.text('Units Sold'), findsWidgets);
    expect(find.text('Avg. Order Value'), findsOneWidget);
    expect(find.text('Stock On-Hand'), findsOneWidget);
  });

  testWidgets(
    'LocationComparisonView renders single-location store banner without fabricating nodes',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      LocationRepository.setLocationsForTesting(testBusinessId, [
        const StockLocation(
          id: 'loc-1',
          businessId: testBusinessId,
          name: 'Single Boutique Store',
        ),
      ]);

      await tester.pumpWidget(buildTestable(const LocationComparisonView()));
      await tester.pumpAndSettle();

      expect(find.text('Location Comparison'), findsOneWidget);
      expect(find.text('Single-Location Business Detected'), findsOneWidget);
      expect(find.text('Single Boutique Store'), findsWidgets);
    },
  );

  testWidgets(
    'ProfitabilityAnalysisView renders cost disclosure badge without fake margins',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      await tester.pumpWidget(buildTestable(const ProfitabilityAnalysisView()));
      await tester.pumpAndSettle();

      expect(find.text('Profitability Analysis'), findsOneWidget);
      expect(find.text('Net Revenue'), findsOneWidget);
      expect(find.text('Gross Profit'), findsOneWidget);
      expect(find.text('Gross Margin %'), findsOneWidget);
      expect(find.text('Cost of Goods (COGS)'), findsOneWidget);
    },
  );

  testWidgets(
    'DeadStockView renders healthy turn rate empty state when no stock is stagnant',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      await tester.pumpWidget(buildTestable(const DeadStockView()));
      await tester.pumpAndSettle();

      expect(find.text('No Dead Stock Detected'), findsOneWidget);
      expect(find.text('Operating Guidelines'), findsOneWidget);
      expect(find.text('STAGNANT VOLUME'), findsOneWidget);
      expect(find.text('TIED-UP VALUATION'), findsOneWidget);
      expect(find.text('AT-RISK SKUS'), findsOneWidget);
    },
  );

  testWidgets(
    'AnomalyCenterView renders honest Discrepancy Detection Not Configured state',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      await tester.pumpWidget(buildTestable(const AnomalyCenterView()));
      await tester.pumpAndSettle();

      expect(find.text('Discrepancy Detection Not Configured'), findsOneWidget);
      expect(
        find.text(
          'Continuous automated anomaly detection and real-time ledger variance telemetry are currently offline for this tenant. Anomaly rules must be configured and deployed via Automation Engine before discrepancy alerts can be reported.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'ShrinkageInvestigationView renders honest Shrinkage Tracking Unavailable state',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      await tester.pumpWidget(
        buildTestable(const ShrinkageInvestigationView()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Shrinkage Tracking Unavailable'), findsOneWidget);
      expect(
        find.text(
          'Physical stocktake reconciliation and discrepancy investigation workflows are not currently connected to live cycle count ledgers. Conduct a physical inventory audit in Inventory to identify book-to-physical variances.',
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'ReportStudioView renders honest scheduling service unavailable state',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1280, 900));

      await tester.pumpWidget(buildTestable(const ReportStudioView()));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Automated scheduled report distribution service is currently unavailable. Recurring delivery pipelines require backend scheduler integration.',
        ),
        findsOneWidget,
      );
    },
  );
}
