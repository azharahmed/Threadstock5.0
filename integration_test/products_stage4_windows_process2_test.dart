import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const ownerEmail = 'owner@pilot.local';
  const defaultPassword = 'Test1234!';
  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/products_stage4_real_persistence/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/16513715-4406-4cc5-84b1-e0076dcf9420');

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
    } else {
      debugPrint('⚠️ [SCREENSHOT] Could not find RenderRepaintBoundary');
    }
  }

  testWidgets(
    'THREADSTOCK 5.0 — PRODUCTS & PHOTOS STAGE 4: WINDOWS PROCESS #2 (RELAUNCH & REOPEN)',
    (tester) async {
      final osPid = pid;
      final startTime = DateTime.now().toIso8601String();
      final exePath = Platform.resolvedExecutable;

      debugPrint('===========================================================');
      debugPrint('WINDOWS PROCESS #2 STARTING (NEW OS PROCESS)');
      debugPrint('OS PID: $osPid');
      debugPrint('Timestamp: $startTime');
      debugPrint('Executable: $exePath');
      debugPrint('Target Endpoint: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // 1. Read checkpoint from Process 1
      final checkpointFile = File('config/stage4_product_checkpoint.json');
      expect(checkpointFile.existsSync(), isTrue, reason: 'Process 1 checkpoint must exist on disk');
      final checkpoint = jsonDecode(checkpointFile.readAsStringSync()) as Map<String, dynamic>;

      final process1Pid = checkpoint['process1Pid'] as int;
      final productId = checkpoint['productId'] as String;
      final expectedName = checkpoint['productName'] as String;
      final storagePath = checkpoint['storagePath'] as String;
      final expectedRetail1 = checkpoint['retailPriceCents1'] as int;
      final expectedRetail2 = checkpoint['retailPriceCents2'] as int;

      debugPrint('[Process #2] Validating process boundary separation...');
      debugPrint('Process 1 PID: $process1Pid | Process 2 PID: $osPid');
      expect(osPid, isNot(equals(process1Pid)), reason: 'Process 2 must be an independent new OS process');

      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }

      // 2. Authenticate fresh in Process 2
      debugPrint('[Process #2] Authenticating in new OS process...');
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
        },
      );

      CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);

      // 3. Independent PostgreSQL re-query
      debugPrint('[Process #2] Querying PostgreSQL for persisted product $productId...');
      final prodRow = await client.from('products').select().eq('id', productId).single();
      expect(prodRow['name'], expectedName);
      expect(prodRow['status'], 'active');
      expect(prodRow['published_at'], isNotNull);
      expect(prodRow['track_stock_levels'], isTrue);

      // Verify variants & exact integer prices
      final variantRows = await client.from('product_variants').select().eq('product_id', productId);
      expect(variantRows.length, 2);
      final prices = variantRows.map((r) => r['retail_price_cents']).toSet();
      expect(prices, containsAll([expectedRetail1, expectedRetail2]));

      // Verify photo persisted in Storage
      final photoBytes = await client.storage.from('product-media').download(storagePath);
      expect(photoBytes.lengthInBytes, greaterThan(0));

      final productRepo = ProductRepository();

      // 4. Render reloaded product UI
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ProductDetailsView(
                productId: productId,
                businessId: targetBizId,
                productRepository: productRepo,
              ),
            ),
          ),
        ),
      );

      await tester.pump();
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await Future.delayed(const Duration(milliseconds: 800));
      await tester.pumpAndSettle();

      await captureScreen(tester, '02_stage4_process2_relaunched_product.png');

      // 5. Test location switching in context and switch tab to Inventory
      debugPrint('[Process #2] Switching tab to Inventory and changing location context...');
      await tester.tap(find.text('Inventory'));
      await tester.pumpAndSettle();
      CurrentBusinessService.instance.setSelectedLocation('aaaa9999-bbbb-cccc-dddd-179198600006');
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await captureScreen(tester, '03_stage4_process2_location_switched.png');

      // 6. Clean up only the run-scoped test product and storage object
      debugPrint('[Process #2] Cleaning up test-owned run records...');
      try {
        await client.storage.from('product-media').remove([storagePath]);
      } catch (_) {}

      try {
        await client.from('product_media').delete().eq('product_id', productId);
        await client.from('product_variants').delete().eq('product_id', productId);
        await client.from('products').delete().eq('id', productId);
      } catch (_) {}

      if (checkpointFile.existsSync()) {
        checkpointFile.deleteSync();
      }

      debugPrint('===========================================================');
      debugPrint('[Process #2] COMPLETED SUCCESSFULLY');
      debugPrint('Process 1 PID: $process1Pid -> Process 2 PID: $osPid');
      debugPrint('Real persistence verified across OS process restart!');
      debugPrint('===========================================================');
    },
  );
}
