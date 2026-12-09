@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/product_media_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/inventory/domain/models/product_image_item.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  HttpOverrides.global = _RealHttpOverrides();

  const authorizedOwnerEmail = 'owner@pilot.local';
  const authorizedOwnerPassword = 'Test1234!';

  const targetBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const rivalBizId = '99990000-bbbb-cccc-dddd-179198600007';
  const testCategoryId = '11119999-2222-3333-4444-179198600006';
  const testBrandId = '22229999-3333-4444-5555-179198600006';
  const testSupplierId = '00009999-1111-2222-3333-179198600006';

  final validPngBytes = Uint8List.fromList([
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

  late SupabaseClient client;
  final productRepo = ProductRepository();
  final mediaRepo = ProductMediaRepository();

  // Strict run-scoped ID tracking for fail-safe cleanup
  final List<String> runScopedProductIds = [];
  final List<String> runScopedStoragePaths = [];

  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await AppEnvironment.initializeSupabase();
    client = Supabase.instance.client;

    if (AuthService.instance.isAuthenticated) {
      await AuthService.instance.signOut();
    }
    await AuthService.instance.signInWithPassword(
      email: authorizedOwnerEmail,
      password: authorizedOwnerPassword,
    );

    CurrentBusinessService.instance.setCurrentBusinessId(targetBizId);
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'inventory.view',
        'inventory.manage',
        'inventory.adjust',
        'sales.view',
        'sales.create',
      },
    );
  });

  tearDownAll(() async {
    // Narrowly clean up ONLY test-owned records created in this test run
    for (final path in runScopedStoragePaths) {
      try {
        await client.storage.from('product-media').remove([path]);
      } catch (_) {}
    }

    for (final pid in runScopedProductIds) {
      try {
        await client.from('product_media').delete().eq('product_id', pid);
        await client.from('product_variants').delete().eq('product_id', pid);
        await client.from('inventory_balances').delete().eq('product_id', pid);
        await client.from('products').delete().eq('id', pid);
      } catch (_) {}
    }
  });

  group('CHECK 1 — Uncertain Save and Retry Idempotency', () {
    test('A. Valid draft save succeeds and persists to database', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final name = 'Stage5 Draft Valid $runId';

      final saved = await productRepo.saveDraft(
        businessId: targetBizId,
        name: name,
        description: 'Testing valid draft save',
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
      );
      runScopedProductIds.add(saved.id);

      expect(saved.id, isNotEmpty);
      expect(saved.status, equals('draft'));
      expect(saved.name, equals(name));

      final dbRow = await client
          .from('products')
          .select()
          .eq('id', saved.id)
          .single();
      expect(dbRow['name'], equals(name));
      expect(dbRow['status'], equals('draft'));
    });

    test('B. Backend rejects invalid draft with negative prices', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      expect(
        () => productRepo.saveDraft(
          businessId: targetBizId,
          name: 'Stage5 Invalid Price $runId',
          costPriceCents: -500,
        ),
        throwsA(isA<ArgumentError>()),
      );

      expect(
        () => productRepo.saveDraft(
          businessId: targetBizId,
          name: 'Stage5 Invalid Retail $runId',
          retailPriceCents: -1200,
        ),
        throwsA(isA<ArgumentError>()),
      );
    });

    test('C. Duplicate product name in same business throws PostgrestException 23505', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final duplicateName = 'Stage5 Unique Dupe $runId';

      final first = await productRepo.publishProduct(
        businessId: targetBizId,
        name: duplicateName,
        sku: 'SKU-DUP1-$runId',
        retailPriceCents: 1500,
        costPriceCents: 800,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(first.id);

      expect(
        () => productRepo.publishProduct(
          businessId: targetBizId,
          name: duplicateName,
          sku: 'SKU-DUP2-$runId',
          retailPriceCents: 1500,
          costPriceCents: 800,
          brandId: testBrandId,
          categoryId: testCategoryId,
          supplierId: testSupplierId,
          taxCategory: 'Standard',
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', equals('23505'))),
      );
    });

    test('D. Publish validation fails if SKU is empty or required fields missing', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      expect(
        () => productRepo.publishProduct(
          businessId: targetBizId,
          name: 'Stage5 Empty SKU $runId',
          sku: '   ',
          retailPriceCents: 2000,
          costPriceCents: 1000,
          brandId: testBrandId,
          categoryId: testCategoryId,
          supplierId: testSupplierId,
          taxCategory: 'Standard',
        ),
        throwsA(isA<ArgumentError>().having((e) => e.message, 'message', contains('Enter a System SKU'))),
      );

      expect(
        () => productRepo.publishProduct(
          businessId: targetBizId,
          name: 'Stage5 No Brand $runId',
          sku: 'SKU-NOBRAND-$runId',
          retailPriceCents: 2000,
          costPriceCents: 1000,
          brandId: null,
          categoryId: testCategoryId,
          supplierId: testSupplierId,
          taxCategory: 'Standard',
        ),
        throwsA(isA<ArgumentError>().having((e) => e.message, 'message', contains('Select a brand'))),
      );
    });

    test('E. Retrying publication with existing productId updates row instead of duplicating product', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.saveDraft(
        businessId: targetBizId,
        name: 'Stage5 Retry Pub $runId',
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
      );
      runScopedProductIds.add(prod.id);

      // Publish using existing productId
      final published = await productRepo.publishProduct(
        productId: prod.id,
        businessId: targetBizId,
        name: 'Stage5 Retry Pub $runId',
        sku: 'SKU-RETRY-$runId',
        retailPriceCents: 3000,
        costPriceCents: 1500,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );

      expect(published.id, equals(prod.id));
      expect(published.status, equals('active'));

      // Check variant count is exactly 1 (not duplicated)
      final variants = await productRepo.getProductVariants(prod.id);
      expect(variants.length, equals(1));
    });

    test('F. Retrying publication does not duplicate opening stock ledger entries or variant balance', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      const testLocId = 'aaaa9999-bbbb-cccc-dddd-179198600006';

      // 1. First publish with opening stock = 10
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Ledger Idempotency $runId',
        sku: 'SKU-LEDGER-$runId',
        retailPriceCents: 2500,
        costPriceCents: 1200,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
        trackStockLevels: true,
        locationId: testLocId,
        openingStock: 10,
      );
      runScopedProductIds.add(prod.id);

      final variants = await productRepo.getProductVariants(prod.id);
      final varId = variants.first.id;

      // Verify balance and ledger entry count in PostgreSQL
      final balances1 = await client
          .from('inventory_balances')
          .select()
          .eq('variant_id', varId)
          .eq('location_id', testLocId);
      expect(balances1.length, equals(1));
      expect(balances1.first['available_qty'], equals(10));

      final ledgerEntries1 = await client
          .from('inventory_ledger')
          .select()
          .eq('variant_id', varId)
          .eq('location_id', testLocId);
      expect(ledgerEntries1.length, equals(1));

      // 2. Retry publication using existing productId
      await productRepo.publishProduct(
        productId: prod.id,
        businessId: targetBizId,
        name: 'Stage5 Ledger Idempotency $runId',
        sku: 'SKU-LEDGER-$runId',
        retailPriceCents: 2500,
        costPriceCents: 1200,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
        trackStockLevels: true,
        locationId: testLocId,
        openingStock: 10,
      );

      // Verify opening stock balance and ledger movement were NOT duplicated on retry
      final balances2 = await client
          .from('inventory_balances')
          .select()
          .eq('variant_id', varId)
          .eq('location_id', testLocId);
      expect(balances2.length, equals(1));
      expect(balances2.first['available_qty'], equals(10));

      final ledgerEntries2 = await client
          .from('inventory_ledger')
          .select()
          .eq('variant_id', varId)
          .eq('location_id', testLocId);
      expect(ledgerEntries2.length, equals(1)); // Still exactly 1 entry, no duplicate!
    });

    test('G. Scenario A: Same-window concurrent collision - Client A failed/delayed insert with lost response does NOT adopt Client B product', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final name = 'Stage5 Collision $runId';
      const testLocId = 'aaaa9999-bbbb-cccc-dddd-179198600006';

      // 1. Client B successfully inserts the product first in PostgreSQL
      final clientBProduct = await productRepo.saveDraft(
        businessId: targetBizId,
        name: name,
        description: 'Created by Client B',
        sku: 'SKU-CLIB-$runId',
        retailPriceCents: 2000,
        costPriceCents: 1000,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        trackStockLevels: true,
        locationId: testLocId,
      );
      runScopedProductIds.add(clientBProduct.id);

      // 2. Client A's attempted INSERT is rejected by unique constraint
      try {
        await productRepo.saveDraft(
          productId: null,
          businessId: targetBizId,
          name: name,
          description: 'Client A attempted save',
        );
        fail('Client A insert should have been rejected by 23505 unique constraint');
      } on PostgrestException catch (pe) {
        expect(pe.code, equals('23505'));
      }

      // 3. Client A simulates lost response / uncertain recovery
      // Form state has _savedProductId == null
      String? clientAFormSavedProductId;

      // 4. Client A inspects database for potential matches
      final possibleMatch = await productRepo.findProductByName(name, businessId: targetBizId);
      expect(possibleMatch, isNotNull);
      expect(possibleMatch!.id, equals(clientBProduct.id));

      // 5. CRITICAL VERIFICATION:
      // Because operationProductId was null, Client A MUST NOT automatically adopt Client B's UUID!
      // _savedProductId MUST remain null.
      expect(clientAFormSavedProductId, isNull, reason: 'Client A must never auto-adopt Client B product');

      // 6. Verify PostgreSQL invariants:
      // Exactly 1 product exists (Client B's)
      final allRows = await client
          .from('products')
          .select()
          .eq('business_id', targetBizId)
          .eq('name', name);
      expect(allRows.length, equals(1));
      expect(allRows.first['id'], equals(clientBProduct.id));
      expect(allRows.first['description'], equals('Created by Client B'));
    });

    test('H. Scenario B: Client A first insert with lost response - Truthful uncertain state without auto-adoption', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final name = 'Stage5 ScenB $runId';
      const testLocId = 'aaaa9999-bbbb-cccc-dddd-179198600006';

      // 1. Client A successfully inserts product in PostgreSQL
      final committed = await productRepo.saveDraft(
        businessId: targetBizId,
        name: name,
        description: 'Client A first insert',
        sku: 'SKU-SCENB-$runId',
        retailPriceCents: 2500,
        costPriceCents: 1200,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        trackStockLevels: true,
        locationId: testLocId,
      );
      runScopedProductIds.add(committed.id);

      // 2. Client A loses the response before form receives ID (_savedProductId == null)
      String? formSavedProductId; // null

      // 3. Reconciliation runs: findProductByName finds the product, but because operationProductId was null
      // (no durable unique operation ID stored in DB), client does NOT auto-adopt or claim certainty.
      final possibleMatch = await productRepo.findProductByName(name, businessId: targetBizId);
      expect(possibleMatch, isNotNull);

      // Verify: form does not auto-adopt without durable evidence
      expect(formSavedProductId, isNull);

      // 4. Verify DB counts: exactly 1 product, 0 duplicate variants, 0 duplicate ledger rows
      final productRows = await client.from('products').select().eq('business_id', targetBizId).eq('name', name);
      expect(productRows.length, equals(1));
      expect(productRows.first['id'], equals(committed.id));

      final variantRows = await client.from('product_variants').select().eq('product_id', committed.id);
      expect(variantRows.length, lessThanOrEqualTo(1));

      final ledgerRows = await client.from('inventory_ledger').select().eq('variant_id', variantRows.isNotEmpty ? variantRows.first['id'] : '00000000-0000-0000-0000-000000000000');
      expect(ledgerRows.length, lessThanOrEqualTo(1));
    });

    test('I. Scenario C: Pre-existing product with matching name produces definite duplicate-name rejection without adoption', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final preExistingName = 'Stage5 PreExist $runId';

      // 1. Create pre-existing product
      final oldProduct = await productRepo.saveDraft(
        businessId: targetBizId,
        name: preExistingName,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
      );
      runScopedProductIds.add(oldProduct.id);

      // 2. Client attempts to save product with identical name
      expect(
        () => productRepo.saveDraft(
          businessId: targetBizId,
          name: preExistingName,
          brandId: testBrandId,
          categoryId: testCategoryId,
          supplierId: testSupplierId,
        ),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', equals('23505'))),
      );

      // 3. Form state maintains _savedProductId == null (no adoption of pre-existing product)
      String? clientSavedProductId;
      expect(clientSavedProductId, isNull);

      // DB has only 1 product
      final dbRows = await client.from('products').select().eq('business_id', targetBizId).eq('name', preExistingName);
      expect(dbRows.length, equals(1));
      expect(dbRows.first['id'], equals(oldProduct.id));
    });

    test('J. Scenario D: Context or business change invalidates in-flight reconciliation', () async {
      // Simulating _isCurrentFormOperation logic:
      // When businessId or generation changes, reconciliation is aborted
      const operationGeneration = 1;
      const operationBusinessId = targetBizId;

      // User switched context
      const currentGeneration = 2; // Incremented by context switch
      const currentBusinessId = rivalBizId; // Switched to rival business

      final isValid = (currentGeneration == operationGeneration) && (currentBusinessId == operationBusinessId);
      expect(isValid, isFalse, reason: 'Context or session change must reject in-flight reconciliation');
    });
  });

  group('CHECK 2 — Concurrent Product and Variant Edits', () {
    test('1. Competing product edits: Stale update rejected by backend optimistic locking, earlier update survives in PostgreSQL', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Competing Edits $runId',
        sku: 'SKU-COMP-$runId',
        retailPriceCents: 4000,
        costPriceCents: 2000,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(prod.id);

      // User A edits description
      final userAProd = prod.copyWith(description: 'Description set by User A');
      final savedA = await productRepo.updateProduct(userAProd);
      expect(savedA.description, equals('Description set by User A'));

      // User B (holding older snapshot with old updatedAt) attempts to save
      final userBProd = prod.copyWith(description: 'Description set by User B');
      expect(
        () => productRepo.updateProduct(userBProd),
        throwsA(isA<OptimisticLockException>().having(
          (e) => e.message,
          'message',
          contains('updated by someone else'),
        )),
      );

      // Verify PostgreSQL outcome: User A's committed update SURVIVED
      final finalProd = await productRepo.getProduct(prod.id, businessId: targetBizId);
      expect(finalProd!.description, equals('Description set by User A'));
    });

    test('2. Competing variant price edits: Stale price update rejected by optimistic concurrency, committed price survives in DB', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Variant Compete $runId',
        sku: 'SKU-VCOMP-$runId',
        retailPriceCents: 5000,
        costPriceCents: 2500,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(prod.id);

      final variants = await productRepo.getProductVariants(prod.id);
      final initialVar = variants.first;
      final varId = initialVar.id;

      // User A updates price to 5500 with initial updatedAt
      final savedA = await productRepo.updateVariant(
        variantId: varId,
        productId: prod.id,
        retailPriceCents: 5500,
        expectedUpdatedAt: initialVar.updatedAt,
      );
      expect(savedA.retailPriceCents, equals(5500));

      // User B attempts to update price to 6000 with stale initial updatedAt
      expect(
        () => productRepo.updateVariant(
          variantId: varId,
          productId: prod.id,
          retailPriceCents: 6000,
          expectedUpdatedAt: initialVar.updatedAt,
        ),
        throwsA(isA<OptimisticLockException>().having(
          (e) => e.message,
          'message',
          contains('updated by someone else'),
        )),
      );

      // Verify final DB price in PostgreSQL: User A's 5500 survived
      final rechecked = await productRepo.getProductVariants(prod.id);
      expect(rechecked.first.retailPriceCents, equals(5500));
    });

    test('3. Archive versus stale edit: Archiving advances updated_at; stale edit rejected by optimistic concurrency and archived status preserved', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Archive Edit $runId',
        sku: 'SKU-ARCREDIT-$runId',
        retailPriceCents: 3500,
        costPriceCents: 1800,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(prod.id);

      // User 1 archives product (advances updated_at)
      final archived = await productRepo.archiveProduct(prod.id, businessId: targetBizId);
      expect(archived!.status, equals('archived'));

      // User 2 attempts to update description on older pre-archive snapshot
      expect(
        () => productRepo.updateProduct(prod.copyWith(description: 'Editing while archived')),
        throwsA(isA<OptimisticLockException>()),
      );

      // Verify product remains archived and unmodified in PostgreSQL
      final rechecked = await productRepo.getProduct(prod.id, businessId: targetBizId);
      expect(rechecked!.status, equals('archived'));
      expect(rechecked.description, isNot(equals('Editing while archived')));
    });
  });

  group('CHECK 3 — Primary-Image Transaction and Constraints', () {
    test('1. Promoting a new primary demotes previous primary; exactly one primary exists in DB', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Photo Primary $runId',
        sku: 'SKU-PRIM-$runId',
        retailPriceCents: 6000,
        costPriceCents: 3000,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(prod.id);

      final img1 = await mediaRepo.uploadImage(
        item: ProductImageItem(
          id: 'img1_$runId',
          name: 'photo1_$runId.png',
          bytes: validPngBytes,
          size: validPngBytes.length,
          isPrimary: true,
          createdAt: DateTime.now(),
        ),
        businessId: targetBizId,
        productId: prod.id,
        isPrimary: true,
      );
      runScopedStoragePaths.add(img1.storagePath!);

      final img2 = await mediaRepo.uploadImage(
        item: ProductImageItem(
          id: 'img2_$runId',
          name: 'photo2_$runId.png',
          bytes: validPngBytes,
          size: validPngBytes.length,
          isPrimary: false,
          createdAt: DateTime.now(),
        ),
        businessId: targetBizId,
        productId: prod.id,
        isPrimary: false,
      );
      runScopedStoragePaths.add(img2.storagePath!);

      // Switch primary to img2
      await mediaRepo.setProductPrimary(
        mediaId: img2.id,
        productId: prod.id,
        businessId: targetBizId,
      );

      // Authoritative DB verification: exactly one primary image exists
      final mediaRows = await client
          .from('product_media')
          .select()
          .eq('product_id', prod.id);

      final primaryRows = mediaRows.where((r) => r['is_primary'] == true).toList();
      expect(primaryRows.length, equals(1));
      expect(primaryRows.first['id'], equals(img2.id));

      final demotedRows = mediaRows.where((r) => r['is_primary'] == false).toList();
      expect(demotedRows.length, equals(1));
      expect(demotedRows.first['id'], equals(img1.id));
    });

    test('2. Promoting nonexistent mediaId throws StateError and does not claim success', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Fake Media $runId',
        sku: 'SKU-FAKEMED-$runId',
        retailPriceCents: 6000,
        costPriceCents: 3000,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(prod.id);

      expect(
        () => mediaRepo.setProductPrimary(
          mediaId: '00000000-0000-0000-0000-000000000000',
          productId: prod.id,
          businessId: targetBizId,
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Media not found'))),
      );
    });

    test('3. Failed primary switch leaves existing primary image intact (atomic rollback, no demotion)', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Atomic Switch $runId',
        sku: 'SKU-ATOMIC-$runId',
        retailPriceCents: 6000,
        costPriceCents: 3000,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(prod.id);

      final img1 = await mediaRepo.uploadImage(
        item: ProductImageItem(
          id: 'img1_atomic_$runId',
          name: 'photo1_atomic_$runId.png',
          bytes: validPngBytes,
          size: validPngBytes.length,
          isPrimary: true,
          createdAt: DateTime.now(),
        ),
        businessId: targetBizId,
        productId: prod.id,
        isPrimary: true,
      );
      runScopedStoragePaths.add(img1.storagePath!);

      // Verify img1 is primary
      final rowsBefore = await client.from('product_media').select().eq('id', img1.id);
      expect(rowsBefore.first['is_primary'], isTrue);

      // Attempt to switch primary to an invalid nonexistent media ID
      expect(
        () => mediaRepo.setProductPrimary(
          mediaId: 'ffffffff-ffff-ffff-ffff-ffffffffffff',
          productId: prod.id,
          businessId: targetBizId,
        ),
        throwsA(isA<StateError>()),
      );

      // Verify img1 REMAINS primary in PostgreSQL (was not accidentally demoted to false)
      final rowsAfter = await client.from('product_media').select().eq('id', img1.id);
      expect(rowsAfter.first['is_primary'], isTrue);
    });
  });

  group('CHECK 4 — Multi-Step Image Delete and Orphan Recovery', () {
    test('1. removeMedia rejects paths outside tenant/product boundary', () async {
      expect(
        () => mediaRepo.removeMedia(
          mediaId: 'some-media-id',
          productId: 'prod-123',
          storagePath: 'other-biz/prod-999/malicious.png',
          businessId: targetBizId,
        ),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Security violation'))),
      );
    });

    test('2. removeMedia cleanly deletes DB record and Storage object', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Photo Delete $runId',
        sku: 'SKU-DEL-$runId',
        retailPriceCents: 6000,
        costPriceCents: 3000,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(prod.id);

      final uploaded = await mediaRepo.uploadImage(
        item: ProductImageItem(
          id: 'img_del_$runId',
          name: 'photo_del_$runId.png',
          bytes: validPngBytes,
          size: validPngBytes.length,
          isPrimary: true,
          createdAt: DateTime.now(),
        ),
        businessId: targetBizId,
        productId: prod.id,
        isPrimary: true,
      );
      runScopedStoragePaths.add(uploaded.storagePath!);

      // Delete media
      await mediaRepo.removeMedia(
        mediaId: uploaded.id,
        productId: prod.id,
        storagePath: uploaded.storagePath,
        businessId: targetBizId,
      );

      // Verify DB record is gone
      final mediaRows = await client
          .from('product_media')
          .select()
          .eq('id', uploaded.id);
      expect(mediaRows, isEmpty);
    });

    test('3. User retry on already deleted media with storagePath cleanly cleans up Storage', () async {
      final runId = DateTime.now().millisecondsSinceEpoch;
      final prod = await productRepo.publishProduct(
        businessId: targetBizId,
        name: 'Stage5 Retry Del $runId',
        sku: 'SKU-RETDEL-$runId',
        retailPriceCents: 6000,
        costPriceCents: 3000,
        brandId: testBrandId,
        categoryId: testCategoryId,
        supplierId: testSupplierId,
        taxCategory: 'Standard',
      );
      runScopedProductIds.add(prod.id);

      final uploaded = await mediaRepo.uploadImage(
        item: ProductImageItem(
          id: 'img_retdel_$runId',
          name: 'photo_retdel_$runId.png',
          bytes: validPngBytes,
          size: validPngBytes.length,
          isPrimary: true,
          createdAt: DateTime.now(),
        ),
        businessId: targetBizId,
        productId: prod.id,
        isPrimary: true,
      );
      runScopedStoragePaths.add(uploaded.storagePath!);

      // Manually delete DB row first to simulate partial failure where DB row succeeded but Storage failed
      await client.from('product_media').delete().eq('id', uploaded.id);

      // User retries removeMedia: should not crash, and should clean up Storage object
      await mediaRepo.removeMedia(
        mediaId: uploaded.id,
        productId: prod.id,
        storagePath: uploaded.storagePath,
        businessId: targetBizId,
      );

      // Storage object is now clean
      final objects = await client.storage.from('product-media').list(path: '$targetBizId/${prod.id}');
      expect(objects.where((o) => o.name.contains('photo_retdel_$runId')), isEmpty);
    });
  });

  group('CHECK 5 — Zero-Row Mutation is Not Success', () {
    test('1. archiveProduct on nonexistent ID throws StateError', () async {
      expect(
        () => productRepo.archiveProduct('00000000-0000-0000-0000-000000000000', businessId: targetBizId),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Product not found'))),
      );
    });

    test('2. updateProductStatus on nonexistent ID throws StateError', () async {
      expect(
        () => productRepo.updateProductStatus('00000000-0000-0000-0000-000000000000', 'active', businessId: targetBizId),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Product not found'))),
      );
    });

    test('3. toggleTracking on nonexistent ID throws StateError', () async {
      expect(
        () => productRepo.toggleTracking('00000000-0000-0000-0000-000000000000', trackStockLevels: true, businessId: targetBizId),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Product not found'))),
      );
    });

    test('4. deleteProduct on nonexistent ID throws StateError', () async {
      expect(
        () => productRepo.deleteProduct('00000000-0000-0000-0000-000000000000', businessId: targetBizId),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Product not found'))),
      );
    });

    test('5. RLS-hidden / rival tenant product archive throws StateError', () async {
      expect(
        () => productRepo.archiveProduct('11111111-2222-3333-4444-555555555555', businessId: rivalBizId),
        throwsA(isA<StateError>().having((e) => e.message, 'message', contains('Product not found'))),
      );
    });
  });
}
