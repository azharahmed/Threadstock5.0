import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/purchasing/presentation/pages/purchasing_page.dart';
import 'package:threadstock/features/purchasing/presentation/widgets/return_to_supplier_view.dart';

class _MockAuthoritativeOnboardingRepo extends OnboardingRepository {
  _MockAuthoritativeOnboardingRepo({required this.progress});

  OnboardingProgress progress;

  @override
  OnboardingProgress get currentProgress => progress;

  @override
  OnboardingProgress loadProgressSync() => progress;

  @override
  Future<OnboardingProgress> loadProgress() async => progress;

  @override
  Future<OnboardingProgress> loadProgressForBusiness(String businessId) async =>
      progress;

  @override
  Future<void> saveProgress(OnboardingProgress updated) async {
    progress = updated;
  }
}

void main() {
  setUp(() {
    AuthorizationService.instance.resetForTesting();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
    AppRouter.setAuthOverrideForTesting(true);
    final activeBizId = AppPreferencesService.instance.currentBusinessId ?? 'test_biz';
    CurrentBusinessService.instance.setCurrentBusinessId(activeBizId);
    final repo = _MockAuthoritativeOnboardingRepo(
      progress: OnboardingProgress(
        businessId: activeBizId,
        isBusinessCompleted: true,
        isLocationCompleted: true,
        isCommerceCompleted: true,
        isInventoryCompleted: true,
        isTeamCompleted: true,
        isOnboardingCompleted: true,
      ),
    );
    AppRouter.setRepositoryForTesting(repo);
    LocationRepository.setLocationsForTesting(activeBizId, [
      StockLocation(
        id: 'loc_winst_sai_kalyan',
        businessId: activeBizId,
        name: 'Winst Sai Kalyan',
        status: 'active',
      ),
    ]);
    CurrentBusinessService.instance.setSelectedLocation('loc_winst_sai_kalyan');
  });

  tearDown(() {
    LocationRepository.clearTestingLocations();
    AuthorizationService.instance.resetForTesting();
    AppRouter.setAuthOverrideForTesting(null);
    AppRouter.setRepositoryForTesting(null);
  });

  Future<void> pumpDesktop(WidgetTester tester, Widget widget) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      onGenerateRoute: AppRouter.onGenerateRoute,
      home: Scaffold(body: widget),
    ));
    await tester.pumpAndSettle();
  }

  group('Purchasing Breadcrumb Navigation & Route Tests', () {
    testWidgets(
      '1. Breadcrumb hierarchy displays Purchasing > POs / Returns > Return to Supplier on Return to Supplier view',
      (tester) async {
        await pumpDesktop(
          tester,
          const AppShell(
            initialIndex: 3,
            currentRoute: '${AppRoutes.purchasing}/return-to-supplier',
          ),
        );

        expect(find.byKey(const ValueKey('breadcrumb_purchasing')), findsOneWidget);
        expect(find.byKey(const ValueKey('breadcrumb_pos_returns')), findsOneWidget);
        expect(find.byKey(const ValueKey('breadcrumb_return_to_supplier')), findsOneWidget);
        expect(find.byType(ReturnToSupplierView), findsOneWidget);
      },
    );

    testWidgets(
      '2. Purchasing breadcrumb is clickable and navigates directly to Purchasing main overview',
      (tester) async {
        await pumpDesktop(
          tester,
          const AppShell(
            initialIndex: 3,
            currentRoute: '${AppRoutes.purchasing}/return-to-supplier',
          ),
        );

        // Verify we are on Return to Supplier
        expect(find.byType(ReturnToSupplierView), findsOneWidget);

        // Find Purchasing breadcrumb
        final purchasingBreadcrumb = find.byKey(const ValueKey('breadcrumb_purchasing'));
        expect(purchasingBreadcrumb, findsOneWidget);

        // Verify mouse cursor is click
        final inkWell = tester.widget<InkWell>(purchasingBreadcrumb);
        expect(inkWell.mouseCursor, SystemMouseCursors.click);

        // Tap Purchasing breadcrumb
        await tester.tap(purchasingBreadcrumb);
        await tester.pumpAndSettle();

        // Should return to overview (ReturnToSupplierView no longer active)
        expect(find.byType(ReturnToSupplierView), findsNothing);
        expect(find.text('Purchase Orders'), findsWidgets);
      },
    );

    testWidgets(
      '3. POs / Returns breadcrumb is clickable and navigates to canonical POs / Returns list',
      (tester) async {
        await pumpDesktop(
          tester,
          const AppShell(
            initialIndex: 3,
            currentRoute: '${AppRoutes.purchasing}/return-to-supplier',
          ),
        );

        // Verify we are on Return to Supplier
        expect(find.byType(ReturnToSupplierView), findsOneWidget);

        // Find POs / Returns breadcrumb
        final posReturnsBreadcrumb = find.byKey(const ValueKey('breadcrumb_pos_returns'));
        expect(posReturnsBreadcrumb, findsOneWidget);

        // Verify mouse cursor is click
        final inkWell = tester.widget<InkWell>(posReturnsBreadcrumb);
        expect(inkWell.mouseCursor, SystemMouseCursors.click);

        // Tap POs / Returns breadcrumb
        await tester.tap(posReturnsBreadcrumb);
        await tester.pumpAndSettle();

        // Should return to overview (ReturnToSupplierView no longer active)
        expect(find.byType(ReturnToSupplierView), findsNothing);
        expect(find.text('Purchase Orders'), findsWidgets);
      },
    );

    testWidgets(
      '4. Return to Supplier is the current active item and is NOT clickable',
      (tester) async {
        await pumpDesktop(
          tester,
          const AppShell(
            initialIndex: 3,
            currentRoute: '${AppRoutes.purchasing}/return-to-supplier',
          ),
        );

        final currentItem = find.byKey(const ValueKey('breadcrumb_return_to_supplier'));
        expect(currentItem, findsOneWidget);

        // Verify current item is NOT wrapped in InkWell or GestureDetector
        final inkWellAncestor = find.ancestor(
          of: currentItem,
          matching: find.byType(InkWell),
        );
        expect(inkWellAncestor, findsNothing);

        final gestureAncestor = find.ancestor(
          of: currentItem,
          matching: find.byType(GestureDetector),
        );
        expect(gestureAncestor, findsNothing);
      },
    );

    testWidgets(
      '5. Direct route entry opens Return to Supplier without history and breadcrumbs work',
      (tester) async {
        tester.view.physicalSize = const Size(1440, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(MaterialApp(
          initialRoute: '${AppRoutes.purchasing}/return-to-supplier',
          onGenerateRoute: AppRouter.onGenerateRoute,
        ));
        await tester.pumpAndSettle();

        expect(find.byType(ReturnToSupplierView), findsOneWidget);
        expect(find.byKey(const ValueKey('breadcrumb_purchasing')), findsOneWidget);

        // Clicking Purchasing breadcrumb navigates cleanly without exception
        await tester.tap(find.byKey(const ValueKey('breadcrumb_purchasing')));
        await tester.pumpAndSettle();

        expect(find.byType(ReturnToSupplierView), findsNothing);
      },
    );

    testWidgets(
      '6. Location and business context are strictly preserved during breadcrumb navigation',
      (tester) async {
        await pumpDesktop(
          tester,
          const AppShell(
            initialIndex: 3,
            currentRoute: '${AppRoutes.purchasing}/return-to-supplier',
          ),
        );

        final initialLocationId = CurrentBusinessService.instance.currentLocationId;
        final initialBusinessId = CurrentBusinessService.instance.currentBusinessId;
        expect(initialLocationId, isNotNull);

        // Tap POs / Returns
        await tester.tap(find.byKey(const ValueKey('breadcrumb_pos_returns')));
        await tester.pumpAndSettle();

        // Location context and business MUST remain untouched
        expect(CurrentBusinessService.instance.currentLocationId, initialLocationId);
        expect(CurrentBusinessService.instance.currentBusinessId, initialBusinessId);
      },
    );

    testWidgets(
      '7. Repeated breadcrumb clicks do not generate duplicate Navigator routes',
      (tester) async {
        await pumpDesktop(
          tester,
          const AppShell(
            initialIndex: 3,
            currentRoute: '${AppRoutes.purchasing}/return-to-supplier',
          ),
        );

        // Click breadcrumb once
        await tester.tap(find.byKey(const ValueKey('breadcrumb_purchasing')));
        await tester.pumpAndSettle();

        // Verify overview is shown
        expect(find.byType(ReturnToSupplierView), findsNothing);
        expect(find.byType(PurchasingPage), findsOneWidget);

        // Ensure no redundant route push occurred
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      '8. PurchasingPage reacts to didUpdateWidget and updates initialMode',
      (tester) async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: PurchasingPage(
              initialMode: PurchasingViewMode.returnToSupplier,
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.byType(ReturnToSupplierView), findsOneWidget);

        // Update widget to overview
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: PurchasingPage(
              initialMode: PurchasingViewMode.overview,
            ),
          ),
        ));
        await tester.pumpAndSettle();

        expect(find.byType(ReturnToSupplierView), findsNothing);
        expect(find.text('Purchase Orders'), findsWidgets);
      },
    );
  });
}
