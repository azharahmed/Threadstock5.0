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
    'STAGE 4 CLOSEOUT — PROCESS 2: COLD START VERIFICATION OF PERSISTED FINANCIAL DATA',
    (tester) async {
      final osPid2 = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 4 CLOSEOUT PROCESS 2 — OS PID: $osPid2');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // Verify cold restart: check PID 1 from tracker
      final pidTrackerFile = File('test_reports/stage4_closeout_pids.json');
      expect(pidTrackerFile.existsSync(), isTrue, reason: 'PID tracker from Process 1 must exist');
      final trackerData = jsonDecode(pidTrackerFile.readAsStringSync()) as Map<String, dynamic>;
      final osPid1 = trackerData['process1_pid'] as int;

      debugPrint('[Cold Restart Proof] Process 1 PID: $osPid1');
      debugPrint('[Cold Restart Proof] Process 2 PID: $osPid2');
      expect(osPid2, isNot(equals(osPid1)), reason: 'Process 2 must be an independent cold process with a distinct PID');

      // Record Process 2 PID
      trackerData['process2_pid'] = osPid2;
      trackerData['process2_timestamp'] = DateTime.now().toIso8601String();
      pidTrackerFile.writeAsStringSync(jsonEncode(trackerData));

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

      expect((dbSales as List).length, equals(2));
      expect((dbReturns as List).length, equals(2));

      int totalGrossSales = 0;
      for (final s in dbSales) {
        totalGrossSales += (s['subtotal_minor'] as num).toInt();
      }
      int totalReturnsSubtotal = 0;
      for (final r in dbReturns) {
        totalReturnsSubtotal += (r['refund_subtotal_minor'] as num).toInt();
      }
      final netMerchandiseSales = totalGrossSales - totalReturnsSubtotal;
      expect(netMerchandiseSales, equals(950000), reason: 'Re-queried Net Merchandise Sales must be ₹9,500.00');

      // 3. Mount AppShell in fresh process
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

      // 4. Capture screenshot of Process 2 Dashboard after cold restart
      await captureScreen(tester, '02_stage4_closeout_process2_dashboard.png');

      // 5. Verify UI displays identical persisted Net Sales ₹9500.00
      expect(find.text('₹9500.00'), findsOneWidget, reason: "Today's Sales must persist Net Sales ₹9500.00 after cold restart");

      debugPrint('===========================================================');
      debugPrint('STAGE 4 CLOSEOUT PROCESS 2 FINISHED — OS PID: $osPid2');
      debugPrint('===========================================================');
    },
  );
}
