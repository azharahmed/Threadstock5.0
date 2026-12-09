import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';
  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const flagshipLocationId = '22222222-2222-2222-2222-222222222222';
  const centralWarehouseLocationId = '33333333-3333-3333-3333-333333333333';

  final rootKey = GlobalKey();
  final screenshotDir = Directory('test_reports/stage5_location_scoping/screenshots');
  final artifactDir = Directory('C:/Users/Admin/.gemini/antigravity-ide/brain/35c84ed1-9e76-4e75-8c29-59d4d0eb05e5');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 600));
    final boundary = rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary != null) {
      final image = await boundary.toImage(pixelRatio: 1.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null) {
        if (!screenshotDir.existsSync()) {
          screenshotDir.createSync(recursive: true);
        }
        final bytes = byteData.buffer.asUint8List();
        final localFile = File('${screenshotDir.path}/$filename');
        localFile.writeAsBytesSync(bytes);

        if (artifactDir.existsSync()) {
          final artFile = File('${artifactDir.path}/$filename');
          artFile.writeAsBytesSync(bytes);
        }

        debugPrint('📸 [SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)');
      }
    } else {
      debugPrint('⚠️ [SCREENSHOT] Could not find RenderRepaintBoundary');
    }
  }

  testWidgets(
    'THREADSTOCK 5.0 — DASHBOARD STAGE 5: LOCATION SCOPING WINDOWS CLOSEOUT',
    (tester) async {
      final osPid = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 5 LOCATION SCOPING WINDOWS TEST — OS PID: $osPid');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // 1. Authenticate as Owner
      debugPrint('[Stage 5 Location] Authenticating as Owner...');
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);

      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'inventory.view',
          'inventory.adjust',
          'inventory.manage',
          'sales.view',
          'sales.create',
          'sales.refund',
          'purchasing.view',
          'purchasing.manage',
          'transfers.view',
          'transfers.manage',
          'customers.view',
          'customers.manage',
          'settings.view',
          'team.view',
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);

      // Mount AppShell
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: AppShell(),
          ),
        ),
      );
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 3));

      // -----------------------------------------------------------------------
      // 1. FLAGSHIP STORE (Screen 1)
      // -----------------------------------------------------------------------
      debugPrint('[Stage 5 Location] 1. Flagship Store selected...');
      expect(find.textContaining('Flagship Store'), findsWidgets);
      expect(find.text('₹9500.00'), findsOneWidget, reason: 'Flagship Store has pilot net sales ₹9,500.00');
      await captureScreen(tester, '01_stage5_location_flagship_store_windows.png');

      // -----------------------------------------------------------------------
      // 2. CENTRAL WAREHOUSE (Screen 2)
      // -----------------------------------------------------------------------
      debugPrint('[Stage 5 Location] 2. Switching to Central Warehouse...');
      CurrentBusinessService.instance.setSelectedLocation(centralWarehouseLocationId);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.textContaining('Central Warehouse'), findsWidgets);
      expect(find.text('₹0.00'), findsOneWidget, reason: 'Central warehouse has ₹0.00 sales');
      expect(find.text('₹9500.00'), findsNothing, reason: 'No stale sales from Flagship Store');
      await captureScreen(tester, '02_stage5_location_central_warehouse_windows.png');

      // -----------------------------------------------------------------------
      // 3. ALL LOCATIONS (Screen 3)
      // -----------------------------------------------------------------------
      debugPrint('[Stage 5 Location] 3. Switching to All Locations...');
      CurrentBusinessService.instance.setSelectedLocation('all');
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.textContaining('All Locations'), findsWidgets);
      expect(find.text('₹9500.00'), findsOneWidget, reason: 'All Locations aggregates entire business ₹9,500.00');
      await captureScreen(tester, '03_stage5_location_all_locations_windows.png');

      // -----------------------------------------------------------------------
      // 4. RAPID SWITCHING BETWEEN LOCATIONS (Screen 4)
      // -----------------------------------------------------------------------
      debugPrint('[Stage 5 Location] 4. Rapid switching between locations...');
      CurrentBusinessService.instance.setSelectedLocation(centralWarehouseLocationId);
      await tester.pump();
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);
      await tester.pump();
      CurrentBusinessService.instance.setSelectedLocation(centralWarehouseLocationId);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.textContaining('Central Warehouse'), findsWidgets);
      expect(find.text('₹0.00'), findsOneWidget);
      await captureScreen(tester, '04_stage5_location_rapid_switching_windows.png');

      // -----------------------------------------------------------------------
      // 5. RETURN TO FLAGSHIP STORE AFTER SWITCHING (Screen 5)
      // -----------------------------------------------------------------------
      debugPrint('[Stage 5 Location] 5. Returning to Flagship Store...');
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      expect(find.textContaining('Flagship Store'), findsWidgets);
      expect(find.text('₹9500.00'), findsOneWidget);
      await captureScreen(tester, '05_stage5_location_return_to_flagship_windows.png');

      // -----------------------------------------------------------------------
      // 6. RESTRICTED USER LOCATION VISIBILITY (Screen 6)
      // -----------------------------------------------------------------------
      debugPrint('[Stage 5 Location] 6. Testing restricted user location visibility...');
      // Restrict permissions to store-level cashier view
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: false,
        roleName: 'Cashier',
        permissions: {
          'inventory.view',
          'sales.view',
          'sales.create',
        },
      );
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 1));

      expect(find.textContaining('Flagship Store'), findsWidgets);
      await captureScreen(tester, '06_stage5_location_restricted_user_visibility_windows.png');

      // Restore Owner permissions
      AuthorizationService.instance.setPermissionsForTesting(
        isOwner: true,
        roleName: 'Owner',
        permissions: {
          'inventory.view',
          'inventory.adjust',
          'inventory.manage',
          'sales.view',
          'sales.create',
          'sales.refund',
          'purchasing.view',
          'purchasing.manage',
          'transfers.view',
          'transfers.manage',
          'customers.view',
          'customers.manage',
          'settings.view',
          'team.view',
        },
      );
      await tester.pumpAndSettle();

      debugPrint('===========================================================');
      debugPrint('[Stage 5 Location] COMPLETED SUCCESSFULLY — OS PID: $osPid');
      debugPrint('===========================================================');
    },
  );
}
