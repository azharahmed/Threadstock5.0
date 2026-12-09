import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/config/app_runtime_storage.dart';

void main() {
  group('Section 5.1 & 5.2 Repository Hygiene Guards', () {
    test('AppRuntimeStorage resolves runtime caches outside repository config/', () {
      final file = AppRuntimeStorage.resolveFile('hygiene_probe_cache.json');
      expect(file, isNotNull);

      final normalizedPath = file!.absolute.path.replaceAll('\\', '/').toLowerCase();
      final repoConfigDir =
          '${Directory.current.absolute.path.replaceAll('\\', '/').toLowerCase()}/config/';

      expect(
        normalizedPath.startsWith(repoConfigDir),
        isFalse,
        reason:
            'Runtime cache files must resolve to OS app-data/temp, never repo config/: $normalizedPath',
      );
    });

    test('lib/ never hardcodes runtime cache writes inside repository config/', () {
      final forbiddenRuntimeConfigWrites = RegExp(
        r'''File\(\s*['"]config/(?!supabase\.local\.json)[^'"]+\.json['"]\s*\)''',
      );
      final offending = <String>[];
      for (final entity in Directory('lib').listSync(recursive: true)) {
        if (entity is File && entity.path.endsWith('.dart')) {
          final normalized = entity.path.replaceAll('\\', '/');
          // AppPreferencesService & AppRuntimeStorage only read legacy config/
          // files during one-time desktop migration.
          if (normalized.endsWith('lib/core/config/app_preferences_service.dart') ||
              normalized.endsWith('lib/core/config/app_runtime_storage.dart')) {
            continue;
          }
          if (forbiddenRuntimeConfigWrites.hasMatch(entity.readAsStringSync())) {
            offending.add(normalized);
          }
        }
      }
      expect(
        offending,
        isEmpty,
        reason:
            'Runtime caches must use AppRuntimeStorage instead of repo config/: ${offending.join(', ')}',
      );
    });

    test('.gitignore, analysis_options.yaml, CI workflow, and tool/README.md enforce hygiene', () {
      final gitignore = File('.gitignore').readAsStringSync();
      for (final entry in const [
        'config/supabase.service.json',
        'config/*_cache.json',
        'config/onboarding_progress_*.json',
        'config/pending_*.json',
        'review_packages/',
        'build_backups/',
        'build_evidence/',
        'execution_evidence/',
        '*.bak',
        '*.original',
        '*.rejected',
        '*.zip',
        '**/__pycache__/',
      ]) {
        expect(
          gitignore.contains(entry),
          isTrue,
          reason: '.gitignore must include "$entry"',
        );
      }

      final analysisOptions = File('analysis_options.yaml').readAsStringSync();
      for (final rule in const [
        'review_packages/**',
        'build_backups/**',
        'avoid_empty_else: true',
        'cancel_subscriptions: true',
        'close_sinks: true',
      ]) {
        expect(
          analysisOptions.contains(rule),
          isTrue,
          reason: 'analysis_options.yaml must include "$rule"',
        );
      }

      expect(File('.github/workflows/ci.yml').existsSync(), isTrue);
      expect(File('tool/README.md').existsSync(), isTrue);
    });

    test('repository tree contains no tracked stale backup/rejected/original or pycache files', () {
      final result = Process.runSync('git', ['ls-files']);
      expect(result.exitCode, 0);
      final tracked = (result.stdout as String)
          .split(RegExp(r'\r?\n'))
          .where((l) => l.trim().isNotEmpty)
          .toList();

      final forbiddenPattern = RegExp(
        r'(\.(bak|original|rejected|pyc|zip)$|(^|/)__pycache__/|^(review_packages|build_backups|build_evidence|build_preservation|build_runtime|execution_evidence|isolated_patch_verification)/|^config/(supabase\.service\.json|supabase\.local\.json|.*_cache\.json|onboarding_progress.*\.json|user_preferences\.json|pending_.*\.json)$)',
        caseSensitive: false,
      );

      final violations = tracked
          .where((path) => forbiddenPattern.hasMatch(path))
          .toList();

      expect(
        violations,
        isEmpty,
        reason: 'Forbidden bloat/backup/cache files tracked in git: $violations',
      );
    });
  });
}
