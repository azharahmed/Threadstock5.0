import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/inventory/data/pending_stock_operation_store.dart';

void main() {
  late Directory tempDir;
  late String storageFilePath;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('threadstock_durability_test_');
    storageFilePath = '${tempDir.path}${Platform.pathSeparator}pending_stock_operations.json';
    PendingStockOperationStore.customStorageFilePathForTesting = storageFilePath;
    PendingStockOperationStore.clearForTesting();
  });

  tearDown(() {
    PendingStockOperationStore.clearForTesting();
    PendingStockOperationStore.customStorageFilePathForTesting = null;
    try {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    } catch (_) {}
  });

  PendingStockOperation createSampleOp({
    String opId = 'op-uuid-1111',
    String businessId = 'biz-001',
    String userId = 'user-001',
    String locationId = 'loc-001',
    String variantId = 'var-001',
    int delta = 10,
    String reason = 'Routine cycle adjustment',
    String status = 'in_flight',
  }) {
    return PendingStockOperation(
      operationId: opId,
      businessId: businessId,
      userId: userId,
      locationId: locationId,
      variantId: variantId,
      quantityDelta: delta,
      expectedCurrentQty: 50,
      reason: reason,
      dispatchedAt: DateTime.now(),
      status: status,
    );
  }

  group('CHECK 2 — ATOMIC LOCAL RECOVERY STORAGE CASES A-J', () {
    test('Case A: Normal durable write and reload', () async {
      final store = PendingStockOperationStore.instance;
      final op = createSampleOp();

      await store.recordInFlight(op);
      expect(File(storageFilePath).existsSync(), isTrue);

      // Simulate cold process exit and relaunch
      store.simulateProcessRestart();

      final reloaded = store.getOperationById(op.operationId);
      expect(reloaded, isNotNull);
      expect(reloaded!.operationId, equals(op.operationId));
      expect(reloaded.businessId, equals(op.businessId));
      expect(reloaded.quantityDelta, equals(op.quantityDelta));
      expect(reloaded.reason, equals(op.reason));
      // In-flight op on restart transitions safely to outcome_uncertain
      expect(reloaded.status, equals(PendingOperationStatus.outcomeUncertain));
    });

    test('Case B: Application exits immediately after a completed local write', () async {
      final store = PendingStockOperationStore.instance;
      final op = createSampleOp(opId: 'op-b-2222', delta: -7, reason: 'Damaged item write-off');

      await store.recordInFlight(op);

      // Verify file is immediately flushed to disk before any subsequent action
      final file = File(storageFilePath);
      expect(file.existsSync(), isTrue);
      final raw = file.readAsStringSync();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      expect(decoded.containsKey('op-b-2222'), isTrue);
      expect(decoded['op-b-2222']['quantityDelta'], equals(-7));

      // Simulate abrupt exit
      store.simulateProcessRestart();
      final restored = store.getOperationById('op-b-2222');
      expect(restored, isNotNull);
      expect(restored!.quantityDelta, equals(-7));
    });

    test('Case C: Application terminates between temporary-file creation and final replacement', () async {
      final store = PendingStockOperationStore.instance;
      final tmpFile = File('$storageFilePath.tmp');

      // Prepare an interrupted .tmp file containing op-c-3333
      final opC = createSampleOp(opId: 'op-c-3333', delta: 15);
      final data = {opC.operationId: opC.toJson()};
      tmpFile.writeAsStringSync(jsonEncode(data), flush: true);

      // Primary file does not exist yet (interrupted before rename)
      expect(File(storageFilePath).existsSync(), isFalse);

      // Process restart should inspect and promote .tmp
      store.simulateProcessRestart();

      final recovered = store.getOperationById('op-c-3333');
      expect(recovered, isNotNull);
      expect(recovered!.operationId, equals('op-c-3333'));
      expect(recovered.quantityDelta, equals(15));
      expect(File(storageFilePath).existsSync(), isTrue);
    });

    test('Case D: Primary JSON is corrupted but backup is current', () async {
      final store = PendingStockOperationStore.instance;
      final op1 = createSampleOp(opId: 'op-d-4444', delta: 25);

      // First write creates the primary file
      await store.recordInFlight(op1);

      // Second write creates/updates the backup from the valid primary file
      final op2 = createSampleOp(opId: 'op-d-5555', delta: 30);
      await store.recordInFlight(op2);

      final bakFile = File('$storageFilePath.bak');
      expect(bakFile.existsSync(), isTrue);

      // Corrupt primary JSON file
      final primaryFile = File(storageFilePath);
      primaryFile.writeAsStringSync('{ INVALID CORRUPTED JSON <<< >>>', flush: true);

      // Restart store
      store.simulateProcessRestart();

      expect(store.hasStorageCorruption, isTrue);
      expect(store.wasRecoveredFromBackup, isTrue);
      expect(store.storageRecoveryNotice, contains('Recovered from local backup copy'));

      final recovered = store.getOperationById('op-d-4444');
      expect(recovered, isNotNull);
      expect(recovered!.quantityDelta, equals(25));
    });

    test('Case E: Primary JSON is corrupted but backup is older and .tmp has newer op', () async {
      final store = PendingStockOperationStore.instance;
      final opOlder = createSampleOp(opId: 'op-e-older', delta: 5);
      final opNewer = createSampleOp(opId: 'op-e-newer', delta: 8);

      // Write older op to backup
      final bakFile = File('$storageFilePath.bak');
      bakFile.writeAsStringSync(jsonEncode({opOlder.operationId: opOlder.toJson()}), flush: true);

      // Newer op was written to .tmp before crash
      final tmpFile = File('$storageFilePath.tmp');
      tmpFile.writeAsStringSync(jsonEncode({opNewer.operationId: opNewer.toJson()}), flush: true);

      // Primary file corrupted
      final primaryFile = File(storageFilePath);
      primaryFile.writeAsStringSync('MALFORMED_HEADER_DATA', flush: true);

      // Restart store
      store.simulateProcessRestart();

      // Store merges newer op from .tmp with backup
      final recoveredNewer = store.getOperationById('op-e-newer');
      expect(recoveredNewer, isNotNull);
      expect(recoveredNewer!.quantityDelta, equals(8));
    });

    test('Case F: Both primary and backup are unavailable or corrupted (Fatal Fail-Closed)', () async {
      final store = PendingStockOperationStore.instance;

      final primaryFile = File(storageFilePath);
      primaryFile.writeAsStringSync('{{{ BAD JSON 1', flush: true);

      final bakFile = File('$storageFilePath.bak');
      bakFile.writeAsStringSync('{{{ BAD JSON 2', flush: true);

      // Restart store
      store.simulateProcessRestart();

      expect(store.hasFatalStorageCorruption, isTrue);
      expect(store.storageRecoveryNotice, contains('CRITICAL'));

      // Fail-closed invariant: recordInFlight MUST throw FileSystemException
      expect(
        () => store.recordInFlight(createSampleOp(opId: 'op-f-blocked')),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('Case G: Two independent pending operations are written concurrently', () async {
      final store = PendingStockOperationStore.instance;
      final op1 = createSampleOp(opId: 'op-g-1', delta: 3);
      final op2 = createSampleOp(opId: 'op-g-2', delta: -4);

      await Future.wait([
        store.recordInFlight(op1),
        store.recordInFlight(op2),
      ]);

      store.simulateProcessRestart();

      expect(store.getOperationById('op-g-1'), isNotNull);
      expect(store.getOperationById('op-g-2'), isNotNull);
      expect(store.getOperationById('op-g-1')!.quantityDelta, equals(3));
      expect(store.getOperationById('op-g-2')!.quantityDelta, equals(-4));
    });

    test('Case H: One operation resolves while another remains uncertain', () async {
      final store = PendingStockOperationStore.instance;
      final op1 = createSampleOp(opId: 'op-h-resolved', delta: 12);
      final op2 = createSampleOp(opId: 'op-h-uncertain', delta: -2);

      await store.recordInFlight(op1);
      await store.recordInFlight(op2);

      await store.markResolved(op1.operationId, isReplay: false);
      await store.markUncertain(op2.operationId, error: 'Socket drop');

      store.simulateProcessRestart();

      final r1 = store.getOperationById(op1.operationId);
      final r2 = store.getOperationById(op2.operationId);

      expect(r1, isNotNull);
      expect(r1!.status, equals(PendingOperationStatus.confirmedPosted));
      expect(r2, isNotNull);
      expect(r2!.status, equals(PendingOperationStatus.outcomeUncertain));
      expect(r2.errorDetails, equals('Socket drop'));
    });

    test('Case I: Disk write is denied (Fail-closed pre-dispatch)', () async {
      // Create a regular file and use it as a parent directory path — guaranteed
      // to throw FileSystemException across Windows, Linux, and macOS.
      final blocker = File(
        '${tempDir.path}${Platform.pathSeparator}not_a_directory_blocker',
      )..writeAsStringSync('blocker');
      final unwritablePath =
          '${blocker.path}${Platform.pathSeparator}pending.json';
      PendingStockOperationStore.customStorageFilePathForTesting = unwritablePath;
      PendingStockOperationStore.instance.simulateProcessRestart();

      expect(
        () => PendingStockOperationStore.instance.recordInFlight(createSampleOp(opId: 'op-i-blocked')),
        throwsA(isA<FileSystemException>()),
      );
    });

    test('Case J: User/business context changes after restart (Tenant Isolation)', () async {
      final store = PendingStockOperationStore.instance;
      final opBizA = createSampleOp(opId: 'op-j-bizA', businessId: 'biz-A', userId: 'user-1', variantId: 'v1');
      final opBizB = createSampleOp(opId: 'op-j-bizB', businessId: 'biz-B', userId: 'user-2', variantId: 'v1');

      await store.recordInFlight(opBizA);
      await store.recordInFlight(opBizB);

      store.simulateProcessRestart();

      // Query for Business A
      final listA = store.getAllUnresolved(businessId: 'biz-A', userId: 'user-1');
      expect(listA.length, equals(1));
      expect(listA.first.operationId, equals('op-j-bizA'));

      // Query for Business B
      final listB = store.getAllUnresolved(businessId: 'biz-B', userId: 'user-2');
      expect(listB.length, equals(1));
      expect(listB.first.operationId, equals('op-j-bizB'));

      // Variant-level query for Business A does not leak Business B
      final varA = store.getUnresolvedForVariant(
        businessId: 'biz-A',
        userId: 'user-1',
        locationId: 'loc-001',
        variantId: 'v1',
      );
      expect(varA.length, equals(1));
      expect(varA.first.businessId, equals('biz-A'));
    });
  });
}
