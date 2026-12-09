@Timeout(Duration(minutes: 2))
library;

// ==============================================================================
// ThreadStock 5.0 — Transfers Stage 4: Actual Distinct-Process Verification
// Target: test/transfers_stage4_cross_process_worker_test.dart
// Launches separate OS processes against a unique temporary journal.
// Uses synchronization to establish overlapping attempts.
// Asserts distinct PIDs, exit codes, process outputs, and final disk contents.
// ==============================================================================

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

class WorkerResult {
  final int pid;
  final int exitCode;
  final String stdout;
  final String stderr;

  WorkerResult({
    required this.pid,
    required this.exitCode,
    required this.stdout,
    required this.stderr,
  });
}

void main() {
  final tempDir = Directory('${Directory.systemTemp.path}/ts_stage4_cross_proc_${DateTime.now().millisecondsSinceEpoch}');

  final flutterBin = Platform.isWindows
      ? (Platform.environment['FLUTTER_ROOT'] != null
          ? '${Platform.environment['FLUTTER_ROOT']}\\bin\\flutter.bat'
          : 'flutter.bat')
      : 'flutter';

  setUpAll(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
    tempDir.createSync(recursive: true);
  });

  tearDownAll(() {
    if (tempDir.existsSync()) {
      try {
        tempDir.deleteSync(recursive: true);
      } catch (_) {}
    }
  });

  Future<WorkerResult> runWorkerProcess({
    required String testName,
    required String journalPath,
    required String action,
    String? resultFile,
    String? readyFile,
    String? gateFile,
    String? cacheLoadedFile,
    String? opId,
    String? bizId,
    String? userId,
    String? transferId,
    String? lineId,
    String? reqId,
    String? opType,
    String? payloadJson,
    int holdMs = 0,
    int qty = 5,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    final args = <String>[
      'test',
      '--no-pub',
      'test/transfers_stage4_cross_process_worker.dart',
      '--dart-define=WORKER_ACTION=$action',
      '--dart-define=JOURNAL_PATH=$journalPath',
      if (resultFile != null) '--dart-define=RESULT_FILE=$resultFile',
      if (readyFile != null) '--dart-define=READY_FILE=$readyFile',
      if (gateFile != null) '--dart-define=GATE_FILE=$gateFile',
      if (cacheLoadedFile != null) '--dart-define=CACHE_LOADED_FILE=$cacheLoadedFile',
      if (opId != null) '--dart-define=OP_ID=$opId',
      if (bizId != null) '--dart-define=BIZ_ID=$bizId',
      if (userId != null) '--dart-define=USER_ID=$userId',
      if (transferId != null) '--dart-define=TRANSFER_ID=$transferId',
      if (lineId != null) '--dart-define=LINE_ID=$lineId',
      if (reqId != null) '--dart-define=REQ_ID=$reqId',
      if (opType != null) '--dart-define=OP_TYPE=$opType',
      if (payloadJson != null) '--dart-define=PAYLOAD_JSON=$payloadJson',
      if (holdMs > 0) '--dart-define=HOLD_MS=$holdMs',
      '--dart-define=QTY=$qty',
    ];

    final process = await Process.start(flutterBin, args);
    final workerPid = process.pid;
    final stdoutBuffer = StringBuffer();
    final stderrBuffer = StringBuffer();

    process.stdout.transform(utf8.decoder).listen((data) => stdoutBuffer.write(data));
    process.stderr.transform(utf8.decoder).listen((data) => stderrBuffer.write(data));

    try {
      final code = await process.exitCode.timeout(timeout, onTimeout: () {
        process.kill(ProcessSignal.sigkill);
        throw TimeoutException('Worker process PID $workerPid ($testName) timed out after ${timeout.inSeconds}s (failing closed).');
      });
      return WorkerResult(
        pid: workerPid,
        exitCode: code,
        stdout: stdoutBuffer.toString(),
        stderr: stderrBuffer.toString(),
      );
    } catch (e) {
      process.kill(ProcessSignal.sigkill);
      rethrow;
    }
  }

  Future<void> waitForReadyFiles(List<String> readyFiles, {Duration timeout = const Duration(seconds: 60)}) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      if (readyFiles.every((f) => File(f).existsSync())) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    // FAIL CLOSED: If any worker failed to signal readiness, fail the test immediately!
    for (final f in readyFiles) {
      expect(File(f).existsSync(), isTrue, reason: 'Worker failed to signal readiness at $f within timeout (failing closed)');
    }
  }

  group('STAGE 4 DISTINCT OS PROCESS VERIFICATION', () {
    const testBizId = '11111111-1111-1111-1111-111111111111';
    const testUserIdA = 'user-00000000-0000-4000-8000-000000000001';
    const testUserIdB = 'user-00000000-0000-4000-8000-000000000002';

    // --------------------------------------------------------------------------
    // 1. Independent writes both survive
    // --------------------------------------------------------------------------
    test('1. Independent writes both survive across concurrent distinct OS processes', () async {
      final caseDir = Directory('${tempDir.path}/case1')..createSync(recursive: true);
      final journalPath = '${caseDir.path}/shared_journal.json';
      final resultA = '${caseDir.path}/res_a.json';
      final resultB = '${caseDir.path}/res_b.json';
      final readyA = '${caseDir.path}/ready_a.txt';
      final readyB = '${caseDir.path}/ready_b.txt';
      final gateFile = '${caseDir.path}/gate.txt';

      const opIdA = '00000004-aaaa-4000-a000-000000000001';
      const opIdB = '00000004-bbbb-4000-b000-000000000002';

      // Launch Process A (Worker A) asynchronously
      final procAFuture = runWorkerProcess(
        testName: 'Worker A',
        journalPath: journalPath,
        action: 'independent_write',
        resultFile: resultA,
        readyFile: readyA,
        gateFile: gateFile,
        opId: opIdA,
        bizId: testBizId,
        userId: testUserIdA,
        transferId: '00000000-0000-4000-8000-000000000001',
        holdMs: 200,
      );

      // Launch Process B (Worker B) asynchronously
      final procBFuture = runWorkerProcess(
        testName: 'Worker B',
        journalPath: journalPath,
        action: 'independent_write',
        resultFile: resultB,
        readyFile: readyB,
        gateFile: gateFile,
        opId: opIdB,
        bizId: testBizId,
        userId: testUserIdB,
        transferId: '00000000-0000-4000-8000-000000000002',
        holdMs: 200,
      );

      // Wait for both processes to signal readiness (Fail closed)
      await waitForReadyFiles([readyA, readyB]);

      // Open synchronization barrier so both execute overlapping attempts
      File(gateFile).writeAsStringSync('GO', flush: true);

      final resA = await procAFuture;
      final resB = await procBFuture;

      expect(resA.exitCode, 0, reason: 'Process A must exit cleanly. Stdout: ${resA.stdout}\nStderr: ${resA.stderr}');
      expect(resB.exitCode, 0, reason: 'Process B must exit cleanly. Stdout: ${resB.stdout}\nStderr: ${resB.stderr}');

      expect(File(resultA).existsSync(), isTrue);
      expect(File(resultB).existsSync(), isTrue);

      final dataA = jsonDecode(File(resultA).readAsStringSync()) as Map<String, dynamic>;
      final dataB = jsonDecode(File(resultB).readAsStringSync()) as Map<String, dynamic>;

      final pidA = dataA['pid'] as int;
      final pidB = dataB['pid'] as int;

      // Assert distinct OS PIDs
      expect(pidA, isPositive);
      expect(pidB, isPositive);
      expect(pidA != pidB, isTrue, reason: 'Process A (PID $pidA) and Process B (PID $pidB) must be distinct OS processes');

      // Assert final disk contents: BOTH operations survive in the shared journal
      final diskFile = File(journalPath);
      expect(diskFile.existsSync(), isTrue);
      final diskJson = jsonDecode(diskFile.readAsStringSync()) as Map<String, dynamic>;

      expect(diskJson.containsKey(opIdA), isTrue, reason: 'Op A must survive on disk');
      expect(diskJson.containsKey(opIdB), isTrue, reason: 'Op B must survive on disk');
    });

    // --------------------------------------------------------------------------
    // 2. Same actor, same transfer: competing action blocked
    // --------------------------------------------------------------------------
    test('2. Same actor, same transfer: competing action blocked across distinct processes', () async {
      final caseDir = Directory('${tempDir.path}/case2')..createSync(recursive: true);
      final journalPath = '${caseDir.path}/shared_journal.json';
      final resultA = '${caseDir.path}/res_a.json';
      final resultB = '${caseDir.path}/res_b.json';
      final readyA = '${caseDir.path}/ready_a.txt';
      final readyB = '${caseDir.path}/ready_b.txt';
      final gateA = '${caseDir.path}/gate_a.txt';
      final gateB = '${caseDir.path}/gate_b.txt';

      const transferId = '00000000-0000-4000-8000-000000000010';
      const opIdA = '00000004-aaaa-4000-a000-000000000011';
      const opIdB = '00000004-bbbb-4000-b000-000000000012';

      // Process A records initial in-flight operation and holds lock
      final procAFuture = runWorkerProcess(
        testName: 'Process A initial write',
        journalPath: journalPath,
        action: 'record',
        resultFile: resultA,
        readyFile: readyA,
        gateFile: gateA,
        opId: opIdA,
        bizId: testBizId,
        userId: testUserIdA,
        transferId: transferId,
        holdMs: 300,
      );

      await waitForReadyFiles([readyA]);
      File(gateA).writeAsStringSync('GO_A', flush: true);

      // Process B (same actor, same transfer) attempts competing write
      final procBFuture = runWorkerProcess(
        testName: 'Process B competing write',
        journalPath: journalPath,
        action: 'record',
        resultFile: resultB,
        readyFile: readyB,
        gateFile: gateB,
        opId: opIdB,
        bizId: testBizId,
        userId: testUserIdA,
        transferId: transferId,
      );

      await waitForReadyFiles([readyB]);
      File(gateB).writeAsStringSync('GO_B', flush: true);

      final resA = await procAFuture;
      final resB = await procBFuture;

      expect(resA.exitCode, 0);
      // Competing write must fail
      expect(resB.exitCode, isNot(0), reason: 'Competing action on same transfer must be blocked');

      final dataA = jsonDecode(File(resultA).readAsStringSync()) as Map<String, dynamic>;
      final dataB = jsonDecode(File(resultB).readAsStringSync()) as Map<String, dynamic>;

      final pidA = dataA['pid'] as int;
      final pidB = dataB['pid'] as int;
      expect(pidA != pidB, isTrue, reason: 'Must execute in distinct OS processes');

      expect(dataB['status'], 'error');
      expect(dataB['error'].toString(), contains('Concurrent operation conflict'));

      // Final disk contents: only original op exists
      final diskJson = jsonDecode(File(journalPath).readAsStringSync()) as Map<String, dynamic>;
      expect(diskJson.containsKey(opIdA), isTrue);
      expect(diskJson.containsKey(opIdB), isFalse);
    });

    // --------------------------------------------------------------------------
    // 3. Different actors, same transfer: conflict blocked without payload leakage
    // --------------------------------------------------------------------------
    test('3. Different actors, same transfer: conflict blocked without payload leakage across processes', () async {
      final caseDir = Directory('${tempDir.path}/case3')..createSync(recursive: true);
      final journalPath = '${caseDir.path}/shared_journal.json';
      final resultA = '${caseDir.path}/res_a.json';
      final resultB = '${caseDir.path}/res_b.json';
      final readyA = '${caseDir.path}/ready_a.txt';
      final readyB = '${caseDir.path}/ready_b.txt';
      final gateA = '${caseDir.path}/gate_a.txt';
      final gateB = '${caseDir.path}/gate_b.txt';

      const transferId = '00000000-0000-4000-8000-000000000020';
      const opIdA = '00000004-aaaa-4000-a000-000000000021';
      const opIdB = '00000004-bbbb-4000-b000-000000000022';
      const sensitiveNote = 'CONFIDENTIAL_MARGIN_DISCOUNT_35_PERCENT';

      // Process A (Actor A) records operation with sensitive payload
      final procAFuture = runWorkerProcess(
        testName: 'Process A Actor A write',
        journalPath: journalPath,
        action: 'record',
        resultFile: resultA,
        readyFile: readyA,
        gateFile: gateA,
        opId: opIdA,
        bizId: testBizId,
        userId: testUserIdA,
        transferId: transferId,
        payloadJson: jsonEncode({'private_notes': sensitiveNote, 'margin': 35}),
        holdMs: 300,
      );

      await waitForReadyFiles([readyA]);
      File(gateA).writeAsStringSync('GO_A', flush: true);

      // Process B (Actor B) attempts operation on same transfer
      final procBFuture = runWorkerProcess(
        testName: 'Process B Actor B write',
        journalPath: journalPath,
        action: 'record',
        resultFile: resultB,
        readyFile: readyB,
        gateFile: gateB,
        opId: opIdB,
        bizId: testBizId,
        userId: testUserIdB,
        transferId: transferId,
      );

      await waitForReadyFiles([readyB]);
      File(gateB).writeAsStringSync('GO_B', flush: true);

      final resA = await procAFuture;
      final resB = await procBFuture;

      expect(resA.exitCode, 0);
      expect(resB.exitCode, isNot(0));

      final dataA = jsonDecode(File(resultA).readAsStringSync()) as Map<String, dynamic>;
      final dataB = jsonDecode(File(resultB).readAsStringSync()) as Map<String, dynamic>;

      final pidA = dataA['pid'] as int;
      final pidB = dataB['pid'] as int;
      expect(pidA != pidB, isTrue);

      final errorMsg = dataB['error'].toString();
      expect(errorMsg, contains('Concurrent actor conflict'));
      expect(errorMsg, isNot(contains(sensitiveNote)), reason: 'Foreign payload must never leak to conflicting actor');
      expect(errorMsg, isNot(contains(testUserIdA)), reason: 'Foreign actor identity must not leak');
    });

    // --------------------------------------------------------------------------
    // 4. Recovery replacement UUID blocked
    // --------------------------------------------------------------------------
    test('4. Recovery replacement UUID blocked across distinct processes', () async {
      final caseDir = Directory('${tempDir.path}/case4')..createSync(recursive: true);
      final journalPath = '${caseDir.path}/shared_journal.json';
      final resultA = '${caseDir.path}/res_a.json';
      final resultB = '${caseDir.path}/res_b.json';

      const transferId = '00000000-0000-4000-8000-000000000030';
      const lineId = 'line-00000000-0000-4000-8000-000000000030';
      const initialReqId = 'c7499482-0001-4a21-9876-000000000031';
      const bypassReqId = 'c7499482-0002-4a21-9876-000000000032';

      // Process A records initial recovery
      final resA = await runWorkerProcess(
        testName: 'Process A initial recovery',
        journalPath: journalPath,
        action: 'record',
        resultFile: resultA,
        opId: initialReqId,
        bizId: testBizId,
        userId: testUserIdA,
        transferId: transferId,
        lineId: lineId,
        reqId: initialReqId,
        opType: 'recovery',
        qty: 5,
      );
      expect(resA.exitCode, 0);

      // Process B attempts recovery on same line with replacement UUID
      final resB = await runWorkerProcess(
        testName: 'Process B replacement recovery',
        journalPath: journalPath,
        action: 'record',
        resultFile: resultB,
        opId: bypassReqId,
        bizId: testBizId,
        userId: testUserIdA,
        transferId: transferId,
        lineId: lineId,
        reqId: bypassReqId,
        opType: 'recovery',
        qty: 5,
      );

      expect(resB.exitCode, isNot(0));

      final dataA = jsonDecode(File(resultA).readAsStringSync()) as Map<String, dynamic>;
      final dataB = jsonDecode(File(resultB).readAsStringSync()) as Map<String, dynamic>;

      final pidA = dataA['pid'] as int;
      final pidB = dataB['pid'] as int;
      expect(pidA != pidB, isTrue);

      expect(dataB['error'].toString(), contains('Replacement recovery UUID rejected'));
      expect(dataB['error'].toString(), contains(initialReqId));

      final diskJson = jsonDecode(File(journalPath).readAsStringSync()) as Map<String, dynamic>;
      expect(diskJson.containsKey(initialReqId), isTrue);
      expect(diskJson.containsKey(bypassReqId), isFalse);
    });

    // --------------------------------------------------------------------------
    // 5. Original unresolved intent survives a distinct-process restart
    // --------------------------------------------------------------------------
    test('5. Original unresolved intent survives a distinct-process restart', () async {
      final caseDir = Directory('${tempDir.path}/case5')..createSync(recursive: true);
      final journalPath = '${caseDir.path}/shared_journal.json';
      final resultA = '${caseDir.path}/res_a.json';
      final resultB = '${caseDir.path}/res_b.json';

      const opIdA = '00000004-aaaa-4000-a000-000000000041';
      const transferId = '00000000-0000-4000-8000-000000000040';

      // Process A records in_flight and terminates cleanly (cold exit)
      final resA = await runWorkerProcess(
        testName: 'Process A cold exit',
        journalPath: journalPath,
        action: 'cold_exit',
        resultFile: resultA,
        opId: opIdA,
        bizId: testBizId,
        userId: testUserIdA,
        transferId: transferId,
      );
      expect(resA.exitCode, 0);

      // Process B boots brand-new OS process, loads journal from disk
      final resB = await runWorkerProcess(
        testName: 'Process B restart verification',
        journalPath: journalPath,
        action: 'verify_restart',
        resultFile: resultB,
        opId: opIdA,
      );
      expect(resB.exitCode, 0);

      final dataA = jsonDecode(File(resultA).readAsStringSync()) as Map<String, dynamic>;
      final dataB = jsonDecode(File(resultB).readAsStringSync()) as Map<String, dynamic>;

      final pidA = dataA['pid'] as int;
      final pidB = dataB['pid'] as int;
      expect(pidA != pidB, isTrue, reason: 'Cold restart must run in separate OS process');

      expect(dataB['targetFound'], isTrue);
      // In-flight operation must be automatically promoted to outcome_uncertain on restart
      expect(dataB['targetStatus'], 'outcome_uncertain');
    });

    // --------------------------------------------------------------------------
    // 6. Uncertain-create cross-process resubmission blocked with zero create RPC calls
    // --------------------------------------------------------------------------
    test('6. Uncertain-create cross-process resubmission: B loaded before A writes, B blocked with zero RPC calls', () async {
      final caseDir = Directory('${tempDir.path}/case6')..createSync(recursive: true);
      final journalPath = '${caseDir.path}/shared_journal.json';
      final resultA = '${caseDir.path}/res_a.json';
      final resultB = '${caseDir.path}/res_b.json';
      final readyB = '${caseDir.path}/ready_b.txt';
      final cacheLoadedB = '${caseDir.path}/cache_loaded_b.txt';
      final gateB = '${caseDir.path}/gate_b.txt';

      const opIdA = '00000004-aaaa-4000-a000-000000000051';
      const opIdB = '00000004-bbbb-4000-b000-000000000052';

      // 1. Start Process B FIRST. It loads its empty journal cache, signals CACHE_LOADED, and waits on gateB
      final procBFuture = runWorkerProcess(
        testName: 'Process B attempt create resubmission',
        journalPath: journalPath,
        action: 'attempt_create',
        resultFile: resultB,
        readyFile: readyB,
        cacheLoadedFile: cacheLoadedB,
        gateFile: gateB,
        opId: opIdB,
        bizId: testBizId,
        userId: testUserIdA, // Same actor and business
      );

      // 2. Wait for Process B to reach readiness and signal that cache is loaded (fail-closed)
      await waitForReadyFiles([readyB, cacheLoadedB]);
      expect(File(cacheLoadedB).existsSync(), isTrue, reason: 'Process B must signal CACHE_LOADED before Process A writes');

      // 3. Keep Process B alive while Process A records the uncertain create
      final resA = await runWorkerProcess(
        testName: 'Process A uncertain create',
        journalPath: journalPath,
        action: 'initial_create_uncertain',
        resultFile: resultA,
        opId: opIdA,
        bizId: testBizId,
        userId: testUserIdA,
      );
      expect(resA.exitCode, 0, reason: 'Process A must record uncertain create and exit 0');

      // 4. Release Process B to attempt resubmission afterward
      File(gateB).writeAsStringSync('RELEASE_B', flush: true);
      final resB = await procBFuture;
      expect(resB.exitCode, 0, reason: 'Process B must handle rejection cleanly and exit 0');

      final dataA = jsonDecode(File(resultA).readAsStringSync()) as Map<String, dynamic>;
      final dataB = jsonDecode(File(resultB).readAsStringSync()) as Map<String, dynamic>;

      final pidA = dataA['pid'] as int;
      final pidB = dataB['pid'] as int;
      expect(pidA != pidB, isTrue, reason: 'Must execute in distinct OS processes');

      // Process B loaded empty cache initially
      expect(dataB['initialOpsCount'], 0, reason: 'Process B loaded cache before Process A wrote');

      // Process B must be blocked under OS lock & fresh disk state
      expect(dataB['status'], 'blocked');
      expect(dataB['error'].toString(), contains('Unresolved create operation in flight'));
      expect(dataB['error'].toString(), contains(opIdA));

      // CRITICAL: B must perform ZERO create RPC calls! Labeled as simulated dispatch boundary.
      expect(dataB['rpcCalls'], 0, reason: 'Zero create RPC calls must be made when unresolved create is present');
      expect(dataB['dispatchBoundary'], 'simulated_dispatch_boundary');

      // Assert Process A's original intent on disk is preserved intact
      final diskFile = File(journalPath);
      expect(diskFile.existsSync(), isTrue);
      final diskJson = jsonDecode(diskFile.readAsStringSync()) as Map<String, dynamic>;
      expect(diskJson.containsKey(opIdA), isTrue);
      expect(diskJson[opIdA]['status'], 'outcome_uncertain');
    });
  });
}
