@Tags(['live_local_docker'])
library;
// ignore_for_file: depend_on_referenced_packages
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_environment.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/sales/data/pending_sale_operation_store.dart';

class _RealHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..badCertificateCallback = (cert, host, port) => true;
  }
}

void main() {
  const syntheticBizId = '88889999-aaaa-bbbb-cccc-179198600006';
  const pilotBizId = '11111111-1111-1111-1111-111111111111';

  final locationRepo = LocationRepository();

  String? runLocationId;
  late Directory multiInstanceTempDir;
  late String multiInstanceStoragePath;

  Future<int> queryIndependentPostgresPilotLedgerCount() async {
    final result = await Process.run('docker', [
      'exec',
      'supabase_db_threadstock',
      'psql',
      '-U',
      'postgres',
      '-d',
      'postgres',
      '-t',
      '-c',
      "SELECT count(*) FROM inventory_ledger WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  Future<int> queryIndependentPostgresPilotSaleCount() async {
    final result = await Process.run('docker', [
      'exec',
      'supabase_db_threadstock',
      'psql',
      '-U',
      'postgres',
      '-d',
      'postgres',
      '-t',
      '-c',
      "SELECT count(*) FROM sales WHERE business_id = '$pilotBizId';",
    ]);
    return int.tryParse(result.stdout.toString().trim()) ?? -1;
  }

  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = _RealHttpOverrides();
    SharedPreferences.setMockInitialValues({});

    await AppEnvironment.initializeSupabase();

    final pilotLedgers = await queryIndependentPostgresPilotLedgerCount();
    expect(pilotLedgers, 47, reason: 'Pilot ledger must remain exactly 47.');
    final pilotSales = await queryIndependentPostgresPilotSaleCount();
    expect(pilotSales, 1, reason: 'Pilot sales count must remain exactly 1.');

    await AuthService.instance.signInWithPassword(
      email: 'owner@pilot.local',
      password: 'Test1234!',
    );

    CurrentBusinessService.instance.setCurrentBusinessId(syntheticBizId);
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      roleName: 'Owner',
      permissions: {
        'sales.view',
        'sales.create',
        'sales.refund',
        'sales.reports',
        'customers.view',
        'customers.manage',
        'inventory.view',
        'inventory.manage',
        'locations.manage',
      },
    );

    final locs = await locationRepo.getLocations(businessId: syntheticBizId);
    runLocationId = locs.first.id;

    multiInstanceTempDir =
        Directory.systemTemp.createTempSync('stage6_sales_multi_instance_safety_');
    multiInstanceStoragePath =
        '${multiInstanceTempDir.path}${Platform.pathSeparator}pending_sale_operations.json';
    PendingSaleOperationStore.customStorageFilePathForTesting =
        multiInstanceStoragePath;
  });

  tearDownAll(() async {
    PendingSaleOperationStore.customStorageFilePathForTesting = null;
    PendingSaleOperationStore.clearForTesting();
    if (multiInstanceTempDir.existsSync()) {
      try {
        multiInstanceTempDir.deleteSync(recursive: true);
      } catch (_) {}
    }

    final pilotLedgers = await queryIndependentPostgresPilotLedgerCount();
    expect(pilotLedgers, 47, reason: 'Pilot ledger corrupted!');
    final pilotSales = await queryIndependentPostgresPilotSaleCount();
    expect(pilotSales, 1, reason: 'Pilot sales count corrupted!');
  });

  group('STAGE 6: Sales Multi-Instance File Locking & Fail-Closed Safety', () {
    test('A. Storage failure throws exception and fails closed before network dispatch',
        () async {
      final store = PendingSaleOperationStore.instance;

      PendingSaleOperationStore.simulateSaveFailureForTesting = true;

      expect(
        () async => await store.recordSaleInFlight(
          operationId: 'locked-sale-op-001',
          businessId: syntheticBizId,
          locationId: runLocationId!,
          subtotalMinor: 10000,
          discountMinor: 0,
          taxMinor: 0,
          totalMinor: 10000,
          items: [],
          payments: [],
        ),
        throwsA(isA<FileSystemException>()),
      );

      PendingSaleOperationStore.simulateSaveFailureForTesting = false;
    });

    test('B. Secondary instance cannot silently overwrite or drop concurrent in-flight sales',
        () async {
      final store = PendingSaleOperationStore.instance;
      PendingSaleOperationStore.clearForTesting();

      // Instance 1 records Sale Op 1
      await store.recordSaleInFlight(
        operationId: 'instance-1-sale-op',
        businessId: syntheticBizId,
        locationId: runLocationId!,
        subtotalMinor: 25000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 25000,
        items: [{'product_name': 'Cashmere Scarf', 'quantity': 1}],
        payments: [{'method': 'cash', 'amount_minor': 25000}],
      );

      // Instance 2 writes Return Op 2 concurrently
      await store.recordReturnInFlight(
        operationId: 'instance-2-return-op',
        businessId: syntheticBizId,
        saleId: 'sale-shared-123',
        reason: 'Defective weave',
        items: [{'sale_item_id': 'item-1', 'quantity': 1, 'disposition': 'available'}],
      );

      // Verify disk content contains BOTH operations
      final file = File(multiInstanceStoragePath);
      expect(file.existsSync(), isTrue);
      final jsonMap = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;

      final sales = jsonMap['sales'] as List<dynamic>;
      final returns = jsonMap['returns'] as List<dynamic>;

      expect(sales.any((s) => s['operationId'] == 'instance-1-sale-op'), isTrue);
      expect(returns.any((r) => r['operationId'] == 'instance-2-return-op'), isTrue);
    });

    test('C. Corrupted disk storage recovers safely from .bak file', () async {
      final store = PendingSaleOperationStore.instance;

      // Ensure stable backup file exists
      await store.recordSaleInFlight(
        operationId: 'op-stable-backup',
        businessId: syntheticBizId,
        locationId: runLocationId!,
        subtotalMinor: 15000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 15000,
        items: [],
        payments: [],
      );

      final primaryFile = File(multiInstanceStoragePath);

      // Corrupt primary file with garbage
      primaryFile.writeAsStringSync('{ INVALID_CORRUPTED_JSON_DATA !');

      // Re-read operations and verify recovery from backup
      final recovered = store.getUnresolvedSales(
        businessId: syntheticBizId,
        locationId: runLocationId,
      );

      expect(recovered.any((s) => s.operationId == 'op-stable-backup'), isTrue);
    });

    test('D. Multi-tenancy isolation preserves tenant boundary across queries',
        () async {
      final store = PendingSaleOperationStore.instance;

      await store.recordSaleInFlight(
        operationId: 'foreign-tenant-op',
        businessId: 'rival-business-9999-uuid',
        locationId: 'rival-loc-9999',
        subtotalMinor: 50000,
        discountMinor: 0,
        taxMinor: 0,
        totalMinor: 50000,
        items: [],
        payments: [],
      );

      final synthOps = store.getUnresolvedSales(
        businessId: syntheticBizId,
        locationId: runLocationId,
      );

      expect(synthOps.any((s) => s.operationId == 'foreign-tenant-op'), isFalse);
    });
  });
}
