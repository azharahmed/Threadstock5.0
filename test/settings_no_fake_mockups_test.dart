import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/realtime_sync_service.dart';
import 'package:threadstock/features/settings/presentation/pages/settings_page.dart';

const _testBizId = '11111111-1111-4111-8111-111111111111';

void main() {
  late Directory tempDir;
  late String prefsFilePath;
  String? lastClipboardText;

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('ts_settings_42_test_');
    prefsFilePath = '${tempDir.path}${Platform.pathSeparator}prefs.json';
    AppPreferencesService.resetForTesting();
    AppPreferencesService.customPrefsFilePathForTesting = prefsFilePath;
    CurrentBusinessService.instance.setCurrentBusinessId(_testBizId);
    RealtimeSyncService.instance.resetForTesting();
    AppLogger.clearForTesting();
    lastClipboardText = null;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>?;
            lastClipboardText = args?['text'] as String?;
            return null;
          }
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': lastClipboardText};
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null);
    RealtimeSyncService.instance.resetForTesting();
    CurrentBusinessService.instance.resetForTesting();
    AppPreferencesService.resetForTesting();
    AppLogger.clearForTesting();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test(
    'Section 4.2 static guard: zero deleted fake mockup files, fabricated strings, or dead callbacks in lib/features/settings',
    () {
      const removedFakeWidgets = [
        'api_webhooks_view.dart',
        'shopify_connector_view.dart',
        'barcode_printing_view.dart',
        'data_retention_view.dart',
        'instore_pos_channel_view.dart',
        'inventory_rules_view.dart',
        'notification_preferences_view.dart',
        'purchasing_defaults_view.dart',
        'sales_channels_view.dart',
        'system_integration_sync_view.dart',
        'transfer_settings_view.dart',
      ];

      final settingsDir = Directory('lib/features/settings');
      expect(settingsDir.existsSync(), isTrue);

      final dartFiles = settingsDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();

      for (final removed in removedFakeWidgets) {
        final match = dartFiles.where(
          (f) => f.path.endsWith('${Platform.pathSeparator}$removed') ||
              f.path.endsWith('/$removed'),
        );
        expect(
          match,
          isEmpty,
          reason: 'Removed fake Settings widget "$removed" must not reappear.',
        );
      }

      const forbiddenTokens = [
        'ts_live_',
        'hooks.example.com',
        'mystore.myshopify.com',
        '24ms',
        'T-8924',
        'Oct 15, 2024',
        'October 15, 2024',
        '99.92%',
        '99.98%',
        '94.20%',
        '1,247 / 10K',
        '48K / 100K',
        '4242',
        '₹4,999',
        'Enterprise inquiry received',
        'finance@threadstock.ai',
      ];

      final deadCallbackPattern = RegExp(
        r'\b(onTap|onPressed)\s*:\s*\(\s*\)\s*\{\s*\}',
      );

      for (final file in dartFiles) {
        final content = file.readAsStringSync();
        for (final token in forbiddenTokens) {
          expect(
            content.contains(token),
            isFalse,
            reason:
                'Fabricated mockup token "$token" found in ${file.path}.',
          );
        }
        expect(
          deadCallbackPattern.hasMatch(content),
          isFalse,
          reason: 'Dead no-op callback found in ${file.path}.',
        );
      }
    },
  );

  testWidgets(
    'SystemSettingsView removes fake LIVE badge and routes Commerce items to honest gated views',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsPage(initialSection: 'system_settings')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('LIVE'), findsNothing);

      for (final entry in const [
        ('Payments & Gateway', 'Payments & Gateway'),
        ('Receipt & POS Settings', 'Receipt & POS Settings'),
        ('Pricing & Promotions', 'Pricing & Promotions'),
      ]) {
        final tile = find.text(entry.$1);
        await tester.ensureVisible(tile);
        await tester.tap(tile);
        await tester.pumpAndSettle();

        expect(find.text(entry.$2), findsOneWidget);
        expect(find.text('Not yet configured'), findsWidgets);
        expect(find.text('Back to Settings'), findsOneWidget);
        expect(find.text('Appearance & Localization'), findsNothing);

        await tester.tap(find.text('Back to Settings'));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'Subscription and Billing initialSections activate directly with honest states and zero fake cards/plans',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // 1. Direct navigation to Subscription & Plan
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsPage(initialSection: 'subscription')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Workspace Subscription'), findsOneWidget);
      expect(find.text('NOT CONNECTED'), findsOneWidget);
      expect(find.textContaining('Professional Plan'), findsNothing);
      expect(find.textContaining('October 15, 2024'), findsNothing);
      expect(find.textContaining('₹4,999'), findsNothing);
      expect(find.textContaining('1,247 / 10K'), findsNothing);
      expect(find.textContaining('48K / 100K'), findsNothing);

      await tester.tap(find.text('Copy Sales Email'));
      await tester.pumpAndSettle();
      expect(lastClipboardText, 'sales@threadstock.ai');

      // 2. Direct navigation to Billing
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsPage(initialSection: 'billing')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Billing & Invoicing'), findsOneWidget);
      expect(find.textContaining('4242'), findsNothing);
      expect(find.text('Primary Default'), findsNothing);
      expect(find.textContaining('finance@threadstock.ai'), findsNothing);
      expect(find.text('Not connected'), findsOneWidget);
      expect(find.text('Set Email'), findsOneWidget);

      // Save local billing email and verify persistence across rebuild
      await tester.tap(find.text('Set Email'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextField).last,
        'accounts@atelier.example',
      );
      await tester.tap(find.text('Save Email'));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('accounts@atelier.example'),
        findsWidgets,
      );
      expect(
        AppPreferencesService.instance.getBillingContactEmail(_testBizId),
        'accounts@atelier.example',
      );
    },
  );

  testWidgets(
    'Help & Support exports real redacted diagnostics and System Status reflects live RealtimeSyncService state',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 960));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      AppLogger.info(
        'SettingsTest',
        'Diagnostic breadcrumb with access_token=supersecret123',
      );

      // 1. Direct navigation to Help & Support
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsPage(initialSection: 'help')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Contact Technical Support'), findsOneWidget);
      expect(
        find.textContaining('Support ticketing is not yet connected'),
        findsOneWidget,
      );
      expect(find.text('Submit Request'), findsNothing);

      await tester.tap(find.text('Copy Redacted Diagnostics'));
      await tester.pumpAndSettle();
      expect(lastClipboardText, isNotNull);
      expect(
        lastClipboardText,
        contains('# ThreadStock Redacted Client Diagnostics'),
      );
      expect(lastClipboardText, contains('Diagnostic breadcrumb'));
      expect(lastClipboardText, isNot(contains('supersecret123')));

      // 2. Direct navigation to System Status
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsPage(initialSection: 'status')),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Client Runtime Diagnostics'), findsWidgets);
      expect(find.text('LOCAL TELEMETRY'), findsOneWidget);
      expect(find.text('Standby'), findsOneWidget);
      expect(find.textContaining('Oct 15, 2024'), findsNothing);
      expect(find.textContaining('99.92%'), findsNothing);
      expect(find.textContaining('94.20%'), findsNothing);
      expect(find.text('Degraded Performance'), findsNothing);

      // Flip live RealtimeSyncService state and verify UI updates reactively
      RealtimeSyncService.instance.setConnectedForTesting(
        connected: true,
        businessId: _testBizId,
      );
      await tester.pumpAndSettle();

      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Standby'), findsNothing);
    },
  );

  testWidgets(
    'Preferences persist edited local settings to disk and keep unsupported theme/language read-only',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 1100));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsPage(initialSection: 'preferences')),
        ),
      );
      await tester.pumpAndSettle();

      // Unsupported Dark Theme and extra locales are not offered as fake selectors
      expect(find.text('Dark Theme'), findsNothing);
      expect(find.text('Light Theme'), findsOneWidget);
      expect(find.text('English (Global US)'), findsOneWidget);

      // Change First Day of Week to Sunday & Table Density to Comfortable View
      await tester.tap(find.text('Sunday'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comfortable View'));
      await tester.pumpAndSettle();

      expect(
        AppPreferencesService.instance.getFirstDayOfWeek(_testBizId),
        'Sunday',
      );
      expect(
        AppPreferencesService.instance.getTableDensity(_testBizId),
        'Comfortable View',
      );

      // Unmount, force fresh reload from disk, and remount SettingsPage
      await tester.pumpWidget(const SizedBox.shrink());
      AppPreferencesService.reloadForTesting();
      AppPreferencesService.customPrefsFilePathForTesting = prefsFilePath;

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(body: SettingsPage(initialSection: 'preferences')),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        AppPreferencesService.instance.getFirstDayOfWeek(_testBizId),
        'Sunday',
      );
      expect(
        AppPreferencesService.instance.getTableDensity(_testBizId),
        'Comfortable View',
      );
    },
  );
}
