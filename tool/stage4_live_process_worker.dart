// ==============================================================================
// ThreadStock 5.0 — Transfers Stage 4 Distinct Process Worker
// Target: tool/stage4_live_process_worker.dart
// 
// OPERATING CONTRACT:
// 1. Executes inside an independent OS process to prove restart & crash recovery.
// 2. Uses production PendingTransferOperationStore against an isolated QA journal.
// 3. Shares the REAL harness guard implementation (GuardedTransfersTransport) rather
//    than duplicating state logic or relying on arithmetic shortcuts.
// 4. Captures and reports its distinct PID, execution timestamps, and disk states.
// 5. Records actual recovery intent with operation type 'recovery', line ID, and stable request UUID.
// 6. Proves that durable budget reservations and run-owned identities survive restart,
//    and that missing, corrupt, or unwritable state fails closed and blocks dispatch
//    with strictly zero downstream calls.
// 7. Never touches the operator's real recovery journal.
// ==============================================================================

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:threadstock/features/transfers/data/pending_transfer_operation_store.dart';
import 'transfers_stage4_live_harness.dart';

void main([List<String>? args]) {
  test('Stage 4 Distinct OS Process Worker Invocation', () async {
    final currentPid = pid;
    final cliArgs = args ?? [];

    String action = const String.fromEnvironment('WORKER_ACTION', defaultValue: '');
    if (action.isEmpty) action = Platform.environment['WORKER_ACTION'] ?? 'read_ops';
    String journalPath = const String.fromEnvironment('JOURNAL_PATH', defaultValue: '');
    if (journalPath.isEmpty) journalPath = Platform.environment['JOURNAL_PATH'] ?? '';
    String guardStatePath = const String.fromEnvironment('GUARD_STATE_PATH', defaultValue: '');
    if (guardStatePath.isEmpty) guardStatePath = Platform.environment['GUARD_STATE_PATH'] ?? '';
    String runId = const String.fromEnvironment('RUN_ID', defaultValue: '');
    if (runId.isEmpty) runId = Platform.environment['RUN_ID'] ?? 'worker_run_test';
    String opId = const String.fromEnvironment('OP_ID', defaultValue: '');
    if (opId.isEmpty) opId = Platform.environment['OP_ID'] ?? '';
    String transferId = const String.fromEnvironment('TRANSFER_ID', defaultValue: '');
    if (transferId.isEmpty) transferId = Platform.environment['TRANSFER_ID'] ?? '';
    String lineId = const String.fromEnvironment('LINE_ID', defaultValue: '');
    if (lineId.isEmpty) lineId = Platform.environment['LINE_ID'] ?? '';
    String reqId = const String.fromEnvironment('REQ_ID', defaultValue: '');
    if (reqId.isEmpty) reqId = Platform.environment['REQ_ID'] ?? '';
    String opType = const String.fromEnvironment('OP_TYPE', defaultValue: '');
    if (opType.isEmpty) opType = Platform.environment['OP_TYPE'] ?? 'recovery';
    int quantity = int.tryParse(const String.fromEnvironment('QUANTITY', defaultValue: '')) ??
        int.tryParse(Platform.environment['QUANTITY'] ?? '') ??
        1;
    String notes = const String.fromEnvironment('NOTES', defaultValue: '');
    if (notes.isEmpty) notes = Platform.environment['NOTES'] ?? canonicalRecoveryNotes;
    String resultFile = const String.fromEnvironment('RESULT_FILE', defaultValue: '');
    if (resultFile.isEmpty) resultFile = Platform.environment['RESULT_FILE'] ?? '';
    String snapshotFile = const String.fromEnvironment('SNAPSHOT_FILE', defaultValue: '');
    if (snapshotFile.isEmpty) snapshotFile = Platform.environment['SNAPSHOT_FILE'] ?? '';
    String bizId = const String.fromEnvironment('BIZ_ID', defaultValue: '');
    if (bizId.isEmpty) bizId = Platform.environment['BIZ_ID'] ?? pilotBizId;
    String userId = const String.fromEnvironment('USER_ID', defaultValue: '');
    if (userId.isEmpty) userId = Platform.environment['USER_ID'] ?? pilotOwnerUserId;

    // Parse CLI overrides if present
    for (int i = 0; i < cliArgs.length - 1; i++) {
      switch (cliArgs[i]) {
        case '--action':
          action = cliArgs[i + 1];
          break;
        case '--journal-path':
          journalPath = cliArgs[i + 1];
          break;
        case '--guard-state-path':
          guardStatePath = cliArgs[i + 1];
          break;
        case '--run-id':
          runId = cliArgs[i + 1];
          break;
        case '--op-id':
          opId = cliArgs[i + 1];
          break;
        case '--transfer-id':
          transferId = cliArgs[i + 1];
          break;
        case '--line-id':
          lineId = cliArgs[i + 1];
          break;
        case '--req-id':
          reqId = cliArgs[i + 1];
          break;
        case '--op-type':
          opType = cliArgs[i + 1];
          break;
        case '--quantity':
          quantity = int.tryParse(cliArgs[i + 1]) ?? quantity;
          break;
        case '--notes':
          notes = cliArgs[i + 1];
          break;
        case '--result-file':
          resultFile = cliArgs[i + 1];
          break;
        case '--snapshot-file':
          snapshotFile = cliArgs[i + 1];
          break;
        case '--biz-id':
          bizId = cliArgs[i + 1];
          break;
        case '--user-id':
          userId = cliArgs[i + 1];
          break;
      }
    }

    if (journalPath.isEmpty &&
        !action.startsWith('reserve_guard_') &&
        !action.startsWith('verify_durable_') &&
        !action.startsWith('test_')) {
      fail('[WORKER_ERROR] Missing JOURNAL_PATH');
    }

    // Safety guard against touching real recovery journal
    if (journalPath.isNotEmpty) {
      final lower = journalPath.toLowerCase();
      if (lower.contains('appdata') && lower.contains('threadstock') && lower.contains('pending_transfer_operations.json')) {
        fail('[FATAL] Worker rejected attempt to use real operator journal: $journalPath');
      }
      // ignore: invalid_use_of_visible_for_testing_member
      PendingTransferOperationStore.customStorageFilePathForTesting = journalPath;
    }

    final store = PendingTransferOperationStore.instance;

    Map<String, dynamic> result = {
      'pid': currentPid,
      'action': action,
      'timestamp': DateTime.now().toUtc().toIso8601String(),
      'success': false,
    };

    try {
      switch (action) {
        case 'record_recovery_inflight':
        case 'record_inflight':
          final effectiveOpId = opId.isNotEmpty ? opId : 'op-${DateTime.now().millisecondsSinceEpoch}';
          final effectiveTransferId = transferId.isNotEmpty ? transferId : '44440000-0000-4000-8000-000000000001';
          final effectiveLineId = lineId.isNotEmpty ? lineId : '55550000-0000-4000-8000-000000000001';
          final effectiveReqId = reqId.isNotEmpty ? reqId : 'c7499482-0004-4a21-9876-000000000004';

          final payload = {
            'action': opType,
            'transfer_id': effectiveTransferId,
            'line_id': effectiveLineId,
            'quantity': quantity,
            'request_id': effectiveReqId,
            'recovery_notes': notes,
          };

          await store.recordInFlight(
            operationId: effectiveOpId,
            businessId: bizId,
            userId: userId,
            transferId: effectiveTransferId,
            operationType: opType,
            payload: payload,
            recoveryRequestId: effectiveReqId,
          );

          final ops = store.getAllOperations();
          final recorded = ops.firstWhere((o) => o.operationId == effectiveOpId);
          result['success'] = true;
          result['operation_id'] = recorded.operationId;
          result['status'] = recorded.status;
          result['operation_type'] = recorded.operationType;
          result['recovery_request_id'] = recorded.recoveryRequestId;
          result['transfer_id'] = recorded.transferId;
          result['payload'] = recorded.payload;
          break;

        case 'promote_restart':
          // Reboots from disk; unhandled in_flight operations are promoted to outcome_uncertain
          final unresolved = store.getUnresolvedOperations(
            businessId: bizId,
            userId: userId,
          );
          result['success'] = true;
          result['unresolved_count'] = unresolved.length;
          result['operations'] = unresolved.map((o) => {
            'operation_id': o.operationId,
            'business_id': o.businessId,
            'user_id': o.userId,
            'operation_type': o.operationType,
            'transfer_id': o.transferId,
            'status': o.status,
            'recovery_request_id': o.recoveryRequestId,
            'payload': o.payload,
          }).toList();
          break;

        case 'verify_identity':
          // Strict authoritative verification of recovery request UUID immutability
          if (opId.isEmpty || reqId.isEmpty) {
            throw ArgumentError('verify_identity requires op-id and req-id');
          }
          final ops = store.getAllOperations();
          final match = ops.where((o) => o.operationId == opId).firstOrNull;
          if (match == null) {
            throw StateError('Operation $opId not found in journal');
          }
          if (match.businessId != bizId) {
            throw StateError('Tenant mismatch: expected $bizId, got ${match.businessId}');
          }
          if (match.userId != userId) {
            throw StateError('Actor mismatch: expected $userId, got ${match.userId}');
          }
          if (match.transferId != transferId) {
            throw StateError('Transfer mismatch: expected $transferId, got ${match.transferId}');
          }
          if (match.recoveryRequestId != reqId) {
            throw StateError('Recovery UUID mismatch: expected $reqId, got ${match.recoveryRequestId}');
          }
          final payload = match.payload;
          if (payload['line_id'] != lineId) {
            throw StateError('Line ID mismatch: expected $lineId, got ${payload['line_id']}');
          }
          if ((payload['quantity'] as num?)?.toInt() != quantity) {
            throw StateError('Quantity mismatch: expected $quantity, got ${payload['quantity']}');
          }
          result['success'] = true;
          result['identity_verified'] = true;
          result['operation_id'] = match.operationId;
          result['recovery_request_id'] = match.recoveryRequestId;
          break;

        case 'reserve_guard_dispatch':
          // Tests actual GuardedTransfersTransport dispatch path to reserve budgets across process
          if (guardStatePath.isEmpty) throw ArgumentError('Missing --guard-state-path');
          final workerLogger = HarnessAuditLog();

          // 1. Explicit new-run initialization (rejects existing file)
          final state = GuardedTransportState.initializeNewRun(
            filePath: guardStatePath,
            runId: runId,
          );

          final countingDownstream = CountingRecordingHttpClient();
          final guard = GuardedTransfersTransport(
            state: state,
            downstream: countingDownstream,
            logger: workerLogger,
          );

          // 2. Dispatch 2 approved transfer creates through the real guard
          final trf1 = '44440000-0000-4000-8000-000000000001';
          final line1 = '55550000-0000-4000-8000-000000000001';
          final trf2 = '44440000-0000-4000-8000-000000000002';
          final line2 = '55550000-0000-4000-8000-000000000002';

          final reqCreate1 = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rpc/create_stock_transfer'));
          reqCreate1.headers['content-type'] = 'application/json';
          reqCreate1.body = jsonEncode({
            'p_business_id': pilotBizId,
            'p_source_location_id': pilotWarehouseLocId,
            'p_destination_location_id': pilotFlagshipLocId,
            'p_status': 'draft',
            'p_lines': [
              {
                'variant_id': pilotVariantId,
                'product_name': pilotProductName,
                'sku': pilotSku,
                'quantity': 5,
              }
            ],
          });
          await guard.send(reqCreate1);
          state.runOwnedTransferIds.add(trf1);
          state.runOwnedLineIds.add(line1);

          final reqCreate2 = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rpc/create_stock_transfer'));
          reqCreate2.headers['content-type'] = 'application/json';
          reqCreate2.body = jsonEncode({
            'p_business_id': pilotBizId,
            'p_source_location_id': pilotWarehouseLocId,
            'p_destination_location_id': pilotFlagshipLocId,
            'p_status': 'draft',
            'p_lines': [
              {
                'variant_id': pilotVariantId,
                'product_name': pilotProductName,
                'sku': pilotSku,
                'quantity': 5,
              }
            ],
          });
          await guard.send(reqCreate2);
          state.runOwnedTransferIds.add(trf2);
          state.runOwnedLineIds.add(line2);

          // 3. Dispatch 1 approved shipment (5 units)
          final reqShip = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rpc/ship_stock_transfer'));
          reqShip.headers['content-type'] = 'application/json';
          reqShip.body = jsonEncode({
            'p_business_id': pilotBizId,
            'p_transfer_id': trf1,
          });
          await guard.send(reqShip);

          // 4. Dispatch 1 approved receipt (4 units)
          final reqReceive = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rpc/receive_stock_transfer'));
          reqReceive.headers['content-type'] = 'application/json';
          reqReceive.body = jsonEncode({
            'p_business_id': pilotBizId,
            'p_transfer_id': trf1,
            'p_lines': [{'line_id': line1, 'received_quantity': 4}],
          });
          await guard.send(reqReceive);

          // 5. Dispatch 1 approved recovery (1 unit)
          final workerReqUuid = 'c7499482-0004-4a21-9876-000000000004';
          final reqRecovery = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rpc/recover_resolved_transfer_stock'));
          reqRecovery.headers['content-type'] = 'application/json';
          reqRecovery.body = jsonEncode({
            'p_business_id': pilotBizId,
            'p_transfer_id': trf1,
            'p_line_id': line1,
            'p_request_id': workerReqUuid,
            'p_quantity': 1,
            'p_recovery_notes': canonicalRecoveryNotes,
          });
          await guard.send(reqRecovery);

          // Persist the saturated state
          state.persistSync();

          if (snapshotFile.isNotEmpty) {
            File(snapshotFile).writeAsStringSync(File(guardStatePath).readAsStringSync(), flush: true);
          }

          result['success'] = true;
          result['action'] = 'reserve_guard_dispatch';
          result['downstream_calls'] = countingDownstream.callCount;
          result['reserved_transfers'] = state.reservedTransfers;
          result['reserved_shipped_units'] = state.reservedShippedUnits;
          result['reserved_received_units'] = state.reservedReceivedUnits;
          result['reserved_recovered_units'] = state.reservedRecoveredUnits;
          result['run_owned_transfers_count'] = state.runOwnedTransferIds.length;
          result['recovery_bindings_count'] = state.recoveryPayloadsByRequestId.length;
          break;

        case 'verify_durable_budget_blocked':
          // Reboots into a fresh process and attempts over-budget operations through real guard
          if (guardStatePath.isEmpty) throw ArgumentError('Missing --guard-state-path');
          final workerLogger = HarnessAuditLog();

          // 1. Reload existing run fail-closed (rejects missing, invalid counters, mismatched run ID)
          final reloadedState = GuardedTransportState.reloadExistingRun(
            filePath: guardStatePath,
            expectedRunId: runId,
          );

          final countingDownstream = CountingRecordingHttpClient();
          final guard = GuardedTransfersTransport(
            state: reloadedState,
            downstream: countingDownstream,
            logger: workerLogger,
          );

          // 2. Attempt over-budget transfer creation through guard dispatch path
          bool createBlocked = false;
          try {
            final reqCreate = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rpc/create_stock_transfer'));
            reqCreate.headers['content-type'] = 'application/json';
            reqCreate.body = jsonEncode({
              'p_business_id': pilotBizId,
              'p_source_location_id': pilotWarehouseLocId,
              'p_destination_location_id': pilotFlagshipLocId,
              'p_status': 'draft',
              'p_lines': [
                {
                  'variant_id': pilotVariantId,
                  'product_name': pilotProductName,
                  'sku': pilotSku,
                  'quantity': 5,
                }
              ],
            });
            await guard.send(reqCreate);
          } catch (e) {
            if (e is BudgetExceededException || e.toString().contains('BudgetExceededException')) {
              createBlocked = true;
            } else {
              rethrow;
            }
          }
          if (!createBlocked) {
            throw StateError('Over-budget transfer create was NOT blocked by guard!');
          }
          if (countingDownstream.callCount != 0) {
            throw StateError('Downstream was called on blocked create! (calls: ${countingDownstream.callCount})');
          }

          // 3. Attempt over-budget shipment through guard dispatch path
          bool shipBlocked = false;
          try {
            final reqShip = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rpc/ship_stock_transfer'));
            reqShip.headers['content-type'] = 'application/json';
            reqShip.body = jsonEncode({
              'p_business_id': pilotBizId,
              'p_transfer_id': '44440000-0000-4000-8000-000000000001',
            });
            await guard.send(reqShip);
          } catch (e) {
            if (e is BudgetExceededException || e.toString().contains('BudgetExceededException')) {
              shipBlocked = true;
            }
          }
          if (!shipBlocked) {
            throw StateError('Over-budget shipment was NOT blocked by guard!');
          }
          if (countingDownstream.callCount != 0) {
            throw StateError('Downstream was called on blocked shipment! (calls: ${countingDownstream.callCount})');
          }

          // 4. Attempt unbudgeted recovery through guard dispatch path
          bool recoveryBlocked = false;
          try {
            final reqRec = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rpc/recover_resolved_transfer_stock'));
            reqRec.headers['content-type'] = 'application/json';
            reqRec.body = jsonEncode({
              'p_business_id': pilotBizId,
              'p_transfer_id': '44440000-0000-4000-8000-000000000001',
              'p_line_id': '55550000-0000-4000-8000-000000000001',
              'p_request_id': 'c7499482-9999-4a21-9876-000000000099', // New UUID not in bindings
              'p_quantity': 1,
              'p_recovery_notes': 'Unapproved recovery attempt',
            });
            await guard.send(reqRec);
          } catch (e) {
            if (e is BudgetExceededException || e.toString().contains('BudgetExceededException')) {
              recoveryBlocked = true;
            }
          }
          if (!recoveryBlocked) {
            throw StateError('Over-budget recovery was NOT blocked by guard!');
          }
          if (countingDownstream.callCount != 0) {
            throw StateError('Downstream was called on blocked recovery! (calls: ${countingDownstream.callCount})');
          }

          if (snapshotFile.isNotEmpty) {
            File(snapshotFile).writeAsStringSync(File(guardStatePath).readAsStringSync(), flush: true);
          }

          result['success'] = true;
          result['action'] = 'verify_durable_budget_blocked';
          result['durable_budget_blocked'] = true;
          result['create_blocked'] = createBlocked;
          result['ship_blocked'] = shipBlocked;
          result['recovery_blocked'] = recoveryBlocked;
          result['downstream_calls'] = countingDownstream.callCount; // Strictly 0
          result['loaded_transfers'] = reloadedState.reservedTransfers;
          result['loaded_received_units'] = reloadedState.reservedReceivedUnits;
          break;

        case 'test_deleted_guard_state':
          if (guardStatePath.isEmpty) throw ArgumentError('Missing --guard-state-path');
          bool caughtDeleted = false;
          try {
            GuardedTransportState.reloadExistingRun(
              filePath: guardStatePath,
              expectedRunId: runId,
            );
          } catch (e) {
            if (e is SecurityGuardStateException || e.toString().contains('SecurityGuardStateException')) {
              caughtDeleted = true;
              result['error_message'] = e.toString();
            }
          }
          if (!caughtDeleted) {
            throw StateError('Deleted guard state failed to throw SecurityGuardStateException!');
          }
          result['success'] = true;
          result['deleted_state_rejected'] = true;
          break;

        case 'test_incomplete_guard_state':
          if (guardStatePath.isEmpty) throw ArgumentError('Missing --guard-state-path');
          // Write syntactically valid JSON missing required fields
          File(guardStatePath).writeAsStringSync('{"version": 1, "run_id": "$runId"}', flush: true);
          if (snapshotFile.isNotEmpty) {
            File(snapshotFile).writeAsStringSync(File(guardStatePath).readAsStringSync(), flush: true);
          }
          bool caughtIncomplete = false;
          try {
            GuardedTransportState.reloadExistingRun(
              filePath: guardStatePath,
              expectedRunId: runId,
            );
          } catch (e) {
            if (e is SecurityGuardStateException || e.toString().contains('SecurityGuardStateException')) {
              caughtIncomplete = true;
              result['error_message'] = e.toString();
            }
          }
          if (!caughtIncomplete) {
            throw StateError('Incomplete guard state failed to throw SecurityGuardStateException!');
          }
          result['success'] = true;
          result['incomplete_state_rejected'] = true;
          break;

        case 'test_corrupt_guard_state':
          if (guardStatePath.isEmpty) throw ArgumentError('Missing --guard-state-path');
          // Write corrupt invalid JSON
          File(guardStatePath).writeAsStringSync('{"version": 1, "corrupted_syntax": [', flush: true);
          if (snapshotFile.isNotEmpty) {
            File(snapshotFile).writeAsStringSync(File(guardStatePath).readAsStringSync(), flush: true);
          }
          bool caughtCorrupt = false;
          try {
            GuardedTransportState.reloadExistingRun(
              filePath: guardStatePath,
              expectedRunId: runId,
            );
          } catch (e) {
            if (e is SecurityGuardStateException || e.toString().contains('SecurityGuardStateException')) {
              caughtCorrupt = true;
              result['error_message'] = e.toString();
            }
          }
          if (!caughtCorrupt) {
            throw StateError('Corrupt guard state failed to throw SecurityGuardStateException!');
          }
          result['success'] = true;
          result['corrupt_state_rejected'] = true;
          break;

        case 'read_ops':
          final ops = store.getUnresolvedOperations(
            businessId: bizId,
            userId: userId,
          );
          result['success'] = true;
          result['count'] = ops.length;
          result['operations'] = ops.map((o) => {
            'operation_id': o.operationId,
            'business_id': o.businessId,
            'user_id': o.userId,
            'operation_type': o.operationType,
            'transfer_id': o.transferId,
            'status': o.status,
            'recovery_request_id': o.recoveryRequestId,
            'payload': o.payload,
          }).toList();
          break;

        default:
          throw ArgumentError('Unknown worker action: $action');
      }
    } catch (e, st) {
      result['success'] = false;
      result['error'] = e.toString();
      result['stack'] = st.toString();
      rethrow;
    } finally {
      final outStr = const JsonEncoder.withIndent('  ').convert(result);
      stdout.writeln(outStr);
      if (resultFile.isNotEmpty) {
        try {
          File(resultFile).writeAsStringSync(outStr, flush: true);
        } catch (_) {}
      }
    }
  });
}
