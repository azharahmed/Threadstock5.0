import 'dart:collection';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'Section 4.3 guard: all 11 audited dead/orphan files stay removed and lib/ has no unexpected unreachable Dart files',
    () {
      const removedOrphans = [
        'lib/features/settings/presentation/widgets/security_authentication_view.dart',
        'lib/features/settings/presentation/widgets/system_audit_log_view.dart',
        'lib/features/settings/presentation/widgets/taxes_currency_view.dart',
        'lib/features/settings/presentation/widgets/document_settings_view.dart',
        'lib/features/settings/presentation/widgets/edit_role_view.dart',
        'lib/features/automations/domain/services/automation_engine.dart',
        'lib/app/widgets/session_expired_dialog.dart',
        'lib/core/auth/permission_gate.dart',
        'lib/features/auth/presentation/widgets/auth_lady_layer.dart',
        'lib/core/services/greeting_service.dart',
        'lib/core/window/desktop_window_service.dart',
      ];

      for (final relPath in removedOrphans) {
        expect(
          File(relPath).existsSync(),
          isFalse,
          reason: 'Removed dead/orphan file "$relPath" must not reappear.',
        );
      }

      // Explicitly staged P3 Riverpod providers/controllers tested via
      // test/core_riverpod_providers_test.dart while feature views migrate.
      const stagedRiverpodFoundation = <String>{
        'lib/core/providers/app_providers.dart',
        'lib/app/shell/providers/app_shell_controller.dart',
        'lib/features/inventory/presentation/providers/inventory_catalog_controller.dart',
        'lib/features/profile/presentation/providers/active_sessions_provider.dart',
        'lib/features/sales/presentation/providers/pos_cart_controller.dart',
      };

      final libRoot = Directory('lib').absolute;
      String normalize(String path) =>
          path.replaceAll('\\', '/').toLowerCase();

      String toRepoRel(File f) {
        final abs = f.absolute.path.replaceAll('\\', '/');
        final rootPrefix = '${Directory.current.absolute.path.replaceAll('\\', '/')}/';
        if (abs.toLowerCase().startsWith(rootPrefix.toLowerCase())) {
          return abs.substring(rootPrefix.length);
        }
        return abs;
      }

      final allFiles = libRoot
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();

      final byNormPath = <String, File>{
        for (final f in allFiles) normalize(f.absolute.path): f,
      };

      final directivePattern = RegExp(
        r'''^\s*(?:import|export|part)\s+['"]([^'"]+)['"]''',
        multiLine: true,
      );

      File? resolveUri(File source, String uri) {
        if (uri.startsWith('dart:')) return null;
        if (uri.startsWith('package:')) {
          const pkgPrefix = 'package:threadstock/';
          if (!uri.startsWith(pkgPrefix)) return null;
          final rel = uri.substring(pkgPrefix.length);
          final resolved = File('${libRoot.path}/$rel').absolute;
          return byNormPath[normalize(resolved.path)];
        }
        final resolved = File('${source.parent.path}/$uri').absolute;
        final canonical = Uri.file(resolved.path).normalizePath().toFilePath();
        return byNormPath[normalize(canonical)];
      }

      final adj = <String, Set<String>>{
        for (final k in byNormPath.keys) k: <String>{},
      };

      for (final entry in byNormPath.entries) {
        final content = entry.value.readAsStringSync();
        for (final match in directivePattern.allMatches(content)) {
          final target = resolveUri(entry.value, match.group(1)!);
          if (target != null) {
            adj[entry.key]!.add(normalize(target.absolute.path));
          }
        }
      }

      final mainKey = normalize(File('lib/main.dart').absolute.path);
      expect(byNormPath.containsKey(mainKey), isTrue);

      final visited = <String>{mainKey};
      final queue = Queue<String>()..add(mainKey);
      while (queue.isNotEmpty) {
        final current = queue.removeFirst();
        for (final next in adj[current] ?? const <String>{}) {
          if (visited.add(next)) {
            queue.add(next);
          }
        }
      }

      final unexpectedOrphans = <String>[];
      for (final entry in byNormPath.entries) {
        if (visited.contains(entry.key)) continue;
        final rel = toRepoRel(entry.value);
        if (!stagedRiverpodFoundation.contains(rel)) {
          unexpectedOrphans.add(rel);
        }
      }

      unexpectedOrphans.sort();
      expect(
        unexpectedOrphans,
        isEmpty,
        reason:
            'Unexpected unreachable/orphan Dart files in lib/: $unexpectedOrphans',
      );
    },
  );
}
