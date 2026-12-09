// ==============================================================================
// ThreadStock 5.0 — Transfers Stage 2 Real Actions & Error Propagation Unit Test
// Target: lib/features/transfers/data/transfers_repository.dart
// Verification Scope:
//   - Isolated offline testing of TransfersRepository action methods:
//     * createTransfer
//     * shipTransfer
//     * receiveTransfer
//     * cancelTransfer
//   - Verifies authoritative RPC naming, parameter serialization, and error propagation.
//   - Asserts SQLSTATE 42501 rethrow without fallback concealment.
// ==============================================================================

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/transfers/data/pending_transfer_operation_store.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/widgets/receive_transfer_view.dart';

class _FakeUser extends Fake implements User {
  @override
  String get id => 'usr-stage2-test-0001';
}

class _FakeAuth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => _FakeUser();
}

class _FakeSupabaseClient extends Fake implements SupabaseClient {
  @override
  GoTrueClient get auth => _FakeAuth();
}

class _TestDoubleTransfersRepository extends TransfersRepository {
  _TestDoubleTransfersRepository({
    this.rpcHandler,
  }) : super(client: _FakeSupabaseClient());

  final Future<dynamic> Function(String functionName, Map<String, dynamic> params)? rpcHandler;
  final List<Map<String, dynamic>> recordedCalls = [];

  @override
  Future<dynamic> invokeRpc(String functionName, Map<String, dynamic> params) async {
    recordedCalls.add({
      'functionName': functionName,
      'params': params,
    });
    if (rpcHandler != null) {
      return rpcHandler!(functionName, params);
    }
    if (functionName == 'receive_stock_transfer') {
      return {
        'id': params['p_transfer_id'],
        'status': 'received',
        'units_credited': 5,
        'total_received': 5,
        'total_shipped': 5,
        'idempotent_replay': false,
      };
    }
    return {
      'success': true,
      'id': '00000000-0000-0000-0000-000000000099',
      'transfer_number': 'TRF-MOCK-001',
      'status': 'draft',
    };
  }

  @override
  Future<Map<String, dynamic>?> getTransferDetails({
    required String transferId,
    String? businessId,
  }) async {
    return {
      'id': transferId,
      'transfer_number': 'TRF-001',
      'status': 'in_transit',
      'source': {'name': 'Main Warehouse'},
      'dest': {'name': 'Retail Boutique'},
      'lines': [
        {
          'id': '11111111-2222-3333-4444-555555555555',
          'product_name': 'Silk Trench Coat',
          'sku': 'SLK-TRN-01',
          'quantity': 5,
          'received_quantity': 0,
        }
      ],
    };
  }
}

void main() {
  late Directory stage2TempDir;
  late String stage2JournalPath;

  setUp(() {
    stage2TempDir = Directory.systemTemp.createTempSync('ts_stage2_actions_');
    stage2JournalPath = '${stage2TempDir.path}/pending_transfers.json';
    PendingTransferOperationStore.customStorageFilePathForTesting = stage2JournalPath;
    PendingTransferOperationStore.clearForTesting();
    CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-0000-0000-000000000001');
    AuthService.instance.setAuthenticatedForTesting(user: _FakeUser());
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  tearDown(() {
    PendingTransferOperationStore.clearForTesting();
    PendingTransferOperationStore.customStorageFilePathForTesting = null;
    try {
      if (stage2TempDir.existsSync()) {
        stage2TempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
    CurrentBusinessService.instance.reset();
    AuthService.instance.resetForTesting();
    AuthorizationService.instance.resetForTesting();
  });
  // NOTE: These unit and widget tests run offline using _TestDoubleTransfersRepository.
  // Authoritative multi-tenant/concurrency tests remain [DATABASE VALIDATION - PENDING DEPLOYMENT].
  group('Transfers Stage 2 — [MOCKED REPOSITORY CONTRACT TEST - OFFLINE] Repository Action Method Contracts', () {
    test('createTransfer invokes create_stock_transfer RPC with correct parameters', () async {
      final repo = _TestDoubleTransfersRepository();
      final lines = [
        {
          'variant_id': 'var-uuid-001',
          'product_name': 'Silk Trench Coat',
          'sku': 'SLK-TRN-01',
          'quantity': 5,
        },
      ];

      final result = await repo.createTransfer(
        businessId: 'biz-uuid-001',
        sourceLocationId: 'loc-src-001',
        destinationLocationId: 'loc-dst-002',
        lines: lines,
        status: 'draft',
        notes: 'Priority transfer',
      );

      expect(repo.recordedCalls.length, 1);
      final call = repo.recordedCalls.first;
      expect(call['functionName'], 'create_stock_transfer');
      expect(call['params']['p_business_id'], 'biz-uuid-001');
      expect(call['params']['p_source_location_id'], 'loc-src-001');
      expect(call['params']['p_destination_location_id'], 'loc-dst-002');
      expect(call['params']['p_status'], 'draft');
      expect(call['params']['p_notes'], 'Priority transfer');
      expect(call['params']['p_lines'], isA<List>());
      final callLines = call['params']['p_lines'] as List;
      expect(callLines.first['variant_id'], 'var-uuid-001');
      expect(callLines.first['quantity'], 5);
      expect(result['id'], '00000000-0000-0000-0000-000000000099');
    });

    test('shipTransfer invokes ship_stock_transfer RPC and propagates 42501', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          if (name == 'ship_stock_transfer') {
            throw const PostgrestException(
              message: 'Access denied: requires transfers.manage permission',
              code: '42501',
            );
          }
          return {};
        },
      );

      expect(
        () => repo.shipTransfer('00000000-0000-0000-0000-000000000001'),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          '42501',
        )),
      );
    });

    test('receiveTransfer invokes receive_stock_transfer RPC and returns response', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          if (name == 'receive_stock_transfer') {
            return {
              'id': params['p_transfer_id'],
              'status': 'received',
              'units_credited': 5,
              'total_received': 5,
              'total_shipped': 5,
              'idempotent_replay': false,
            };
          }
          return {};
        },
      );

      final res = await repo.receiveTransfer('00000000-0000-0000-0000-000000000001');
      expect(repo.recordedCalls.first['functionName'], 'receive_stock_transfer');
      expect(repo.recordedCalls.first['params']['p_transfer_id'], '00000000-0000-0000-0000-000000000001');
      expect(res['status'], 'received');
      expect(res['idempotent_replay'], false);
    });

    test('cancelTransfer invokes cancel_stock_transfer RPC with reason and propagates denial', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          if (name == 'cancel_stock_transfer') {
            if (params['p_reason'] == 'Forbidden') {
              throw const PostgrestException(
                message: 'Access denied: requires transfers.manage permission',
                code: '42501',
              );
            }
            return {
              'id': params['p_transfer_id'],
              'status': 'cancelled',
            };
          }
          return {};
        },
      );

      final okRes = await repo.cancelTransfer('00000000-0000-0000-0000-000000000001', reason: 'Replaced by order');
      expect(okRes['status'], 'cancelled');
      expect(repo.recordedCalls.last['params']['p_reason'], 'Replaced by order');

      expect(
        () => repo.cancelTransfer('00000000-0000-0000-0000-000000000002', reason: 'Forbidden'),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          '42501',
        )),
      );
    });

    test('receiveTransfer forwards p_lines when lineReceipts are provided', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          return {
            'id': params['p_transfer_id'],
            'status': 'received',
            'units_credited': 4,
            'total_received': 4,
            'total_shipped': 4,
            'idempotent_replay': false,
            'lines_received': params['p_lines'],
          };
        },
      );

      final lineReceipts = [
        {'sku': 'SKU-001', 'received_quantity': 4},
      ];
      final res = await repo.receiveTransfer(
        '00000000-0000-0000-0000-000000000001',
        lineReceipts: lineReceipts,
      );
      expect(repo.recordedCalls.first['params']['p_lines'], isA<List>());
      expect(res['lines_received'], lineReceipts);
    });

    test('shipTransfer, receiveTransfer, and cancelTransfer throw on unexpected null response', () async {
      final nullRepo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async => null,
      );

      await expectLater(
        () => nullRepo.shipTransfer('00000000-0000-0000-0000-000000000001'),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('Unexpected empty or null response from ship_stock_transfer'),
        )),
      );

      await expectLater(
        () => nullRepo.receiveTransfer('00000000-0000-0000-0000-000000000001'),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('Unexpected empty or null response from receive_stock_transfer'),
        )),
      );

      await expectLater(
        () => nullRepo.cancelTransfer('00000000-0000-0000-0000-000000000001'),
        throwsA(isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('Unexpected empty or null response from cancel_stock_transfer'),
        )),
      );
    });

    test('receiveTransfer parses short-receipt discrepancy response contract offline', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          final lines = params['p_lines'] as List<dynamic>?;
          return {
            'id': params['p_transfer_id'],
            'status': 'in_transit', // Remains in_transit because 1 unit is outstanding
            'units_credited': 4,
            'total_received': 4,
            'total_shipped': 5,
            'idempotent_replay': false,
            'has_discrepancy': true,
            'discrepancy_summary': '1 unit outstanding (4 of 5 received)',
            'lines': lines,
          };
        },
      );

      final res = await repo.receiveTransfer(
        '00000000-0000-0000-0000-000000000001',
        lineReceipts: [
          {'sku': 'SLK-TRN-01', 'received_quantity': 4},
        ],
      );

      expect(res['status'], 'in_transit');
      expect(res['has_discrepancy'], true);
      expect(res['discrepancy_summary'], contains('1 unit outstanding'));
    });

    test('receiveTransfer validates cumulative receipt quantity update offline', () async {
      final recordedLines = <dynamic>[];
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          recordedLines.addAll(params['p_lines'] as List<dynamic>);
          return {
            'id': params['p_transfer_id'],
            'status': 'received', // Fully received on second batch
            'units_credited': 1,
            'total_received': 5,
            'total_shipped': 5,
            'idempotent_replay': false,
            'has_discrepancy': false,
            'cumulative_received': 5,
          };
        },
      );

      // Second delivery batch arrives with final 5th unit (cumulative = 5)
      final res = await repo.receiveTransfer(
        '00000000-0000-0000-0000-000000000001',
        lineReceipts: [
          {'line_id': '00000000-0000-0000-0000-000000000010', 'received_quantity': 5},
        ],
      );

      expect(recordedLines.length, 1);
      expect((recordedLines.first as Map)['received_quantity'], 5);
      expect((recordedLines.first as Map)['line_id'], '00000000-0000-0000-0000-000000000010');
      expect(res['status'], 'received');
      expect(res['has_discrepancy'], false);
    });

    test('resolveTransferDiscrepancy invokes RPC and parses resolution response', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          if (name == 'resolve_transfer_discrepancy') {
            return {
              'id': params['p_transfer_id'],
              'status': 'received',
              'discrepancy_resolved': true,
              'notes': params['p_resolution_notes'],
            };
          }
          return {};
        },
      );

      final res = await repo.resolveTransferDiscrepancy(
        transferId: '00000000-0000-0000-0000-000000000001',
        resolutionNotes: 'Carrier transit loss confirmed; 1 unit written off under claim CL-109.',
      );

      expect(res['status'], 'received');
      expect(res['discrepancy_resolved'], true);
      expect(res['notes'], contains('Carrier transit loss'));
    });
  });

  group('Transfers Stage 2 — [MOCKED REPOSITORY CONTRACT TEST - OFFLINE] Payload Validation & Error Propagation Contracts', () {
    test('propagates 42501 when caller is not authenticated or lacks permission', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'User does not have permission to manage transfers',
            code: '42501',
          );
        },
      );

      expect(
        () => repo.receiveTransfer('00000000-0000-0000-0000-000000000001'),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
      );
    });

    test('propagates 42501 when caller lacks destination location access on receipt', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'User does not have access to destination location',
            code: '42501',
          );
        },
      );

      expect(
        () => repo.receiveTransfer('00000000-0000-0000-0000-000000000001'),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
      );
    });

    test('propagates 22023 on duplicate line_id in receipt payload', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'Duplicate line_id in receipt payload',
            code: '22023',
          );
        },
      );

      expect(
        () => repo.receiveTransfer(
          '00000000-0000-0000-0000-000000000001',
          lineReceipts: [
            {'line_id': '00000000-0000-0000-0000-000000000010', 'received_quantity': 2},
            {'line_id': '00000000-0000-0000-0000-000000000010', 'received_quantity': 3},
          ],
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '22023')),
      );
    });

    test('propagates 23503 on foreign or unknown line_id', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'Line does not belong to transfer',
            code: '23503',
          );
        },
      );

      expect(
        () => repo.receiveTransfer(
          '00000000-0000-0000-0000-000000000001',
          lineReceipts: [
            {'line_id': '99999999-9999-9999-9999-999999999999', 'received_quantity': 1},
          ],
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '23503')),
      );
    });

    test('propagates 22023 on non-integer or negative quantity', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'received_quantity must be a non-negative integer',
            code: '22023',
          );
        },
      );

      expect(
        () => repo.receiveTransfer(
          '00000000-0000-0000-0000-000000000001',
          lineReceipts: [
            {'line_id': '00000000-0000-0000-0000-000000000010', 'received_quantity': -1},
          ],
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '22023')),
      );
    });

    test('propagates 22023 on decreasing cumulative quantity', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'Cumulative received quantity cannot decrease for line',
            code: '22023',
          );
        },
      );

      expect(
        () => repo.receiveTransfer(
          '00000000-0000-0000-0000-000000000001',
          lineReceipts: [
            {'line_id': '00000000-0000-0000-0000-000000000010', 'received_quantity': 3}, // existing was 4
          ],
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '22023')),
      );
    });

    test('propagates 22023 on over-receipt beyond shipped quantity', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'Received quantity cannot exceed shipped quantity for line',
            code: '22023',
          );
        },
      );

      expect(
        () => repo.receiveTransfer(
          '00000000-0000-0000-0000-000000000001',
          lineReceipts: [
            {'line_id': '00000000-0000-0000-0000-000000000010', 'received_quantity': 99}, // shipped was 5
          ],
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '22023')),
      );
    });

    test('propagates P0001 when attempting to cancel a fully received transfer', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'Cannot cancel a fully received transfer',
            code: 'P0001',
          );
        },
      );

      expect(
        () => repo.cancelTransfer('00000000-0000-0000-0000-000000000001'),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', 'P0001')),
      );
    });

    test('propagates 22023 when resolving discrepancy without resolution notes', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          throw const PostgrestException(
            message: 'Resolution notes are required to resolve a discrepancy',
            code: '22023',
          );
        },
      );

      expect(
        () => repo.resolveTransferDiscrepancy(
          transferId: '00000000-0000-0000-0000-000000000001',
          resolutionNotes: '',
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '22023')),
      );
    });

    test('cancelTransfer rejects in-transit cancellation with P0001 without verified physical return', () async {
      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          if (name == 'cancel_stock_transfer') {
            throw const PostgrestException(
              message: 'Cannot cancel an in-transit transfer without a verified physical return workflow',
              code: 'P0001',
            );
          }
          return {};
        },
      );

      expect(
        () => repo.cancelTransfer('00000000-0000-0000-0000-000000000001'),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', 'P0001')),
      );
    });

    test('recoverResolvedTransferStock supports persisted request UUID, large shortages, and retry safety', () async {
      final recordedRequests = <String, Map<String, dynamic>>{};

      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          if (name == 'recover_resolved_transfer_stock') {
            final reqId = params['p_request_id']?.toString();
            final lineId = params['p_line_id']?.toString();
            final qty = params['p_quantity'] as int;

            if (reqId != null && recordedRequests.containsKey(reqId)) {
              final existing = recordedRequests[reqId]!;
              if (existing['line_id'] == lineId && existing['quantity'] == qty) {
                // Identical retry: credit zero, idempotent replay
                return {
                  'id': params['p_transfer_id'],
                  'line_id': lineId,
                  'request_id': reqId,
                  'recovered_quantity': 0,
                  'idempotent_replay': true,
                  'message': 'Audited recovery already processed with identical request_id',
                };
              } else {
                // Conflicting retry: fail with 22023
                throw const PostgrestException(
                  message: 'Conflicting recovery payload for existing request_id',
                  code: '22023',
                );
              }
            }

            if (reqId != null) {
              recordedRequests[reqId] = {'line_id': lineId, 'quantity': qty};
            }

            return {
              'id': params['p_transfer_id'],
              'line_id': lineId,
              'request_id': reqId,
              'recovered_quantity': qty,
              'idempotent_replay': false,
              'message': 'Resolved stock recovered and credited to destination',
            };
          }
          return {};
        },
      );

      const trfId = '00000000-0000-0000-0000-000000000001';
      const lineId = '11111111-2222-3333-4444-555555555555';
      const reqId = '99999999-8888-7777-6666-555555555555';

      // 1. Initial recovery of a large shortage (3 units)
      final initialRes = await repo.recoverResolvedTransferStock(
        transferId: trfId,
        lineId: lineId,
        quantity: 3,
        recoveryNotes: 'Located 3 missing units in carrier inspection warehouse',
        requestId: reqId,
      );
      expect(initialRes['idempotent_replay'], isFalse);
      expect(initialRes['recovered_quantity'], 3);

      // 2. Identical retry with same request UUID credits 0 and returns idempotent_replay = true
      final retryRes = await repo.recoverResolvedTransferStock(
        transferId: trfId,
        lineId: lineId,
        quantity: 3,
        recoveryNotes: 'Located 3 missing units in carrier inspection warehouse',
        requestId: reqId,
      );
      expect(retryRes['idempotent_replay'], isTrue);
      expect(retryRes['recovered_quantity'], 0);

      // 3. Conflicting retry with same request UUID but different quantity fails with 22023
      expect(
        () => repo.recoverResolvedTransferStock(
          transferId: trfId,
          lineId: lineId,
          quantity: 4, // Conflicting quantity
          recoveryNotes: 'Different quantity attempted',
          requestId: reqId,
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '22023')),
      );
    });

    test('recoverResolvedTransferStock rejects missing, empty, or non-UUID request identity before RPC', () async {
      final repo = _TestDoubleTransfersRepository();

      // Empty string request ID
      expect(
        () => repo.recoverResolvedTransferStock(
          transferId: '00000000-0000-0000-0000-000000000001',
          lineId: '11111111-2222-3333-4444-555555555555',
          quantity: 2,
          recoveryNotes: 'Attempt with empty key',
          requestId: '',
        ),
        throwsA(isA<ArgumentError>().having((e) => e.message, 'message', contains('mandatory'))),
      );

      // Malformed non-UUID request ID
      expect(
        () => repo.recoverResolvedTransferStock(
          transferId: '00000000-0000-0000-0000-000000000001',
          lineId: '11111111-2222-3333-4444-555555555555',
          quantity: 2,
          recoveryNotes: 'Attempt with malformed key',
          requestId: 'not-a-valid-uuid-format',
        ),
        throwsA(isA<ArgumentError>().having((e) => e.message, 'message', contains('mandatory'))),
      );

      // Zero RPC calls should have been dispatched
      expect(repo.recordedCalls, isEmpty);
    });

    test('operator recovery action retains request identity across timeouts and retries', () async {
      int attempts = 0;
      final dispatchedRequestIds = <String>[];

      // Simulated operator action generating key once at initiation
      final operatorActionRequestId = '88888888-7777-6666-5555-444444444444';

      final repo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          attempts++;
          dispatchedRequestIds.add(params['p_request_id'] as String);

          if (attempts == 1) {
            // First attempt times out or encounters network blip
            throw Exception('Connection timeout or dropped response');
          }
          // Second attempt (retry) succeeds with idempotent replay
          return {
            'id': params['p_transfer_id'],
            'line_id': params['p_line_id'],
            'request_id': params['p_request_id'],
            'recovered_quantity': 0,
            'idempotent_replay': true,
          };
        },
      );

      // Attempt 1: Fails due to timeout
      Map<String, dynamic>? result;
      try {
        result = await repo.recoverResolvedTransferStock(
          transferId: '00000000-0000-0000-0000-000000000001',
          lineId: '11111111-2222-3333-4444-555555555555',
          quantity: 2,
          recoveryNotes: 'Retry test',
          requestId: operatorActionRequestId,
        );
      } catch (_) {
        // Expected network/timeout error
      }
      expect(result, isNull);

      // Attempt 2: Operator retries; the exact same request UUID is retained and re-sent
      result = await repo.recoverResolvedTransferStock(
        transferId: '00000000-0000-0000-0000-000000000001',
        lineId: '11111111-2222-3333-4444-555555555555',
        quantity: 2,
        recoveryNotes: 'Retry test',
        requestId: operatorActionRequestId, // Same key retained
      );

      expect(attempts, 2);
      expect(dispatchedRequestIds.length, 2);
      expect(dispatchedRequestIds[0], operatorActionRequestId);
      expect(dispatchedRequestIds[1], operatorActionRequestId);
      expect(result['idempotent_replay'], isTrue);
    });
  });

  group('Transfers Stage 2 — [MOCKED WIDGET CONTRACT TEST - OFFLINE] UI Behavior & Pure Dependency Injection Tests', () {
    test('ReceiveTransferView.mapLinesToReceiveItems maps raw records into ReceiveItemData', () {
      final rawLines = [
        {
          'id': '11111111-2222-3333-4444-555555555555',
          'product_name': 'Silk Trench Coat',
          'sku': 'SLK-TRN-01',
          'quantity': 5,
          'received_quantity': 4,
        },
        {
          'id': '22222222-3333-4444-5555-666666666666',
          'product_name': 'Cashmere Scarf',
          'sku': 'CSH-SCF-02',
          'quantity': 10,
          'received_quantity': 0,
        },
      ];

      final items = ReceiveTransferView.mapLinesToReceiveItems(rawLines);
      expect(items.length, 2);
      expect(items[0].lineId, '11111111-2222-3333-4444-555555555555');
      expect(items[0].name, 'Silk Trench Coat');
      expect(items[0].sku, 'SLK-TRN-01');
      expect(items[0].expectedQty, 5);
      expect(items[0].receivedQty, 4);

      expect(items[1].lineId, '22222222-3333-4444-5555-666666666666');
      expect(items[1].name, 'Cashmere Scarf');
      expect(items[1].expectedQty, 10);
      expect(items[1].receivedQty, 0);
    });

    testWidgets('ReceiveTransferView blocks submission when line item is missing line UUID (constructor injected repo)', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeRepo = _TestDoubleTransfersRepository();

      final itemsWithoutId = [
        ReceiveItemData(
          lineId: null, // Missing line UUID
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          category: 'Outerwear',
          unit: 'pcs',
          expectedQty: 5,
          receivedQty: 4,
          conditionStatus: 'Good Condition',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: '00000000-0000-0000-0000-000000000001',
              initialItems: itemsWithoutId,
              repository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final completeButton = find.text('Complete Receipt');
      await tester.ensureVisible(completeButton);
      expect(completeButton, findsOneWidget);
      await tester.tap(completeButton);
      await tester.pumpAndSettle();

      expect(fakeRepo.recordedCalls, isEmpty);
      expect(find.textContaining('missing a valid line UUID'), findsOneWidget);
    });

    testWidgets('ReceiveTransferView explicit Receive All passes null lineReceipts (constructor injected repo)', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeRepo = _TestDoubleTransfersRepository();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: '00000000-0000-0000-0000-000000000001',
              initialItems: const [],
              repository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final receiveAllButton = find.text('Receive All Remaining');
      await tester.ensureVisible(receiveAllButton);
      expect(receiveAllButton, findsOneWidget);
      await tester.tap(receiveAllButton);
      await tester.pumpAndSettle();

      final confirmAllButton = find.text('Confirm Receive All');
      expect(confirmAllButton, findsOneWidget);
      await tester.tap(confirmAllButton);
      await tester.pumpAndSettle();

      expect(fakeRepo.recordedCalls.length, 1);
      final call = fakeRepo.recordedCalls.first;
      expect(call['functionName'], 'receive_stock_transfer');
      expect(call['params']['p_transfer_id'], '00000000-0000-0000-0000-000000000001');
      expect(call['params'].containsKey('p_lines'), isFalse);
    });

    testWidgets('ReceiveTransferView with valid line UUID submits exact cumulative counts (constructor injected repo)', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final fakeRepo = _TestDoubleTransfersRepository();

      final itemsWithId = [
        ReceiveItemData(
          lineId: '11111111-2222-3333-4444-555555555555',
          name: 'Silk Trench Coat',
          sku: 'SLK-TRN-01',
          category: 'Outerwear',
          unit: 'pcs',
          expectedQty: 5,
          receivedQty: 4,
          conditionStatus: 'Good Condition',
          imageAsset: '',
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: '00000000-0000-0000-0000-000000000001',
              initialItems: itemsWithId,
              repository: fakeRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final completeButton = find.text('Complete Receipt');
      await tester.ensureVisible(completeButton);
      await tester.tap(completeButton);
      await tester.pumpAndSettle();

      final confirmButton = find.text('Confirm Receipt');
      expect(confirmButton, findsOneWidget);
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      expect(fakeRepo.recordedCalls.length, 1);
      final call = fakeRepo.recordedCalls.first;
      expect(call['functionName'], 'receive_stock_transfer');
      final lines = call['params']['p_lines'] as List;
      expect(lines.length, 1);
      expect(lines.first['line_id'], '11111111-2222-3333-4444-555555555555');
      expect(lines.first['received_quantity'], 4);
    });

    testWidgets('ReceiveTransferView displays truthful error message on Receive All failure', (tester) async {
      tester.view.physicalSize = const Size(1600, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final failingRepo = _TestDoubleTransfersRepository(
        rpcHandler: (name, params) async {
          if (name == 'receive_stock_transfer') {
            throw const PostgrestException(
              message: 'Transfer must be shipped (in_transit) before it can be received',
              code: 'P0001',
            );
          }
          return {};
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiveTransferView(
              transferId: '00000000-0000-0000-0000-000000000001',
              initialItems: const [],
              repository: failingRepo,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final receiveAllButton = find.text('Receive All Remaining');
      await tester.ensureVisible(receiveAllButton);
      await tester.tap(receiveAllButton);
      await tester.pumpAndSettle();

      final confirmAllButton = find.text('Confirm Receive All');
      await tester.tap(confirmAllButton);
      await tester.pumpAndSettle();

      expect(failingRepo.recordedCalls.length, 1);
      expect(find.textContaining('Transfer must be shipped'), findsOneWidget);
    });
  });
}
