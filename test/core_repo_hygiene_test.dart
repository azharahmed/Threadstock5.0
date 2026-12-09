import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/config/app_runtime_storage.dart';

void main() {
  tearDown(AppRuntimeStorage.resetForTesting);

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

    test('AppRuntimeStorage.initialize uses path_provider support dir outside repo config/', () async {
      final tempRoot = Directory.systemTemp.createTempSync('ts_path_provider_test_');
      addTearDown(() {
        AppRuntimeStorage.resetForTesting();
        if (tempRoot.existsSync()) {
          tempRoot.deleteSync(recursive: true);
        }
      });

      var resolverInvoked = false;
      AppRuntimeStorage.appSupportDirectoryResolverOverride = () async {
        resolverInvoked = true;
        return tempRoot;
      };

      final dir = await AppRuntimeStorage.initialize();
      expect(resolverInvoked, isTrue);
      expect(dir, isNotNull);
      expect(dir!.existsSync(), isTrue);

      final cacheFile = AppRuntimeStorage.resolveFile('brands_cache.json');
      expect(cacheFile, isNotNull);
      expect(
        cacheFile!.absolute.path.replaceAll('\\', '/').toLowerCase(),
        startsWith(tempRoot.absolute.path.replaceAll('\\', '/').toLowerCase()),
      );

      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(
        RegExp(r'^\s+path_provider:\s*', multiLine: true).hasMatch(pubspec),
        isTrue,
        reason: 'pubspec.yaml must declare direct dependency path_provider',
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

    test('.gitignore, analysis_options.yaml, CI, gitleaks, and PR governance enforce 5.2', () {
      final gitignore = File('.gitignore').readAsStringSync();
      for (final entry in const [
        'config/supabase.service.json',
        'config/*_cache.json',
        'config/onboarding_progress_*.json',
        'config/user_preferences.json',
        'config/pending_*.json',
        'review_packages/',
        'build_backups/',
        'build_evidence/',
        'build_preservation/',
        'build_runtime/',
        'execution_evidence/',
        'isolated_patch_verification/',
        'scratch/',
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
        'build/**',
        'review_packages/**',
        'scratch/**',
        'build_evidence/**',
        'build_backups/**',
        'build_preservation/**',
        'build_runtime/**',
        'execution_evidence/**',
        'isolated_patch_verification/**',
        "'**/*.g.dart'",
        "'**/*.freezed.dart'",
        'avoid_empty_else: true',
        'cancel_subscriptions: true',
        'close_sinks: true',
        'unawaited_futures: true',
      ]) {
        expect(
          analysisOptions.contains(rule),
          isTrue,
          reason: 'analysis_options.yaml must include "$rule"',
        );
      }

      expect(
        Directory('review_packages').existsSync(),
        isFalse,
        reason: 'review_packages/ must stay archived outside the active git workspace',
      );

      final ci = File('.github/workflows/ci.yml').readAsStringSync();
      for (final check in const [
        'config/supabase.service.json',
        'config/user_preferences.json',
        'scratch/**',
        'gitleaks/gitleaks-action',
        'flutter analyze',
        'flutter test',
        'supabase db reset',
        'supabase/tests/*.sql',
      ]) {
        expect(
          ci.contains(check),
          isTrue,
          reason: '.github/workflows/ci.yml must enforce "$check"',
        );
      }

      expect(File('.gitleaks.toml').existsSync(), isTrue);
      expect(File('.github/CODEOWNERS').existsSync(), isTrue);
      expect(File('.github/PULL_REQUEST_TEMPLATE.md').existsSync(), isTrue);
      expect(File('.githooks/pre-commit').existsSync(), isTrue);
      expect(File('.githooks/pre-push').existsSync(), isTrue);
      expect(File('CONTRIBUTING.md').existsSync(), isTrue);
      expect(File('tool/README.md').existsSync(), isTrue);

      final branchProtection = jsonDecode(
        File('.github/branch-protection-main.json').readAsStringSync(),
      ) as Map<String, dynamic>;
      final contexts = List<String>.from(
        (branchProtection['required_status_checks'] as Map)['contexts'] as List,
      );
      expect(
        contexts,
        containsAll(const [
          'Secret & Repo Hygiene Scan',
          'Flutter Analyze & Hermetic Test Suite',
          'Clean DB Migration Replay & RLS Isolation Tests',
        ]),
      );
      expect(branchProtection['allow_force_pushes'], isFalse);
      expect(branchProtection['allow_deletions'], isFalse);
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
