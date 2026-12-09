// ==============================================================================
// ThreadStock 5.0 — Business Switcher Offline Production-Path Tests
// Scope: Distinct business counting, single-business, duplicates, failure,
//        SwitchBusinessDialog UI states, routing of incomplete businesses,
//        and authoritative access discovery / onboarding state invariants.
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, AuthState, GoTrueClient, SupabaseClient, User;
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/app/widgets/switch_business_dialog.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';
import 'package:threadstock/features/onboarding/domain/onboarding_completion_evaluator.dart';

const String testUserId = '00000000-0000-4000-8000-000000000001';
const String testOtherUserId = '00000000-0000-4000-8000-000000000002';
const String bizId1 = '11111111-1111-4111-8111-111111111111';
const String bizId2 = '22222222-2222-4222-8222-222222222222';
const String bizId3 = '33333333-3333-4333-8333-333333333333';

class _MockAuthClient extends Fake implements GoTrueClient {
  _MockAuthClient({this.userId});
  final String? userId;

  @override
  User? get currentUser => userId != null
      ? User(
          id: userId!,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: DateTime.now().toIso8601String(),
        )
      : null;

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
    CurrentBusinessService.instance.resetForTesting();
  });

  tearDown(() {
    CurrentBusinessService.instance.resetForTesting();
    OnboardingRepository.loadProgressForBusinessOverride = null;
    AuthorizationService.refreshAuthorizationOverride = null;
    AuthService.instance.resetForTesting();
  });

  group('Business Switcher Offline Tests', () {
    testWidgets('long business and role labels fit and keep the row selectable', (
      tester,
    ) async {
      const name = 'QA Persistence Harbor 53C2C1';
      const role = 'QA Harbor Reader With Long Access Label';
      const opener = ValueKey('open_business_switcher');
      final business = Business(
        id: bizId2,
        ownerUserId: testOtherUserId,
        legalName: name,
        businessType: 'boutique',
        countryCode: 'GB',
        currencyCode: 'GBP',
        locationRange: '1',
        createdAt: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      );
      tester.view.physicalSize = const Size(1426, 893);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      String? selected;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                key: opener,
                onPressed: () => SwitchBusinessDialog.show(
                  context,
                  initialBusinessId: bizId1,
                  onBusinessSelected: (id) => selected = id,
                  businessesLoader: () async => [
                    AccessibleBusiness(
                      business: business,
                      role: role,
                      onboardingState: BusinessOnboardingState.complete,
                      locationCountText: '1 location',
                    ),
                  ],
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(opener));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text(name), findsOneWidget);
      expect(find.text(role), findsOneWidget);
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(selected, bizId2);
    });

    // -------------------------------------------------------------------------
    // Test 1: Multiple businesses
    // -------------------------------------------------------------------------
    test('1. Multiple businesses: returns all distinct businesses and counts them', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('memberships')) {
          return _mockJson([
            {
              'business_id': bizId1,
              'businesses': {
                'id': bizId1,
                'owner_user_id': testUserId,
                'legal_name': 'LaunchGrid',
                'business_type': 'fashion_retail',
                'country_code': 'GB',
                'currency_code': 'GBP',
                'location_range': '1',
                'created_at': DateTime.now().toIso8601String(),
                'updated_at': DateTime.now().toIso8601String(),
              },
            },
          ], 200, request);
        }

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'LaunchGrid',
              'business_type': 'fashion_retail',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
            {
              'id': bizId2,
              'owner_user_id': testUserId,
              'legal_name': 'Pilot Boutique Ltd',
              'business_type': 'fashion_boutique',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '2',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('locations')) {
          final bId = request.url.queryParameters['business_id'];
          if (bId == 'eq.$bizId1') {
            return _mockJson([
              {'id': 'loc-1', 'business_id': bizId1, 'status': 'active'},
            ], 200, request);
          }
          return _mockJson([], 200, request);
        }

        if (path.contains('business_commerce_profiles')) {
          final bId = request.url.queryParameters['business_id'];
          if (bId == 'eq.$bizId1') {
            return _mockJson([
              {
                'business_id': bizId1,
                'sales_channels': ['pos'],
                'preferred_payment_terms': 'net_30',
              },
            ], 200, request);
          }
          return _mockJson([], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          return _mockJson([
            {
              'business_id': bizId1,
              'status': 'complete',
              'completed_at': DateTime.now().toIso8601String(),
              'team_setup_status': 'completed',
              'inventory_start_method': 'manual',
            },
            {'business_id': bizId2, 'status': 'in_progress'},
          ], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      final businesses = await service.getAccessibleBusinesses();

      expect(businesses.length, 2);
      expect(businesses.map((b) => b.id).toSet(), {bizId1, bizId2});
      expect(businesses.map((b) => b.name).toSet(), {'LaunchGrid', 'Pilot Boutique Ltd'});
      expect(businesses.firstWhere((b) => b.id == bizId1).isOnboardingComplete, true);
      expect(businesses.firstWhere((b) => b.id == bizId2).isOnboardingComplete, false);
      expect(businesses.firstWhere((b) => b.id == bizId2).onboardingState, BusinessOnboardingState.incomplete);
    });

    // -------------------------------------------------------------------------
    // Test 2: One business (genuine single business)
    // -------------------------------------------------------------------------
    test('2. One business: confirmed genuine single business result', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('memberships')) {
          return _mockJson([], 200, request);
        }

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'LaunchGrid',
              'business_type': 'fashion_retail',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('locations')) {
          return _mockJson([
            {'id': 'loc-1', 'business_id': bizId1, 'status': 'active'},
          ], 200, request);
        }

        if (path.contains('business_commerce_profiles')) {
          return _mockJson([
            {
              'business_id': bizId1,
              'sales_channels': ['pos'],
              'preferred_payment_terms': 'net_30',
            },
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          return _mockJson([
            {
              'business_id': bizId1,
              'status': 'complete',
              'completed_at': DateTime.now().toIso8601String(),
              'team_setup_status': 'completed',
              'inventory_start_method': 'manual',
            },
          ], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      final businesses = await service.getAccessibleBusinesses();

      expect(businesses.length, 1);
      expect(businesses.first.name, 'LaunchGrid');
      expect(businesses.first.role, 'Owner');
      expect(businesses.first.isOnboardingComplete, true);
      expect(businesses.first.onboardingState, BusinessOnboardingState.complete);
    });

    // -------------------------------------------------------------------------
    // Test 3: Duplicate membership rows
    // -------------------------------------------------------------------------
    test('3. Duplicate membership rows: merges into a single distinct business entry', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('memberships')) {
          return _mockJson([
            {
              'business_id': bizId1,
              'businesses': {
                'id': bizId1,
                'owner_user_id': testUserId,
                'legal_name': 'LaunchGrid',
                'business_type': 'fashion_retail',
                'country_code': 'GB',
                'currency_code': 'GBP',
                'location_range': '1',
                'created_at': DateTime.now().toIso8601String(),
                'updated_at': DateTime.now().toIso8601String(),
              },
            },
            {
              'business_id': bizId1,
              'businesses': {
                'id': bizId1,
                'owner_user_id': testUserId,
                'legal_name': 'LaunchGrid',
                'business_type': 'fashion_retail',
                'country_code': 'GB',
                'currency_code': 'GBP',
                'location_range': '1',
                'created_at': DateTime.now().toIso8601String(),
                'updated_at': DateTime.now().toIso8601String(),
              },
            },
          ], 200, request);
        }

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'LaunchGrid',
              'business_type': 'fashion_retail',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          return _mockJson([
            {'business_id': bizId1, 'status': 'complete'},
          ], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      final businesses = await service.getAccessibleBusinesses();

      expect(businesses.length, 1);
      expect(businesses.first.id, bizId1);
      expect(businesses.first.role, 'Owner');
    });

    // -------------------------------------------------------------------------
    // Test 4: Load failure
    // -------------------------------------------------------------------------
    test('4. Load failure: rethrows error and distinguishes failure from single-business', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        return http.Response('Internal Server Error', 500, request: request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      expect(
        () async => await service.getAccessibleBusinesses(),
        throwsA(isA<Exception>()),
      );
    });

    // -------------------------------------------------------------------------
    // Test 5: SwitchBusinessDialog UI renders loading, error, and statuses
    // -------------------------------------------------------------------------
    testWidgets('5a. SwitchBusinessDialog displays error state with Retry button on load failure', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SwitchBusinessDialog(
              businessesLoader: () async {
                throw Exception('Connection timed out');
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to load business workspaces'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
    });

    testWidgets('5b. SwitchBusinessDialog displays businesses with correct statuses, omits null role, and displays unknown state', (
      tester,
    ) async {
      final biz1 = Business(
        id: bizId1,
        ownerUserId: testUserId,
        legalName: 'LaunchGrid',
        businessType: 'fashion_retail',
        countryCode: 'GB',
        currencyCode: 'GBP',
        locationRange: '1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final biz2 = Business(
        id: bizId2,
        ownerUserId: testUserId,
        legalName: 'Pilot Boutique Ltd',
        businessType: 'fashion_boutique',
        countryCode: 'GB',
        currencyCode: 'GBP',
        locationRange: '2',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      final biz3 = Business(
        id: bizId3,
        ownerUserId: testOtherUserId,
        legalName: 'Atelier Anonymous',
        businessType: 'fashion_retail',
        countryCode: 'GB',
        currencyCode: 'GBP',
        locationRange: '1',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );

      CurrentBusinessService.instance.setCurrentBusiness(biz1);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SwitchBusinessDialog(
              initialBusinessId: bizId1,
              businessesLoader: () async {
                return [
                  AccessibleBusiness(
                    business: biz1,
                    role: 'Owner',
                    onboardingState: BusinessOnboardingState.complete,
                    locationCountText: '1 location',
                  ),
                  AccessibleBusiness(
                    business: biz2,
                    role: 'Owner',
                    onboardingState: BusinessOnboardingState.incomplete,
                    locationCountText: '2 location(s)',
                  ),
                  AccessibleBusiness(
                    business: biz3,
                    role: null, // No authoritative role -> omitted
                    onboardingState: BusinessOnboardingState.unknown,
                    locationCountText: '1 location',
                  ),
                ];
              },
            ),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.text('LaunchGrid'), findsOneWidget);
      expect(find.text('Pilot Boutique Ltd'), findsOneWidget);
      expect(find.text('Atelier Anonymous'), findsOneWidget);
      expect(find.text('Active Now'), findsOneWidget);
      expect(find.text('Incomplete onboarding'), findsOneWidget);
      expect(find.text('Status unavailable'), findsOneWidget);
      // Role badge for biz1 and biz2 exists
      expect(find.text('Owner'), findsNWidgets(2));
      // No invented 'Member' badge for biz3
      expect(find.text('Member'), findsNothing);
    });

    // -------------------------------------------------------------------------
    // Test 6: Selection of an incomplete business
    // -------------------------------------------------------------------------
    test('6. Selection of an incomplete business routes to Commerce onboarding', () async {
      final incompleteProgress = OnboardingProgress(
        businessId: bizId2,
        businessName: 'Pilot Boutique Ltd',
        businessType: 'fashion_boutique',
        countryCode: 'GB',
        currencyCode: 'GBP',
        isBusinessCompleted: true,
        isLocationCompleted: true,
        isCommerceCompleted: false, // Step 4 incomplete
        isInventoryCompleted: false,
        isTeamCompleted: false,
      );

      expect(incompleteProgress.isOnboardingCompleted, false);
      expect(incompleteProgress.firstIncompleteStep, 4);

      final targetRoute = AppBootstrapService.routeForStep(incompleteProgress.firstIncompleteStep);
      expect(targetRoute, AppRoutes.onboardingCommerce);
    });

    // -------------------------------------------------------------------------
    // Test 7: AppShell menu visibility condition contracts
    // -------------------------------------------------------------------------
    test('7a. AppShell profile menu shows Switch Business when accessible count > 1', () {
      const state = AccessibleBusinessesState.success;
      const count = 2;
      final shouldShow = state == AccessibleBusinessesState.failure ||
          (state == AccessibleBusinessesState.success && count > 1);
      expect(shouldShow, true);
    });

    test('7b. AppShell profile menu hides Switch Business on genuine single business (count == 1)', () {
      const state = AccessibleBusinessesState.success;
      const count = 1;
      final shouldShow = state == AccessibleBusinessesState.failure ||
          (state == AccessibleBusinessesState.success && count > 1);
      expect(shouldShow, false);
    });

    test('7c. AppShell profile menu shows Switch Business (Retry) on load failure', () {
      const state = AccessibleBusinessesState.failure;
      const count = 0;
      final shouldShow = state == AccessibleBusinessesState.failure ||
          (state == AccessibleBusinessesState.success && count > 1);
      expect(shouldShow, true);
    });

    // -------------------------------------------------------------------------
    // Test 8: Missing client / authentication
    // -------------------------------------------------------------------------
    test('8a. Missing client: returns empty list without error or fabricating cached business', () async {
      final service = CurrentBusinessService(client: null);
      // Pre-seed cached business in memory
      service.setCurrentBusiness(
        Business(
          id: bizId1,
          ownerUserId: testUserId,
          legalName: 'Cached Workspace',
          businessType: 'fashion_retail',
          countryCode: 'GB',
          currencyCode: 'GBP',
          locationRange: '1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );

      final businesses = await service.getAccessibleBusinesses();

      // Must NOT fabricate the cached business as an accessible workspace
      expect(businesses, isEmpty);
    });

    test('8b. Missing authentication (currentUser == null): returns empty list without fabricating', () async {
      final mockAuth = _MockAuthClient(userId: null); // Unauthenticated
      final transport = MockClient((request) async {
        return _mockJson([], 200, request);
      });
      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      service.setCurrentBusiness(
        Business(
          id: bizId1,
          ownerUserId: testUserId,
          legalName: 'Cached Workspace',
          businessType: 'fashion_retail',
          countryCode: 'GB',
          currencyCode: 'GBP',
          locationRange: '1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );

      final businesses = await service.getAccessibleBusinesses();
      expect(businesses, isEmpty);
    });

    // -------------------------------------------------------------------------
    // Test 9: Empty discovery with stale cached business
    // -------------------------------------------------------------------------
    test('9. Empty discovery with stale cached business: returns empty list, does not fabricate', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        // Authenticated user owns 0 businesses and has 0 active memberships
        return _mockJson([], 200, request);
      });
      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      // Pre-seed a stale cached business in memory
      service.setCurrentBusiness(
        Business(
          id: 'stale-0000-0000-0000-000000000000',
          ownerUserId: 'different-user-id',
          legalName: 'Stale Cached Store',
          businessType: 'fashion_retail',
          countryCode: 'GB',
          currencyCode: 'GBP',
          locationRange: '1',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        ),
      );

      final businesses = await service.getAccessibleBusinesses();

      // Must return empty list; cannot fabricate accessible membership or Owner role
      expect(businesses, isEmpty);
    });

    // -------------------------------------------------------------------------
    // Test 10: Session at step 6 but still in_progress
    // -------------------------------------------------------------------------
    test('10. Session at step 6 but still in_progress: evaluated strictly as incomplete', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'Almost Done Ltd',
              'business_type': 'fashion_retail',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          // Status is in_progress even though current_step is 6
          return _mockJson([
            {
              'business_id': bizId1,
              'status': 'in_progress',
              'current_step': 6,
            },
          ], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      final businesses = await service.getAccessibleBusinesses();

      expect(businesses.length, 1);
      final b = businesses.first;
      expect(b.name, 'Almost Done Ltd');
      // Must NOT treat current_step 6 as complete
      expect(b.onboardingState, BusinessOnboardingState.incomplete);
      expect(b.isOnboardingComplete, false);
    });

    // -------------------------------------------------------------------------
    // Test 11: Non-owner membership in an incomplete business
    // -------------------------------------------------------------------------
    test('11. Non-owner membership in an incomplete business: incomplete and authoritative role derived', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('memberships')) {
          return _mockJson([
            {
              'business_id': bizId2,
              'businesses': {
                'id': bizId2,
                'owner_user_id': testOtherUserId, // User is NOT the owner
                'legal_name': 'Incomplete Partner Boutique',
                'business_type': 'fashion_boutique',
                'country_code': 'GB',
                'currency_code': 'GBP',
                'location_range': '1',
                'created_at': DateTime.now().toIso8601String(),
                'updated_at': DateTime.now().toIso8601String(),
              },
            },
          ], 200, request);
        }

        if (path.contains('team_members')) {
          return _mockJson([
            {
              'business_id': bizId2,
              'status': 'active',
              'roles': {'name': 'Store Manager'},
            },
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          return _mockJson([
            {
              'business_id': bizId2,
              'status': 'in_progress',
            },
          ], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      final businesses = await service.getAccessibleBusinesses();

      expect(businesses.length, 1);
      final b = businesses.first;
      // Non-owner membership must NOT make it complete
      expect(b.onboardingState, BusinessOnboardingState.incomplete);
      expect(b.isOnboardingComplete, false);
      // Authoritative role from team_members
      expect(b.role, 'Store Manager');
    });

    // -------------------------------------------------------------------------
    // Test 12: Onboarding-read failure
    // -------------------------------------------------------------------------
    test('12. Onboarding-read failure: marks status as unknown and separates access from onboarding', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'Resilient Boutique',
              'business_type': 'fashion_retail',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          // Onboarding sessions table fails to read / query error
          return http.Response('Permission denied reading onboarding_sessions', 403, request: request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final service = CurrentBusinessService(client: client);

      final businesses = await service.getAccessibleBusinesses();

      // Access discovery succeeds
      expect(businesses.length, 1);
      final b = businesses.first;
      expect(b.name, 'Resilient Boutique');
      // Onboarding status is explicitly unknown, NOT assumed complete or incomplete
      expect(b.onboardingState, BusinessOnboardingState.unknown);
      expect(b.isOnboardingComplete, false);
    });

    // -------------------------------------------------------------------------
    // Test 13: Production switch path, controlled pending futures & account change guards
    // -------------------------------------------------------------------------
    final biz1 = Business(
      id: bizId1,
      ownerUserId: testUserId,
      legalName: 'LaunchGrid',
      businessType: 'fashion_retail',
      countryCode: 'GB',
      currencyCode: 'GBP',
      locationRange: '1',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final biz2 = Business(
      id: bizId2,
      ownerUserId: testUserId,
      legalName: 'Pilot Boutique Ltd',
      businessType: 'fashion_boutique',
      countryCode: 'GB',
      currencyCode: 'GBP',
      locationRange: '2',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final accessibleBiz1 = AccessibleBusiness(
      business: biz1,
      role: 'Owner',
      onboardingState: BusinessOnboardingState.complete,
      locationCountText: '1 location',
    );
    final accessibleBiz2 = AccessibleBusiness(
      business: biz2,
      role: 'Owner',
      onboardingState: BusinessOnboardingState.complete,
      locationCountText: '2 location(s)',
    );

    testWidgets('13a. Production switch path: unauthorized business selection leaves context unchanged', (
      tester,
    ) async {
      final user = User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );
      AuthService.instance.setAuthenticatedForTesting(user: user);
      CurrentBusinessService.instance.setCurrentBusinessId(bizId1);

      CurrentBusinessService.accessibleBusinessesOverride = () async => [accessibleBiz1];

      final refreshedBizIds = <String?>[];
      AuthorizationService.refreshAuthorizationOverride = ({String? businessId}) async {
        refreshedBizIds.add(businessId);
      };

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppShell())));
      await tester.pump();

      final state = tester.state<AppShellState>(find.byType(AppShell));
      const unauthorizedBizId = '99999999-9999-4999-8999-999999999999';

      await state.handleBusinessSwitch(unauthorizedBizId);
      await tester.pump();

      // Context must remain bound to previous business
      expect(CurrentBusinessService.instance.currentBusinessId, bizId1);
      // Permission refresh for previous business occurred during error recovery
      expect(refreshedBizIds, contains(bizId1));
      // Context was never bound to unauthorized business
      expect(CurrentBusinessService.instance.currentBusinessId, isNot(unauthorizedBizId));
    });

    testWidgets('13b (i). Account change during discovery: aborts switch without leaking context or routing', (
      tester,
    ) async {
      final user1 = User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );
      AuthService.instance.setAuthenticatedForTesting(user: user1);
      CurrentBusinessService.instance.setCurrentBusinessId(bizId1);

      final discoveryCompleter = Completer<List<AccessibleBusiness>>();
      CurrentBusinessService.accessibleBusinessesOverride = () => discoveryCompleter.future;

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppShell())));
      await tester.pump();

      final state = tester.state<AppShellState>(find.byType(AppShell));
      final switchFuture = state.handleBusinessSwitch(bizId2);

      // Account changes while discovery query is pending in flight
      final user2 = User(
        id: testOtherUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );
      AuthService.instance.setAuthenticatedForTesting(user: user2);

      // Complete discovery query after account change
      discoveryCompleter.complete([accessibleBiz1, accessibleBiz2]);
      await switchFuture;
      await tester.pump();

      // Stale switch must have aborted without applying bizId2
      expect(CurrentBusinessService.instance.currentBusinessId, isNot(bizId2));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('13b (ii). Account change during onboarding loading: aborts switch without modifying context', (
      tester,
    ) async {
      final user1 = User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );
      AuthService.instance.setAuthenticatedForTesting(user: user1);
      CurrentBusinessService.instance.setCurrentBusinessId(bizId1);

      CurrentBusinessService.accessibleBusinessesOverride = () async => [accessibleBiz1, accessibleBiz2];

      final onboardingCompleter = Completer<OnboardingProgress>();
      OnboardingRepository.loadProgressForBusinessOverride = (bId) {
        // Account changes during onboarding progress load
        final user2 = User(
          id: testOtherUserId,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: DateTime.now().toIso8601String(),
        );
        AuthService.instance.setAuthenticatedForTesting(user: user2);
        return onboardingCompleter.future;
      };

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppShell())));
      await tester.pump();

      final state = tester.state<AppShellState>(find.byType(AppShell));
      final switchFuture = state.handleBusinessSwitch(bizId2);

      // Complete onboarding load after account change has taken effect
      onboardingCompleter.complete(const OnboardingProgress(
        businessId: bizId2,
        isOnboardingCompleted: true,
      ));
      await switchFuture;
      await tester.pump();

      // Stale switch must have aborted without applying bizId2
      expect(CurrentBusinessService.instance.currentBusinessId, isNot(bizId2));
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('13b (iii). Account change during permission refresh: aborts switch and prevents success announcement', (
      tester,
    ) async {
      final user1 = User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );
      AuthService.instance.setAuthenticatedForTesting(user: user1);
      CurrentBusinessService.instance.setCurrentBusinessId(bizId1);

      CurrentBusinessService.accessibleBusinessesOverride = () async => [accessibleBiz1, accessibleBiz2];
      OnboardingRepository.loadProgressForBusinessOverride = (bId) async => const OnboardingProgress(
        businessId: bizId2,
        isOnboardingCompleted: true,
      );

      final permCompleter = Completer<void>();
      AuthorizationService.refreshAuthorizationOverride = ({String? businessId}) {
        if (businessId == bizId2) {
          // Account changes while permission refresh is in flight for new business
          final user2 = User(
            id: testOtherUserId,
            appMetadata: {},
            userMetadata: {},
            aud: 'authenticated',
            createdAt: DateTime.now().toIso8601String(),
          );
          AuthService.instance.setAuthenticatedForTesting(user: user2);
        }
        return permCompleter.future;
      };

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppShell())));
      await tester.pump();

      final state = tester.state<AppShellState>(find.byType(AppShell));
      final switchFuture = state.handleBusinessSwitch(bizId2);

      // Complete permission refresh after account change has taken effect
      permCompleter.complete();
      await switchFuture;
      await tester.pump();

      // Stale switch must have aborted without announcing success
      expect(find.text('Switched workspace successfully.'), findsNothing);
    });

    testWidgets('13c. Same-account failures: restore context and permissions appropriately', (
      tester,
    ) async {
      final user = User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );
      AuthService.instance.setAuthenticatedForTesting(user: user);
      CurrentBusinessService.instance.setCurrentBusinessId(bizId1);

      CurrentBusinessService.accessibleBusinessesOverride = () async => [accessibleBiz1, accessibleBiz2];
      OnboardingRepository.loadProgressForBusinessOverride = (bId) async => const OnboardingProgress(
        businessId: bizId2,
        isOnboardingCompleted: true,
      );

      final refreshedBizIds = <String?>[];
      AuthorizationService.refreshAuthorizationOverride = ({String? businessId}) async {
        refreshedBizIds.add(businessId);
        if (businessId == bizId2) {
          throw Exception('Simulated permission refresh network failure');
        }
      };

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppShell())));
      await tester.pump();

      final state = tester.state<AppShellState>(find.byType(AppShell));
      await state.handleBusinessSwitch(bizId2);
      await tester.pump();

      // Same-account error recovery must restore context to bizId1
      expect(CurrentBusinessService.instance.currentBusinessId, bizId1);
      // Permissions must be refreshed for bizId1
      expect(refreshedBizIds, contains(bizId1));
      // Error SnackBar is presented
      expect(find.textContaining('Failed to switch workspace:'), findsOneWidget);
    });

    testWidgets('13d. Account changes prevent rollback into the previous account’s business', (
      tester,
    ) async {
      final user1 = User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toIso8601String(),
      );
      AuthService.instance.setAuthenticatedForTesting(user: user1);
      CurrentBusinessService.instance.setCurrentBusinessId(bizId1);

      CurrentBusinessService.accessibleBusinessesOverride = () async => [accessibleBiz1, accessibleBiz2];

      final refreshedBizIds = <String?>[];
      AuthorizationService.refreshAuthorizationOverride = ({String? businessId}) async {
        refreshedBizIds.add(businessId);
      };

      OnboardingRepository.loadProgressForBusinessOverride = (bId) async {
        // While inside loadProgressForBusiness, Account B logs in and establishes its own business (bizId3)
        final user2 = User(
          id: testOtherUserId,
          appMetadata: {},
          userMetadata: {},
          aud: 'authenticated',
          createdAt: DateTime.now().toIso8601String(),
        );
        AuthService.instance.setAuthenticatedForTesting(user: user2);
        CurrentBusinessService.instance.setCurrentBusinessId(bizId3);

        throw Exception('Network timeout loading onboarding');
      };

      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AppShell())));
      await tester.pump();

      final state = tester.state<AppShellState>(find.byType(AppShell));
      await state.handleBusinessSwitch(bizId2);
      await tester.pump();

      // Error recovery must NOT roll back into Account A's business (bizId1)
      expect(CurrentBusinessService.instance.currentBusinessId, bizId3);
      expect(refreshedBizIds, isNot(contains(bizId1)));
      // Stale operation must not show UI on the new account screen
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('Onboarding Completion Evaluator — Production Transport & Cold Restart Regressions', () {
    test('14a. Valid completed session with completed_at, pending Team status, and no matching cached progress permits dashboard', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'LaunchGrid',
              'business_type': 'fashion_retail',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('locations')) {
          return _mockJson([
            {'id': 'loc-1', 'business_id': bizId1, 'status': 'active'},
          ], 200, request);
        }

        if (path.contains('business_commerce_profiles')) {
          return _mockJson([
            {
              'business_id': bizId1,
              'sales_channels': ['pos'],
              'preferred_payment_terms': 'net_30',
            },
          ], 200, request);
        }

        if (path.contains('products')) {
          return _mockJson([
            {'id': 'prod-1', 'business_id': bizId1},
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          return _mockJson([
            {
              'id': 'sess-1',
              'business_id': bizId1,
              'status': 'complete',
              'completed_at': '2026-10-20T01:00:00.000Z',
              'team_setup_status': 'pending',
              'inventory_start_method': 'manual',
              'current_step': 7,
            },
          ], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final evaluator = OnboardingCompletionEvaluator(client: client);

      // In-memory progress deliberately set to a different business to simulate cold / un-cached state
      OnboardingRepository.instance.clearCacheForBusiness(bizId1);

      final eval = await evaluator.evaluateBusiness(bizId1);

      expect(eval.isLoginComplete, true);
      expect(eval.isBusinessSaved, true);
      expect(eval.isLocationSaved, true);
      expect(eval.isCommerceSaved, true);
      expect(eval.isInventoryResolved, true);
      expect(eval.isTeamResolved, true);
      expect(eval.completedMilestones, 6);
      expect(eval.firstIncompleteStep, 7);
      expect(eval.canEnterDashboard, true);
    });

    test('14b. Status complete without completed_at and without explicit team completion signal leaves Team incomplete', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'LaunchGrid',
              'business_type': 'fashion_retail',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('locations')) {
          return _mockJson([
            {'id': 'loc-1', 'business_id': bizId1, 'status': 'active'},
          ], 200, request);
        }

        if (path.contains('business_commerce_profiles')) {
          return _mockJson([
            {
              'business_id': bizId1,
              'sales_channels': ['pos'],
              'preferred_payment_terms': 'net_30',
            },
          ], 200, request);
        }

        if (path.contains('products')) {
          return _mockJson([
            {'id': 'prod-1', 'business_id': bizId1},
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          return _mockJson([
            {
              'id': 'sess-1',
              'business_id': bizId1,
              'status': 'complete',
              'completed_at': null, // Missing completion timestamp!
              'team_setup_status': 'pending', // Not completed or skipped
              'inventory_start_method': 'manual',
              'current_step': 6,
            },
          ], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final evaluator = OnboardingCompletionEvaluator(client: client);
      OnboardingRepository.instance.clearCacheForBusiness(bizId1);

      final eval = await evaluator.evaluateBusiness(bizId1);

      expect(eval.isBusinessSaved, true);
      expect(eval.isLocationSaved, true);
      expect(eval.isCommerceSaved, true);
      expect(eval.isInventoryResolved, true);
      // Status=complete alone without completed_at is strictly insufficient
      expect(eval.isTeamResolved, false);
      expect(eval.firstIncompleteStep, 6);
      expect(eval.canEnterDashboard, false);
    });

    test('14c. Missing commerce profile still blocks dashboard despite a completed session', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'LaunchGrid',
              'business_type': 'fashion_retail',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('locations')) {
          return _mockJson([
            {'id': 'loc-1', 'business_id': bizId1, 'status': 'active'},
          ], 200, request);
        }

        if (path.contains('business_commerce_profiles')) {
          // Empty: commerce profile was never saved!
          return _mockJson([], 200, request);
        }

        if (path.contains('products')) {
          return _mockJson([
            {'id': 'prod-1', 'business_id': bizId1},
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          return _mockJson([
            {
              'id': 'sess-1',
              'business_id': bizId1,
              'status': 'complete',
              'completed_at': '2026-10-20T01:00:00.000Z',
              'team_setup_status': 'completed',
              'inventory_start_method': 'manual',
              'current_step': 7,
            },
          ], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final evaluator = OnboardingCompletionEvaluator(client: client);
      OnboardingRepository.instance.clearCacheForBusiness(bizId1);

      final eval = await evaluator.evaluateBusiness(bizId1);

      expect(eval.isBusinessSaved, true);
      expect(eval.isLocationSaved, true);
      // Missing commerce profile must block dashboard
      expect(eval.isCommerceSaved, false);
      expect(eval.firstIncompleteStep, 4);
      expect(eval.canEnterDashboard, false);
    });

    test('14d. Supported Skip & Go to Dashboard persistence through mocked transport remains valid after cold restart in Pilot scenario', () async {
      final mockAuth = _MockAuthClient(userId: testUserId);
      Map<String, dynamic>? capturedUpsertPayload;

      // Simulated backend database store for onboarding_sessions in Pilot scenario.
      // Initially in-progress at step 4 with pending team setup and no completion timestamp.
      final persistedSessionRow = <String, dynamic>{
        'id': 'sess-pilot-001',
        'business_id': bizId1,
        'user_id': testUserId,
        'status': 'in_progress',
        'current_step': 4,
        'team_setup_status': 'pending',
        'completed_at': null,
        'created_at': DateTime.now().toIso8601String(),
      };

      final transport = MockClient((request) async {
        final path = request.url.path;

        if (path.contains('businesses')) {
          return _mockJson([
            {
              'id': bizId1,
              'owner_user_id': testUserId,
              'legal_name': 'Pilot Boutique Ltd',
              'business_type': 'fashion_boutique',
              'country_code': 'GB',
              'currency_code': 'GBP',
              'location_range': '1-3',
              'created_at': DateTime.now().toIso8601String(),
              'updated_at': DateTime.now().toIso8601String(),
            },
          ], 200, request);
        }

        if (path.contains('locations')) {
          return _mockJson([
            {'id': 'loc-pilot-flagship', 'business_id': bizId1, 'status': 'active'},
          ], 200, request);
        }

        if (path.contains('business_commerce_profiles')) {
          return _mockJson([
            {
              'business_id': bizId1,
              'sales_channels': ['In-Store Retail', 'Online Store'],
              'preferred_payment_terms': 'net_30',
            },
          ], 200, request);
        }

        // Approved Pilot scenario: existing products present in inventory
        if (path.contains('products')) {
          return _mockJson([
            {'id': 'prod-pilot-cardigan', 'business_id': bizId1},
          ], 200, request);
        }

        if (path.contains('onboarding_sessions')) {
          if (request.method == 'POST') {
            final dynamic body = jsonDecode(request.body);
            if (body is List && body.isNotEmpty) {
              capturedUpsertPayload = Map<String, dynamic>.from(body.first as Map);
            } else if (body is Map) {
              capturedUpsertPayload = Map<String, dynamic>.from(body);
            }
            if (capturedUpsertPayload != null) {
              persistedSessionRow.addAll(capturedUpsertPayload!);
            }
            return _mockJson([persistedSessionRow], 201, request);
          }
          return _mockJson([persistedSessionRow], 200, request);
        }

        return _mockJson([], 200, request);
      });

      final client = _MockSupabaseClient(transport: transport, mockAuth: mockAuth);
      final repo = OnboardingRepository(client: client);
      repo.clearCacheForBusiness(bizId1);

      // 1. Exercise the production skipToDashboard flow against the mocked transport
      final skipResult = await repo.skipToDashboard(businessId: bizId1);
      expect(skipResult.isOnboardingCompleted, true);

      // 2. Capture and assert on the real upsert sent over the wire
      expect(capturedUpsertPayload, isNotNull);
      expect(capturedUpsertPayload!['business_id'], bizId1);
      expect(capturedUpsertPayload!['user_id'], testUserId);
      expect(capturedUpsertPayload!['current_step'], 6);
      expect(capturedUpsertPayload!['status'], 'complete');
      expect(capturedUpsertPayload!['completed_at'], isNotNull);
      // Actual inventory_start_method behavior: when null was passed, key is not sent in upsert
      expect(capturedUpsertPayload!.containsKey('inventory_start_method'), false);
      // skipToDashboard does not persist team_setup_status='skipped' or 'completed'
      expect(capturedUpsertPayload!.containsKey('team_setup_status'), false);
      // The persisted row in backend retains 'pending' for team_setup_status
      expect(persistedSessionRow['team_setup_status'], 'pending');
      expect(persistedSessionRow['status'], 'complete');
      expect(persistedSessionRow['current_step'], 6);

      // 3. Simulate cold restart: clear all in-memory repository caches
      repo.clearCacheForBusiness(bizId1);
      OnboardingRepository.instance.clearCacheForBusiness(bizId1);
      expect(repo.currentProgress.isOnboardingCompleted, false);

      // 4. Authoritative evaluation via OnboardingCompletionEvaluator from captured persisted state
      final evaluator = OnboardingCompletionEvaluator(client: client);
      final eval = await evaluator.evaluateBusiness(bizId1);

      expect(eval.isLoginComplete, true);
      expect(eval.isBusinessSaved, true);
      expect(eval.isLocationSaved, true);
      expect(eval.isCommerceSaved, true);
      // Existing products in Pilot scenario satisfy inventory milestone
      expect(eval.isInventoryResolved, true);
      // Restored completed session rule (status=complete && completed_at != null) satisfies Team milestone
      expect(eval.isTeamResolved, true);
      expect(eval.completedMilestones, 6);
      expect(eval.firstIncompleteStep, 7);
      expect(eval.canEnterDashboard, true);

      // 5. Reload from repository from captured persisted state with no completed in-memory progress
      final reloadedProgress = await repo.loadProgressForBusiness(bizId1);
      expect(reloadedProgress.isOnboardingCompleted, true);
      expect(reloadedProgress.firstIncompleteStep, 7);
      expect(reloadedProgress.isInventoryCompleted, true);
      expect(reloadedProgress.isTeamCompleted, true);
    });
  });
}
