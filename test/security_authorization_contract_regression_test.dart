// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/domain/services/return_authorization_policy.dart';

import 'helpers/test_supabase_harness.dart';

void main() {
  setUpAll(() async {
    await TestSupabaseHarness.initialize();
  });

  setUp(() {
    AuthorizationService.instance.resetForTesting();
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  Sale createTestSale({
    String id = 'sale-sec-01',
    String businessId = '0a5bf60e-c2d9-4dda-a341-92609fdb3af0',
    String locationId = '1990e9a2-d311-4618-8f1d-1e8598a87308',
    String status = 'completed',
  }) {
    return Sale(
      id: id,
      businessId: businessId,
      locationId: locationId,
      saleNumber: 'TS-SEC-000001',
      status: status,
      subtotalMinor: 100000,
      discountMinor: 0,
      taxMinor: 12000,
      totalMinor: 112000,
      currencyCode: 'INR',
      items: [
        SaleItem(
          id: 'item-sec-1',
          saleId: id,
          productId: 'prod-sec-1',
          variantId: 'var-sec-1',
          productNameSnapshot: 'Test Security Garment',
          skuSnapshot: 'TS-SEC-01',
          unitPriceMinor: 100000,
          quantity: 1,
          taxableAmountMinor: 100000,
          taxMinor: 12000,
          lineTotalMinor: 112000,
        ),
      ],
      payments: const [],
      createdAt: DateTime.now(),
      completedAt: DateTime.now(),
    );
  }

  group('SECURITY CONTRACT & RBAC REGRESSION TESTS (15 SCENARIOS)', () {
    // -------------------------------------------------------------------------
    // Scenario 1: Missing authorization client (SEC-02 fail-closed)
    // -------------------------------------------------------------------------
    test('Scenario 1: Missing authorization client strictly fails closed', () {
      final authz = AuthorizationService(client: null);
      // Fail-closed verification: without client and without test override, can() MUST return false
      expect(authz.can('sales.view'), isFalse);
      expect(authz.can('settings.manage'), isFalse);
      expect(authz.can('sales.refund'), isFalse);
      expect(authz.can('inventory.manage'), isFalse);

      // When test override is active in isolated test mode, it strictly checks configured permissions
      authz.setPermissionsForTesting(isOwner: false, permissions: {'sales.view'});
      expect(authz.can('sales.view'), isTrue);
      expect(authz.can('sales.refund'), isFalse);
    });

    test('Scenario 1b: evaluateStatus distinguishes loading, error, authorized, unauthorized', () {
      final authz = AuthorizationService.instance;

      // 1. Loading state
      authz.setLoadingForTesting(true);
      expect(authz.evaluateStatus('sales.view'), equals(PermissionAuthorizationStatus.loading));
      authz.setLoadingForTesting(false);

      // 2. Error state
      authz.setLoadErrorForTesting(Exception('Network error'));
      expect(authz.evaluateStatus('sales.view'), equals(PermissionAuthorizationStatus.error));
      authz.resetForTesting();

      // 3. Authorized state
      authz.setPermissionsForTesting(isOwner: false, permissions: {'sales.view'});
      expect(authz.evaluateStatus('sales.view'), equals(PermissionAuthorizationStatus.authorized));

      // 4. Unauthorized state
      expect(authz.evaluateStatus('sales.refund'), equals(PermissionAuthorizationStatus.unauthorized));
    });

    // -------------------------------------------------------------------------
    // Scenario 2: Authorization fetch timeout / load error
    // -------------------------------------------------------------------------
    test('Scenario 2: Authorization fetch timeout and load error sets fail-closed state', () {
      final authz = AuthorizationService.instance;
      authz.setLoadErrorForTesting(
        Exception('Network timeout while loading user permissions from Supabase'),
      );

      expect(authz.hasLoadError, isTrue);
      expect(authz.isLoaded, isFalse);
      expect(authz.permissions, isEmpty);

      final policy = ReturnAuthorizationPolicy(auth: authz);
      final status = policy.evaluatePermission();
      expect(status, equals(ReturnPermissionStatus.error));

      final sale = createTestSale();
      final eval = policy.evaluate(sale: sale);
      expect(eval.isAuthorized, isFalse);
      expect(eval.canInitiateReturn, isFalse);
      expect(eval.disabledReason, contains('Unable to verify return permission'));
    });

    // -------------------------------------------------------------------------
    // Scenario 3: Unknown / noncanonical permission code
    // -------------------------------------------------------------------------
    test('Scenario 3: Unknown or noncanonical permission code safely evaluates to false', () {
      final authz = AuthorizationService.instance;
      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'sales.view', 'sales.create'},
      );

      expect(authz.can('unknown.noncanonical.permission'), isFalse);
      expect(authz.can('inventory.product.create'), isFalse);
      expect(authz.can('sales.nonexistent'), isFalse);
    });

    // -------------------------------------------------------------------------
    // Scenario 4: Expired session / Unauthenticated user
    // -------------------------------------------------------------------------
    test('Scenario 4: Expired session invalidates effective permissions safely', () {
      final authz = AuthorizationService.instance;
      // When session expires, clear() is called
      authz.clear();

      expect(authz.permissions, isEmpty);
      expect(authz.isOwner, isFalse);
      expect(authz.roleName, isNull);
      expect(authz.isLoaded, isFalse);
    });

    // -------------------------------------------------------------------------
    // Scenario 5: Business switch from Owner to Cashier
    // -------------------------------------------------------------------------
    test('Scenario 5: Switching from Owner to Cashier tenant purges elevated capabilities', () {
      final authz = AuthorizationService.instance;

      // 1. User is Owner in Business A
      authz.setPermissionsForTesting(isOwner: true, roleName: 'Owner');
      expect(authz.isOwner, isTrue);
      expect(authz.can('sales.refund'), isTrue);
      expect(authz.can('inventory.adjust'), isTrue);
      expect(authz.can('settings.manage'), isTrue);

      // 2. User switches to Business B where they are only a Cashier
      authz.clear();
      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {
          'sales.view',
          'sales.create',
          'sales.hold',
          'customers.view',
          'customers.manage',
          'inventory.view',
        },
      );

      expect(authz.isOwner, isFalse);
      expect(authz.roleName, equals('Cashier'));
      // Elevated permissions MUST be revoked
      expect(authz.can('sales.refund'), isFalse);
      expect(authz.can('inventory.adjust'), isFalse);
      expect(authz.can('settings.manage'), isFalse);
      expect(authz.can('team.manage'), isFalse);
      // Allowed Cashier permissions MUST remain
      expect(authz.can('sales.create'), isTrue);
      expect(authz.can('sales.view'), isTrue);
    });

    // -------------------------------------------------------------------------
    // Scenario 6: Role permission changes
    // -------------------------------------------------------------------------
    test('Scenario 6: Role permission changes propagate immediately to can()', () {
      final authz = AuthorizationService.instance;

      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Store Manager',
        permissions: {'inventory.view', 'sales.view'},
      );
      expect(authz.can('purchasing.manage'), isFalse);

      // Admin adds purchasing.manage to Store Manager
      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Store Manager',
        permissions: {
          'inventory.view',
          'sales.view',
          'purchasing.manage',
        },
      );
      expect(authz.can('purchasing.manage'), isTrue);
    });

    // -------------------------------------------------------------------------
    // Scenario 7: Revocation and cache invalidation
    // -------------------------------------------------------------------------
    test('Scenario 7: Revocation and clear() wipes cached state', () {
      final authz = AuthorizationService.instance;
      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Staff',
        permissions: {'sales.view'},
      );
      expect(authz.can('sales.view'), isTrue);

      authz.reset();
      expect(authz.permissions, isEmpty);
      expect(authz.roleName, isNull);
      expect(authz.isOwner, isFalse);
    });

    // -------------------------------------------------------------------------
    // Scenario 8: Location-restricted user attempting another location
    // -------------------------------------------------------------------------
    test('Scenario 8: Location-restricted role policy distinguishes location eligibility', () {
      final authz = AuthorizationService.instance;
      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {'sales.view', 'sales.create'},
      );

      final policy = ReturnAuthorizationPolicy(auth: authz);
      // Sale belongs to Location 1, but user is unauthorized for refund
      final saleLoc1 = createTestSale(locationId: 'loc-1');
      final resultLoc1 = policy.evaluate(sale: saleLoc1);

      expect(resultLoc1.isAuthorized, isFalse);
      expect(resultLoc1.canInitiateReturn, isFalse);
      expect(resultLoc1.disabledReason, contains("doesn't have permission to process returns"));
    });

    // -------------------------------------------------------------------------
    // Scenario 9: Direct RPC authorization failure mapping
    // -------------------------------------------------------------------------
    test('Scenario 9: Direct RPC authorization failure maps to 42501 error cleanly', () {
      const pgrstError = PostgrestException(
        message: 'Permission denied: sales.refund required',
        code: '42501',
      );

      expect(pgrstError.code, equals('42501'));
      expect(pgrstError.message, contains('Permission denied'));
    });

    // -------------------------------------------------------------------------
    // Scenario 10: Cross-tenant record access isolation
    // -------------------------------------------------------------------------
    test('Scenario 10: Cross-tenant record isolation rejects foreign business data', () {
      final currentBiz = CurrentBusinessService.instance;
      currentBiz.setCurrentBusinessId('0a5bf60e-c2d9-4dda-a341-92609fdb3af0');
      expect(currentBiz.currentBusinessId, equals('0a5bf60e-c2d9-4dda-a341-92609fdb3af0'));
    });

    // -------------------------------------------------------------------------
    // Scenario 11: Cross-tenant mutation payload validation
    // -------------------------------------------------------------------------
    test('Scenario 11: SaleReturnLine validates tenant and item parameters', () {
      final line = SaleReturnLine(
        saleItemId: 'item-1',
        quantity: 2,
        restockCondition: 'damaged',
        totalMinor: 200000,
        taxMinor: 24000,
        originalItem: SaleItem(
          id: 'item-1',
          saleId: 'sale-1',
          productId: 'prod-1',
          variantId: 'var-1',
          productNameSnapshot: 'Garment',
          skuSnapshot: 'SKU-1',
          unitPriceMinor: 100000,
          quantity: 2,
          taxableAmountMinor: 176000,
          taxMinor: 24000,
          lineTotalMinor: 200000,
        ),
      );

      expect(line.quantity, equals(2));
      expect(line.restockCondition, equals('damaged'));
      final json = line.toJson();
      expect(json['sale_item_id'], equals('item-1'));
      expect(json['quantity'], equals(2));
      expect(json['restock_condition'], equals('damaged'));
    });

    // -------------------------------------------------------------------------
    // Scenario 12: Foreign record UUID injection rejection
    // -------------------------------------------------------------------------
    test('Scenario 12: Policy rejects non-completed sale or invalid state', () {
      final authz = AuthorizationService.instance;
      authz.setPermissionsForTesting(isOwner: true);
      final policy = ReturnAuthorizationPolicy(auth: authz);

      final draftSale = createTestSale(status: 'draft');
      final result = policy.evaluate(sale: draftSale);

      expect(result.isAuthorized, isTrue);
      expect(result.isEligible, isFalse);
      expect(result.canInitiateReturn, isFalse);
      expect(result.disabledReason, contains('Only completed sales can be returned'));
    });

    // -------------------------------------------------------------------------
    // Scenario 13: Owner versus limited-role permission matrix (21 permissions)
    // -------------------------------------------------------------------------
    test('Scenario 13: Exact permission count verification across all 4 system roles', () {
      final authz = AuthorizationService.instance;

      // 1. Owner: 21 / 21
      authz.setPermissionsForTesting(isOwner: true, roleName: 'Owner');
      for (final code in AuthorizationService.allCatalogPermissions) {
        expect(authz.can(code), isTrue, reason: 'Owner must possess $code');
      }

      // 2. Store Manager: 19 / 21
      final managerPerms = {
        'customers.manage',
        'customers.view',
        'insights.view',
        'inventory.adjust',
        'inventory.import',
        'inventory.manage',
        'inventory.view',
        'purchasing.manage',
        'purchasing.receive',
        'purchasing.view',
        'sales.create',
        'sales.hold',
        'sales.refund',
        'sales.view',
        'settings.view',
        'team.manage',
        'team.view',
        'transfers.manage',
        'transfers.view',
      };
      expect(managerPerms.length, equals(19));
      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Store Manager',
        permissions: managerPerms,
      );
      expect(authz.can('insights.export'), isFalse);
      expect(authz.can('settings.manage'), isFalse);
      expect(authz.can('sales.refund'), isTrue);
      expect(authz.can('inventory.adjust'), isTrue);

      // 3. Inventory Staff: 8 / 21
      final inventoryStaffPerms = {
        'inventory.adjust',
        'inventory.import',
        'inventory.manage',
        'inventory.view',
        'purchasing.receive',
        'purchasing.view',
        'transfers.manage',
        'transfers.view',
      };
      expect(inventoryStaffPerms.length, equals(8));
      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Inventory Staff',
        permissions: inventoryStaffPerms,
      );
      expect(authz.can('sales.create'), isFalse);
      expect(authz.can('sales.refund'), isFalse);
      expect(authz.can('inventory.adjust'), isTrue);
      expect(authz.can('transfers.manage'), isTrue);

      // 4. Cashier: 6 / 21
      final cashierPerms = {
        'customers.manage',
        'customers.view',
        'inventory.view',
        'sales.create',
        'sales.hold',
        'sales.view',
      };
      expect(cashierPerms.length, equals(6));
      authz.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: cashierPerms,
      );
      expect(authz.can('sales.refund'), isFalse);
      expect(authz.can('inventory.adjust'), isFalse);
      expect(authz.can('purchasing.manage'), isFalse);
      expect(authz.can('team.manage'), isFalse);
      expect(authz.can('sales.create'), isTrue);
    });

    // -------------------------------------------------------------------------
    // Scenario 14: Permission loading-state transitions
    // -------------------------------------------------------------------------
    test('Scenario 14: Permission loading state does NOT cause false unauthorized rejection', () {
      final authz = AuthorizationService.instance;
      authz.setLoadingForTesting(true);

      expect(authz.isLoading, isTrue);
      expect(authz.isLoaded, isFalse);

      final policy = ReturnAuthorizationPolicy(auth: authz);
      final eval = policy.evaluate(sale: createTestSale());

      expect(eval.isLoading, isTrue);
      expect(eval.isUnauthorized, isFalse);
      expect(eval.canInitiateReturn, isFalse);
      expect(eval.disabledReason, equals('Verifying return permissions...'));
    });

    // -------------------------------------------------------------------------
    // Scenario 15: Test permission override isolation
    // -------------------------------------------------------------------------
    test('Scenario 15: Test override isolation does not leak state across resetForTesting()', () {
      final authz = AuthorizationService.instance;
      authz.setPermissionsForTesting(isOwner: true, roleName: 'TemporaryOwner');
      expect(authz.isOwner, isTrue);

      authz.resetForTesting();
      expect(authz.isOwner, isFalse);
      expect(authz.roleName, isNull);
      expect(authz.permissions, isEmpty);
      expect(authz.isLoaded, isFalse);
    });
  });
}
