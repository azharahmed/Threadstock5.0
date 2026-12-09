import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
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
  const testCategoryId = '11119999-2222-3333-4444-179198600006';
  const testBrandId = '22229999-3333-4444-5555-179198600006';
  const testSupplierId = '00009999-1111-2222-3333-179198600006';
  const testColorOptionValueId = '33339999-4444-5555-6666-179198600006';

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/products_stage4_real_persistence/screenshots');
  final artifactDir = Directory(
      'C:/Users/Admin/.gemini/antigravity-ide/brain/16513715-4406-4cc5-84b1-e0076dcf9420');

  final patternFile =
      File('test_reports/products_stage2_real_actions/test_fabric_pattern_256.png');
  final validPngBytes = patternFile.existsSync()
      ? patternFile.readAsBytesSync()
      : Uint8List.fromList([
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
          0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
          0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
          0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
          0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41,
          0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0x00,
          0x00, 0x03, 0x01, 0x01, 0x00, 0x18, 0xDD, 0x8D,
          0xB0, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E,
          0x44, 0xAE, 0x42, 0x60, 0x82,
        ]);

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
    'THREADSTOCK 5.0 — PRODUCTS & PHOTOS STAGE 4: WINDOWS PROCESS #1 (CREATE & PERSIST)',
    (tester) async {
      final osPid = pid;
      final startTime = DateTime.now().toIso8601String();
      final exePath = Platform.resolvedExecutable;

      debugPrint('===========================================================');
      debugPrint('WINDOWS PROCESS #1 STARTING');
      debugPrint('OS PID: $osPid');
      debugPrint('Timestamp: $startTime');
      debugPrint('Executable: $exePath');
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

      // Authenticate as Owner
      debugPrint('[Process #1] Authenticating as Owner...');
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

      final productRepo = ProductRepository();
      final mediaRepo = ProductMediaRepository();

      // 1. Create and publish test-owned product
      final runTimestamp = DateTime.now().millisecondsSinceEpoch;
      final productName = 'Stage4 Windows Couture Gown $runTimestamp';
      final sku1 = 'S4-WIN-P1-$runTimestamp';

      debugPrint('[Process #1] Creating and publishing product: $productName...');
      final publishedProduct = await productRepo.publishProduct(
        businessId: targetBizId,
        name: productName,
        description: 'Windows Process 1 Verified Couture Silk Gown',
        categoryId: testCategoryId,
        brandId: testBrandId,
        supplierId: testSupplierId,
        taxCategory: 'standard',
        sku: sku1,
        costPriceCents: 12500,  // ₹125.00
        retailPriceCents: 27500, // ₹275.00
        trackStockLevels: true,
        tags: ['windows', 'process1', 'silk', 'restart'],
      );

      expect(publishedProduct.id, isNotNull);
      final productId = publishedProduct.id;

      // 2. Add second variant directly to PostgreSQL
      final sku2 = 'S4-WIN-P2-M-$runTimestamp';
      final v2Row = await client.from('product_variants').insert({
        'product_id': productId,
        'sku': sku2,
        'barcode': '89020002$runTimestamp',
        'color': 'Burgundy',
        'color_option_value_id': testColorOptionValueId,
        'size': 'M',
        'material': 'Silk',
        'retail_price_cents': 29500, // ₹295.00
        'cost_price_cents': 13500,   // ₹135.00
        'status': 'active',
      }).select().single();

      // 3. Upload real image
      final testPhoto = ProductImageItem(
        id: 'img_win_$runTimestamp',
        name: 'win_gown_front.png',
        size: validPngBytes.lengthInBytes,
        createdAt: DateTime.now(),
        bytes: validPngBytes,
      );

      final uploadedPhoto = await mediaRepo.uploadProductMedia(
        item: testPhoto,
        businessId: targetBizId,
        productId: productId,
        isPrimary: true,
        colorOptionValueId: testColorOptionValueId,
        isColorPrimary: true,
      );

      expect(uploadedPhoto.storagePath, isNotNull);

      // 4. Save checkpoint for Process 2
      final checkpointData = {
        'process1Pid': osPid,
        'process1Timestamp': startTime,
        'process1Exe': exePath,
        'productId': productId,
        'productName': productName,
        'sku1': sku1,
        'sku2': sku2,
        'variant2Id': v2Row['id'],
        'storagePath': uploadedPhoto.storagePath,
        'retailPriceCents1': 27500,
        'retailPriceCents2': 29500,
      };

      final checkpointFile = File('config/stage4_product_checkpoint.json');
      checkpointFile.writeAsStringSync(jsonEncode(checkpointData));
      debugPrint('[Process #1] Checkpoint written to ${checkpointFile.path}');

      // 5. Render UI inside AppShell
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

      await captureScreen(tester, '01_stage4_process1_product_saved.png');

      debugPrint('===========================================================');
      debugPrint('[Process #1] COMPLETED SUCCESSFULLY');
      debugPrint('PID: $osPid | Product ID: $productId');
      debugPrint('===========================================================');
    },
  );
}
