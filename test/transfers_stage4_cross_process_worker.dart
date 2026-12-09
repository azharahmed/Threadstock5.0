// ==============================================================================
// ThreadStock 5.0 — Stage 4 Distinct OS Process Worker
// Target: test/transfers_stage4_cross_process_worker.dart
// Executes specific transfer store operations inside an independent OS process.
// Captures distinct PID, execution status, errors, and writes results to disk.
// ==============================================================================

import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/transfers/data/pending_transfer_operation_store.dart';

void main() {
  test('Stage 4 Distinct OS Process Worker Invocation', () async {
    final currentPid = pid;

    const action = String.fromEnvironment('WORKER_ACTION', defaultValue: 'read_ops');
    const journalPath = String.fromEnvironment('JOURNAL_PATH', defaultValue: '');
    const resultFile = String.fromEnvironment('RESULT_FILE', defaultValue: '');
    const readyFile = String.fromEnvironment('READY_FILE', defaultValue: '');
    const gateFile = String.fromEnvironment('GATE_FILE', defaultValue: '');
    const cacheLoadedFile = String.fromEnvironment('CACHE_LOADED_FILE', defaultValue: '');

    const opId = String.fromEnvironment('OP_ID', defaultValue: '');
    const bizId = String.fromEnvironment('BIZ_ID', defaultValue: '11111111-1111-1111-1111-111111111111');
    const userId = String.fromEnvironment('USER_ID', defaultValue: 'user-00000000-0000-4000-8000-000000000001');
    const transferId = String.fromEnvironment('TRANSFER_ID', defaultValue: '');
    const lineId = String.fromEnvironment('LINE_ID', defaultValue: '');
    const reqId = String.fromEnvironment('REQ_ID', defaultValue: '');
    const opType = String.fromEnvironment('OP_TYPE', defaultValue: 'ship');
    const payloadStr = String.fromEnvironment('PAYLOAD_JSON', defaultValue: '{}');
    const holdMs = int.fromEnvironment('HOLD_MS', defaultValue: 0);
    const int qty = int.fromEnvironment('QTY', defaultValue: 5);

    if (journalPath.isEmpty) {
      fail('Worker invocation missing JOURNAL_PATH');
    }

    PendingTransferOperationStore.customStorageFilePathForTesting = journalPath;

    // Synchronization signal 1: Worker has booted in its OS process
    if (readyFile.isNotEmpty) {
      try {
        File(readyFile).writeAsStringSync('ready-$currentPid', flush: true);
      } catch (_) {}
    }

    // Synchronization barrier 2: Wait for orchestrator gate before attempting locked mutation
    // For attempt_create with cacheLoadedFile, gate waiting occurs after cache is loaded
    if (gateFile.isNotEmpty && cacheLoadedFile.isEmpty) {
      final gate = File(gateFile);
      final maxWait = DateTime.now().add(const Duration(seconds: 20));
      while (!gate.existsSync() && DateTime.now().isBefore(maxWait)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      if (!gate.existsSync()) {
        fail('Worker PID $currentPid gate timeout: gate file was never opened (failing closed).');
      }
    }

    Map<String, dynamic> payload = {};
    if (payloadStr.isNotEmpty && payloadStr != '{}') {
      try {
        payload = Map<String, dynamic>.from(jsonDecode(payloadStr) as Map);
      } catch (_) {}
    }

    final resultMap = <String, dynamic>{
      'pid': currentPid,
      'action': action,
      'status': 'unknown',
    };

    void writeResult(Map<String, dynamic> data) {
      if (resultFile.isNotEmpty) {
        try {
          File(resultFile).writeAsStringSync(jsonEncode(data), flush: true);
        } catch (_) {}
      }
    }

    try {
      switch (action) {
        case 'independent_write':
        case 'record':
          final targetOpId = opId.isNotEmpty ? opId : PendingTransferOperationStore.generateOperationId();
          await PendingTransferOperationStore.instance.recordInFlight(
            operationId: targetOpId,
            businessId: bizId,
            userId: userId,
            transferId: transferId,
            operationType: opType,
            lineId: lineId.isNotEmpty ? lineId : null,
            recoveryRequestId: reqId.isNotEmpty ? reqId : null,
            payload: payload.isNotEmpty ? payload : {'worker_pid': currentPid, 'quantity': qty},
          );

          if (holdMs > 0) {
            await Future<void>.delayed(Duration(milliseconds: holdMs));
          }

          final allOps = PendingTransferOperationStore.instance.getAllOperations();
          resultMap['status'] = 'ok';
          resultMap['operationId'] = targetOpId;
          resultMap['opsCount'] = allOps.length;
          resultMap['ops'] = allOps.map((o) => o.toJson()).toList();
          writeResult(resultMap);
          break;

        case 'initial_create_uncertain':
          // Process A records a create operation and marks it outcome_uncertain
          final targetOpId = opId.isNotEmpty ? opId : PendingTransferOperationStore.generateOperationId();
          await PendingTransferOperationStore.instance.recordInFlight(
            operationId: targetOpId,
            businessId: bizId,
            userId: userId,
            transferId: 'pending_create_$targetOpId',
            operationType: 'create',
            payload: payload.isNotEmpty ? payload : {'notes': 'uncertain create from Proc A'},
          );
          await PendingTransferOperationStore.instance.markOutcomeUncertain(targetOpId);

          resultMap['status'] = 'ok';
          resultMap['operationId'] = targetOpId;
          writeResult(resultMap);
          break;

        case 'attempt_create':
          // Process B attempts create resubmission after having loaded earlier disk state
          // Step 1: Load initial cache into memory
          final initialOps = PendingTransferOperationStore.instance.getAllOperations();
          resultMap['initialOpsCount'] = initialOps.length;

          // Step 2: Signal CACHE_LOADED to orchestrator if requested
          if (cacheLoadedFile.isNotEmpty) {
            try {
              File(cacheLoadedFile).writeAsStringSync('CACHE_LOADED_$currentPid', flush: true);
            } catch (_) {}
          }

          // Step 3: Wait for release gate while keeping Process B alive
          if (gateFile.isNotEmpty) {
            final gate = File(gateFile);
            final maxWait = DateTime.now().add(const Duration(seconds: 25));
            while (!gate.existsSync() && DateTime.now().isBefore(maxWait)) {
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
            if (!gate.existsSync()) {
              fail('Worker PID $currentPid gate timeout: gate file was never opened (failing closed).');
            }
          }

          // Step 4: Now attempt create submission
          int rpcCallsMade = 0;
          final targetOpId = opId.isNotEmpty ? opId : PendingTransferOperationStore.generateOperationId();

          try {
            await PendingTransferOperationStore.instance.recordInFlight(
              operationId: targetOpId,
              businessId: bizId,
              userId: userId,
              transferId: 'pending_create_$targetOpId',
              operationType: 'create',
              payload: payload.isNotEmpty ? payload : {'notes': 'resubmission from Proc B'},
            );
            // If persistence succeeded, simulated UI/repo dispatch boundary:
            rpcCallsMade++;
            resultMap['status'] = 'ok';
          } catch (e) {
            // Fail closed: zero RPC calls permitted on unresolved create
            resultMap['status'] = 'blocked';
            resultMap['error'] = e.toString();
          }

          // Label local counter as simulated dispatch boundary per requirement
          resultMap['rpcCalls'] = rpcCallsMade;
          resultMap['dispatchBoundary'] = 'simulated_dispatch_boundary';
          resultMap['operationId'] = targetOpId;
          writeResult(resultMap);
          break;

        case 'cold_exit':
          // Records in-flight operation and terminates process without resolving
          final targetOpId = opId.isNotEmpty ? opId : PendingTransferOperationStore.generateOperationId();
          await PendingTransferOperationStore.instance.recordInFlight(
            operationId: targetOpId,
            businessId: bizId,
            userId: userId,
            transferId: transferId,
            operationType: opType,
            payload: payload.isNotEmpty ? payload : {'worker_pid': currentPid},
          );

          resultMap['status'] = 'ok';
          resultMap['operationId'] = targetOpId;
          writeResult(resultMap);
          // Cold termination: process ends while operation is strictly in_flight
          break;

        case 'verify_restart':
          // Brand-new OS process boots against the shared journal
          final allOps = PendingTransferOperationStore.instance.getAllOperations();
          final target = allOps.where((o) => o.operationId == opId).firstOrNull;

          resultMap['status'] = 'ok';
          resultMap['targetFound'] = target != null;
          resultMap['targetStatus'] = target?.status;
          resultMap['opsCount'] = allOps.length;
          resultMap['ops'] = allOps.map((o) => o.toJson()).toList();
          writeResult(resultMap);
          break;

        default:
          throw ArgumentError('Unknown worker action: $action');
      }
    } catch (e) {
      resultMap['status'] = 'error';
      resultMap['error'] = e.toString();
      writeResult(resultMap);
      rethrow;
    }
  });
}
