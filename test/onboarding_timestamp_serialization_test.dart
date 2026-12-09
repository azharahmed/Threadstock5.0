// ==============================================================================
// ThreadStock 5.0 — Onboarding Timestamp UTC Serialization Tests
//
// Verifies that client-generated database instants are explicitly serialized
// as UTC (ending in 'Z') to prevent timezone misalignment in database timestamptz
// columns, while strictly preserving field omission, null behavior, and existing
// onboarding invariants.
// ==============================================================================

import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, AuthState, GoTrueClient, SupabaseClient, User;
import 'package:threadstock/features/onboarding/data/onboarding_repository.dart';
import 'package:threadstock/features/onboarding/domain/models/onboarding_progress.dart';

const String testUserId = 'b5859677-b28c-4154-8f10-444b2232770c';
const String testBizId = '11111111-1111-1111-1111-111111111111';

class _MockAuthClient extends Fake implements GoTrueClient {
  _MockAuthClient();

  @override
  User? get currentUser => User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {},
        aud: 'authenticated',
        createdAt: DateTime.now().toUtc().toIso8601String(),
      );

  @override
  Stream<AuthState> get onAuthStateChangeSync => const Stream.empty();
}

class _MockSupabaseClient extends SupabaseClient {
  _MockSupabaseClient({
    required http.Client transport,
    required this.mockAuth,
  }) : super(
          'https://mock.supabase.co',
          'mock-anon-key',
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

MockClient _createMockTransport({
  void Function(Map<String, dynamic> payload)? onUpsert,
}) {
  return MockClient((request) async {
    final path = request.url.path;

    if (path.contains('onboarding_sessions')) {
      if (request.method == 'POST') {
        final body = jsonDecode(request.body);
        Map<String, dynamic>? payload;
        if (body is Map) {
          payload = Map<String, dynamic>.from(body);
        } else if (body is List && body.isNotEmpty) {
          payload = Map<String, dynamic>.from(body.first as Map);
        }
        if (payload != null && onUpsert != null) {
          onUpsert(payload);
        }
        return _mockJson([payload ?? {}], 201, request);
      }
      return _mockJson([], 200, request);
    }

    if (path.contains('locations')) {
      return _mockJson([
        {
          'id': '33333333-3333-3333-3333-333333333333',
          'business_id': testBizId,
          'name': 'Central Warehouse',
          'status': 'active',
        }
      ], 200, request);
    }

    return _mockJson([], 200, request);
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    OnboardingRepository.nowOverrideForTesting = null;
  });

  group('Onboarding Timestamp UTC Serialization Invariant Tests', () {
    test(
      'Requirement 1 & 2: saveProgress with isOnboardingCompleted=true serializes completed_at explicitly in UTC with trailing Z and preserves local instant',
      () async {
        // Construct a controlled non-UTC (local) DateTime instant
        final localInstant = DateTime(2026, 10, 20, 7, 36, 17, 400, 154);
        expect(localInstant.isUtc, isFalse,
            reason: 'DateTime constructor must produce a local (non-UTC) instance');

        Map<String, dynamic>? capturedUpsert;

        final transport = _createMockTransport(
          onUpsert: (payload) => capturedUpsert = payload,
        );

        final client = _MockSupabaseClient(
          transport: transport,
          mockAuth: _MockAuthClient(),
        );

        final repo = OnboardingRepository(
          client: client,
          now: () => localInstant,
        );

        const progress = OnboardingProgress(
          businessId: testBizId,
          businessName: 'Pilot Boutique Ltd',
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          isTeamCompleted: true,
          teamSetupStatus: 'completed',
          isOnboardingCompleted: true,
        );

        await repo.saveProgress(progress);

        expect(capturedUpsert, isNotNull);
        final completedAtStr = capturedUpsert!['completed_at'] as String;

        // 1. Emitted timestamp explicitly identifies UTC via trailing 'Z'
        expect(completedAtStr.endsWith('Z'), isTrue,
            reason: 'Database instant must end in Z to explicitly identify UTC');

        // 2. Non-UTC local time preserves the exact instant
        final parsedCompletedAt = DateTime.parse(completedAtStr);
        expect(parsedCompletedAt.isUtc, isTrue);
        expect(parsedCompletedAt.millisecondsSinceEpoch,
            equals(localInstant.toUtc().millisecondsSinceEpoch),
            reason: 'UTC instant milliseconds must equal local instant milliseconds');
        expect(completedAtStr, equals(localInstant.toUtc().toIso8601String()));
      },
    );

    test(
      'Requirement 2 & 3: team_setup_completed_at is serialized in UTC for both completed and skipped statuses',
      () async {
        final localInstant = DateTime(2026, 10, 20, 7, 36, 17, 500);

        Map<String, dynamic>? capturedUpsert;

        final transport = _createMockTransport(
          onUpsert: (payload) => capturedUpsert = payload,
        );

        final client = _MockSupabaseClient(
          transport: transport,
          mockAuth: _MockAuthClient(),
        );

        final repo = OnboardingRepository(
          client: client,
          now: () => localInstant,
        );

        // Case A: teamSetupStatus = 'completed'
        await repo.saveProgress(const OnboardingProgress(
          businessId: testBizId,
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          isTeamCompleted: true,
          teamSetupStatus: 'completed',
          isOnboardingCompleted: true,
        ));

        expect(capturedUpsert, isNotNull);
        final teamCompletedAt = capturedUpsert!['team_setup_completed_at'] as String;
        expect(teamCompletedAt.endsWith('Z'), isTrue);
        expect(teamCompletedAt, equals(localInstant.toUtc().toIso8601String()));

        // Case B: teamSetupStatus = 'skipped'
        capturedUpsert = null;
        await repo.saveProgress(const OnboardingProgress(
          businessId: testBizId,
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: true,
          isTeamCompleted: true,
          teamSetupStatus: 'skipped',
          isOnboardingCompleted: true,
        ));

        expect(capturedUpsert, isNotNull);
        final teamSkippedAt = capturedUpsert!['team_setup_completed_at'] as String;
        expect(teamSkippedAt.endsWith('Z'), isTrue);
        expect(teamSkippedAt, equals(localInstant.toUtc().toIso8601String()));
      },
    );

    test(
      'Requirement 3 & 4: In-progress completed_at remains explicitly null in database payload',
      () async {
        Map<String, dynamic>? capturedUpsert;

        final transport = _createMockTransport(
          onUpsert: (payload) => capturedUpsert = payload,
        );

        final client = _MockSupabaseClient(
          transport: transport,
          mockAuth: _MockAuthClient(),
        );

        final repo = OnboardingRepository(client: client);

        const inProgress = OnboardingProgress(
          businessId: testBizId,
          isBusinessCompleted: true,
          isLocationCompleted: true,
          isCommerceCompleted: true,
          isInventoryCompleted: false,
          isOnboardingCompleted: false,
        );

        await repo.saveProgress(inProgress);

        expect(capturedUpsert, isNotNull);
        expect(capturedUpsert!['status'], equals('in_progress'));
        expect(capturedUpsert!.containsKey('completed_at'), isTrue);
        expect(capturedUpsert!['completed_at'], isNull,
            reason: 'In-progress onboarding session must persist completed_at as null');
      },
    );

    test(
      'Requirement 4 & 5: Optional fields remain omitted when appropriate (inventory_start_method, teamSetupStatus)',
      () async {
        Map<String, dynamic>? capturedUpsert;

        final transport = _createMockTransport(
          onUpsert: (payload) => capturedUpsert = payload,
        );

        final client = _MockSupabaseClient(
          transport: transport,
          mockAuth: _MockAuthClient(),
        );

        final repo = OnboardingRepository(client: client);

        // When inventoryStartMethod is null and teamSetupStatus is null
        await repo.saveProgress(const OnboardingProgress(
          businessId: testBizId,
          isBusinessCompleted: true,
          inventoryStartMethod: null,
          teamSetupStatus: null,
          isOnboardingCompleted: false,
        ));

        expect(capturedUpsert, isNotNull);
        expect(capturedUpsert!.containsKey('inventory_start_method'), isFalse,
            reason: 'Null inventoryStartMethod must be omitted from payload');
        expect(capturedUpsert!.containsKey('team_setup_status'), isFalse,
            reason: 'Null teamSetupStatus must be omitted from payload');
        expect(capturedUpsert!.containsKey('team_setup_completed_at'), isFalse,
            reason: 'team_setup_completed_at must be omitted when teamSetupStatus is null');

        // When teamSetupStatus is 'pending', team_setup_completed_at must NOT be included
        capturedUpsert = null;
        await repo.saveProgress(const OnboardingProgress(
          businessId: testBizId,
          isBusinessCompleted: true,
          teamSetupStatus: 'pending',
          isOnboardingCompleted: false,
        ));

        expect(capturedUpsert, isNotNull);
        expect(capturedUpsert!['team_setup_status'], equals('pending'));
        expect(capturedUpsert!.containsKey('team_setup_completed_at'), isFalse,
            reason: 'Pending teamSetupStatus must not write team_setup_completed_at');
      },
    );

    test(
      'Requirement 1, 2, 5: skipToDashboard writes completed_at explicitly in UTC and omits optional inventory_start_method when null',
      () async {
        final localInstant = DateTime(2026, 10, 20, 7, 36, 17, 400);

        Map<String, dynamic>? capturedUpsert;

        final transport = _createMockTransport(
          onUpsert: (payload) => capturedUpsert = payload,
        );

        final client = _MockSupabaseClient(
          transport: transport,
          mockAuth: _MockAuthClient(),
        );

        final repo = OnboardingRepository(
          client: client,
          now: () => localInstant,
        );

        final result = await repo.skipToDashboard(businessId: testBizId);

        expect(result.isOnboardingCompleted, isTrue);
        expect(capturedUpsert, isNotNull);
        expect(capturedUpsert!['business_id'], equals(testBizId));
        expect(capturedUpsert!['user_id'], equals(testUserId));
        expect(capturedUpsert!['current_step'], equals(6));
        expect(capturedUpsert!['status'], equals('complete'));

        final completedAt = capturedUpsert!['completed_at'] as String;
        expect(completedAt.endsWith('Z'), isTrue,
            reason: 'skipToDashboard completed_at must end in Z for UTC');
        expect(completedAt, equals(localInstant.toUtc().toIso8601String()));
        expect(DateTime.parse(completedAt).millisecondsSinceEpoch,
            equals(localInstant.toUtc().millisecondsSinceEpoch));

        // When null was passed, inventory_start_method is omitted
        expect(capturedUpsert!.containsKey('inventory_start_method'), isFalse);
        // skipToDashboard does not touch team setup columns
        expect(capturedUpsert!.containsKey('team_setup_status'), isFalse);
        expect(capturedUpsert!.containsKey('team_setup_completed_at'), isFalse);
      },
    );

    test(
      'Static nowOverrideForTesting hook allows controlling timestamp generation on repository singletons',
      () async {
        final overrideInstant = DateTime.utc(2026, 10, 20, 2, 6, 17, 400);
        OnboardingRepository.nowOverrideForTesting = () => overrideInstant;

        Map<String, dynamic>? capturedUpsert;

        final transport = _createMockTransport(
          onUpsert: (payload) => capturedUpsert = payload,
        );

        final client = _MockSupabaseClient(
          transport: transport,
          mockAuth: _MockAuthClient(),
        );

        // Repo without instance-level now function will use nowOverrideForTesting
        final repo = OnboardingRepository(client: client);

        await repo.saveProgress(const OnboardingProgress(
          businessId: testBizId,
          isOnboardingCompleted: true,
        ));

        expect(capturedUpsert, isNotNull);
        expect(capturedUpsert!['completed_at'], equals('2026-10-20T02:06:17.400Z'));
      },
    );
  });
}
