// ==============================================================================
// ThreadStock 5.0 — AuthorizationService Offline Production-Path Tests
// Scope: Real refreshAuthorization with Authenticated Client & Mock Transport
// Covers:
//   1. Role switch: old location assignments do not accumulate across role changes
//   2. User switch within same business: old grants fail closed before new refresh
//   3. Failed/incomplete assignment load does not preserve prior grants
//   4. Delayed old refresh after clear/logout/tenant change does not restore stale grants
//   5. Established SQL contract alignment: Owner, All-Location role, Selected-Location role, Inactive members
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, AuthState, GoTrueClient, SupabaseClient, User;
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';

const String testBizId = '00000000-0000-0000-0000-000000000001';
const String testBizId2 = '00000000-0000-0000-0000-000000000002';
const String testUserId1 = 'user-00000000-0000-4000-8000-000000000001';
const String testUserId2 = 'user-00000000-0000-4000-8000-000000000002';
const String locA = 'aaaaaaaa-0000-0000-0000-000000000001';
const String locB = 'bbbbbbbb-0000-0000-0000-000000000002';
const String locC = 'cccccccc-0000-0000-0000-000000000003';

class _MockAuthClient extends Fake implements GoTrueClient {
  _MockAuthClient({required this.userId});
  String userId;

  @override
  User? get currentUser => User(
        id: userId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _MockSupabaseClient extends SupabaseClient {
  _MockSupabaseClient({
    required http.Client transport,
    required this.mockAuth,
  }) : super(
          'https://test.supabase.co',
          'test-anon-key',
          httpClient: transport,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );

  final _MockAuthClient mockAuth;

  @override
  GoTrueClient get auth => mockAuth;
}

http.Response _mockJson(dynamic body, int status, http.BaseRequest req) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json'},
    request: req,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AuthorizationService.instance.clear();
    CurrentBusinessService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
  });

  tearDown(() {
    AuthorizationService.instance.clear();
    CurrentBusinessService.instance.resetForTesting();
  });

  group('AuthorizationService: Isolated, Identity-Bound Refresh & Contract Alignment', () {
    // -------------------------------------------------------------------------
    // Test 1: Role switch: old location assignments do not accumulate
    // -------------------------------------------------------------------------
    test('1. Role switch: Role A assigned location A, then Role B assigned only B purges location A', () async {
      String currentRoleId = 'role-a';

      final mockAuth = _MockAuthClient(userId: testUserId1);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([{'id': testBizId, 'owner_user_id': 'different-owner'}], 200, request);
        }
        if (path.contains('memberships')) {
          return _mockJson([{'status': 'active'}], 200, request);
        }
        if (path.contains('team_members')) {
          return _mockJson([
            {
              'id': 'tm-01',
              'role_id': currentRoleId,
              'status': 'active',
              'roles': {
                'id': currentRoleId,
                'name': currentRoleId == 'role-a' ? 'Warehouse Staff' : 'Branch Staff',
                'is_system': false,
                'location_scope': 'selected',
              },
            }
          ], 200, request);
        }
        if (path.contains('role_permissions')) {
          return _mockJson([
            {'permissions': {'code': 'transfers.manage'}},
            {'permissions': {'code': 'transfers.view'}},
          ], 200, request);
        }
        if (path.contains('role_locations')) {
          if (currentRoleId == 'role-a') {
            return _mockJson([{'location_id': locA}], 200, request);
          } else {
            return _mockJson([{'location_id': locB}], 200, request);
          }
        }
        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final authz = AuthorizationService.instance;

      // Phase 1: Refresh with Role A
      await authz.refreshAuthorization(overrideClient: client);

      expect(authz.isOwner, isFalse);
      expect(authz.roleName, 'Warehouse Staff');
      expect(authz.locationScope, 'selected');
      expect(authz.assignedLocationIds, contains(locA));
      expect(authz.assignedLocationIds, isNot(contains(locB)));
      expect(authz.hasLocationAccess(locA), isTrue);
      expect(authz.hasLocationAccess(locB), isFalse);

      // Phase 2: Role changed to Role B (assigned only to locB)
      currentRoleId = 'role-b';
      await authz.refreshAuthorization(overrideClient: client, forceRefresh: true);

      expect(authz.roleName, 'Branch Staff');
      expect(authz.locationScope, 'selected');
      expect(authz.assignedLocationIds, contains(locB));
      expect(authz.assignedLocationIds, isNot(contains(locA)), reason: 'Location A assignment must not accumulate when switched to Role B');
      expect(authz.hasLocationAccess(locB), isTrue);
      expect(authz.hasLocationAccess(locA), isFalse, reason: 'Role B user must not retain location A access');
    });

    // -------------------------------------------------------------------------
    // Test 2: User change within same business: old grants fail closed before new refresh
    // -------------------------------------------------------------------------
    test('2. User change within same business: old grants cannot authorize new user before refresh', () async {
      final mockAuth = _MockAuthClient(userId: testUserId1);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([{'id': testBizId, 'owner_user_id': 'different-owner'}], 200, request);
        }
        if (path.contains('memberships')) {
          return _mockJson([{'status': 'active'}], 200, request);
        }
        if (path.contains('team_members')) {
          final isUser1 = request.url.query.contains(testUserId1);
          return _mockJson([
            {
              'id': isUser1 ? 'tm-01' : 'tm-02',
              'role_id': isUser1 ? 'role-manager' : 'role-cashier',
              'status': 'active',
              'roles': {
                'id': isUser1 ? 'role-manager' : 'role-cashier',
                'name': isUser1 ? 'Manager' : 'Cashier',
                'is_system': false,
                'location_scope': 'selected',
              },
            }
          ], 200, request);
        }
        if (path.contains('role_permissions')) {
          if (request.url.query.contains('role-manager')) {
            return _mockJson([
              {'permissions': {'code': 'transfers.manage'}},
              {'permissions': {'code': 'inventory.adjust'}},
            ], 200, request);
          } else {
            return _mockJson([
              {'permissions': {'code': 'sales.create'}},
            ], 200, request);
          }
        }
        if (path.contains('role_locations')) {
          if (request.url.query.contains('role-manager')) {
            return _mockJson([{'location_id': locA}], 200, request);
          } else {
            return _mockJson([{'location_id': locC}], 200, request);
          }
        }
        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final authz = AuthorizationService.instance;

      // User 1 refreshes and gets Manager permissions
      await authz.refreshAuthorization(overrideClient: client);
      expect(authz.can('transfers.manage'), isTrue);
      expect(authz.hasLocationAccess(locA), isTrue);
      expect(authz.lastRefreshedUserId, testUserId1);

      // Now User 2 logs in on the client BEFORE refreshAuthorization is called
      mockAuth.userId = testUserId2;

      // Crucial security invariant: can() and hasLocationAccess() MUST fail closed for User 2!
      expect(authz.can('transfers.manage'), isFalse, reason: 'Old User 1 permissions must not authorize User 2');
      expect(authz.can('inventory.adjust'), isFalse);
      expect(authz.hasLocationAccess(locA), isFalse, reason: 'Old User 1 location access must not authorize User 2');

      // Now User 2 refreshes authorization
      await authz.refreshAuthorization(overrideClient: client);

      expect(authz.lastRefreshedUserId, testUserId2);
      expect(authz.roleName, 'Cashier');
      expect(authz.can('sales.create'), isTrue);
      expect(authz.can('transfers.manage'), isFalse);
      expect(authz.hasLocationAccess(locC), isTrue);
      expect(authz.hasLocationAccess(locA), isFalse);
    });

    // -------------------------------------------------------------------------
    // Test 3: Failed or incomplete assignment loading does not preserve prior grants
    // -------------------------------------------------------------------------
    test('3. Failed or incomplete assignment loading does not preserve prior grants', () async {
      bool failRoleLocations = false;

      final mockAuth = _MockAuthClient(userId: testUserId1);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([{'id': testBizId, 'owner_user_id': 'different-owner'}], 200, request);
        }
        if (path.contains('memberships')) {
          return _mockJson([{'status': 'active'}], 200, request);
        }
        if (path.contains('team_members')) {
          return _mockJson([
            {
              'id': 'tm-01',
              'role_id': 'role-staff',
              'status': 'active',
              'roles': {
                'id': 'role-staff',
                'name': 'Staff',
                'is_system': false,
                'location_scope': 'selected',
              },
            }
          ], 200, request);
        }
        if (path.contains('role_permissions')) {
          return _mockJson([
            {'permissions': {'code': 'transfers.manage'}},
          ], 200, request);
        }
        if (path.contains('role_locations')) {
          if (failRoleLocations) {
            return http.Response('Internal Server Error', 500, request: request);
          }
          return _mockJson([{'location_id': locA}], 200, request);
        }
        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final authz = AuthorizationService.instance;

      // Phase 1: Successful load
      await authz.refreshAuthorization(overrideClient: client);
      expect(authz.can('transfers.manage'), isTrue);
      expect(authz.hasLocationAccess(locA), isTrue);
      expect(authz.hasLoadError, isFalse);

      // Phase 2: Refresh encounters network/database failure on role_locations
      failRoleLocations = true;
      await authz.refreshAuthorization(overrideClient: client, forceRefresh: true);

      expect(authz.hasLoadError, isTrue);
      expect(authz.can('transfers.manage'), isFalse, reason: 'Failed refresh must purge and fail closed');
      expect(authz.hasLocationAccess(locA), isFalse, reason: 'Failed location query must not preserve prior location grant');
      expect(authz.assignedLocationIds, isEmpty);
      expect(authz.permissions, isEmpty);
      expect(authz.isLoaded, isFalse);
    });

    // -------------------------------------------------------------------------
    // Test 4: Delayed old refresh after clear/logout/tenant change cannot restore stale authorization
    // -------------------------------------------------------------------------
    test('4. Delayed old refresh after clear/logout/tenant change cannot restore stale authorization', () async {
      final completer = Completer<http.Response>();

      final mockAuth = _MockAuthClient(userId: testUserId1);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return completer.future; // delayed response!
        }
        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final authz = AuthorizationService.instance;

      // Start refresh for Tenant 1
      final future = authz.refreshAuthorization(overrideClient: client);
      expect(authz.isLoading, isTrue);

      // User logs out or switches tenant before future completes!
      authz.clear();

      expect(authz.isLoading, isFalse);
      expect(authz.permissions, isEmpty);

      // Now complete the delayed response
      completer.complete(
        http.Response(
          jsonEncode([{'id': testBizId, 'owner_user_id': testUserId1}]),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );

      await future;

      // Stale refresh MUST NOT restore owner privileges after clear()
      expect(authz.isOwner, isFalse, reason: 'Delayed old refresh must be discarded and never restore stale state');
      expect(authz.permissions, isEmpty);
      expect(authz.lastRefreshedUserId, isNull);
      expect(authz.lastRefreshedBusinessId, isNull);
      expect(authz.isLoaded, isFalse);
    });

    // -------------------------------------------------------------------------
    // Test 5: Valid Owner / All / Selected / Inactive cases follow established SQL contract
    // -------------------------------------------------------------------------
    test('5. Valid Owner / All / Selected / Inactive cases follow established SQL contract', () async {
      String scenario = 'owner';

      final mockAuth = _MockAuthClient(userId: testUserId1);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          if (scenario == 'owner') {
            return _mockJson([{'id': testBizId, 'owner_user_id': testUserId1}], 200, request);
          }
          return _mockJson([{'id': testBizId, 'owner_user_id': 'other-owner'}], 200, request);
        }

        if (path.contains('memberships')) {
          if (scenario == 'inactive-member') {
            return _mockJson([{'status': 'inactive'}], 200, request);
          }
          return _mockJson([{'status': 'active'}], 200, request);
        }

        if (path.contains('team_members')) {
          if (scenario == 'inactive-team-member') {
            return _mockJson([
              {
                'id': 'tm-01',
                'role_id': 'role-all',
                'status': 'inactive',
                'roles': {'id': 'role-all', 'name': 'Staff', 'is_system': false, 'location_scope': 'all'}
              }
            ], 200, request);
          }
          if (scenario == 'all-scope') {
            return _mockJson([
              {
                'id': 'tm-01',
                'role_id': 'role-all',
                'status': 'active',
                'roles': {'id': 'role-all', 'name': 'General Manager', 'is_system': false, 'location_scope': 'all'}
              }
            ], 200, request);
          }
          if (scenario == 'null-scope-coalesces-all') {
            // Migration 057 line 86: coalesce(r.location_scope, 'all')
            return _mockJson([
              {
                'id': 'tm-01',
                'role_id': 'role-legacy',
                'status': 'active',
                'roles': {'id': 'role-legacy', 'name': 'Legacy Role', 'is_system': false, 'location_scope': null}
              }
            ], 200, request);
          }
          if (scenario == 'selected-scope') {
            return _mockJson([
              {
                'id': 'tm-01',
                'role_id': 'role-selected',
                'status': 'active',
                'roles': {'id': 'role-selected', 'name': 'Store Clerk', 'is_system': false, 'location_scope': 'selected'}
              }
            ], 200, request);
          }
          return _mockJson([], 200, request);
        }

        if (path.contains('role_permissions')) {
          return _mockJson([
            {'permissions': {'code': 'transfers.manage'}},
          ], 200, request);
        }

        if (path.contains('role_locations')) {
          return _mockJson([{'location_id': locA}], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final authz = AuthorizationService.instance;

      // Subcase 5A: Owner
      scenario = 'owner';
      await authz.refreshAuthorization(overrideClient: client, forceRefresh: true);
      expect(authz.isOwner, isTrue);
      expect(authz.roleName, 'Owner');
      expect(authz.can('transfers.manage'), isTrue);
      expect(authz.can('settings.manage'), isTrue);
      expect(authz.hasLocationAccess(locA), isTrue);
      expect(authz.hasLocationAccess(locB), isTrue);
      expect(authz.hasLocationAccess(locC), isTrue);

      // Subcase 5B: All-location role
      scenario = 'all-scope';
      await authz.refreshAuthorization(overrideClient: client, forceRefresh: true);
      expect(authz.isOwner, isFalse);
      expect(authz.roleName, 'General Manager');
      expect(authz.locationScope, 'all');
      expect(authz.can('transfers.manage'), isTrue);
      expect(authz.hasLocationAccess(locA), isTrue);
      expect(authz.hasLocationAccess(locB), isTrue);
      expect(authz.hasLocationAccess(locC), isTrue);

      // Subcase 5C: Null location_scope coalesces to 'all' per Migration 057 line 86
      scenario = 'null-scope-coalesces-all';
      await authz.refreshAuthorization(overrideClient: client, forceRefresh: true);
      expect(authz.locationScope, 'all');
      expect(authz.hasLocationAccess(locA), isTrue);
      expect(authz.hasLocationAccess(locB), isTrue);

      // Subcase 5D: Selected-location role
      scenario = 'selected-scope';
      await authz.refreshAuthorization(overrideClient: client, forceRefresh: true);
      expect(authz.locationScope, 'selected');
      expect(authz.assignedLocationIds, contains(locA));
      expect(authz.hasLocationAccess(locA), isTrue);
      expect(authz.hasLocationAccess(locB), isFalse);

      // Subcase 5E: Inactive membership
      scenario = 'inactive-member';
      await authz.refreshAuthorization(overrideClient: client, forceRefresh: true);
      expect(authz.can('transfers.manage'), isFalse);
      expect(authz.hasLocationAccess(locA), isFalse);

      // Subcase 5F: Inactive team_member
      scenario = 'inactive-team-member';
      await authz.refreshAuthorization(overrideClient: client, forceRefresh: true);
      expect(authz.can('transfers.manage'), isFalse);
      expect(authz.hasLocationAccess(locA), isFalse);
    });

    // -------------------------------------------------------------------------
    // Test 6: Refresh-ownership race: stale refresh cannot clear newer refresh's
    // tracking fields, change loading state, or disrupt deduplication/success
    // -------------------------------------------------------------------------
    test(
      '6. Refresh-ownership race: stale refresh completion cannot clear newer in-flight tracking, alter loading, or disrupt success',
      () async {
        final completerA = Completer<http.Response>();
        final completerB = Completer<http.Response>();
        http.BaseRequest? reqA;
        http.BaseRequest? reqB;
        int requestCount = 0;

        final mockAuth = _MockAuthClient(userId: testUserId1);
        final transport = MockClient((request) async {
          final path = request.url.path;

          if (path.contains('businesses')) {
            requestCount++;
            if (requestCount == 1) {
              reqA = request;
              return completerA.future; // Hold Refresh A
            } else if (requestCount == 2) {
              reqB = request;
              return completerB.future; // Hold Refresh B
            }
          }
          if (path.contains('memberships')) {
            return _mockJson([{'status': 'active'}], 200, request);
          }
          if (path.contains('team_members')) {
            return _mockJson([
              {
                'id': 'tm-01',
                'role_id': 'role-manager',
                'status': 'active',
                'roles': {
                  'id': 'role-manager',
                  'name': 'Store Manager',
                  'is_system': false,
                  'location_scope': 'selected',
                },
              }
            ], 200, request);
          }
          if (path.contains('role_permissions')) {
            return _mockJson([
              {'permissions': {'code': 'transfers.manage'}},
            ], 200, request);
          }
          if (path.contains('role_locations')) {
            return _mockJson([{'location_id': locA}], 200, request);
          }
          return _mockJson([], 200, request);
        });

        final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
        final authz = AuthorizationService.instance;

        // Step 1: Start Refresh A (held independently by completerA)
        final futureA = authz.refreshAuthorization(overrideClient: client);
        expect(authz.isLoading, isTrue);
        expect(authz.inFlightKey, '$testBizId:$testUserId1');
        final genA = authz.inFlightGeneration;
        expect(genA, isNotNull);

        // Step 2: clear() invalidates A
        authz.clear();
        expect(authz.isLoading, isFalse);
        expect(authz.inFlightKey, isNull);
        expect(authz.inFlightGeneration, isNull);

        // Step 3: Start Refresh B for the same user/business (held independently by completerB)
        final futureB = authz.refreshAuthorization(overrideClient: client);
        expect(authz.isLoading, isTrue);
        expect(authz.inFlightKey, '$testBizId:$testUserId1');
        final genB = authz.inFlightGeneration;
        expect(genB, isNotNull);
        expect(genB, isNot(equals(genA)));

        // Step 4: Another same-identity caller (Caller C) attempts refresh while B is pending
        // Must deduplicate against B and await its completion
        bool callerCDeduplicated = false;
        final futureC = authz.refreshAuthorization(overrideClient: client).then((_) {
          callerCDeduplicated = true;
        });

        // Step 5: Complete A while B remains pending!
        // We complete A with a 500 error to verify that an older failure cannot disrupt newer success.
        completerA.complete(
          http.Response('Internal Server Error', 500, request: reqA, headers: {'content-type': 'application/json'}),
        );
        await futureA; // Future A completes

        // Step 6: Assert B remains tracked and loading, with no grants, and error is not polluted
        expect(authz.isLoading, isTrue, reason: 'B must remain loading even after A completes');
        expect(authz.inFlightKey, '$testBizId:$testUserId1', reason: 'A must not clear B tracking key');
        expect(authz.inFlightGeneration, genB, reason: 'A must not clear B inFlightGeneration');
        expect(authz.hasLoadError, isFalse, reason: 'A failure must not pollute active state while B is pending');
        expect(authz.can('transfers.manage'), isFalse, reason: 'No grants while B is still pending');
        expect(authz.isLoaded, isFalse);
        expect(callerCDeduplicated, isFalse, reason: 'Caller C must still be awaiting B');

        // Step 7: Complete B with valid evidence
        completerB.complete(
          _mockJson([{'id': testBizId, 'owner_user_id': 'other-owner'}], 200, reqB!),
        );

        await futureB;
        await futureC;

        // Step 8: Assert B publishes its own grants, loading ends, error is null, tracking is cleared, Caller C finished
        expect(authz.isLoading, isFalse, reason: 'Loading must end when B completes');
        expect(authz.hasLoadError, isFalse);
        expect(authz.isLoaded, isTrue);
        expect(authz.can('transfers.manage'), isTrue, reason: 'B valid evidence must be published');
        expect(authz.hasLocationAccess(locA), isTrue);
        expect(authz.hasLocationAccess(locB), isFalse);
        expect(authz.roleName, 'Store Manager');
        expect(authz.lastRefreshedUserId, testUserId1);
        expect(authz.lastRefreshedBusinessId, testBizId);
        expect(authz.inFlightKey, isNull, reason: 'In-flight key must be cleared after B completes');
        expect(authz.inFlightGeneration, isNull);
        expect(callerCDeduplicated, isTrue, reason: 'Caller C must have resolved with B');
      },
    );
  });
}
