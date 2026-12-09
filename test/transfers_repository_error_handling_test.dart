// ==============================================================================
// ThreadStock 5.0 — TransfersRepository Error Handling & Fallback Isolation Test
// Target: lib/features/transfers/data/transfers_repository.dart
// Verification Objective:
//   - Fully isolated: zero live network, zero Supabase initialization, zero credentials.
//   - Uses constructor dependency injection (client: _FakeSupabaseClient()).
//   - When invokeRpc encounters SQLSTATE 42501 (permission denied), production
//     getTransfers must rethrow the exception immediately.
//   - Uses `await expectLater` on the returned Future.
//   - Asserts exactly 1 RPC call and STRICTLY ZERO fallback transport calls.
//   - When invokeRpc encounters a non-permission error (e.g. 42703 undefined column),
//     production getTransfers enters the direct-table fallback transport path.
// ==============================================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';

class _FakeUser extends Fake implements User {
  @override
  String get id => 'test-user-b5859677-b28c-4154-8f10-444b2232770c';
}

class _FakeAuth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => _FakeUser();
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {
  @override
  GoTrueClient get auth => _FakeAuth();
}

/// Test double instrumented at the exact RPC and direct-table fallback transport boundaries.
class _InstrumentedFallbackTransfersRepository extends TransfersRepository {
  _InstrumentedFallbackTransfersRepository({
    required this.rpcErrorToThrow,
    this.fallbackReturnData,
  }) : super(client: _FakeSupabaseClient());

  final Object rpcErrorToThrow;
  final dynamic fallbackReturnData;

  int rpcCallCount = 0;
  int fallbackTransportCallCount = 0;

  @override
  Future<dynamic> invokeRpc(String functionName, Map<String, dynamic> params) async {
    rpcCallCount++;
    throw rpcErrorToThrow;
  }

  @override
  Future<dynamic> fetchDirectTransfers(
    String businessId, {
    String? destinationLocationId,
  }) async {
    fallbackTransportCallCount++;
    return fallbackReturnData ?? const [];
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const testBizId = '11111111-1111-1111-1111-111111111111';

  group('TransfersRepository: Transport Boundary & Fallback Isolation Tests (Offline / Zero-Network)', () {
    test('REQ-01: RPC permission denial 42501 rethrows immediately with ZERO fallback calls', () async {
      final repo = _InstrumentedFallbackTransfersRepository(
        rpcErrorToThrow: const PostgrestException(
          message: 'Access denied: insufficient permissions for business transfers',
          code: '42501',
        ),
      );

      // Execute production getTransfers and await expectLater on the returned Future
      final future = repo.getTransfers(businessId: testBizId);
      await expectLater(
        future,
        throwsA(
          isA<PostgrestException>()
              .having((e) => e.code, 'code', '42501')
              .having((e) => e.message, 'message', contains('insufficient permissions')),
        ),
      );

      // Assert observable transport calls
      expect(repo.rpcCallCount, equals(1), reason: 'Expected exactly 1 RPC transport attempt');
      expect(
        repo.fallbackTransportCallCount,
        equals(0),
        reason: 'CRITICAL: Fallback transport must NEVER be called upon SQLSTATE 42501 rejection',
      );
    });

    test('REQ-02: Non-permission error (e.g. 42703 undefined column) activates fallback transport', () async {
      final repo = _InstrumentedFallbackTransfersRepository(
        rpcErrorToThrow: const PostgrestException(
          message: 'column does not exist',
          code: '42703',
        ),
        fallbackReturnData: [
          {
            'id': 'trf-001',
            'transfer_number': 'TRF-TEST-0001',
            'source_location_id': 'loc-src',
            'destination_location_id': 'loc-dst',
            'source': {'name': 'Main Warehouse'},
            'dest': {'name': 'Retail Outlet'},
            'status': 'in_transit',
            'notes': 'Test notes',
            'lines': [
              {'id': 'line-1', 'quantity': 5},
            ],
            'created_at': DateTime.now().toIso8601String(),
            'updated_at': DateTime.now().toIso8601String(),
          }
        ],
      );

      final future = repo.getTransfers(businessId: testBizId);
      final result = await future;
      await expectLater(future, completion(isA<List<Map<String, dynamic>>>()));

      // Assert observable transport calls: RPC was attempted, then fallback was called
      expect(repo.rpcCallCount, equals(1));
      expect(repo.fallbackTransportCallCount, equals(1), reason: 'Fallback transport should be called on 42703');
      expect(result.length, equals(1));
      expect(result.first['transfer_number'], equals('TRF-TEST-0001'));
      expect(result.first['total_units'], equals(5));
    });
  });
}
