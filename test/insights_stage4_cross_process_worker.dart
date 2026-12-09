import 'dart:convert';
import 'dart:io';
import 'package:threadstock/features/insights/data/insights_snapshot_store.dart';

/// Standalone CLI worker executed in an independent OS sub-process via Process.run.
/// Verifies true OS-level process boundary persistence across restarts,
/// entirely distinct from in-memory map clearing.
void main(List<String> args) {
  if (args.isEmpty) {
    stderr.writeln(
      'Usage: insights_stage4_cross_process_worker <command> [args...]',
    );
    exit(2);
  }

  final command = args[0];
  final Map<String, String> flags = {};
  for (int i = 1; i < args.length; i++) {
    final arg = args[i];
    if (arg.startsWith('--') &&
        i + 1 < args.length &&
        !args[i + 1].startsWith('--')) {
      flags[arg.substring(2)] = args[i + 1];
      i++;
    } else if (arg.startsWith('--')) {
      flags[arg.substring(2)] = 'true';
    }
  }

  final storagePath = flags['storage-path'];
  if (storagePath == null || storagePath.isEmpty) {
    stderr.writeln('Error: --storage-path is required');
    exit(2);
  }

  InsightsSnapshotStore.setStorageFileForTesting(File(storagePath));

  final userId = flags['user-id'] ?? 'worker_principal_id';
  InsightsSnapshotStore.setPrincipalForTesting(userId);
  InsightsSnapshotStore.setAuthorizerForTesting((biz, loc, report) => true);

  if (command == 'write') {
    final businessId = flags['business-id'] ?? '';
    final locationId = flags['location-id'];
    final reportType = flags['report-type'] ?? 'weekly_sales';
    final isQualified = flags['qualified'] != 'false';
    final filterCriteria = flags['filter'] ?? 'all';
    final timezone = flags['timezone'];
    final pStartStr = flags['period-start'];
    final pEndStr = flags['period-end'];
    final pStart = pStartStr != null ? DateTime.tryParse(pStartStr) : null;
    final pEnd = pEndStr != null ? DateTime.tryParse(pEndStr) : null;

    final payloadRaw = flags['payload'] ?? '{}';
    final payload = jsonDecode(payloadRaw) as Map<String, dynamic>;

    final now = DateTime.now();
    final record = InsightsSnapshotRecord.create(
      userId: userId,
      businessId: businessId,
      locationId: locationId,
      reportType: reportType,
      filterCriteria: filterCriteria,
      periodStart: pStart,
      periodEnd: pEnd,
      timezone: timezone,
      sourceObservedAt: now,
      createdAt: now,
      isCoverageQualified: isQualified,
      payload: payload,
    );

    final failure = flags['failure-stage'];
    if (failure != null) {
      InsightsSnapshotStore.simulateFailureStage = SaveFailureStage.values
          .byName(failure);
    }
    InsightsSnapshotStore.instance.saveSnapshot(record);
    stdout.writeln(jsonEncode({'pid': pid, 'record': record.toJson()}));
    exit(0);
  } else if (command == 'read') {
    final businessId = flags['business-id'] ?? '';
    final locationId = flags['location-id'];
    final reportType = flags['report-type'] ?? 'weekly_sales';
    final filterCriteria = flags['filter'] ?? 'all';
    final timezone = flags['timezone'];
    final pStartStr = flags['period-start'];
    final pEndStr = flags['period-end'];
    final pStart = pStartStr != null ? DateTime.tryParse(pStartStr) : null;
    final pEnd = pEndStr != null ? DateTime.tryParse(pEndStr) : null;

    final record = InsightsSnapshotStore.instance.getSnapshot(
      userId: userId,
      businessId: businessId,
      locationId: locationId,
      reportType: reportType,
      filterCriteria: filterCriteria,
      periodStart: pStart,
      periodEnd: pEnd,
      timezone: timezone,
    );

    if (record == null) {
      stderr.writeln('ERROR: snapshot not found or invalid');
      exit(1);
    }

    stdout.writeln(jsonEncode({'pid': pid, 'record': record.toJson()}));
    exit(0);
  } else {
    stderr.writeln('Unknown command: $command');
    exit(2);
  }
}
