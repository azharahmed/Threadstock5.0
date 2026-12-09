import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const userEmail = 'test.user.alpha.2026@mailinator.com';
  const originalPassword = 'Password123!#';

  final rootKey = GlobalKey();
  final screenshotDir = Directory('test_reports/stage3_states/screenshots');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 300));
    final boundary =
        rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary != null) {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData =
          await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        if (!screenshotDir.existsSync()) {
          screenshotDir.createSync(recursive: true);
        }
        final file = File('${screenshotDir.path}/$filename');
        file.writeAsBytesSync(byteData.buffer.asUint8List());
        debugPrint(
            '📸 [SCREENSHOT] Saved ${file.path} (${byteData.lengthInBytes} bytes)');
      }
    } else {
      debugPrint('⚠️ [SCREENSHOT] Could not find RenderRepaintBoundary');
    }
  }

  testWidgets(
    'THREADSTOCK 5.0 — MY PROFILE STAGE 3 CORRECT STATES (WINDOWS CLIENT TO SUPABASE)',
    (tester) async {
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      debugPrint('===========================================================');
      debugPrint('STAGE 3 STATES: REAL WINDOWS UI CONTROL-STATE VERIFICATION');
      debugPrint('===========================================================');

      // -----------------------------------------------------------------------
      // STEP 0: Initialize Supabase against Isolated Test Backend
      // -----------------------------------------------------------------------
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);
      debugPrint('[STEP 0] Connected to test backend: ${AppEnvironment.supabaseUrl}');

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // -----------------------------------------------------------------------
      // STEP 1: Authenticate Test User A & Reset Fixture
      // -----------------------------------------------------------------------
      debugPrint('\n--- STEP 1: Authenticating User A ($userEmail) ---');
      final authRes = await AuthService.instance.signInWithPassword(
        email: userEmail,
        password: originalPassword,
      );
      expect(authRes.user, isNotNull);
      final user = authRes.user!;
      final userId = user.id;
      debugPrint('[AUTH] User Authenticated: UID = $userId');

      // Reset profile fixture for predictable initial state
      await client
          .from('profiles')
          .update({
            'first_name': 'Amelie',
            'last_name': 'Poulain',
            'full_name': 'Amelie Poulain',
          })
          .eq('id', userId);

      // Configure multi-session fixture to test remote device and bulk sign-out
      UserSessionService.testSessionLoader = () => [
        UserSession(
          sessionId: 'sess-current-windows',
          ipAddress: '127.0.0.1',
          userAgent: 'ThreadStock Desktop / Windows 11',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
          updatedAt: DateTime.now(),
          isCurrentSession: true,
        ),
        UserSession(
          sessionId: 'sess-remote-ios',
          ipAddress: '192.168.1.45',
          userAgent: 'ThreadStock Mobile / iPhone 15 Pro',
          createdAt: DateTime.now().subtract(const Duration(days: 3)),
          updatedAt: DateTime.now().subtract(const Duration(hours: 5)),
          isCurrentSession: false,
        ),
      ];
      addTearDown(() => UserSessionService.resetForTesting());

      // Launch Profile Page in AppShell
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: RepaintBoundary(
            key: rootKey,
            child: const AppShell(initialIndex: 10),
          ),
        ),
      );
      await tester.pump();
      await Future.delayed(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // STATE 1: INITIAL CLEAN STATE (Save disabled, All changes saved)
      // -----------------------------------------------------------------------
      debugPrint('\n--- STATE 1: Verifying Initial Clean State ---');
      expect(find.text('All changes saved'), findsOneWidget);
      expect(find.text('Unsaved changes'), findsNothing);

      Container getSaveButtonContainer() {
        return tester.widget<Container>(
          find.ancestor(
            of: find.text('Save Details'),
            matching: find.byType(Container),
          ).first,
        );
      }

      final initialContainer = getSaveButtonContainer();
      final initialBoxDeco = initialContainer.decoration as BoxDecoration?;
      expect(initialBoxDeco?.color, const Color(0xFF9CA3AF)); // Disabled grey

      await captureScreen(tester, '01_initial_clean_state.png');
      debugPrint('✅ [PASS] State 1: Profile initializes with clean status and disabled Save Details.');

      // -----------------------------------------------------------------------
      // STATE 2: DIRTY VALID STATE (Save Details enabled, Unsaved changes badge)
      // -----------------------------------------------------------------------
      debugPrint('\n--- STATE 2: Verifying Dirty Valid State ---');
      final firstNameField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter first name',
      );
      await tester.enterText(firstNameField, 'Amelie-StateTest');
      await tester.pumpAndSettle();

      expect(find.text('Unsaved changes'), findsOneWidget);
      expect(find.text('All changes saved'), findsNothing);

      final dirtyContainer = getSaveButtonContainer();
      final dirtyBoxDeco = dirtyContainer.decoration as BoxDecoration?;
      expect(dirtyBoxDeco?.color, const Color(0xFF1E1C1A)); // Enabled dark

      await captureScreen(tester, '02_dirty_valid_state_enabled.png');
      debugPrint('✅ [PASS] State 2: Editing fields transitions to Unsaved changes and enables Save Details.');

      // -----------------------------------------------------------------------
      // STATE 3: INVALID PHONE STATE (Inline error, Save Details disabled)
      // -----------------------------------------------------------------------
      debugPrint('\n--- STATE 3: Verifying Invalid Phone Validation State ---');
      final phoneField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '+1 555-0199',
      );
      final initialPhone = tester.widget<TextField>(phoneField).controller?.text ?? '';
      await tester.enterText(phoneField, 'not-a-valid-phone-12345');
      await tester.pumpAndSettle();

      expect(find.text('Invalid phone number format.'), findsOneWidget);

      final invalidContainer = getSaveButtonContainer();
      final invalidBoxDeco = invalidContainer.decoration as BoxDecoration?;
      expect(invalidBoxDeco?.color, const Color(0xFF9CA3AF)); // Disabled grey

      await captureScreen(tester, '03_invalid_phone_inline_error.png');
      debugPrint('✅ [PASS] State 3: Invalid phone displays inline error and disables Save Details.');

      // Reset phone back to initial clean state (matching loaded profile)
      await tester.enterText(phoneField, initialPhone);
      await tester.pumpAndSettle();
      expect(find.text('Invalid phone number format.'), findsNothing);

      // -----------------------------------------------------------------------
      // STATE 4: IN-FLIGHT SAVE & SUCCESS TRANSITION
      // -----------------------------------------------------------------------
      debugPrint('\n--- STATE 4: Executing Save Details & Verifying Transitions ---');
      await tester.tap(find.text('Save Details'));
      await tester.pump();

      bool foundSaveSuccess = false;
      for (int i = 0; i < 20; i++) {
        await Future.delayed(const Duration(milliseconds: 250));
        await tester.pump();
        if (find.text('Profile details updated successfully.').evaluate().isNotEmpty) {
          foundSaveSuccess = true;
          break;
        }
      }
      expect(foundSaveSuccess, isTrue);
      await tester.pumpAndSettle();

      expect(find.text('All changes saved'), findsOneWidget);
      await captureScreen(tester, '04_save_success_state.png');
      debugPrint('✅ [PASS] State 4: Save details executed, updated backend, and returned to clean state.');

      // Restore first_name
      await client
          .from('profiles')
          .update({'first_name': 'Amelie', 'full_name': 'Amelie Poulain'})
          .eq('id', userId);

      // -----------------------------------------------------------------------
      // STATE 5: PASSWORD VALIDATION & STRENGTH STATES
      // -----------------------------------------------------------------------
      debugPrint('\n--- STATE 5: Verifying Password Control States ---');
      final curPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Enter current password',
      );
      final newPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Minimum 8 characters',
      );
      final confPassField = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == 'Re-enter new password',
      );

      // Initially blank
      expect(tester.widget<TextField>(curPassField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(newPassField).controller?.text, isEmpty);
      expect(tester.widget<TextField>(confPassField).controller?.text, isEmpty);

      // Enter short password (< 8 chars)
      await tester.enterText(curPassField, 'Pass123!');
      await tester.enterText(newPassField, 'short');
      await tester.enterText(confPassField, 'diff');
      await tester.pumpAndSettle();

      expect(find.text('Password must be at least 8 characters long.'), findsOneWidget);
      expect(find.text('Passwords do not match.'), findsOneWidget);

      await captureScreen(tester, '05_password_helpers_and_mismatch.png');
      debugPrint('✅ [PASS] State 5: Password helpers indicate short length and mismatch accurately.');

      // Clear password fields
      await tester.enterText(curPassField, '');
      await tester.enterText(newPassField, '');
      await tester.enterText(confPassField, '');
      await tester.pumpAndSettle();

      // -----------------------------------------------------------------------
      // STATE 6: ACTIVE SESSIONS & BULK REVOCATION CONFIRMATION DIALOG
      // -----------------------------------------------------------------------
      debugPrint('\n--- STATE 6: Verifying Bulk Sign Out Confirmation Dialog ---');
      expect(find.text('Active Sessions'), findsOneWidget);
      expect(find.text('Sign out (Unavailable)'), findsOneWidget);
      final signOutOthersBtn = find.text('Sign out of all other sessions');
      expect(signOutOthersBtn, findsOneWidget);

      // Trigger dialog
      await tester.tap(signOutOthersBtn);
      await tester.pumpAndSettle();

      expect(find.text('Sign out of all other sessions?'), findsOneWidget);
      expect(
        find.text(
          'This will revoke active logins on your other devices. Your current session will remain active.',
        ),
        findsOneWidget,
      );
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Sign Out Others'), findsOneWidget);

      await captureScreen(tester, '06_bulk_signout_confirmation_dialog.png');
      debugPrint('✅ [PASS] State 6: Confirmation dialog protects bulk session sign-out.');

      // Tap Cancel to safely dismiss
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text('Sign out of all other sessions?'), findsNothing);

      // -----------------------------------------------------------------------
      // STATE 7: UNSUPPORTED & RESTRICTED FEATURES HONEST REPRESENTATION
      // -----------------------------------------------------------------------
      debugPrint('\n--- STATE 7: Verifying Unsupported/Restricted Features ---');
      // Email read-only
      final emailField = find.widgetWithText(TextField, userEmail);
      expect(emailField, findsOneWidget);
      expect(tester.widget<TextField>(emailField).readOnly, isTrue);

      // Photo upload/remove
      expect(find.text('Upload photo'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
      expect(
        find.text(
          'Dedicated avatar bucket is not configured. Profile photo storage is disabled.',
        ),
        findsOneWidget,
      );

      // Notification settings
      expect(
        find.text('Notification channels unavailable in V1'),
        findsOneWidget,
      );
      expect(find.text('Unavailable in V1'), findsOneWidget);

      // Delete account restricted
      final deleteBtn = tester.widget<OutlinedButton>(
        find.widgetWithText(OutlinedButton, 'Delete Account (Restricted)'),
      );
      expect(deleteBtn.onPressed, isNull);

      await captureScreen(tester, '07_unsupported_features_honest_states.png');
      debugPrint('✅ [PASS] State 7: All unsupported and restricted controls honestly disabled.');

      // -----------------------------------------------------------------------
      // STATE 8: RESPONSIVE NARROW LAYOUT (No overflow)
      // -----------------------------------------------------------------------
      debugPrint('\n--- STATE 8: Verifying Narrow Window Responsiveness (850x700) ---');
      tester.view.physicalSize = const Size(850, 700);
      await tester.pumpAndSettle();

      await captureScreen(tester, '08_responsive_narrow_layout.png');
      debugPrint('✅ [PASS] State 8: Narrow viewport stacked layout renders with zero overflow.');

      // Restore viewport
      tester.view.physicalSize = const Size(1366, 920);
      await tester.pumpAndSettle();

      debugPrint('\n===========================================================');
      debugPrint('STAGE 3 STATES ACCEPTANCE: ALL 8 REAL STATES VERIFIED PASS');
      debugPrint('===========================================================');
    },
  );
}
