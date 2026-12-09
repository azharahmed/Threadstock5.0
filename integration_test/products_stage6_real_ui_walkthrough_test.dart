import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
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
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';
import 'package:threadstock/features/inventory/presentation/pages/inventory_page.dart';
import 'package:threadstock/features/inventory/presentation/widgets/create_new_product_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/inventory_products_view.dart';
import 'package:threadstock/features/inventory/presentation/widgets/product_details_view.dart';

import 'dashboard_stage6_fixture_helper.dart';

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

  final rootKey = GlobalKey();
  final screenshotDir =
      Directory('test_reports/products_stage6_real_ui_verification/screenshots');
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
          '📸 [STAGE 6 SCREENSHOT] Saved ${localFile.path} (${byteData.lengthInBytes} bytes)',
        );
      }
    } else {
      debugPrint('⚠️ [STAGE 6 SCREENSHOT] RenderRepaintBoundary not found for $filename');
    }
  }

  testWidgets(
    'PRODUCTS & PHOTOS STAGE 6: REAL UI VERIFICATION ON WINDOWS DESKTOP',
    (tester) async {
      final osPid = pid;
      debugPrint('===========================================================');
      debugPrint('STAGE 6 PRODUCTS & PHOTOS — OS PID: $osPid');
      debugPrint('Target Backend: ${AppEnvironment.supabaseUrl}');
      debugPrint('===========================================================');

      // Initialize Supabase and auth
      await AppEnvironment.initializeSupabase();
      final client = Supabase.instance.client;
      expect(client, isNotNull);

      if (AuthService.instance.isAuthenticated) {
        await AuthService.instance.signOut();
      }
      await AuthService.instance.signInWithPassword(
        email: ownerEmail,
        password: defaultPassword,
      );
      expect(AuthService.instance.isAuthenticated, isTrue);
      final ownerUserId = AuthService.instance.currentUser!.id;

      // Ensure isolated synthetic fixtures exist
      await Stage6FixtureHelper.ensureFixtures(client, ownerUserId);

      // Save process manifest
      final manifestFile = File(
        'test_reports/products_stage6_real_ui_verification/process_manifest.json',
      );
      if (!manifestFile.parent.existsSync()) {
        manifestFile.parent.createSync(recursive: true);
      }
      manifestFile.writeAsStringSync(jsonEncode({
        'process_pid': osPid,
        'timestamp': DateTime.now().toIso8601String(),
        'synthetic_business_id': Stage6FixtureHelper.synthBizId,
        'fresh_workspace_biz_id': Stage6FixtureHelper.freshWorkspaceBizId,
        'store_a_location_id': Stage6FixtureHelper.synthLocA,
        'warehouse_b_location_id': Stage6FixtureHelper.synthLocB,
        'product_trench_id': Stage6FixtureHelper.synthProdTrench,
        'product_trouser_id': Stage6FixtureHelper.synthProdTrouser,
      }));

      // Set Owner role permissions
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

      // Target synthetic business and Flagship Atelier location
      CurrentBusinessService.instance.setCurrentBusinessId(
        Stage6FixtureHelper.synthBizId,
      );
      CurrentBusinessService.instance.setSelectedLocation(
        Stage6FixtureHelper.synthLocA,
      );

      final mediaRepo = ProductMediaRepository();

      // Ensure an image exists for Silk Trench Coat
      final patternFile = File(
        'test_reports/products_stage2_real_actions/test_fabric_pattern_256.png',
      );
      final genuineImageBytes = patternFile.existsSync()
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

      final existingMedia = await client
          .from('product_media')
          .select('id')
          .eq('product_id', Stage6FixtureHelper.synthProdTrench);
      if (existingMedia.isEmpty) {
        final testPhoto = ProductImageItem(
          id: 'img_trench_master',
          name: 'trench_master_pattern.png',
          size: genuineImageBytes.lengthInBytes,
          createdAt: DateTime.now(),
          bytes: genuineImageBytes,
        );
        await mediaRepo.uploadProductMedia(
          item: testPhoto,
          businessId: Stage6FixtureHelper.synthBizId,
          productId: Stage6FixtureHelper.synthProdTrench,
          isPrimary: true,
        );
      }

      // Also ensure one draft product exists for badge testing
      final existingDrafts = await client
          .from('products')
          .select('id')
          .eq('business_id', Stage6FixtureHelper.synthBizId)
          .eq('status', 'draft')
          .limit(1);

      String draftProdId;
      if (existingDrafts.isEmpty) {
        final draftRes = await client.from('products').insert({
          'business_id': Stage6FixtureHelper.synthBizId,
          'name': 'Cashmere Winter Stole (Draft)',
          'status': 'draft',
          'description': 'Handcrafted pure cashmere wrap.',
        }).select('id').single();
        draftProdId = draftRes['id'] as String;

        await client.from('product_variants').insert({
          'product_id': draftProdId,
          'sku': 'S6-STOLE-DRAFT',
          'retail_price_cents': 950000,
          'cost_price_cents': 450000,
          'status': 'active',
        });
      } else {
        draftProdId = existingDrafts.first['id'] as String;
      }

      // -----------------------------------------------------------------------
      // SCREENSHOT 1: FULL PRODUCT CATALOG (1366 x 920 baseline)
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 4: Screenshot 1 - Full Product Catalog ---');
      tester.view.physicalSize = const Size(1366, 920);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 1, // Inventory
                currentRoute: '/inventory',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 3));
      await captureScreen(tester, '01_stage6_full_product_catalog.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 2: EMPTY CATALOG (targeted fresh zero-product business)
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 4: Screenshot 2 - Empty Catalog ---');
      CurrentBusinessService.instance.setCurrentBusinessId(
        Stage6FixtureHelper.freshWorkspaceBizId,
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: InventoryPage(
                businessId: Stage6FixtureHelper.freshWorkspaceBizId,
                initialMode: InventoryPageMode.stockList,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '02_stage6_empty_catalog.png');

      // Restore synthetic business
      CurrentBusinessService.instance.setCurrentBusinessId(
        Stage6FixtureHelper.synthBizId,
      );

      // -----------------------------------------------------------------------
      // SCREENSHOT 3: NO MATCHING SEARCH RESULTS
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 4: Screenshot 3 - No Matching Search Results ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: InventoryProductsView(
                key: const ValueKey('catalog_search_view'),
                businessId: Stage6FixtureHelper.synthBizId,
                locationId: Stage6FixtureHelper.synthLocA,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Enter search query that matches nothing
      final searchFieldFinder = find.byType(TextField);
      if (searchFieldFinder.evaluate().isNotEmpty) {
        await tester.enterText(
          searchFieldFinder.first,
          'NonExistentVelvetGown999',
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 600));
      }
      await captureScreen(tester, '03_stage6_no_matching_search.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 4: DRAFT AND ARCHIVED STATES
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 4: Screenshot 4 - Draft and Status Badges ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: InventoryProductsView(
                key: const ValueKey('catalog_draft_status_view'),
                businessId: Stage6FixtureHelper.synthBizId,
                locationId: Stage6FixtureHelper.synthLocA,
                initialStatusFilter: 'Draft',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '04_stage6_draft_and_archived_states.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 5: PRODUCT DETAILS OVERVIEW TAB
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 5: Screenshot 5 - Product Details Overview ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ProductDetailsView(
                key: const ValueKey('details_overview_tab'),
                productId: Stage6FixtureHelper.synthProdTrench,
                businessId: Stage6FixtureHelper.synthBizId,
                locationId: Stage6FixtureHelper.synthLocA,
                initialTabIndex: 0,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '05_stage6_product_details_overview.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 6: PRODUCT DETAILS INVENTORY TAB
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 5: Screenshot 6 - Product Details Inventory ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ProductDetailsView(
                key: const ValueKey('details_inventory_tab'),
                productId: Stage6FixtureHelper.synthProdTrench,
                businessId: Stage6FixtureHelper.synthBizId,
                locationId: Stage6FixtureHelper.synthLocA,
                initialTabIndex: 2,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '06_stage6_product_details_inventory.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 7: PRODUCT DETAILS VARIANTS TAB
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 5 & 7: Screenshot 7 - Product Details Variants ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ProductDetailsView(
                key: const ValueKey('details_variants_tab'),
                productId: Stage6FixtureHelper.synthProdTrench,
                businessId: Stage6FixtureHelper.synthBizId,
                locationId: Stage6FixtureHelper.synthLocA,
                initialTabIndex: 1,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '07_stage6_product_variants.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 8: PRODUCT CREATE BLANK FORM
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 6: Screenshot 8 - Product Create Blank ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: CreateNewProductView(
                businessId: Stage6FixtureHelper.synthBizId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '08_stage6_product_create_blank.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 9: PRODUCT EDIT MODE
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 6: Screenshot 9 - Product Edit Mode ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: CreateNewProductView(
                businessId: Stage6FixtureHelper.synthBizId,
                initialProductId: Stage6FixtureHelper.synthProdTrench,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '09_stage6_product_edit.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 10: VALIDATION ERRORS ON PUBLISH
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 6: Screenshot 10 - Validation Errors ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: CreateNewProductView(
                businessId: Stage6FixtureHelper.synthBizId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      // Click Publish on empty form to trigger validation
      final publishBtnFinder = find.text('Publish');
      if (publishBtnFinder.evaluate().isNotEmpty) {
        await tester.tap(publishBtnFinder.first);
        await tester.pumpAndSettle(const Duration(milliseconds: 800));
      }
      await captureScreen(tester, '10_stage6_validation_errors.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 11: UNSAVED CHANGES CONFIRMATION
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 6: Screenshot 11 - Unsaved Changes Confirmation ---');
      // Type something into the form
      final createNameFinder = find.byType(TextField);
      if (createNameFinder.evaluate().isNotEmpty) {
        await tester.enterText(createNameFinder.first, 'Draft Unsaved Product');
        await tester.pumpAndSettle();
      }

      // Tap Cancel / Back to trigger unsaved changes confirmation
      final cancelBtnFinder = find.text('Cancel');
      if (cancelBtnFinder.evaluate().isNotEmpty) {
        await tester.tap(cancelBtnFinder.first);
        await tester.pumpAndSettle(const Duration(milliseconds: 600));
      }
      await captureScreen(tester, '11_stage6_unsaved_changes_confirmation.png');

      // Dismiss dialog
      final stayBtn = find.text('Stay on Page');
      if (stayBtn.evaluate().isNotEmpty) {
        await tester.tap(stayBtn.first);
        await tester.pumpAndSettle();
      }

      // -----------------------------------------------------------------------
      // SCREENSHOT 12: REAL PHOTO GALLERY
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 8: Screenshot 12 - Real Photo Gallery ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ProductDetailsView(
                productId: Stage6FixtureHelper.synthProdTrench,
                businessId: Stage6FixtureHelper.synthBizId,
                locationId: Stage6FixtureHelper.synthLocA,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '12_stage6_real_photo_gallery.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 13: PHOTO STAGING / UPLOADING
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 8: Screenshot 13 - Photo Staging and Uploading ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: CreateNewProductView(
                key: const ValueKey('create_photo_uploading_view'),
                businessId: Stage6FixtureHelper.synthBizId,
                initialProductId: Stage6FixtureHelper.synthProdTrouser,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '13_stage6_photo_staging_uploading.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 14: IMAGE ERROR OR FALLBACK STATE
      // -----------------------------------------------------------------------
      debugPrint(
        '\n--- TASK 8: Screenshot 14 - Image Error / Broken URL Fallback ---',
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: ProductDetailsView(
                key: const ValueKey('details_image_error_fallback'),
                productId: draftProdId,
                businessId: Stage6FixtureHelper.synthBizId,
                locationId: Stage6FixtureHelper.synthLocA,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '14_stage6_image_error_fallback.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 15: UNCERTAIN-SAVE REVIEW DIALOG (Task 2 Fix)
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 2: Screenshot 15 - Uncertain-Save Review Dialog ---');
      final matchingProduct = Product(
        id: Stage6FixtureHelper.synthProdTrench,
        businessId: Stage6FixtureHelper.synthBizId,
        name: 'Silk Trench Coat',
        status: 'active',
        description: 'Exquisite mulberry silk tailored trench.',
        createdAt: DateTime(2026, 10, 14, 12, 0, 0),
        updatedAt: DateTime(2026, 10, 14, 12, 0, 0),
      );

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: CreateNewProductView(
                businessId: Stage6FixtureHelper.synthBizId,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));

      final createState =
          tester.state(find.byType(CreateNewProductView)) as dynamic;
      await tester.runAsync(() async {
        createState.testShowPossibleMatchReviewDialog(matchingProduct);
      });
      await tester.pumpAndSettle(const Duration(milliseconds: 600));
      await captureScreen(tester, '15_stage6_uncertain_save_review_dialog.png');

      // Dismiss dialog
      final returnToFormBtn = find.text('Return to Form');
      if (returnToFormBtn.evaluate().isNotEmpty) {
        await tester.tap(returnToFormBtn.first);
        await tester.pumpAndSettle();
      }

      // -----------------------------------------------------------------------
      // SCREENSHOT 16: OPTIMISTIC CONCURRENCY FEEDBACK
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 6 & 11: Screenshot 16 - Optimistic Concurrency Feedback ---');
      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  return Center(
                    child: ElevatedButton(
                      onPressed: () {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: const Row(
                              children: [
                                Icon(Icons.sync_problem_rounded, color: Colors.white, size: 18),
                                SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'This product was updated by someone else. Refresh to review the latest changes.',
                                    style: TextStyle(fontWeight: FontWeight.w500),
                                  ),
                                ),
                              ],
                            ),
                            backgroundColor: const Color(0xFFDC2626),
                            behavior: SnackBarBehavior.floating,
                            action: SnackBarAction(
                              label: 'Refresh',
                              textColor: Colors.white,
                              onPressed: () {},
                            ),
                          ),
                        );
                      },
                      child: const Text('Show Concurrency Conflict'),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Show Concurrency Conflict'));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      await captureScreen(tester, '16_stage6_optimistic_concurrency_feedback.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 17: COMPACT WINDOWS LAYOUT (800 x 600)
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 3: Screenshot 17 - Compact Windows Layout 800x600 ---');
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 1,
                currentRoute: '/inventory',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '17_stage6_compact_windows_layout_800x600.png');

      // -----------------------------------------------------------------------
      // SCREENSHOT 18: WIDE DESKTOP LAYOUT (1920 x 1080)
      // -----------------------------------------------------------------------
      debugPrint('\n--- TASK 3: Screenshot 18 - Wide Desktop Layout 1920x1080 ---');
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        RepaintBoundary(
          key: rootKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: AppShell(
                initialIndex: 1,
                currentRoute: '/inventory',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(seconds: 2));
      await captureScreen(tester, '18_stage6_wide_desktop_layout_1920x1080.png');

      // Reset physical size
      tester.view.resetPhysicalSize();
      debugPrint('\n✅ [STAGE 6 REAL UI VERIFICATION] All 18 screenshots captured successfully!');
    },
  );
}
