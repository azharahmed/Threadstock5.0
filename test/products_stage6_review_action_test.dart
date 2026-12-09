import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testBusinessId = '88889999-aaaa-bbbb-cccc-179198600006';

  setUp(() {
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'inventory.view',
        'inventory.manage',
      },
    );
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
  });

  group('Check 2 — Non-Destructive Uncertain Save Review Workflow', () {
    testWidgets('1. Competing same-business product: User A reviews User B product, returns to form without adoption', (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      // User B's product in the same business
      final userBProduct = Product(
        id: 'user-b-product-uuid-1111',
        businessId: testBusinessId,
        name: 'Silk Trench Coat',
        status: 'active',
        description: 'User B confirmed silk trench coat in same business.',
        createdAt: DateTime(2026, 10, 14, 12, 0, 0),
        updatedAt: DateTime(2026, 10, 14, 12, 0, 0),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreateNewProductView(
              businessId: testBusinessId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // User A enters form inputs
      final nameFinder = find.byType(TextField).first;
      await tester.enterText(nameFinder, 'Silk Trench Coat');
      await tester.pumpAndSettle();

      final state = tester.state(find.byType(CreateNewProductView)) as dynamic;
      expect(state, isNotNull);

      // Verify User A's _savedProductId is initially null
      expect(state.savedProductId, isNull);

      // User A loses response and opens Review
      await tester.runAsync(() async {
        state.testShowPossibleMatchReviewDialog(userBProduct);
      });
      await tester.pumpAndSettle();

      // Verify dialog is displayed with matching product details
      expect(find.text('Possible Matching Product'), findsOneWidget);
      expect(find.text('Silk Trench Coat'), findsWidgets);
      expect(find.text('ACTIVE'), findsOneWidget);
      expect(find.textContaining('Product ID: user-b-product-uuid-1111'), findsOneWidget);
      expect(find.textContaining('User B confirmed silk trench coat'), findsOneWidget);
      expect(find.text('Return to Form'), findsOneWidget);

      // Verify dangerous "Adopt Existing Product" button does NOT exist
      expect(find.text('Adopt Existing Product'), findsNothing);

      // Click "Return to Form"
      await tester.tap(find.text('Return to Form'));
      await tester.pumpAndSettle();

      // Verify:
      // 1. Dialog is closed
      expect(find.text('Possible Matching Product'), findsNothing);
      // 2. User A's _savedProductId remains strictly null (did NOT adopt User B's ID)
      expect(state.savedProductId, isNull);
      // 3. User A's form input remains intact
      expect(find.text('Silk Trench Coat'), findsOneWidget);
      // 4. No false green success banner
      expect(find.textContaining('Linked to existing'), findsNothing);
      expect(find.textContaining('Save confirmed'), findsNothing);
    });

    testWidgets('2. Cross-tenant possible match is rejected from display by hard tenant boundary', (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      const rivalBusinessId = '99999999-9999-9999-9999-999999999999';
      final rivalProduct = Product(
        id: 'rival-prod-1234',
        businessId: rivalBusinessId,
        name: 'Rival Silk Coat',
        status: 'active',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CreateNewProductView(
              businessId: testBusinessId,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final state = tester.state(find.byType(CreateNewProductView)) as dynamic;
      await tester.runAsync(() async {
        state.testShowPossibleMatchReviewDialog(rivalProduct);
      });
      await tester.pumpAndSettle();

      // Dialog must NOT show for a rival tenant product
      expect(find.text('Possible Matching Product'), findsNothing);
      expect(state.savedProductId, isNull);
    });
  });
}
