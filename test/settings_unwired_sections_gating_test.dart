import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/settings/presentation/pages/settings_page.dart';

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    CurrentBusinessService.instance.setCurrentBusinessId(
      '11111111-1111-4111-8111-111111111111',
    );
  });

  tearDown(() {
    CurrentBusinessService.instance.resetForTesting();
  });

  testWidgets(
    'unwired Settings sections show honest not-yet-configured states with zero fake keys or connectors',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      for (final section in const [
        'api_webhooks',
        'shopify_connector',
        'purchasing_defaults',
        'integrations',
        'transfer_settings',
        'barcode_printing',
        'data_retention',
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SettingsPage(initialSection: section),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Not yet configured'), findsWidgets);
        expect(find.text('Back to Settings'), findsOneWidget);
        expect(find.textContaining('ts_live_'), findsNothing);
        expect(find.textContaining('mystore.myshopify.com'), findsNothing);
        expect(find.textContaining('hooks.example.com'), findsNothing);
      }
    },
  );

  testWidgets(
    'Help & Support and System Status tabs do not display fabricated tickets or incidents',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(1440, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SettingsPage(initialSection: 'preferences'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Help & Support'));
      await tester.pumpAndSettle();
      expect(find.textContaining('T-8924'), findsNothing);
      expect(find.textContaining('Oct 10, 2024'), findsNothing);
      expect(
        find.textContaining('Support ticketing is not yet connected'),
        findsOneWidget,
      );

      await tester.tap(find.text('System Status'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Oct 02: AI Recommendation Outage'), findsNothing);
      expect(find.textContaining('Oct 18: Major Database Indexing'), findsNothing);
      expect(
        find.textContaining('Live incident feed is not yet connected'),
        findsOneWidget,
      );
    },
  );
}
