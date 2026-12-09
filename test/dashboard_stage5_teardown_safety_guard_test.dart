import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('STAGE 5 TEST SAFETY CLOSEOUT — STATIC SAFETY GUARD', () {
    const pilotBusinessId = '11111111-1111-1111-1111-111111111111';
    const forbiddenSeedScript = 'seed_mature_dashboard.sql';
    const forbiddenClearScript = 'clear_dashboard_fixtures.sql';
    final currentGuardFileName = 'dashboard_stage5_teardown_safety_guard_test.dart';

    test('1. Stage 4 test no longer executes seed_mature_dashboard.sql in teardown', () {
      final stage4File = File('test/dashboard_stage4_final_reconciliation_test.dart');
      expect(stage4File.existsSync(), isTrue, reason: 'Stage 4 test file must exist');

      final content = stage4File.readAsStringSync();
      expect(
        content.contains(forbiddenSeedScript),
        isFalse,
        reason: 'Stage 4 test must never execute seed script in teardown',
      );
      expect(
        content.contains('docker exec'),
        isFalse,
        reason: 'Stage 4 test must not invoke docker exec external process commands',
      );
    });

    test('2. Neither test/ nor integration_test/ executes seed or clear fixture scripts or docker exec', () {
      final scanDirs = [Directory('test'), Directory('integration_test')];
      final dartFiles = <File>[];

      for (final dir in scanDirs) {
        if (!dir.existsSync()) continue;
        dartFiles.addAll(
          dir
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart') && !f.path.endsWith(currentGuardFileName)),
        );
      }

      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        expect(
          content.contains(forbiddenSeedScript),
          isFalse,
          reason: 'File ${file.path} must not reference or execute $forbiddenSeedScript',
        );
        expect(
          content.contains(forbiddenClearScript),
          isFalse,
          reason: 'File ${file.path} must not reference or execute $forbiddenClearScript',
        );
        expect(
          content.contains('docker exec'),
          isFalse,
          reason: 'File ${file.path} must not run external docker exec commands',
        );
      }
    });

    test('3. Neither test/ nor integration_test/ performs broad whole-business DELETE on pilot business', () {
      final scanDirs = [Directory('test'), Directory('integration_test')];
      final dartFiles = <File>[];

      for (final dir in scanDirs) {
        if (!dir.existsSync()) continue;
        dartFiles.addAll(
          dir
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => f.path.endsWith('.dart') && !f.path.endsWith(currentGuardFileName)),
        );
      }

      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        if (content.contains(pilotBusinessId)) {
          // Verify it does not execute .delete().eq('business_id', pilotBusinessId)
          final hasBroadDelete = content.contains(".delete()") &&
              (content.contains("eq('business_id', pilotBusinessId)") ||
                  content.contains("eq('business_id', '$pilotBusinessId')"));
          expect(
            hasBroadDelete,
            isFalse,
            reason: 'File ${file.path} must not perform un-scoped DELETE against shared pilot business',
          );
        }
      }
    });

    test('4. integration_test/dashboard_stage1_real_data_test.dart does not insert or delete pilot sales/returns', () {
      final stage1Integration = File('integration_test/dashboard_stage1_real_data_test.dart');
      expect(stage1Integration.existsSync(), isTrue, reason: 'Stage 1 integration test file must exist');

      final content = stage1Integration.readAsStringSync();
      expect(
        content.contains(".delete()"),
        isFalse,
        reason: 'dashboard_stage1_real_data_test.dart must not delete any database records',
      );
      expect(
        content.contains(".from('sales').insert"),
        isFalse,
        reason: 'dashboard_stage1_real_data_test.dart must not directly insert sales records',
      );
      expect(
        content.contains(".from('sale_returns').insert"),
        isFalse,
        reason: 'dashboard_stage1_real_data_test.dart must not directly insert sale_returns records',
      );
    });

    test('5. Reachable orchestration scripts under tool/ do not execute seed or clear fixture scripts', () {
      final toolDir = Directory('tool');
      expect(toolDir.existsSync(), isTrue, reason: 'tool directory must exist');

      final scriptFiles = toolDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.ps1') || f.path.endsWith('.sh') || f.path.endsWith('.py'));

      for (final file in scriptFiles) {
        final content = file.readAsStringSync();
        expect(
          content.contains(forbiddenSeedScript),
          isFalse,
          reason: 'Orchestration script ${file.path} must not execute $forbiddenSeedScript',
        );
        expect(
          content.contains(forbiddenClearScript),
          isFalse,
          reason: 'Orchestration script ${file.path} must not execute $forbiddenClearScript',
        );
      }
    });

    test('6. Stage 4 Check 2 persistence runs in an isolated synthetic business', () {
      final stage4File = File('test/dashboard_stage4_final_reconciliation_test.dart');
      final content = stage4File.readAsStringSync();

      expect(
        content.contains('ISOLATED SYNTHETIC BUSINESS'),
        isTrue,
        reason: 'Stage 4 Check 2 must be explicitly documented and isolated to synthetic businesses',
      );
      expect(
        content.contains('synthBizId ='),
        isTrue,
        reason: 'Stage 4 Check 2 must generate a unique synthetic business ID',
      );
    });
  });
}
