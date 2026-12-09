import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/settings/data/team_roles_repository.dart';

void main() {
  const testBusinessId = '00000000-0000-4000-8000-000000000001';

  setUp(() {
    TeamRolesRepository.clearLocalOverridesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(testBusinessId);
    TeamRolesRepository.setTestingFixtures(
      roles: TeamRolesRepository.getCanonicalSystemRoles(testBusinessId),
    );
  });

  tearDown(() {
    TeamRolesRepository.clearLocalOverridesForTesting();
    LocationRepository.clearTestingLocations();
    CurrentBusinessService.instance.setCurrentBusinessId(null);
  });

  group(
    'Requirement 1 & 3: Demo Users Removed & Canonical Live Team Directory',
    () {
      test('Demo users are absent from the empty directory', () async {
        final members = await TeamRolesRepository.instance.getTeamMembers(
          businessId: testBusinessId,
        );
        final names = members.map((m) => m.fullName.toLowerCase()).toList();
        final emails = members.map((m) => m.email.toLowerCase()).toList();

        expect(names.contains('marcus brody'), isFalse);
        expect(names.contains('devendra patel'), isFalse);
        expect(names.contains('riya sharma'), isFalse);
        expect(emails.contains('m.brody@threadstock.com'), isFalse);
        expect(emails.contains('d.patel@suratdenim.in'), isFalse);
        expect(emails.contains('r.sharma@threadstock.com'), isFalse);
      });

      test('An empty directory does not invent an owner', () async {
        final members = await TeamRolesRepository.instance.getTeamMembers(
          businessId: testBusinessId,
        );
        expect(members, isEmpty);
      });
    },
  );

  group(
    'Requirement 6 & 8: 21 Backend Catalog Permissions & Owner Locked 21/21',
    () {
      test('Catalog contains exactly 21 canonical permission codes', () {
        expect(AppPermission.catalog.length, equals(21));
        expect(AuthorizationService.allCatalogPermissions.length, equals(21));

        for (final p in AppPermission.catalog) {
          expect(
            AuthorizationService.allCatalogPermissions.contains(p.code),
            isTrue,
          );
        }
      });

      test(
        'Owner system role has 21 / 21 permissions, locked from removal',
        () async {
          final roles = await TeamRolesRepository.instance.getRoles(
            businessId: testBusinessId,
          );
          final ownerRole = roles.firstWhere((r) => r.name == 'Owner');

          expect(ownerRole.isSystem, isTrue);
          expect(ownerRole.permissionCodes.length, equals(21));
          expect(ownerRole.locationScope, equals('all'));
          expect(
            ownerRole.description,
            equals('Full business administration authority'),
          );

          // Attempting to remove permissions from Owner must throw
          expect(
            () async =>
                await TeamRolesRepository.instance.updateRolePermissions(
                  roleId: ownerRole.id,
                  permissionCodes: {'inventory.view'},
                  locationScope: 'all',
                  locationIds: [],
                ),
            throwsA(isA<Exception>()),
          );
        },
      );

      test(
        'Canonical role fixtures carry expected counts: Owner 21, Store Manager 19, Inventory Staff 8, Cashier 6',
        () async {
          final roles = await TeamRolesRepository.instance.getRoles(
            businessId: testBusinessId,
          );
          final sm = roles.firstWhere((r) => r.name == 'Store Manager');
          final inv = roles.firstWhere((r) => r.name == 'Inventory Staff');
          final cashier = roles.firstWhere((r) => r.name == 'Cashier');

          expect(sm.permissionCodes.length, equals(19));
          expect(inv.permissionCodes.length, equals(8));
          expect(cashier.permissionCodes.length, equals(6));
        },
      );
    },
  );

  group('Requirement 9 & 11: Owner Protection & System Role Protection', () {
    test('System roles cannot be deleted', () async {
      final roles = await TeamRolesRepository.instance.getRoles(
        businessId: testBusinessId,
      );
      final ownerRole = roles.firstWhere((r) => r.name == 'Owner');
      final cashierRole = roles.firstWhere((r) => r.name == 'Cashier');

      expect(
        () async =>
            await TeamRolesRepository.instance.deleteCustomRole(ownerRole.id),
        throwsA(isA<Exception>()),
      );
      expect(
        () async =>
            await TeamRolesRepository.instance.deleteCustomRole(cashierRole.id),
        throwsA(isA<Exception>()),
      );
    });
  });

  group(
    'Requirement 10 & 12: Custom Role Creation & Normalized Duplication Prevention',
    () {
      test(
        'Creating a custom role persists and is immediately visible in role list',
        () async {
          final newRole = await TeamRolesRepository.instance.createCustomRole(
            businessId: testBusinessId,
            name: 'Warehouse Specialist',
            description: 'Handles high-volume logistics and receiving',
            permissionCodes: {
              'inventory.view',
              'inventory.manage',
              'purchasing.receive',
            },
            locationScope: 'selected',
            locationIds: ['loc_winst_1'],
          );

          expect(newRole.name, equals('Warehouse Specialist'));
          expect(newRole.isSystem, isFalse);
          expect(newRole.locationScope, equals('selected'));
          expect(
            newRole.permissionCodes,
            containsAll([
              'inventory.view',
              'inventory.manage',
              'purchasing.receive',
            ]),
          );

          final rolesAfter = await TeamRolesRepository.instance.getRoles(
            businessId: testBusinessId,
          );
          expect(
            rolesAfter.any((r) => r.name == 'Warehouse Specialist'),
            isTrue,
          );
        },
      );

      test(
        'Duplicate normalized role names within business are prevented',
        () async {
          await TeamRolesRepository.instance.createCustomRole(
            businessId: testBusinessId,
            name: 'Warehouse Manager',
            description: 'First warehouse manager',
            permissionCodes: {'inventory.view'},
            locationScope: 'all',
            locationIds: [],
          );

          // Attempt normalized duplicates (lowercase, extra spaces)
          expect(
            () async => await TeamRolesRepository.instance.createCustomRole(
              businessId: testBusinessId,
              name: 'warehouse manager',
              description: 'Duplicate lowercase',
              permissionCodes: {'inventory.view'},
              locationScope: 'all',
              locationIds: [],
            ),
            throwsA(isA<Exception>()),
          );

          expect(
            () async => await TeamRolesRepository.instance.createCustomRole(
              businessId: testBusinessId,
              name: '  Warehouse Manager  ',
              description: 'Duplicate with whitespace',
              permissionCodes: {'inventory.view'},
              locationScope: 'all',
              locationIds: [],
            ),
            throwsA(isA<Exception>()),
          );
        },
      );

      test(
        'Custom role can be deleted if no active members assigned',
        () async {
          final tempRole = await TeamRolesRepository.instance.createCustomRole(
            businessId: testBusinessId,
            name: 'Temporary Associate',
            description: 'Seasonal staff',
            permissionCodes: {'sales.create'},
            locationScope: 'all',
            locationIds: [],
          );

          await TeamRolesRepository.instance.deleteCustomRole(tempRole.id);

          final rolesAfter = await TeamRolesRepository.instance.getRoles(
            businessId: testBusinessId,
          );
          expect(rolesAfter.any((r) => r.id == tempRole.id), isFalse);
        },
      );
    },
  );

  group(
    'Requirement 16 & 17: Locations Real Data, Timezone & Manager Assignment',
    () {
      test(
        'Location displays real active store and does not infer missing timezone',
        () async {
          LocationRepository.setLocationsForTesting(testBusinessId, [
            const StockLocation(
              id: 'loc_winst_1',
              businessId: testBusinessId,
              name: 'Winst sai kalyan',
              locationType: 'retail_store',
              status: 'active',
              city: 'Bangalore',
              countryCode: 'IN',
              streetAddress: 'Sai Kalyan Arcade',
              timezone: null, // missing timezone
            ),
          ]);

          final locs = await LocationRepository().getLocations(
            businessId: testBusinessId,
          );
          expect(locs.length, equals(1));

          final loc = locs.first;
          expect(loc.name, equals('Winst sai kalyan'));
          expect(loc.locationType, equals('retail_store'));
          expect(loc.status, equals('active'));
          expect(loc.city, equals('Bangalore'));

          // If timezone is missing, it should be displayed as 'Not configured', never inferred from device
          final tzDisplay =
              (loc.timezone != null && loc.timezone!.trim().isNotEmpty)
              ? loc.timezone!.trim()
              : 'Not configured';
          expect(tzDisplay, equals('Not configured'));
        },
      );
    },
  );

  group('Requirement 18 & 19: Real Audit Log & Empty State', () {
    test(
      'Audit events returns empty list with honest empty state when no changes recorded',
      () async {
        final events = await TeamRolesRepository.instance.getAuditEvents(
          businessId: testBusinessId,
        );
        expect(events, isEmpty);
      },
    );

    test('Audit log records real role modification events', () async {
      TeamRolesRepository.addLocalAuditEventForTesting(
        AuthAuditEvent(
          id: 'audit_1',
          eventType: 'role.permission_added',
          actorName: 'Azhar Ahmed',
          actorEmail: 'azharmails@gmail.com',
          roleName: 'Store Manager',
          afterState: {'permission': 'sales.refund'},
          createdAt: DateTime(2026, 10, 8, 22, 14),
        ),
      );

      final events = await TeamRolesRepository.instance.getAuditEvents(
        businessId: testBusinessId,
      );
      expect(events.length, equals(1));
      expect(events.first.actorName, equals('Azhar Ahmed'));
      expect(events.first.eventType, equals('role.permission_added'));
      expect(events.first.roleName, equals('Store Manager'));
    });
  });
}
