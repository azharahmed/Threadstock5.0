import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/domain/services/return_authorization_policy.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ReturnAuthorizationPolicy policy;

  Sale createTestSale({
    String id = 'sale-1',
    String saleNumber = 'TS-2026-000014',
    String status = 'completed',
    int quantity = 1,
  }) {
    return Sale(
      id: id,
      businessId: '0a5bf60e-c2d9-4dda-a341-92609fdb3af0',
      locationId: '1990e9a2-d311-4618-8f1d-1e8598a87308',
      saleNumber: saleNumber,
      status: status,
      subtotalMinor: 250000,
      discountMinor: 0,
      taxMinor: 30000,
      totalMinor: 280000,
      currencyCode: 'INR',
      items: [
        SaleItem(
          id: 'item-1',
          saleId: id,
          productId: 'prod-1',
          variantId: 'var-1',
          productNameSnapshot: 'Product 6',
          skuSnapshot: 'BR-P6-47985',
          unitPriceMinor: 250000,
          quantity: quantity,
          taxableAmountMinor: 250000,
          taxMinor: 30000,
          lineTotalMinor: 280000,
          taxCategorySnapshot: 'Apparel Standard (12% GST)',
        ),
      ],
      payments: const [],
      createdAt: DateTime.now(),
      completedAt: DateTime.now(),
    );
  }

  SaleReturn createTestReturn({
    String returnId = 'ret-1',
    String saleId = 'sale-1',
    String saleNumber = 'TS-2026-000014',
    int returnedQuantity = 1,
  }) {
    return SaleReturn(
      id: returnId,
      saleId: saleId,
      number: 'RET-000001',
      saleNumber: saleNumber,
      customer: 'Walk-in',
      location: 'Winst sai kalyan',
      status: 'completed',
      reason: 'Wrong size',
      currencyCode: 'INR',
      totalMinor: 280000,
      lines: [
        SaleReturnLine(
          saleItemId: 'item-1',
          quantity: returnedQuantity,
          totalMinor: 280000,
          taxMinor: 30000,
          restockCondition: 'available',
          originalItem: SaleItem(
            id: 'item-1',
            saleId: saleId,
            productId: 'prod-1',
            variantId: 'var-1',
            productNameSnapshot: 'Product 6',
            skuSnapshot: 'BR-P6-47985',
            unitPriceMinor: 250000,
            quantity: 1,
            taxableAmountMinor: 250000,
            taxMinor: 30000,
            lineTotalMinor: 280000,
            taxCategorySnapshot: 'Apparel Standard (12% GST)',
          ),
        ),
      ],
      createdAt: DateTime.now(),
    );
  }

  setUp(() {
    policy = ReturnAuthorizationPolicy.instance;
    AuthorizationService.instance.resetForTesting();
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  group('ReturnAuthorizationPolicy - RBAC & Permissions', () {
    test('1. Owner with sales.refund is allowed', () {
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
      );

      final status = policy.evaluatePermission();
      expect(status, ReturnPermissionStatus.authorized);

      final sale = createTestSale();
      final result = policy.evaluate(sale: sale);

      expect(result.isAuthorized, isTrue);
      expect(result.canInitiateReturn, isTrue);
      expect(result.disabledReason, isNull);
    });

    test('2. Role without sales.refund (e.g. Cashier) is disabled with explicit tooltip', () {
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'sales.view', 'sales.create', 'sales.hold', 'inventory.view'},
      );

      final status = policy.evaluatePermission();
      expect(status, ReturnPermissionStatus.unauthorized);

      final sale = createTestSale();
      final result = policy.evaluate(sale: sale);

      expect(result.isAuthorized, isFalse);
      expect(result.isUnauthorized, isTrue);
      expect(result.canInitiateReturn, isFalse);
      expect(
        result.disabledReason,
        "Your role doesn't have permission to process returns.",
      );
    });

    test('3. Permission loading is NOT falsely treated as unauthorized denial', () {
      AuthorizationService.instance.setLoadingForTesting(true);

      final status = policy.evaluatePermission();
      expect(status, ReturnPermissionStatus.loading);

      final sale = createTestSale();
      final result = policy.evaluate(sale: sale);

      expect(result.isLoading, isTrue);
      expect(result.isUnauthorized, isFalse);
      expect(result.canInitiateReturn, isFalse);
      expect(result.disabledReason, 'Verifying return permissions...');
    });

    test('4. Permission load error triggers retry/error state instead of denial', () {
      AuthorizationService.instance.setLoadErrorForTesting(
        Exception('Network connectivity failure during permission fetch'),
      );

      final status = policy.evaluatePermission();
      expect(status, ReturnPermissionStatus.error);

      final sale = createTestSale();
      final result = policy.evaluate(sale: sale);

      expect(result.isError, isTrue);
      expect(result.isUnauthorized, isFalse);
      expect(result.canInitiateReturn, isFalse);
      expect(result.disabledReason, 'Unable to verify return permission. Retry.');
    });
  });

  group('ReturnAuthorizationPolicy - Sale Eligibility vs Authorization', () {
    test('5. Completed returnable sale (TS-2026-000014) is fully eligible', () {
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

      final sale = createTestSale(status: 'completed', quantity: 1);
      final elig = policy.evaluateSaleEligibility(sale);

      expect(elig.isEligible, isTrue);
      expect(elig.reason, isNull);

      final result = policy.evaluate(sale: sale);
      expect(result.canInitiateReturn, isTrue);
    });

    test('6. Fully returned sale produces eligibility message, NOT permission denial', () {
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

      final sale = createTestSale(quantity: 1);
      final returned = createTestReturn(returnedQuantity: 1);

      final elig = policy.evaluateSaleEligibility(sale, returns: [returned]);
      expect(elig.isEligible, isFalse);
      expect(elig.reason, 'All items in this sale have already been returned.');

      final result = policy.evaluate(sale: sale, returns: [returned]);
      expect(result.isAuthorized, isTrue); // Authorized as Owner!
      expect(result.isEligible, isFalse);  // Ineligible because already returned!
      expect(result.canInitiateReturn, isFalse);
      // Disabled reason MUST be the eligibility reason, not permission denied
      expect(result.disabledReason, 'All items in this sale have already been returned.');
    });

    test('7. Cancelled or refunded sale status is rejected on eligibility', () {
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);

      final refundedSale = createTestSale(status: 'refunded');
      final refundedResult = policy.evaluate(sale: refundedSale);
      expect(refundedResult.isEligible, isFalse);
      expect(
        refundedResult.disabledReason,
        'This sale has already been fully refunded.',
      );

      final cancelledSale = createTestSale(status: 'cancelled');
      final cancelledResult = policy.evaluate(sale: cancelledSale);
      expect(cancelledResult.isEligible, isFalse);
      expect(
        cancelledResult.disabledReason,
        'Cancelled sales cannot be returned.',
      );
    });
  });

  group('ReturnAuthorizationPolicy - Location & Business Scoping', () {
    test('8. Location switch within business retains sales.refund without dropping permissions', () {
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        permissions: {'sales.refund', 'sales.view'},
      );

      CurrentBusinessService.instance.setCurrentBusinessId('0a5bf60e-c2d9-4dda-a341-92609fdb3af0');
      CurrentBusinessService.instance.setCurrentLocationId('1990e9a2-d311-4618-8f1d-1e8598a87308'); // Winst sai kalyan

      expect(AuthorizationService.instance.can('sales.refund'), isTrue);
      expect(policy.evaluatePermission(), ReturnPermissionStatus.authorized);

      // Switch location to elegant (bc25d128-a3ea-4f25-b782-7fa2300e2ffc)
      CurrentBusinessService.instance.setCurrentLocationId('bc25d128-a3ea-4f25-b782-7fa2300e2ffc');

      // Permissions must remain stable
      expect(AuthorizationService.instance.can('sales.refund'), isTrue);
      expect(policy.evaluatePermission(), ReturnPermissionStatus.authorized);

      // Switch back to Winst sai kalyan
      CurrentBusinessService.instance.setCurrentLocationId('1990e9a2-d311-4618-8f1d-1e8598a87308');
      expect(AuthorizationService.instance.can('sales.refund'), isTrue);
      expect(policy.evaluatePermission(), ReturnPermissionStatus.authorized);
    });

    test('9. Business switch resets and updates authorization context safely', () {
      AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
      expect(policy.evaluatePermission(), ReturnPermissionStatus.authorized);

      // Reset on tenant context switch
      AuthorizationService.instance.clear();

      expect(AuthorizationService.instance.isLoaded, isFalse);
      expect(policy.evaluatePermission(), ReturnPermissionStatus.loading);
    });
  });
}
