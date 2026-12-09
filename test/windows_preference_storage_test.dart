import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TASK 10: WINDOWS PREFERENCE STORAGE READINESS', () {
    late Directory tempDir;
    late String customPrefsPath;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('threadstock_prefs_test_');
      customPrefsPath = '${tempDir.path}${Platform.pathSeparator}user_preferences.json';
      AppPreferencesService.customPrefsFilePathForTesting = customPrefsPath;
      AppPreferencesService.reloadForTesting();
    });

    tearDown(() {
      AppPreferencesService.reloadForTesting();
      if (tempDir.existsSync()) {
        try {
          tempDir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    test('1. Resolves and writes to designated preferences path', () async {
      final prefs = AppPreferencesService.instance;
      const testBizId = '55555555-5555-5555-5555-555555555555';
      await prefs.setCurrentBusinessId(testBizId);
      await prefs.setCurrentLocationId(testBizId, 'loc-alpha-123');

      final file = File(customPrefsPath);
      expect(file.existsSync(), isTrue, reason: 'Preferences file must exist on disk');

      final content = file.readAsStringSync();
      final data = jsonDecode(content) as Map<String, dynamic>;
      expect(data['currentBusinessId'], testBizId);
      expect(data['currentLocationByBusiness'][testBizId], 'loc-alpha-123');

      // Verify no plaintext credentials stored
      expect(data.containsKey('password'), isFalse);
      expect(data.containsKey('token'), isFalse);
      expect(data.containsKey('apiKey'), isFalse);
    });

    test('2. Layout and preferences survive full simulated reload', () async {
      final prefs = AppPreferencesService.instance;
      const testBizId = '66666666-6666-6666-6666-666666666666';
      const testUserId = 'user-synthetic-999';

      final layout = [
        {'id': 'kpi_sales', 'visible': true, 'order': 0},
        {'id': 'kpi_stock', 'visible': false, 'order': 1},
      ];

      await prefs.setDashboardLayout(testBizId, layout, userId: testUserId);
      expect(prefs.getDashboardLayout(testBizId, userId: testUserId), layout);

      // Simulate full process reload
      AppPreferencesService.customPrefsFilePathForTesting = customPrefsPath;
      AppPreferencesService.reloadForTesting();

      final reloaded = AppPreferencesService.instance.getDashboardLayout(testBizId, userId: testUserId);
      expect(reloaded, isNotNull);
      expect(reloaded!.length, 2);
      expect(reloaded[0]['id'], 'kpi_sales');
      expect(reloaded[0]['visible'], isTrue);
      expect(reloaded[1]['id'], 'kpi_stock');
      expect(reloaded[1]['visible'], isFalse);
    });

    test('3. Disk write failure and rollback preserves state', () async {
      final prefs = AppPreferencesService.instance;
      const testBizId = '77777777-7777-7777-7777-777777777777';
      const testUserId = 'user-synthetic-888';

      final initialLayout = [
        {'id': 'kpi_sales', 'visible': true, 'order': 0},
      ];
      await prefs.setDashboardLayout(testBizId, initialLayout, userId: testUserId);

      // Simulate disk write failure
      AppPreferencesService.saveFailureSimulatedForTesting = true;

      final badLayout = [
        {'id': 'kpi_corrupted', 'visible': false, 'order': 99},
      ];

      expect(
        () async => await prefs.setDashboardLayout(testBizId, badLayout, userId: testUserId),
        throwsA(isA<FileSystemException>()),
      );

      // Verify in-memory state rolled back to initialLayout
      expect(prefs.getDashboardLayout(testBizId, userId: testUserId), initialLayout);

      // Re-enable disk writes and verify successful write
      AppPreferencesService.saveFailureSimulatedForTesting = false;
      final updatedLayout = [
        {'id': 'kpi_sales', 'visible': true, 'order': 0},
        {'id': 'sales_trend', 'visible': true, 'order': 1},
      ];
      await prefs.setDashboardLayout(testBizId, updatedLayout, userId: testUserId);
      expect(prefs.getDashboardLayout(testBizId, userId: testUserId), updatedLayout);
    });

    test('4. Standard APPDATA location creates ThreadStock folder on Windows', () {
      if (Platform.isWindows && Platform.environment['APPDATA'] != null) {
        final appData = Platform.environment['APPDATA']!;
        final dir = Directory('$appData\\ThreadStock');
        expect(dir.existsSync(), isTrue);
      }
    });
  });
}
