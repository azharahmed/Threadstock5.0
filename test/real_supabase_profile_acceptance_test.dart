@Tags(['live_local_docker'])
library;
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/features/profile/data/user_profile_service.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/presentation/pages/profile_page.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  const testSupabaseUrl = 'https://dhcdvlcapsruhomrozxg.supabase.co';
  const testSupabaseKey =
      'sb_publishable_eQzfDHfE5SWTnUVsZ9-gkQ_ZrmeGx5H';

  const userAEmail = 'test.user.alpha.2026@mailinator.com';
  const userBEmail = 'test.user.bravo.2026@mailinator.com';
  const commonPassword = 'Password123!#';

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});
    try {
      await Supabase.initialize(
        url: testSupabaseUrl,
        publishableKey: testSupabaseKey,
      );
    } catch (_) {
      // Already initialized
    }
    await AuthService.instance.initialize();
  });

  setUp(() {
    UserProfileService.resetForTesting();
    UserSessionService.resetForTesting();
    ProfilePage.resetForTesting();
  });

  tearDown(() async {
    await AuthService.instance.signOut();
    UserProfileService.resetForTesting();
    UserSessionService.resetForTesting();
    ProfilePage.resetForTesting();
  });

  group('REAL SUPABASE BACKEND STAGE 1 ACCEPTANCE TEST', () {
    testWidgets('Live UI verification with two test accounts on isolated backend', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final client = Supabase.instance.client;

      // ========================================================
      // STEP 1: Authenticate User A against isolated test backend
      // ========================================================
      debugPrint('[TEST TRACE] Authenticating User A ($userAEmail)...');
      final authResA = await AuthService.instance.signInWithPassword(
        email: userAEmail,
        password: commonPassword,
      );
      expect(authResA.user, isNotNull);
      final userAId = authResA.user!.id;
      debugPrint('[TEST TRACE] User A Signed in: ID=$userAId');

      // Query raw database row for User A to compare
      final rawProfileA = await client
          .from('profiles')
          .select()
          .eq('id', userAId)
          .single();
      debugPrint('[TEST TRACE] Database Profile A: ${jsonEncode(rawProfileA)}');
      expect(rawProfileA['first_name'], 'Amelie');
      expect(rawProfileA['last_name'], 'Poulain');

      // Pump ProfilePage in live UI
      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pump();
      // Allow async load to complete
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Verify User A exact values in the rendered UI
      expect(find.text('Amelie'), findsOneWidget);
      expect(find.text('Poulain'), findsOneWidget);
      expect(find.text(userAEmail), findsOneWidget);
      expect(find.text('AP'), findsOneWidget); // Initials for Amelie Poulain

      // Strict check: zero Admin User fallbacks
      expect(find.text('Admin User'), findsNothing);
      expect(find.text('admin@threadstock.app'), findsNothing);
      expect(find.text('+91 98765 43210'), findsNothing);
      expect(find.text('AD'), findsNothing);

      // Verify verified badge
      expect(find.text('Verified'), findsOneWidget);

      // ========================================================
      // STEP 2: Real Profile Edit & Persistence to Database
      // ========================================================
      debugPrint('[TEST TRACE] Editing User A profile via UI...');
      final firstNameField = find.widgetWithText(TextField, 'Amelie');
      await tester.enterText(firstNameField, 'Amelie-Claire');
      await tester.pump();

      await tester.tap(find.text('Save Details'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pumpAndSettle();

      expect(find.text('Profile details updated successfully.'), findsOneWidget);

      // Verify live database record was actually mutated on Supabase
      final updatedDbProfileA = await client
          .from('profiles')
          .select()
          .eq('id', userAId)
          .single();
      debugPrint(
        '[TEST TRACE] Database Profile A after save: ${jsonEncode(updatedDbProfileA)}',
      );
      expect(updatedDbProfileA['first_name'], 'Amelie-Claire');
      expect(updatedDbProfileA['full_name'], 'Amelie-Claire Poulain');

      // ========================================================
      // STEP 3: Refresh & Application Restart simulation
      // ========================================================
      debugPrint('[TEST TRACE] Simulating page refresh/restart for User A...');
      UserProfileService.instance.clear();
      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      expect(find.text('Amelie-Claire'), findsOneWidget);
      expect(find.text('Poulain'), findsOneWidget);
      expect(find.text('AP'), findsOneWidget);

      // Restore first name for idempotency
      await client
          .from('profiles')
          .update({'first_name': 'Amelie', 'full_name': 'Amelie Poulain'})
          .eq('id', userAId);

      // ========================================================
      // STEP 4: Logout and Account Switching
      // ========================================================
      debugPrint('[TEST TRACE] Signing out User A...');
      await AuthService.instance.signOut();
      await tester.pumpAndSettle();

      // Verify previous user's data is cleared from service
      expect(UserProfileService.instance.currentProfile, isNull);

      // ========================================================
      // STEP 5: Authenticate User B against isolated test backend
      // ========================================================
      debugPrint('[TEST TRACE] Authenticating User B ($userBEmail)...');
      final authResB = await AuthService.instance.signInWithPassword(
        email: userBEmail,
        password: commonPassword,
      );
      expect(authResB.user, isNotNull);
      final userBId = authResB.user!.id;
      debugPrint('[TEST TRACE] User B Signed in: ID=$userBId');

      // Query raw database row for User B
      final rawProfileB = await client
          .from('profiles')
          .select()
          .eq('id', userBId)
          .single();
      debugPrint('[TEST TRACE] Database Profile B: ${jsonEncode(rawProfileB)}');
      expect(rawProfileB['first_name'], 'Gianni');
      expect(rawProfileB['last_name'], 'Verso');

      // Pump ProfilePage for User B
      await tester.pumpWidget(const MaterialApp(home: ProfilePage()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();

      // Verify User B exact values in the rendered UI
      expect(find.text('Gianni'), findsOneWidget);
      expect(find.text('Verso'), findsOneWidget);
      expect(find.text(userBEmail), findsOneWidget);
      expect(find.text('GV'), findsOneWidget); // Initials for Gianni Verso

      // Verify User A data is completely gone
      expect(find.text('Amelie'), findsNothing);
      expect(find.text('Amelie-Claire'), findsNothing);
      expect(find.text('Poulain'), findsNothing);
      expect(find.text(userAEmail), findsNothing);
      expect(find.text('AP'), findsNothing);

      // Strict check: zero Admin User fallbacks
      expect(find.text('Admin User'), findsNothing);
      expect(find.text('admin@threadstock.app'), findsNothing);
      expect(find.text('+91 98765 43210'), findsNothing);
      expect(find.text('AD'), findsNothing);

      debugPrint('[TEST TRACE] STAGE 1 ACCEPTANCE TEST PASSED WITH 100% REAL SUPABASE DATA!');
    });
  });
}
