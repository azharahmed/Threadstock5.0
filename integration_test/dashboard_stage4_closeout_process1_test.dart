import 'dart:convert';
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
  const secondLocationId = '33333333-3333-3333-3333-333333333333';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/stage4_closeout/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/35c84ed1-9e76-4e75-8c29-59d4d0eb05e5');

  Future<void> captureScreen(WidgetTester tester, String filename) async {
    await tester.pump();
    await Future.delayed(const Duration(milliseconds: 600));
    final boundary =
        rootKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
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

        debugPrint(
          '📸 [SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    }
  }

  testWidgets(
    'STAGE 4 CLOSEOUT — PROCESS 1: INITIAL RECONCILED DASHBOARD & SCOPE ISOLATION',
    (tester) async {
      final osPid1 = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 4 CLOSEOUT PROCESS 1 — OS PID: $osPid1');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // Save PID 1 for cross-process cold start verification
      final pidTrackerFile = File('test_reports/stage4_closeout_pids.json');
      if (!pidTrackerFile.parent.existsSync()) {
        pidTrackerFile.parent.createSync(recursive: true);
      }
      pidTrackerFile.writeAsStringSync(jsonEncode({
        'process1_pid': osPid1,
        'process1_timestamp': DateTime.now().toIso8601String(),
      }));

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      // 1. Authenticate as Owner
      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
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

      // Select Flagship Location
      CurrentBusinessService.instance.setCurrentBusinessId(pilotBusinessId);
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);

      // 2. Independently query PostgreSQL records
      final dbSales = await client
          .from('sales')
          .select('id, subtotal_minor, tax_minor, total_minor, status')
          .eq('business_id', pilotBusinessId)
          .eq('location_id', flagshipLocationId)
          .eq('status', 'completed');
      final dbReturns = await client
          .from('sale_returns')
          .select('id, return_number, refund_subtotal_minor, refund_tax_minor, refund_total_minor, status')
          .eq('business_id', pilotBusinessId)
          .eq('location_id', flagshipLocationId)
          .eq('status', 'completed');

      debugPrint('[Process 1] Completed Sales Count: ${(dbSales as List).length}');
      debugPrint('[Process 1] Completed Returns Count: ${(dbReturns as List).length}');

      // Calculate expected financial metrics
      int expectedGrossSales = 0;
      int expectedGrossCharged = 0;
      for (final s in dbSales) {
        expectedGrossSales += (s['subtotal_minor'] as num).toInt();
        expectedGrossCharged += (s['total_minor'] as num).toInt();
      }

      int expectedReturnsSubtotal = 0;
      int expectedRefundTotal = 0;
      for (final r in dbReturns) {
        expectedReturnsSubtotal += (r['refund_subtotal_minor'] as num).toInt();
        expectedRefundTotal += (r['refund_total_minor'] as num).toInt();
      }

      final expectedNetSales = expectedGrossSales - expectedReturnsSubtotal;
      final expectedNetCollected = expectedGrossCharged - expectedRefundTotal;

      debugPrint('[Process 1] Reconciled Expected Metrics:');
      debugPrint('  Gross Merchandise Sales: ₹${expectedGrossSales / 100}');
      debugPrint('  Return Merchandise Subtotal: ₹${expectedReturnsSubtotal / 100}');
      debugPrint('  Net Merchandise Sales: ₹${expectedNetSales / 100}');
      debugPrint('  Refund Total: ₹${expectedRefundTotal / 100}');
      debugPrint('  Net Collected: ₹${expectedNetCollected / 100}');

      expect(expectedNetSales, equals(950000), reason: 'Net Merchandise Sales must equal exactly ₹9,500.00');

      // 3. Mount AppShell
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

      // 4. Capture screenshot of Process 1 Dashboard
      await captureScreen(tester, '01_stage4_closeout_process1_dashboard.png');

      // 5. Verify UI displays Net Sales ₹9500.00
      expect(find.text('₹9500.00'), findsOneWidget, reason: "Today's Sales must display Net Sales ₹9500.00");

      // 6. Test Location Isolation (Switch to Second Location)
      CurrentBusinessService.instance.setSelectedLocation(secondLocationId);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      await captureScreen(tester, '01_stage4_closeout_location_b_dashboard.png');
      expect(find.text('₹0.00'), findsWidgets, reason: 'Second location must report zero sales');

      // Restore Flagship Location
      CurrentBusinessService.instance.setSelectedLocation(flagshipLocationId);
      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));

      debugPrint('===========================================================');
      debugPrint('STAGE 4 CLOSEOUT PROCESS 1 FINISHED — OS PID: $osPid1');
      debugPrint('===========================================================');
    },
  );
}
