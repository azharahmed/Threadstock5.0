// ignore_for_file: depend_on_referenced_packages

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/router/app_router.dart';
import 'package:threadstock/app/shell/connection_error_page.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/business/app_bootstrap_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/core/navigation/navigation_guard.dart';
import 'package:threadstock/core/network/verification_http_transport.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';

class MockExpiredLocalStorage extends LocalStorage {
  MockExpiredLocalStorage({required this.expiredSessionJson});

  final String expiredSessionJson;
  bool _hasSession = true;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => _hasSession;

  @override
  Future<String?> accessToken() async => _hasSession ? expiredSessionJson : null;

  @override
  Future<void> removePersistedSession() async {
    _hasSession = false;
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    _hasSession = true;
  }
}

String createMockJwt({
  String sub = 'b5859677-b28c-4154-8f10-444b2232770c',
  String role = 'authenticated',
  int? exp,
}) {
  final header = base64Url.encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})));
  final futureExp = exp ?? ((DateTime.now().millisecondsSinceEpoch ~/ 1000) + 3600);
  final payload = base64Url.encode(utf8.encode(jsonEncode({
    'sub': sub,
    'role': role,
    'exp': futureExp,
  })));
  return '$header.$payload.mock_signature';
}

Map<String, dynamic> createMockTokenResponse({
  String sub = 'b5859677-b28c-4154-8f10-444b2232770c',
  String role = 'authenticated',
  int? exp,
  String email = 'owner@pilot.local',
}) {
  final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final expiresAt = exp ?? (nowSec + 3600);
  return {
    'access_token': createMockJwt(sub: sub, role: role, exp: exp),
    'token_type': 'bearer',
    'expires_in': 3600,
    'expires_at': expiresAt,
    'refresh_token': 'mock_refresh_token',
    'user': {
      'id': sub,
      'aud': role,
      'role': role,
      'email': email,
    },
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final recordedRequests = <http.BaseRequest>[];
  late http.Client mockInnerClient;
  late VerificationHttpTransport verificationTransport;
  late SupabaseClient supabase;
  late TransfersRepository repository;

  const testBizId = '11111111-1111-1111-1111-111111111111';
  const testTransferId = '227c7b48-b607-45cc-85f2-bacd0aff6311';

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.disposeForTesting();
    recordedRequests.clear();

    mockInnerClient = MockClient((request) async {
      recordedRequests.add(request);
      final urlStr = request.url.toString();

      // Auth token response
      if (urlStr.contains('/auth/v1/token')) {
        return http.Response(
          jsonEncode(createMockTokenResponse()),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
          },
          request: request,
        );
      }

      // Auth user response
      if (urlStr.contains('/auth/v1/user')) {
        return http.Response(
          jsonEncode({
            'id': 'b5859677-b28c-4154-8f10-444b2232770c',
            'email': 'owner@pilot.local',
            'role': 'authenticated',
          }),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
          },
          request: request,
        );
      }

      // Read queries for business resolution & onboarding evaluation
      if (urlStr.contains('/rest/v1/businesses')) {
        return http.Response(
          jsonEncode([
            {
              'id': testBizId,
              'legal_name': 'Pilot Enterprise',
              'dba_brand_name': 'Pilot',
              'owner_user_id': 'b5859677-b28c-4154-8f10-444b2232770c',
              'created_at': '2026-10-18T10:00:00Z',
              'updated_at': '2026-10-18T12:00:00Z',
              'business_type': 'boutique',
              'currency': 'USD',
            }
          ]),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-range': '0-1/1',
          },
          request: request,
        );
      }

      if (urlStr.contains('/rest/v1/onboarding_sessions') ||
          urlStr.contains('/rest/v1/onboarding_steps')) {
        return http.Response(
          jsonEncode([
            {
              'id': '99999999-9999-9999-9999-999999999999',
              'business_id': testBizId,
              'status': 'complete',
              'completed_at': '2026-10-18T10:00:00Z',
              'inventory_start_method': 'manual',
              'team_setup_status': 'completed',
            }
          ]),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-range': '0-1/1',
          },
          request: request,
        );
      }

      if (urlStr.contains('/rest/v1/locations')) {
        return http.Response(
          jsonEncode([
            {
              'id': '22222222-2222-2222-2222-222222222222',
              'business_id': testBizId,
              'name': 'Primary Warehouse',
              'type': 'warehouse',
              'status': 'active',
              'is_active': true,
              'is_default': true,
            }
          ]),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-range': '0-1/1',
          },
          request: request,
        );
      }

      if (urlStr.contains('/rest/v1/business_commerce_profiles')) {
        return http.Response(
          jsonEncode([
            {
              'business_id': testBizId,
              'sales_channels': ['in_store'],
              'preferred_payment_terms': 'net30',
            }
          ]),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-range': '0-1/1',
          },
          request: request,
        );
      }

      if (urlStr.contains('/rest/v1/products')) {
        return http.Response(
          jsonEncode([
            {
              'id': '11111111-2222-3333-4444-555555555555',
              'business_id': testBizId,
            }
          ]),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-range': '0-1/1',
          },
          request: request,
        );
      }

      if (urlStr.contains('/rest/v1/business_memberships') ||
          urlStr.contains('/rest/v1/memberships') ||
          urlStr.contains('/rest/v1/user_roles')) {
        return http.Response(
          jsonEncode([
            {
              'id': '88888888-8888-8888-8888-888888888888',
              'business_id': testBizId,
              'user_id': 'b5859677-b28c-4154-8f10-444b2232770c',
              'role': 'Owner',
              'status': 'active',
            }
          ]),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-range': '0-1/1',
          },
          request: request,
        );
      }

      // Read queries targeting stock_transfers
      if (urlStr.contains('stock_transfers') || request.method == 'GET') {
        final data = [
          {
            'id': testTransferId,
            'transfer_number': 'TRF-20261018-0020',
            'status': 'received',
            'notes': 'Verified test transfer',
            'created_at': '2026-10-18T10:00:00Z',
            'updated_at': '2026-10-18T12:00:00Z',
            'source_location_id': '33333333-3333-3333-3333-333333333333',
            'destination_location_id': '22222222-2222-2222-2222-222222222222',
            'lines': [
              {
                'id': '8f2954e4-2da2-42bb-aa6b-439d02cde206',
                'product_name': 'Cashmere Knit Cardigan',
                'sku': 'CKC-CRM-M',
                'quantity': 5,
                'received_quantity': 4,
                'recovered_quantity': 1,
              }
            ]
          }
        ];
        return http.Response(
          jsonEncode(data),
          200,
          headers: {
            'content-type': 'application/json; charset=utf-8',
            'content-range': '0-1/1',
          },
          request: request,
        );
      }

      // Default RPC response
      final rpcData = {
        'id': testTransferId,
        'transfer_number': 'TRF-20261018-0020',
        'status': 'received',
        'units_credited': 4,
        'total_received': 4,
        'total_shipped': 5,
      };
      return http.Response(
        jsonEncode(rpcData),
        200,
        headers: {
          'content-type': 'application/json; charset=utf-8',
          'content-range': '0-1/1',
        },
        request: request,
      );
    });

    verificationTransport = VerificationHttpTransport(inner: mockInnerClient);

    supabase = SupabaseClient(
      'http://127.0.0.1:55321',
      'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
      httpClient: verificationTransport,
    );
    repository = TransfersRepository(client: supabase);
  });

  tearDown(() async {
    await AppEnvironment.disposeForTesting();
  });

  group('Transfers Tier B Readiness: Offline Protection & Verification Mode Tests', () {
    test('1. Production verification process lock is irreversible once activated', () {
      // Initially, verification mode is not locked
      expect(AppEnvironment.isVerificationMode, isFalse);
      expect(AppEnvironment.isVerificationProcessLocked, isFalse);
      expect(TransfersRepository.isVerificationModeActive, isFalse);

      // Activate the authoritative production verification process lock
      AppEnvironment.activateVerificationProcessLock();

      expect(AppEnvironment.isVerificationMode, isTrue);
      expect(AppEnvironment.isVerificationProcessLocked, isTrue);
      expect(TransfersRepository.isVerificationModeActive, isTrue);

      // Attempt to disable verification mode via AppEnvironment testing hook
      expect(
        () => AppEnvironment.setVerificationModeForTesting(false),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Cannot disable verification mode: process lock is active and irreversible.'),
          ),
        ),
        reason: 'AppEnvironment process lock must be strictly irreversible.',
      );

      // Attempt to disable verification mode via TransfersRepository testing hook
      expect(
        () => TransfersRepository.setVerificationModeForTesting(false),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Cannot disable verification mode: process lock is active and irreversible.'),
          ),
        ),
        reason: 'TransfersRepository lock must be strictly irreversible.',
      );

      // State remains locked
      expect(AppEnvironment.isVerificationMode, isTrue);
      expect(TransfersRepository.isVerificationModeActive, isTrue);
    });

    test('2. Authoritative target validation enforces exact origin http://127.0.0.1:55321', () {
      // A. Verification Mode Target Validation
      // 1. Approved exact origin
      final approved = AppEnvironment.validateTargetUrl(
        'http://127.0.0.1:55321',
        isVerificationMode: true,
      );
      expect(approved.scheme, equals('http'));
      expect(approved.host, equals('127.0.0.1'));
      expect(approved.port, equals(55321));

      // 2. Reject alternate scheme (https)
      expect(
        () => AppEnvironment.validateTargetUrl(
          'https://127.0.0.1:55321',
          isVerificationMode: true,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('scheme "http"'),
        )),
      );

      // 3. Reject alternate port (5432)
      expect(
        () => AppEnvironment.validateTargetUrl(
          'http://127.0.0.1:5432',
          isVerificationMode: true,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('target port must be 55321'),
        )),
      );

      // 4. Reject user credentials
      expect(
        () => AppEnvironment.validateTargetUrl(
          'http://admin:secret@127.0.0.1:55321',
          isVerificationMode: true,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('cannot contain user credentials'),
        )),
      );

      // 5. Reject unexpected subpaths
      expect(
        () => AppEnvironment.validateTargetUrl(
          'http://127.0.0.1:55321/api/v1',
          isVerificationMode: true,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('must not specify subpaths'),
        )),
      );

      // 6. Reject query parameters
      expect(
        () => AppEnvironment.validateTargetUrl(
          'http://127.0.0.1:55321/?bypass=true',
          isVerificationMode: true,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('must not contain query parameters'),
        )),
      );

      // 7. Reject fragment
      expect(
        () => AppEnvironment.validateTargetUrl(
          'http://127.0.0.1:55321/#anchor',
          isVerificationMode: true,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('must not contain fragment'),
        )),
      );

      // 8. Reject remote targets
      expect(
        () => AppEnvironment.validateTargetUrl(
          'https://api.threadstock.io',
          isVerificationMode: true,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('scheme "http"'),
        )),
      );

      // B. Ordinary Mode Target Validation
      // Ordinary mode allows legitimate production remote endpoints over HTTPS
      final remoteUri = AppEnvironment.validateTargetUrl(
        'https://api.threadstock.io',
        isVerificationMode: false,
      );
      expect(remoteUri.host, equals('api.threadstock.io'));

      // Ordinary mode rejects unencrypted HTTP for remote endpoints
      expect(
        () => AppEnvironment.validateTargetUrl(
          'http://api.threadstock.io',
          isVerificationMode: false,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('Ordinary mode targets must use HTTPS'),
        )),
      );
    });

    test('3. Direct table writes (INSERT, UPDATE, DELETE) are intercepted before forwarding', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final initialRecordedCount = recordedRequests.length;

      // A. Direct INSERT attempt
      await expectLater(
        () => supabase.from('stock_transfers').insert({
          'transfer_number': 'TRF-TEST-DISALLOWED',
          'business_id': testBizId,
        }),
        throwsA(isA<VerificationWriteBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Direct table write [POST] on "/rest/v1/stock_transfers" is strictly prohibited'),
        )),
      );
      expect(recordedRequests.length, equals(initialRecordedCount),
          reason: 'Direct INSERT must result in ZERO downstream requests.');

      // B. Direct UPDATE attempt
      await expectLater(
        () => supabase.from('stock_transfers').update({
          'status': 'cancelled',
        }).eq('id', testTransferId),
        throwsA(isA<VerificationWriteBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Direct table write [PATCH] on "/rest/v1/stock_transfers" is strictly prohibited'),
        )),
      );
      expect(recordedRequests.length, equals(initialRecordedCount),
          reason: 'Direct UPDATE must result in ZERO downstream requests.');

      // C. Direct DELETE attempt
      await expectLater(
        () => supabase.from('stock_transfers').delete().eq('id', testTransferId),
        throwsA(isA<VerificationWriteBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Direct table write [DELETE] on "/rest/v1/stock_transfers" is strictly prohibited'),
        )),
      );
      expect(recordedRequests.length, equals(initialRecordedCount),
          reason: 'Direct DELETE must result in ZERO downstream requests.');
    });

    test('4. All six transfer mutation RPCs are intercepted before forwarding', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final sixMutationRpcs = [
        'create_stock_transfer',
        'ship_stock_transfer',
        'receive_stock_transfer',
        'cancel_stock_transfer',
        'resolve_transfer_discrepancy',
        'recover_resolved_transfer_stock',
      ];

      for (final rpcName in sixMutationRpcs) {
        final initialRecordedCount = recordedRequests.length;

        // 1. Repository-level defensive guard check
        expect(
          () => repository.invokeRpc(rpcName, {'p_transfer_id': testTransferId}),
          throwsA(
            isA<StateError>().having(
              (e) => e.message,
              'message',
              contains('READ-ONLY VERIFICATION GUARD: Mutating transfer RPC "$rpcName" is strictly prohibited'),
            ),
          ),
          reason: 'Repository guard must block RPC $rpcName.',
        );

        // 2. Direct client-level transport boundary check
        await expectLater(
          () => supabase.rpc(rpcName, params: {'p_transfer_id': testTransferId}),
          throwsA(
            isA<VerificationWriteBlockedException>().having(
              (e) => e.message,
              'message',
              contains('Mutating transfer RPC "$rpcName" is strictly prohibited in verification mode.'),
            ),
          ),
          reason: 'Verification transport must intercept mutating RPC $rpcName.',
        );

        // Assert ZERO downstream requests reached the inner client
        expect(
          recordedRequests.length,
          equals(initialRecordedCount),
          reason: 'ZERO downstream requests must be forwarded for RPC $rpcName.',
        );
      }
    });

    test('5. Auth traffic (login, refresh) is separately classified and blocked during default verification mode', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final initialRecordedCount = recordedRequests.length;

      // 1. Password login attempt in default verification mode
      final loginRequest = http.Request(
        'POST',
        Uri.parse('http://127.0.0.1:55321/auth/v1/token?grant_type=password'),
      )
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode({'email': 'owner@pilot.local', 'password': 'secret'});

      expect(
        () => verificationTransport.send(loginRequest),
        throwsA(
          isA<VerificationAuthBlockedException>().having(
            (e) => e.message,
            'message',
            contains('is not authorized in default verification mode'),
          ),
        ),
      );

      // 2. Token refresh attempt
      final refreshRequest = http.Request(
        'POST',
        Uri.parse('http://127.0.0.1:55321/auth/v1/token?grant_type=refresh_token'),
      )
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode({'refresh_token': 'dummy_refresh_token'});

      expect(
        () => verificationTransport.send(refreshRequest),
        throwsA(
          isA<VerificationAuthBlockedException>().having(
            (e) => e.message,
            'message',
            contains('is not authorized in default verification mode'),
          ),
        ),
      );

      expect(
        recordedRequests.length,
        equals(initialRecordedCount),
        reason: 'Auth traffic must result in ZERO downstream requests in default verification mode.',
      );
    });

    test('6. Required read queries and read-only RPC allowlist succeed normally', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final initialRecordedCount = recordedRequests.length;

      // 1. Required table read query (GET)
      final readResult = await supabase
          .from('stock_transfers')
          .select('id, transfer_number, status')
          .eq('business_id', testBizId);

      expect(readResult, isNotNull);
      expect(readResult.length, equals(1));
      expect(recordedRequests.length, equals(initialRecordedCount + 1));
      final lastGet = recordedRequests.last;
      expect(lastGet.method, equals('GET'));
      expect(lastGet.url.path, equals('/rest/v1/stock_transfers'));
      expect(lastGet.url.queryParameters['business_id'], equals('eq.$testBizId'));

      // 2. Allowed read-only RPC (POST via allowlist)
      final rpcResult = await supabase.rpc(
        'list_stock_transfers',
        params: {'p_business_id': testBizId},
      );

      expect(rpcResult, isNotNull);
      expect(recordedRequests.length, equals(initialRecordedCount + 2));
      final lastRpc = recordedRequests.last;
      expect(lastRpc.method, equals('POST'));
      expect(lastRpc.url.path, equals('/rest/v1/rpc/list_stock_transfers'));
    });

    test('7. Fail-closed RPC routing rejects unknown RPCs across all HTTP methods with ZERO forwarding', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final methodsToTest = ['GET', 'HEAD', 'POST', 'PATCH', 'PUT', 'DELETE'];
      final unknownRpcs = ['unknown_custom_rpc', 'get_transfer_summary', 'check_transfer_eligibility', 'arbitrary_proc'];

      for (final rpc in unknownRpcs) {
        for (final m in methodsToTest) {
          final initialRecordedCount = recordedRequests.length;
          final req = http.Request(
            m,
            Uri.parse('http://127.0.0.1:55321/rest/v1/rpc/$rpc'),
          );

          expect(
            () => verificationTransport.send(req),
            throwsA(isA<VerificationWriteBlockedException>().having(
              (e) => e.message,
              'message',
              contains('Unapproved RPC "$rpc" with method [$m] is strictly prohibited'),
            )),
            reason: 'RPC $rpc with method $m must be rejected before network forwarding.',
          );

          expect(
            recordedRequests.length,
            equals(initialRecordedCount),
            reason: 'Unknown RPC $rpc [$m] must result in ZERO downstream requests.',
          );
        }
      }

      // Malformed RPC path tests
      final malformedPaths = [
        'http://127.0.0.1:55321/rest/v1/rpc',
        'http://127.0.0.1:55321/rest/v1/rpc/',
        'http://127.0.0.1:55321/rest/v1/rpc/list_stock_transfers/extra_segment',
      ];

      for (final path in malformedPaths) {
        final initialRecordedCount = recordedRequests.length;
        final req = http.Request('POST', Uri.parse(path));

        expect(
          () => verificationTransport.send(req),
          throwsA(isA<VerificationWriteBlockedException>().having(
            (e) => e.message,
            'message',
            contains('Malformed RPC endpoint path'),
          )),
        );

        expect(recordedRequests.length, equals(initialRecordedCount));
      }

      // Foreign and alternate RPC prefix tests:
      // /functions/v1/rpc/list_stock_transfers, /rpc/list_stock_transfers, /api/rpc/list_stock_transfers
      final alternatePrefixPaths = [
        'http://127.0.0.1:55321/functions/v1/rpc/list_stock_transfers',
        'http://127.0.0.1:55321/rpc/list_stock_transfers',
        'http://127.0.0.1:55321/api/rpc/list_stock_transfers',
      ];

      for (final altPath in alternatePrefixPaths) {
        for (final m in ['GET', 'POST', 'PATCH', 'DELETE']) {
          final initialRecordedCount = recordedRequests.length;
          final req = http.Request(m, Uri.parse(altPath));

          expect(
            () => verificationTransport.send(req),
            throwsA(isA<VerificationSecurityBlockedException>().having(
              (e) => e.message,
              'message',
              contains('Foreign or alternate RPC endpoint prefix'),
            )),
            reason: 'Alternate RPC path $altPath [$m] must be blocked with ZERO forwarding.',
          );

          expect(recordedRequests.length, equals(initialRecordedCount),
              reason: 'Zero forwarding for alternate RPC prefix $altPath');
        }
      }

      // Explicit confirmation that the EXACT approved RPC path forwards
      final approvedRpcCount = recordedRequests.length;
      final approvedRpcReq = http.Request(
        'POST',
        Uri.parse('http://127.0.0.1:55321/rest/v1/rpc/list_stock_transfers'),
      )..body = jsonEncode({'p_business_id': testBizId});

      final approvedResp = await verificationTransport.send(approvedRpcReq);
      expect(approvedResp.statusCode, equals(200));
      expect(recordedRequests.length, equals(approvedRpcCount + 1));
      expect(recordedRequests.last.url.path, equals('/rest/v1/rpc/list_stock_transfers'));
      expect(recordedRequests.last.method, equals('POST'));
    });

    test('8. Per-request destination validation enforces origin and rejects foreign targets with ZERO forwarding', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      // A. Allowed-looking path on foreign origin (https://api.threadstock.io)
      final foreignOriginReq = http.Request(
        'GET',
        Uri.parse('https://api.threadstock.io/rest/v1/stock_transfers?business_id=eq.$testBizId'),
      );

      final initialRecordedCount = recordedRequests.length;
      expect(
        () => verificationTransport.send(foreignOriginReq),
        throwsA(isA<VerificationSecurityBlockedException>().having(
          (e) => e.message,
          'message',
          contains('VERIFICATION DESTINATION GUARD: Request destination "https://api.threadstock.io:443" is not authorized'),
        )),
      );
      expect(recordedRequests.length, equals(initialRecordedCount),
          reason: 'Foreign origin request must result in ZERO downstream requests.');

      // B. Foreign port (http://127.0.0.1:5432)
      final foreignPortReq = http.Request(
        'GET',
        Uri.parse('http://127.0.0.1:5432/rest/v1/stock_transfers'),
      );
      expect(
        () => verificationTransport.send(foreignPortReq),
        throwsA(isA<VerificationSecurityBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Must be "http://127.0.0.1:55321"'),
        )),
      );
      expect(recordedRequests.length, equals(initialRecordedCount));

      // C. Target containing user credentials in URL
      final userinfoReq = http.Request(
        'GET',
        Uri.parse('http://admin:secret@127.0.0.1:55321/rest/v1/stock_transfers'),
      );
      expect(
        () => verificationTransport.send(userinfoReq),
        throwsA(isA<VerificationSecurityBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Request contains user credentials in URL'),
        )),
      );
      expect(recordedRequests.length, equals(initialRecordedCount));

      // D. Foreign endpoint path (not /rest/v1/ or /auth/v1/)
      final foreignPathReq = http.Request(
        'GET',
        Uri.parse('http://127.0.0.1:55321/api/v2/unauthorized_service'),
      );
      expect(
        () => verificationTransport.send(foreignPathReq),
        throwsA(isA<VerificationSecurityBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Unrecognized endpoint path'),
        )),
      );
      expect(recordedRequests.length, equals(initialRecordedCount));
    });

    test('9. Ordinary mode retains normal client forwarding when verification mode is inactive', () async {
      // In ordinary mode (verification lock NOT active)
      expect(AppEnvironment.isVerificationMode, isFalse);
      expect(TransfersRepository.isVerificationModeActive, isFalse);

      final initialRecordedCount = recordedRequests.length;

      // Ordinary mode allows POST requests to proceed through transport
      final result = await supabase.rpc(
        'ship_stock_transfer',
        params: {'p_transfer_id': testTransferId},
      );

      expect(result, isNotNull);
      expect(recordedRequests.length, equals(initialRecordedCount + 1));
      final lastReq = recordedRequests.last;
      expect(lastReq.method, equals('POST'));
      expect(lastReq.url.path, equals('/rest/v1/rpc/ship_stock_transfer'));
    });

    test('10. Actual production configuration-to-client path enforces default denial, opt-in wiring, and target lock', () async {
      await AppEnvironment.disposeForTesting();
      recordedRequests.clear();

      // A. Default configuration denies password login
      await AppEnvironment.initializeSupabase(
        configOverride: {
          'SUPABASE_URL': 'http://127.0.0.1:55321',
          'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
          'THREADSTOCK_VERIFICATION_MODE': true,
          // Explicitly no THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN -> defaults to false
        },
        httpClientOverride: mockInnerClient,
      );

      expect(AppEnvironment.isVerificationMode, isTrue);
      expect(AppEnvironment.isSingleOwnerLoginAllowed, isFalse);

      final client = Supabase.instance.client;
      final defaultTransport = AppEnvironment.activeVerificationTransport!;
      expect(defaultTransport.allowSingleOwnerLogin, isFalse);
      expect(defaultTransport.loginBudget, equals(0));

      final initialRecordedCount = recordedRequests.length;
      await expectLater(
        () => client.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'valid_password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('is not authorized in default verification mode'),
          ),
        ),
      );
      expect(recordedRequests.length, equals(initialRecordedCount),
          reason: 'Default configuration must result in ZERO downstream auth requests.');

      // B. Explicit opt-in reaches the transport used by production initialization
      await AppEnvironment.disposeForTesting();
      recordedRequests.clear();

      await AppEnvironment.initializeSupabase(
        configOverride: {
          'SUPABASE_URL': 'http://127.0.0.1:55321',
          'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
          'THREADSTOCK_VERIFICATION_MODE': true,
          'THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN': true,
        },
        httpClientOverride: mockInnerClient,
      );

      expect(AppEnvironment.isVerificationMode, isTrue);
      expect(AppEnvironment.isSingleOwnerLoginAllowed, isTrue);

      final optInTransport = AppEnvironment.activeVerificationTransport!;
      expect(optInTransport.allowSingleOwnerLogin, isTrue);
      expect(optInTransport.loginBudget, equals(1));

      // C. Opt-in without verification mode fails before dispatch
      await AppEnvironment.disposeForTesting();
      await expectLater(
        () => AppEnvironment.initializeSupabase(
          configOverride: {
            'SUPABASE_URL': 'http://127.0.0.1:55321',
            'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
            'THREADSTOCK_VERIFICATION_MODE': false,
            'THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN': true,
          },
          httpClientOverride: mockInnerClient,
        ),
        throwsA(isA<AppConfigurationException>().having(
          (e) => e.message,
          'message',
          contains('Single owner login is only permitted when verification mode is active'),
        )),
      );

      // D. Opt-in against an unauthorized target fails before dispatch
      await AppEnvironment.disposeForTesting();
      await expectLater(
        () => AppEnvironment.initializeSupabase(
          configOverride: {
            'SUPABASE_URL': 'http://127.0.0.1:54321', // wrong port
            'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
            'THREADSTOCK_VERIFICATION_MODE': true,
            'THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN': true,
          },
          httpClientOverride: mockInnerClient,
        ),
        throwsA(isA<AppConfigurationException>()),
      );

      await AppEnvironment.disposeForTesting();
      await expectLater(
        () => AppEnvironment.initializeSupabase(
          configOverride: {
            'SUPABASE_URL': 'https://api.threadstock.io', // remote host
            'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
            'THREADSTOCK_VERIFICATION_MODE': true,
            'THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN': true,
          },
          httpClientOverride: mockInnerClient,
        ),
        throwsA(isA<AppConfigurationException>()),
      );
    });

    testWidgets('11. Actual expired-session startup routes to connection error; supported UI navigation reaches login and authenticates', (tester) async {
      await AppEnvironment.disposeForTesting();
      recordedRequests.clear();

      final expiredSessionJson = jsonEncode({
        'access_token': createMockJwt(exp: 1000), // Expired timestamp in the past
        'token_type': 'bearer',
        'expires_in': 3600,
        'expires_at': 1000,
        'refresh_token': 'expired_refresh_token_12345',
        'user': {
          'id': 'b5859677-b28c-4154-8f10-444b2232770c',
          'aud': 'authenticated',
          'role': 'authenticated',
          'email': 'owner@pilot.local',
        },
      });

      final mockStorage = MockExpiredLocalStorage(expiredSessionJson: expiredSessionJson);

      // Initialize production client with synthetic SDK-managed expired session storage and explicit opt-in
      await AppEnvironment.initializeSupabase(
        configOverride: {
          'SUPABASE_URL': 'http://127.0.0.1:55321',
          'SUPABASE_PUBLISHABLE_KEY': 'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
          'THREADSTOCK_VERIFICATION_MODE': true,
          'THREADSTOCK_ALLOW_SINGLE_OWNER_LOGIN': true,
        },
        httpClientOverride: mockInnerClient,
        localStorageOverride: mockStorage,
      );

      final transport = AppEnvironment.activeVerificationTransport!;

      // 1. Production bootstrap with expired session
      final bootstrapFuture = AppBootstrapService.bootstrap();
      BootstrapResult? bootstrapResult;
      unawaited(bootstrapFuture.then((r) => bootstrapResult = r));
      while (bootstrapResult == null) {
        await tester.pump(const Duration(milliseconds: 500));
      }

      // Expired session causes refresh to be blocked with zero downstream refresh requests
      expect(bootstrapResult!.initialRoute, equals(AppRoutes.connectionError));
      expect(bootstrapResult!.status, equals(BootstrapStatus.networkUnavailable));

      final refreshRequests = recordedRequests.where(
        (r) => r.url.path.contains('/auth/v1/token') && r.url.queryParameters['grant_type'] == 'refresh_token',
      ).toList();
      expect(refreshRequests, isEmpty, reason: 'Zero downstream refresh requests must be dispatched.');

      // Password-login allowance remains available
      expect(transport.loginBudget, equals(1), reason: 'Password-login allowance must remain 1 after blocked refresh.');

      // 2. Exercise supported UI navigation: from resulting startup state (/connection-error) to Sign In (/login)
      NavigationGuard.initializeAuthRedirect();
      NavigationGuard.setCurrentRoute(AppRoutes.connectionError);

      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        try {
          Supabase.instance.client.auth.stopAutoRefresh();
        } catch (_) {}
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: NavigationGuard.navigatorKey,
          navigatorObservers: [NavigationGuard.observer],
          initialRoute: AppRoutes.connectionError,
          onGenerateRoute: AppRouter.onGenerateRoute,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ConnectionErrorPage), findsOneWidget);
      final returnToLoginBtn = find.text('Sign out and return to login');
      expect(returnToLoginBtn, findsOneWidget);

      // Tap "Sign out and return to login"
      await tester.tap(returnToLoginBtn);
      await tester.pumpAndSettle();

      // Verify actual supported navigation reached Sign In
      expect(find.byKey(const Key('login_email_input')), findsOneWidget);
      expect(find.byKey(const Key('login_password_input')), findsOneWidget);
      final submitButton = find.byKey(const Key('login_submit_button'));
      expect(submitButton, findsOneWidget);
      expect(NavigationGuard.currentRoute, equals(AppRoutes.login));

      // Password allowance remains available
      expect(transport.loginBudget, equals(1));

      // 3. Submit normal sign-in form
      await tester.enterText(find.byKey(const Key('login_email_input')), 'owner@pilot.local');
      await tester.enterText(find.byKey(const Key('login_password_input')), 'valid_password');
      await tester.tap(submitButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 300));

      // Verify exactly one owner password request dispatched downstream
      final passwordRequests = recordedRequests.where(
        (r) => r.url.path.contains('/auth/v1/token') && r.url.queryParameters['grant_type'] == 'password',
      ).toList();
      expect(passwordRequests.length, equals(1), reason: 'Exactly one owner password request dispatched downstream.');
      expect(transport.loginBudget, equals(0), reason: 'Password login budget consumed.');

      // Validated session acceptance
      expect(AuthService.instance.isAuthenticated, isTrue);
      expect(AuthService.instance.currentUser?.email, equals('owner@pilot.local'));

      // Next expected route
      expect(NavigationGuard.currentRoute, equals(AppRoutes.overview));

      // Unmount widget tree to cleanly cancel periodic timers in AppShell / Overview
      await tester.pumpWidget(const SizedBox());
      try {
        Supabase.instance.client.auth.stopAutoRefresh();
      } catch (_) {}
    });

    test('11b. Concurrent eligible submissions dispatch exactly once', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final recorded = <http.BaseRequest>[];
      final mock = MockClient((req) async {
        recorded.add(req);
        // Small delay to simulate in-flight execution
        await Future<void>.delayed(const Duration(milliseconds: 20));
        return http.Response(
          jsonEncode(createMockTokenResponse()),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: req,
        );
      });

      final transport = VerificationHttpTransport(
        inner: mock,
        allowSingleOwnerLogin: true,
      );
      final client = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport,
      );

      expect(transport.loginBudget, equals(1));

      // Dispatch two concurrent eligible submissions
      final submission1 = client.auth.signInWithPassword(
        email: 'owner@pilot.local',
        password: 'valid_password',
      );
      final submission2 = client.auth.signInWithPassword(
        email: 'owner@pilot.local',
        password: 'valid_password',
      );

      final outcomes = await Future.wait([
        submission1.then((_) => 'success').catchError((e) => 'error: $e'),
        submission2.then((_) => 'success').catchError((e) => 'error: $e'),
      ]);

      // Exactly one succeeds, and the other is rejected with budget exhausted
      expect(outcomes, contains('success'));
      expect(
        outcomes.any((o) => o.contains('Single owner login budget exhausted')),
        isTrue,
        reason: 'Concurrent submission must see budget exhausted.',
      );

      // Exactly ONE request reached downstream mock
      expect(recorded.length, equals(1),
          reason: 'Concurrent eligible submissions must dispatch exactly once.');
      expect(transport.loginBudget, equals(0));
    });

    test('12. Wrong email: Login with non-owner email is blocked before forwarding', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final recorded = <http.BaseRequest>[];
      final mock = MockClient((req) async {
        recorded.add(req);
        return http.Response('{}', 200);
      });

      final transport = VerificationHttpTransport(
        inner: mock,
        allowSingleOwnerLogin: true,
      );
      final client = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport,
      );

      await expectLater(
        () => client.auth.signInWithPassword(
          email: 'attacker@pilot.local',
          password: 'password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('strictly restricted to "owner@pilot.local"'),
          ),
        ),
      );

      expect(recorded, isEmpty, reason: 'Wrong email must result in ZERO forwarded requests.');
    });

    test('13. Wrong UUID in response: In-memory validation rejects user UUID mismatch', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final mock = MockClient((req) async {
        final wrongUuidData = createMockTokenResponse(
          sub: '99999999-9999-9999-9999-999999999999',
        );
        return http.Response(
          jsonEncode(wrongUuidData),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: req,
        );
      });

      final transport = VerificationHttpTransport(
        inner: mock,
        allowSingleOwnerLogin: true,
      );
      final client = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport,
      );

      await expectLater(
        () => client.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('does not match approved owner UUID'),
          ),
        ),
      );
    });

    test('14. Wrong role in response: In-memory validation rejects non-authenticated role', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final mock = MockClient((req) async {
        final wrongRoleData = createMockTokenResponse(role: 'anonymous');
        return http.Response(
          jsonEncode(wrongRoleData),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: req,
        );
      });

      final transport = VerificationHttpTransport(
        inner: mock,
        allowSingleOwnerLogin: true,
      );
      final client = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport,
      );

      await expectLater(
        () => client.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('is not "authenticated"'),
          ),
        ),
      );
    });

    test('15. Expired JWT in response: In-memory validation rejects expired token claim', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final mock = MockClient((req) async {
        // Expiration in the past (1000000000 = year 2001)
        final expiredData = createMockTokenResponse(exp: 1000000000);
        return http.Response(
          jsonEncode(expiredData),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: req,
        );
      });

      final transport = VerificationHttpTransport(
        inner: mock,
        allowSingleOwnerLogin: true,
      );
      final client = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport,
      );

      await expectLater(
        () => client.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('JWT token expiry is in the past'),
          ),
        ),
      );
    });

    test('16. Malformed JWT in response: In-memory validation rejects invalid JWT payload', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final mock = MockClient((req) async {
        final malformedData = {
          'access_token': 'not_a_valid_jwt_format',
          'token_type': 'bearer',
          'expires_in': 3600,
          'expires_at': 2000000000,
          'refresh_token': 'dummy',
          'user': {
            'id': 'b5859677-b28c-4154-8f10-444b2232770c',
            'role': 'authenticated',
            'email': 'owner@pilot.local',
          },
        };
        return http.Response(
          jsonEncode(malformedData),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: req,
        );
      });

      final transport = VerificationHttpTransport(
        inner: mock,
        allowSingleOwnerLogin: true,
      );
      final client = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport,
      );

      await expectLater(
        () => client.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('JWT access token must consist of exactly 3 parts'),
          ),
        ),
      );
    });

    test('17. Redirect response: HTTP 302 from auth endpoint is rejected fail-closed', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final mock = MockClient((req) async {
        return http.Response(
          'Redirecting',
          302,
          headers: {'location': 'http://attacker.com/steal'},
          request: req,
        );
      });

      final transport = VerificationHttpTransport(
        inner: mock,
        allowSingleOwnerLogin: true,
      );
      final client = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport,
      );

      await expectLater(
        () => client.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Redirect response (302) from auth endpoint is strictly prohibited'),
          ),
        ),
      );
    });

    test('18. Ambiguous / duplicate query parameters on auth endpoint are rejected', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final transport = VerificationHttpTransport(
        inner: mockInnerClient,
        allowSingleOwnerLogin: true,
      );

      // Ambiguous query: duplicate grant_type parameter
      final ambiguousReq = http.Request(
        'POST',
        Uri.parse('http://127.0.0.1:55321/auth/v1/token?grant_type=password&grant_type=refresh_token'),
      )
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode({'email': 'owner@pilot.local', 'password': 'secret'});

      expect(
        () => transport.send(ambiguousReq),
        throwsA(
          isA<VerificationAuthBlockedException>().having(
            (e) => e.message,
            'message',
            contains('Ambiguous, missing, or extraneous query parameters'),
          ),
        ),
      );

      // Extraneous query parameter tested on separate transport instance
      final transport2 = VerificationHttpTransport(
        inner: mockInnerClient,
        allowSingleOwnerLogin: true,
      );
      final extraParamReq = http.Request(
        'POST',
        Uri.parse('http://127.0.0.1:55321/auth/v1/token?grant_type=password&bypass=1'),
      )
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode({'email': 'owner@pilot.local', 'password': 'secret'});

      expect(
        () => transport2.send(extraParamReq),
        throwsA(
          isA<VerificationAuthBlockedException>().having(
            (e) => e.message,
            'message',
            contains('Ambiguous, missing, or extraneous query parameters'),
          ),
        ),
      );
    });

    test('19. Refresh denial: POST /auth/v1/token?grant_type=refresh_token is blocked without consuming password-login allowance', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final transport = VerificationHttpTransport(
        inner: mockInnerClient,
        allowSingleOwnerLogin: true,
      );

      expect(transport.loginBudget, equals(1));

      final refreshReq = http.Request(
        'POST',
        Uri.parse('http://127.0.0.1:55321/auth/v1/token?grant_type=refresh_token'),
      )
        ..headers['content-type'] = 'application/json'
        ..body = jsonEncode({'refresh_token': 'dummy'});

      expect(
        () => transport.send(refreshReq),
        throwsA(
          isA<VerificationAuthBlockedException>().having(
            (e) => e.message,
            'message',
            contains('Token refresh is prohibited in verification mode.'),
          ),
        ),
      );

      // Verify allowance was NOT consumed by the blocked refresh attempt!
      expect(transport.loginBudget, equals(1),
          reason: 'Blocked refresh request must preserve the single owner login budget.');
    });

    test('20. Failure and response-validation rejection retain the consumed allowance', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      // A. Dispatched attempt fails on server (HTTP 401): budget retained at 0
      final mock401 = MockClient((req) async {
        return http.Response(
          jsonEncode({'message': 'Invalid login credentials'}),
          401,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: req,
        );
      });

      final transport401 = VerificationHttpTransport(
        inner: mock401,
        allowSingleOwnerLogin: true,
      );
      final client401 = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport401,
      );

      expect(transport401.loginBudget, equals(1));
      await expectLater(
        () => client401.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'wrong_password',
        ),
        throwsA(isA<AuthException>()),
      );
      expect(transport401.loginBudget, equals(0));

      // Subsequent attempt is blocked immediately because budget was retained at 0
      await expectLater(
        () => client401.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'valid_password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Single owner login budget exhausted'),
          ),
        ),
      );

      // B. Dispatched attempt fails in-memory response validation (wrong UUID): budget retained at 0
      final mockWrongUuid = MockClient((req) async {
        final wrongUuidData = createMockTokenResponse(
          sub: '99999999-9999-9999-9999-999999999999',
        );
        return http.Response(
          jsonEncode(wrongUuidData),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: req,
        );
      });

      final transportWrongUuid = VerificationHttpTransport(
        inner: mockWrongUuid,
        allowSingleOwnerLogin: true,
      );
      final clientWrongUuid = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transportWrongUuid,
      );

      expect(transportWrongUuid.loginBudget, equals(1));
      await expectLater(
        () => clientWrongUuid.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'valid_password',
        ),
        throwsA(isA<AuthException>()),
      );
      expect(transportWrongUuid.loginBudget, equals(0));

      // Subsequent attempt is blocked immediately
      await expectLater(
        () => clientWrongUuid.auth.signInWithPassword(
          email: 'owner@pilot.local',
          password: 'valid_password',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.message,
            'message',
            contains('Single owner login budget exhausted'),
          ),
        ),
      );
    });

    test('21. Minimum exact user-read endpoint: GET /auth/v1/user succeeds; non-GET is rejected', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final transport = VerificationHttpTransport(
        inner: mockInnerClient,
        allowSingleOwnerLogin: true,
      );

      // 1. Parameterless GET succeeds
      final getReq = http.Request(
        'GET',
        Uri.parse('http://127.0.0.1:55321/auth/v1/user'),
      );
      final res = await transport.send(getReq);
      expect(res.statusCode, equals(200));

      // 2. GET with extraneous parameters is rejected
      final getWithParamReq = http.Request(
        'GET',
        Uri.parse('http://127.0.0.1:55321/auth/v1/user?extra=1'),
      );
      expect(
        () => transport.send(getWithParamReq),
        throwsA(isA<VerificationSecurityBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Only parameterless GET is permitted on "/auth/v1/user"'),
        )),
      );

      // 3. POST on /auth/v1/user is rejected
      final postReq = http.Request(
        'POST',
        Uri.parse('http://127.0.0.1:55321/auth/v1/user'),
      );
      expect(
        () => transport.send(postReq),
        throwsA(isA<VerificationSecurityBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Only parameterless GET is permitted on "/auth/v1/user"'),
        )),
      );
    });

    test('22. Business mutations remain strictly blocked after successful authentication (all six canonical transfer mutation RPCs and direct table writes)', () async {
      AppEnvironment.activateVerificationProcessLock();
      expect(AppEnvironment.isVerificationMode, isTrue);

      final transport = VerificationHttpTransport(
        inner: mockInnerClient,
        allowSingleOwnerLogin: true,
      );
      final client = SupabaseClient(
        'http://127.0.0.1:55321',
        'sb_publishable_ACJWlzQHlZjBrEguHvfOxg_3BJgxAaH',
        httpClient: transport,
      );

      // 1. Authenticate client
      final authResponse = await client.auth.signInWithPassword(
        email: 'owner@pilot.local',
        password: 'valid_password',
      );
      expect(authResponse.user, isNotNull);

      // 2. Verify all six canonical transfer mutation RPCs are STILL strictly blocked
      final sixCanonicalMutationRpcs = [
        'create_stock_transfer',
        'ship_stock_transfer',
        'receive_stock_transfer',
        'cancel_stock_transfer',
        'resolve_transfer_discrepancy',
        'recover_resolved_transfer_stock',
      ];

      for (final rpcName in sixCanonicalMutationRpcs) {
        await expectLater(
          () => client.rpc(rpcName, params: {'p_transfer_id': testTransferId}),
          throwsA(
            isA<VerificationWriteBlockedException>().having(
              (e) => e.message,
              'message',
              contains('Mutating transfer RPC "$rpcName" is strictly prohibited in verification mode.'),
            ),
          ),
          reason: 'Authenticated client must STILL be blocked from mutating RPC $rpcName.',
        );
      }

      // 3. Direct table writes remain strictly blocked
      await expectLater(
        () => client.from('stock_transfers').insert({'status': 'draft'}),
        throwsA(isA<VerificationWriteBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Direct table write [POST] on "/rest/v1/stock_transfers" is strictly prohibited'),
        )),
      );

      await expectLater(
        () => client.from('stock_transfers').update({'status': 'completed'}).eq('id', testTransferId),
        throwsA(isA<VerificationWriteBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Direct table write [PATCH] on "/rest/v1/stock_transfers" is strictly prohibited'),
        )),
      );

      await expectLater(
        () => client.from('stock_transfers').delete().eq('id', testTransferId),
        throwsA(isA<VerificationWriteBlockedException>().having(
          (e) => e.message,
          'message',
          contains('Direct table write [DELETE] on "/rest/v1/stock_transfers" is strictly prohibited'),
        )),
      );

      // 4. Approved table reads and read RPC still succeed
      final readRes = await client.from('stock_transfers').select('id, status').eq('business_id', testBizId);
      expect(readRes, isNotEmpty);

      final readRpcRes = await client.rpc('list_stock_transfers', params: {'p_business_id': testBizId});
      expect(readRpcRes, isNotNull);
    });
  });
}
