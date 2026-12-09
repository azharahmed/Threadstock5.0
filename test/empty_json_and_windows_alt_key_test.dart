import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/app/widgets/command_palette_dialog.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';
import 'package:threadstock/core/services/json_response_helper.dart';
import 'package:threadstock/features/business/domain/models/business.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JSON RESPONSE HELPER TESTS', () {
    test('1. Empty body throws descriptive FormatException', () {
      expect(
        () => JsonResponseHelper.decodeJsonResponse<Map<String, dynamic>>(
          '',
          source: 'test.empty',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Expected JSON response but received an empty body.'),
          ),
        ),
      );
    });

    test('2. Whitespace-only body throws descriptive FormatException', () {
      expect(
        () => JsonResponseHelper.decodeJsonResponse<Map<String, dynamic>>(
          '   \n\t  ',
          source: 'test.whitespace',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Expected JSON response but received an empty body.'),
          ),
        ),
      );
    });

    test(
      '3. decodeOptionalJsonResponse returns null on empty or whitespace body',
      () {
        final res1 =
            JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
              '',
              source: 'test.optional.empty',
            );
        expect(res1, isNull);

        final res2 =
            JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
              '   \n  ',
              source: 'test.optional.whitespace',
            );
        expect(res2, isNull);
      },
    );

    test('4. HTTP 204 No Content is handled without jsonDecode', () {
      expect(
        () => JsonResponseHelper.decodeJsonResponse<Map<String, dynamic>>(
          '',
          source: 'test.204',
          statusCode: 204,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(
              'Received HTTP 204 No Content where non-empty JSON was expected.',
            ),
          ),
        ),
      );

      final opt =
          JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
            '',
            source: 'test.204.opt',
            statusCode: 204,
          );
      expect(opt, isNull);
    });

    test('5. HTML error page is intercepted before jsonDecode', () {
      const htmlPayload =
          '<!DOCTYPE html><html><body>502 Bad Gateway</body></html>';
      expect(
        () => JsonResponseHelper.decodeJsonResponse<Map<String, dynamic>>(
          htmlPayload,
          source: 'test.html',
          statusCode: 502,
          contentType: 'text/html',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Expected JSON but received HTML response'),
          ),
        ),
      );
    });

    test('6. Plain-text error message is intercepted before jsonDecode', () {
      expect(
        () => JsonResponseHelper.decodeJsonResponse<Map<String, dynamic>>(
          'Service Unavailable',
          source: 'test.plainText',
          statusCode: 503,
          contentType: 'text/plain',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Expected JSON but received plain-text message'),
          ),
        ),
      );
    });

    test('7. Malformed JSON returns structured diagnostic FormatException', () {
      expect(
        () => JsonResponseHelper.decodeJsonResponse<Map<String, dynamic>>(
          '{"ok": false, "error": "unclosed',
          source: 'test.malformed',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('Malformed JSON payload'),
          ),
        ),
      );
    });

    test('8. Valid JSON decodes cleanly with accurate type', () {
      final decoded =
          JsonResponseHelper.decodeJsonResponse<Map<String, dynamic>>(
            '{"ok": true, "status": "OK", "count": 42}',
            source: 'test.valid',
            statusCode: 200,
            contentType: 'application/json',
          );
      expect(decoded['ok'], isTrue);
      expect(decoded['status'], 'OK');
      expect(decoded['count'], 42);
    });
  });

  group('WINDOWS ALT KEY AND KEYBOARD SHORTCUT TESTS', () {
    setUp(() {
      AppPreferencesService.resetForTesting();
      CurrentBusinessService.instance.clear();
      CurrentBusinessService.instance.setCurrentBusiness(
        Business(
          id: 'e7c1462e-0478-4f5b-8b97-7c8bc3580bec',
          ownerUserId: 'user-001',
          legalName: 'Test Business',
          businessType: 'retail',
          countryCode: 'IN',
          currencyCode: 'INR',
          locationRange: '1-5',
          createdAt: DateTime(2026, 1, 1),
          updatedAt: DateTime(2026, 1, 1),
        ),
      );
      CurrentBusinessService.instance.setCurrentLocationId('loc-1');
    });

    tearDown(() {
      AppPreferencesService.resetForTesting();
      CurrentBusinessService.instance.clear();
    });

    testWidgets(
      '9. Pressing Left Alt or Right Alt alone is a strict no-op in AppShell',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(const MaterialApp(home: AppShell()));
        await tester.pumpAndSettle();

        // Send Alt Left
        await tester.sendKeyEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();

        // Send Alt Right
        await tester.sendKeyEvent(LogicalKeyboardKey.altRight);
        await tester.pump();

        // Verify no unexpected modal, dialog, or drawer was opened
        expect(find.byType(CommandPaletteDialog), findsNothing);
        expect(find.byType(Dialog), findsNothing);
      },
    );

    testWidgets(
      '10. CommandPaletteDialog handles Alt and Arrow navigation safely',
      (tester) async {
        tester.view.physicalSize = const Size(1920, 1080);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: CommandPaletteDialog())),
        );
        await tester.pumpAndSettle();

        // Pressing Alt Left or Alt Right should not crash or trigger selection
        await tester.sendKeyEvent(LogicalKeyboardKey.altLeft);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.altRight);
        await tester.pump();

        // Arrow down and arrow up navigation
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        await tester.pump();

        // Escape pops the dialog
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
      },
    );
  });
}
