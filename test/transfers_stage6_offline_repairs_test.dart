// ignore_for_file: deprecated_member_use, unused_local_variable
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:threadstock/app/shell/app_shell.dart';
import 'package:threadstock/app/widgets/activity_drawer.dart';
import 'package:threadstock/app/widgets/command_palette_dialog.dart';
import 'package:threadstock/core/auth/auth_service.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/responsive/app_breakpoints.dart';
import 'package:threadstock/core/widgets/threadstock_hover_row.dart';
import 'package:threadstock/core/window/desktop_window_service.dart';
import 'package:threadstock/features/ai_studio/presentation/pages/ai_studio_page.dart';
import 'package:threadstock/features/inventory/data/location_repository.dart';
import 'package:threadstock/features/inventory/domain/models/stock_location.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/pages/transfers_page.dart';

class _TestTransfersRepo extends TransfersRepository {
  _TestTransfersRepo({
    required this.onGetTransfers,
    this.onGetTransferDetails,
  });

  final Future<List<Map<String, dynamic>>> Function({
    String? businessId,
    String? destinationLocationId,
  }) onGetTransfers;

  final Future<Map<String, dynamic>?> Function({
    required String transferId,
    String? businessId,
  })? onGetTransferDetails;

  @override
  Future<List<Map<String, dynamic>>> getTransfers({
    String? businessId,
    String? destinationLocationId,
  }) {
    return onGetTransfers(
      businessId: businessId,
      destinationLocationId: destinationLocationId,
    );
  }

  @override
  Future<Map<String, dynamic>?> getTransferDetails({
    required String transferId,
    String? businessId,
  }) {
    if (onGetTransferDetails != null) {
      return onGetTransferDetails!(
        transferId: transferId,
        businessId: businessId,
      );
    }
    return super.getTransferDetails(
      transferId: transferId,
      businessId: businessId,
    );
  }
}

const String testBizId = '00000000-0000-0000-0000-000000000001';
const String testUserId = '00000000-0000-0000-0000-000000000002';
const String warehouseLocId = '11111111-1111-1111-1111-111111111111';
const String flagshipLocId = '22222222-2222-2222-2222-222222222222';

const StockLocation warehouseLoc = StockLocation(
  id: warehouseLocId,
  businessId: testBizId,
  name: 'Central Warehouse',
  status: 'active',
);

const StockLocation flagshipLoc = StockLocation(
  id: flagshipLocId,
  businessId: testBizId,
  name: 'Flagship Store',
  status: 'active',
);

const String transferId1 = '227c7b48-b607-45cc-85f2-bacd0aff6311';
const String transferNumber1 = 'TRF-20261018-0020';
const String transferId2 = '337c7b48-b607-45cc-85f2-bacd0aff6322';
const String transferNumber2 = 'TRF-20261018-0021';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    CurrentBusinessService.instance.setCurrentBusinessId(testBizId);
    CurrentBusinessService.instance.setCurrentLocationId(null);
    LocationRepository.setLocationsForTesting(testBizId, [warehouseLoc, flagshipLoc]);

    AuthService.instance.setAuthenticatedForTesting(
      user: User(
        id: testUserId,
        appMetadata: {},
        userMetadata: {'full_name': 'Test QA Operator'},
        aud: 'authenticated',
        createdAt: '2026-10-18T00:00:00Z',
      ),
    );
    AuthorizationService.instance.setPermissionsForTesting(
      isOwner: true,
      locationScope: 'all',
      permissions: {
        'transfers.view',
        'transfers.manage',
      },
    );
  });

  tearDown(() {
    TransfersRepository.setInstanceForTesting(null);
    LocationRepository.clearTestingLocations();
    AuthorizationService.instance.resetForTesting();
    CurrentBusinessService.instance.setCurrentLocationId(null);
  });

  group('1. Compact Window Support Constraints & Responsive Viewport', () {
    test('DesktopWindowService and AppBreakpoints enforce 800x600 logical client minimum', () {
      expect(DesktopWindowService.minWidth, 800.0);
      expect(DesktopWindowService.minHeight, 600.0);
      expect(AppBreakpoints.minWindowWidth, 800.0);
      expect(AppBreakpoints.minWindowHeight, 600.0);
      expect(AppBreakpoints.compactDesktop, 800.0);
    });

    testWidgets('AppShell renders at 800x600 logical client viewport without overflow', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) async => {
          'id': transferId,
          'transfer_number': transferNumber1,
          'status': 'in_transit',
          'lines': [
            {
              'id': 'line-1',
              'product_name': 'Cashmere Knit Cardigan',
              'sku': 'CKC-CRM-M',
              'quantity': 5,
            }
          ]
        },
      );
      TransfersRepository.setInstanceForTesting(repo);
      addTearDown(() => TransfersRepository.setInstanceForTesting(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: AppShell(
            initialIndex: 4,
            currentRoute: '/transfers',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(AppShell), findsOneWidget);
      expect(find.byType(TransfersPage), findsOneWidget);
      expect(find.text(transferNumber1), findsWidgets);
      // No layout overflow exception thrown
      expect(tester.takeException(), isNull);
    });

    testWidgets('TransfersPage renders at 800x600 logical client viewport without overflow', (tester) async {
      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) async => {
          'id': transferId,
          'transfer_number': transferNumber1,
          'status': 'in_transit',
          'lines': [
            {
              'id': 'line-1',
              'product_name': 'Cashmere Knit Cardigan',
              'sku': 'CKC-CRM-M',
              'quantity': 5,
            }
          ]
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(TransfersPage), findsOneWidget);
      expect(find.text(transferNumber1), findsWidgets);
      expect(tester.takeException(), isNull);
    });
  });

  group('2. Transfers Side Panel Authoritative Data & Stale Response Protection', () {
    testWidgets('Side panel distinguishes Total Styles from Total Units and agrees with lines', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) async => {
          'id': transferId,
          'transfer_number': transferNumber1,
          'status': 'in_transit',
          'lines': [
            {
              'id': 'line-1',
              'product_name': 'Cashmere Knit Cardigan',
              'sku': 'CKC-CRM-M',
              'quantity': 5,
            }
          ]
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      await tester.pumpAndSettle();

      // Side panel must show Total Styles (1) and Total Units (5) distinctly
      expect(find.text('Total Styles'), findsOneWidget);
      expect(find.text('1'), findsWidgets);
      expect(find.text('Total Units'), findsOneWidget);
      expect(find.text('5'), findsWidgets);

      // Side panel header must show Items (1), NOT Items (0)
      expect(find.text('Items (1)'), findsOneWidget);

      // Authoritative line must be rendered
      expect(find.text('Cashmere Knit Cardigan'), findsOneWidget);
      expect(find.text('SKU: CKC-CRM-M'), findsOneWidget);
      expect(find.text('Qty: 5'), findsOneWidget);
    });

    testWidgets('Authoritative empty detail response never falls back to positive summary count', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1, // Summary says 1 style
            'total_units': 5, // Summary says 5 units
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) async => {
          'id': transferId,
          'transfer_number': transferNumber1,
          'status': 'in_transit',
          'lines': [], // Authoritative lines are empty!
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      await tester.pumpAndSettle();

      // Must NOT display positive summary count when authoritative lines are empty
      expect(find.text('Items (0)'), findsOneWidget);
      expect(find.text('Items (1)'), findsNothing);
      expect(find.text('No items recorded for this transfer'), findsOneWidget);

      // Total Styles and Total Units must be 0, not falling back to 1 and 5
      expect(find.text('Total Styles'), findsOneWidget);
      expect(find.text('0'), findsWidgets);
      expect(find.text('Total Units'), findsOneWidget);
    });

    testWidgets('Missing variant information does not fabricate "Standard"', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 2,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) async => {
          'id': transferId,
          'transfer_number': transferNumber1,
          'status': 'in_transit',
          'lines': [
            {
              'id': 'line-1',
              'product_name': 'Unbranded Tote Bag',
              'sku': '', // Empty SKU, no variant
              'quantity': 2,
            }
          ],
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Unbranded Tote Bag'), findsOneWidget);
      expect(find.text('Standard'), findsNothing); // Never fabricate "Standard"
    });

    testWidgets('Side panel never displays Items (0) while loading authoritative lines', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final completer = Completer<Map<String, dynamic>?>();

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) => completer.future,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      // Pump initial frame
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // While details request is pending, it must show loading '…', NEVER Items (0)
      expect(find.text('Items (…)'), findsOneWidget);
      expect(find.text('Items (0)'), findsNothing);

      // Now complete the details request
      completer.complete({
        'id': transferId1,
        'lines': [
          {
            'id': 'line-1',
            'product_name': 'Cashmere Knit Cardigan',
            'sku': 'CKC-CRM-M',
            'quantity': 5,
          }
        ]
      });
      await tester.pumpAndSettle();

      // Confirmed Items (1) with loaded line
      expect(find.text('Items (1)'), findsOneWidget);
      expect(find.text('Cashmere Knit Cardigan'), findsOneWidget);
    });

    testWidgets('Rapid selection changes discard stale in-flight responses and display active transfer', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final completer1 = Completer<Map<String, dynamic>?>();
      final completer2 = Completer<Map<String, dynamic>?>();

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          },
          {
            'id': transferId2,
            'transfer_number': transferNumber2,
            'status': 'pending',
            'source_location_id': flagshipLocId,
            'destination_location_id': warehouseLocId,
            'source_location_name': 'Flagship Store',
            'destination_location_name': 'Central Warehouse',
            'total_items': 2,
            'total_units': 10,
            'created_at': '2026-10-18T11:00:00Z',
          },
        ],
        onGetTransferDetails: ({required transferId, businessId}) {
          if (transferId == transferId1) return completer1.future;
          return completer2.future;
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Now rapidly tap transfer 2 row before transfer 1 resolves
      expect(find.text(transferNumber2), findsWidgets);
      await tester.tap(find.text(transferNumber2).first);
      // Pump past double-tap disambiguation timeout (300ms)
      await tester.pump(const Duration(milliseconds: 350));

      // Resolve transfer 1 AFTER transfer 2 was selected (stale response)
      completer1.complete({
        'id': transferId1,
        'lines': [
          {
            'id': 'line-1',
            'product_name': 'Old Transfer 1 Item',
            'sku': 'OLD-SKU-1',
            'quantity': 5,
          }
        ]
      });
      await tester.pump();

      // Ensure stale Transfer 1 item was NOT shown for Transfer 2
      expect(find.text('Old Transfer 1 Item'), findsNothing);

      // Now complete transfer 2
      completer2.complete({
        'id': transferId2,
        'lines': [
          {
            'id': 'line-2',
            'product_name': 'New Transfer 2 Silk Dress',
            'sku': 'NEW-SILK-2',
            'quantity': 10,
          }
        ]
      });
      await tester.pumpAndSettle();

      expect(find.text('New Transfer 2 Silk Dress'), findsOneWidget);
      expect(find.text('Old Transfer 1 Item'), findsNothing);
    });

    testWidgets('Switching business context while detail request is pending drops stale result', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int detailsCallCount = 0;
      final completerOld = Completer<Map<String, dynamic>?>();
      final completerNew = Completer<Map<String, dynamic>?>();

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) {
          detailsCallCount++;
          if (detailsCallCount == 1) return completerOld.future;
          return completerNew.future;
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Detail request 1 is in-flight. Switch business context!
      CurrentBusinessService.instance.setCurrentBusinessId('00000000-0000-0000-0000-000000000002');
      await tester.pump();

      // Complete in-flight request 1 with data from old business
      completerOld.complete({
        'id': transferId1,
        'lines': [
          {
            'id': 'line-1',
            'product_name': 'Stale Cross-Business Item',
            'sku': 'STALE-BIZ-SKU',
            'quantity': 5,
          }
        ]
      });
      await tester.pump();

      // Stale result must NOT repopulate the panel
      expect(find.text('Stale Cross-Business Item'), findsNothing);

      // Complete new request
      completerNew.complete({
        'id': transferId1,
        'lines': [
          {
            'id': 'line-new',
            'product_name': 'New Business Verified Item',
            'sku': 'NEW-BIZ-SKU',
            'quantity': 3,
          }
        ]
      });
      await tester.pumpAndSettle();

      expect(find.text('New Business Verified Item'), findsOneWidget);
      expect(find.text('Stale Cross-Business Item'), findsNothing);
    });

    testWidgets('Switching location context while detail request is pending drops stale error', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int detailsCallCount = 0;
      final completerOld = Completer<Map<String, dynamic>?>();
      final completerNew = Completer<Map<String, dynamic>?>();

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) {
          detailsCallCount++;
          if (detailsCallCount == 1) return completerOld.future;
          return completerNew.future;
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Detail request 1 is in-flight. Switch location!
      CurrentBusinessService.instance.setCurrentLocationId(flagshipLocId);
      await tester.pump();

      // Complete in-flight request 1 with an error
      completerOld.completeError(Exception('Old location network error'));
      await tester.pump();

      // Stale error must NOT be shown
      expect(find.textContaining('Old location network error'), findsNothing);

      // Complete new request successfully
      completerNew.complete({
        'id': transferId1,
        'lines': [
          {
            'id': 'line-1',
            'product_name': 'Location Switch Item',
            'sku': 'LOC-SKU',
            'quantity': 2,
          }
        ]
      });
      await tester.pumpAndSettle();

      expect(find.text('Location Switch Item'), findsOneWidget);
      expect(find.textContaining('Old location network error'), findsNothing);
    });

    testWidgets('Clearing transfer selection while detail request is pending drops stale result', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final completer = Completer<Map<String, dynamic>?>();

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) => completer.future,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(
            repository: repo,
            initialTransferId: transferId1,
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // Detail request is in-flight. Clear the selection!
      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(
            repository: repo,
            initialTransferId: '',
          ),
        ),
      );
      await tester.pump();

      // Complete the held detail request
      completer.complete({
        'id': transferId1,
        'lines': [
          {
            'id': 'line-1',
            'product_name': 'Orphaned Transfer Item',
            'sku': 'ORPHAN-SKU',
            'quantity': 5,
          }
        ]
      });
      await tester.pumpAndSettle();

      // Stale result must NOT repopulate the panel
      expect(find.text('Orphaned Transfer Item'), findsNothing);
    });

    testWidgets('Pending-request regression: older failed request does not overwrite newer successful load', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      int transfersCallCount = 0;
      final completerOld = Completer<List<Map<String, dynamic>>>();
      final completerNew = Completer<List<Map<String, dynamic>>>();

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) {
          transfersCallCount++;
          if (transfersCallCount == 1) return completerOld.future;
          return completerNew.future;
        },
        onGetTransferDetails: ({required transferId, businessId}) async => {
          'id': transferId,
          'transfer_number': transferNumber2,
          'status': 'in_transit',
          'lines': [
            {
              'id': 'line-2',
              'product_name': 'New Verified Item',
              'sku': 'NEW-SKU-2',
              'quantity': 10,
            }
          ]
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      // Wait for initial frame where request 1 is launched
      await tester.pump();
      expect(transfersCallCount, 1);

      // Now trigger a newer request by switching location context
      CurrentBusinessService.instance.setCurrentLocationId(flagshipLocId);
      await tester.pump();
      expect(transfersCallCount, 2);

      // Finish the newer request successfully with newer rows
      completerNew.complete([
        {
          'id': transferId2,
          'transfer_number': transferNumber2,
          'status': 'in_transit',
          'source_location_id': warehouseLocId,
          'destination_location_id': flagshipLocId,
          'source_location_name': 'Central Warehouse',
          'destination_location_name': 'Flagship Store',
          'total_items': 2,
          'total_units': 10,
          'created_at': '2026-10-18T12:00:00Z',
        }
      ]);
      await tester.pumpAndSettle();

      // Assert newer request is visible and successful
      expect(find.text(transferNumber2), findsWidgets);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Retry'), findsNothing);

      // Now fail the older request
      completerOld.completeError(Exception('Old loadTransfers network error'));
      await tester.pumpAndSettle();

      // The newer rows, counts, and successful state must remain intact
      expect(find.text(transferNumber2), findsWidgets);
      expect(find.textContaining('Old loadTransfers network error'), findsNothing);
      expect(find.text('Retry'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('Load failure displays error message with retry and does not crash', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      bool shouldFail = true;

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) async {
          if (shouldFail) {
            throw Exception('Network connection timed out');
          }
          return {
            'id': transferId,
            'lines': [
              {
                'id': 'line-1',
                'product_name': 'Recovered Cashmere Cardigan',
                'sku': 'CKC-CRM-M',
                'quantity': 5,
              }
            ]
          };
        },
      );

      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(repository: repo),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('Failed to load transfer items'), findsOneWidget);
      expect(find.text('Retry loading items'), findsOneWidget);

      // Ensure visible before tapping
      await tester.ensureVisible(find.text('Retry loading items'));
      await tester.pumpAndSettle();

      // Retry
      shouldFail = false;
      await tester.tap(find.text('Retry loading items'));
      await tester.pumpAndSettle();

      expect(find.text('Recovered Cashmere Cardigan'), findsOneWidget);
      expect(find.text('Retry loading items'), findsNothing);
    });

    testWidgets('Tapping "View all items" in side panel navigates to Transfer Order Details', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) async => {
          'id': transferId,
          'transfer_number': transferNumber1,
          'status': 'in_transit',
          'lines': [
            {
              'id': 'line-1',
              'product_name': 'Cashmere Knit Cardigan',
              'sku': 'CKC-CRM-M',
              'quantity': 5,
            }
          ]
        },
      );

      String? reportedTitle;
      await tester.pumpWidget(
        MaterialApp(
          home: TransfersPage(
            repository: repo,
            onTitleChanged: (title) => reportedTitle = title,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('View all items'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('View all items'));
      await tester.pumpAndSettle();

      expect(reportedTitle, 'Transfer Order Details');
    });
  });

  group('3. Keyboard Focus Traversal, Visibility, and Supported Activation', () {
    testWidgets('ThreadStockHoverRow renders visible focus border and activates on Enter/Space', (tester) async {
      bool tapped = false;
      final focusNode = FocusNode();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ThreadStockHoverRow(
              focusNode: focusNode,
              onTap: () => tapped = true,
              child: const Text('Hover Row Content'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Request focus
      focusNode.requestFocus();
      await tester.pumpAndSettle();

      expect(focusNode.hasFocus, isTrue);

      // Press Enter
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(tapped, isTrue);

      // Reset and press Space
      tapped = false;
      await tester.sendKeyEvent(LogicalKeyboardKey.space);
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });

    testWidgets('AppShell keyboard accessibility: Search, AI button, Notifications, and Navigation', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final repo = _TestTransfersRepo(
        onGetTransfers: ({businessId, destinationLocationId}) async => [
          {
            'id': transferId1,
            'transfer_number': transferNumber1,
            'status': 'in_transit',
            'source_location_id': warehouseLocId,
            'destination_location_id': flagshipLocId,
            'source_location_name': 'Central Warehouse',
            'destination_location_name': 'Flagship Store',
            'total_items': 1,
            'total_units': 5,
            'created_at': '2026-10-18T10:00:00Z',
          }
        ],
        onGetTransferDetails: ({required transferId, businessId}) async => {
          'id': transferId,
          'transfer_number': transferNumber1,
          'status': 'in_transit',
          'lines': [
            {
              'id': 'line-1',
              'product_name': 'Cashmere Knit Cardigan',
              'sku': 'CKC-CRM-M',
              'quantity': 5,
            }
          ]
        },
      );
      TransfersRepository.setInstanceForTesting(repo);
      addTearDown(() => TransfersRepository.setInstanceForTesting(null));

      await tester.pumpWidget(
        const MaterialApp(
          home: AppShell(
            initialIndex: 4,
            currentRoute: '/transfers',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Top bar search must exist with single focus stop (nested TextField does not request focus)
      final topBarSearchFieldFinder = find.descendant(
        of: find.byKey(const ValueKey('top_bar_search_action')),
        matching: find.byType(TextField),
      );
      expect(topBarSearchFieldFinder, findsOneWidget);
      final textField = tester.widget<TextField>(topBarSearchFieldFinder);
      expect(textField.canRequestFocus, isFalse);

      // Theme toggle does NOT accept focus (remains honestly disabled)
      final themeFinder = find.ancestor(
        of: find.byIcon(Icons.dark_mode_outlined),
        matching: find.byType(Focus),
      );
      expect(themeFinder, findsWidgets);
      final themeFocus = tester.widget<Focus>(themeFinder.first);
      expect(themeFocus.canRequestFocus, isFalse);

      Future<void> tabUntilFocused(Finder finder) async {
        final element = tester.element(finder);
        final targetNode = Focus.of(element);
        int tabs = 0;
        while (!targetNode.hasFocus && tabs < 40) {
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pump();
          tabs++;
        }
        expect(targetNode.hasFocus, isTrue, reason: 'Tab failed to focus target within 40 tabs');
      }

      // 1. Exercise Tab traversal to Sales navigation item
      final salesFinder = find.byKey(const ValueKey('nav_item_2'));
      await tabUntilFocused(salesFinder);

      // Assert visible focus border on Sales navigation item
      final salesContainer = tester.widget<Container>(
        find.descendant(of: salesFinder, matching: find.byType(Container)).first,
      );
      final salesBoxDec = salesContainer.decoration as BoxDecoration;
      final salesBorder = salesBoxDec.border as Border;
      expect(salesBorder.top.color, AppShell.navFocusBorderColor);

      // Supported keyboard action: Activate Sales with Enter
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Sales'), findsWidgets);

      // 2. Exercise Tab traversal to Search in top bar
      final searchFinder = find.byKey(const ValueKey('top_bar_search_action'));
      await tabUntilFocused(searchFinder);

      // Assert visible focus border on Search
      final searchContainer = tester.widget<Container>(
        find.descendant(of: searchFinder, matching: find.byType(Container)).first,
      );
      final searchBoxDec = searchContainer.decoration as BoxDecoration;
      final searchBorder = searchBoxDec.border as Border;
      expect(searchBorder.top.color, AppShell.navFocusBorderColor);
      expect(searchBorder.top.width, 1.5);

      // Supported keyboard action: Activate Search with Enter opens command palette
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPaletteDialog), findsOneWidget);

      // Dismiss command palette with Escape
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.byType(CommandPaletteDialog), findsNothing);

      // 3. Exercise Tab traversal to AI Button (skipping honestly disabled Theme toggle)
      final aiFinder = find.byKey(const ValueKey('top_bar_ai_action'));
      await tabUntilFocused(aiFinder);

      // Assert visible focus border on AI Button
      final aiContainer = tester.widget<Container>(
        find.descendant(of: aiFinder, matching: find.byType(Container)).first,
      );
      final aiBoxDec = aiContainer.decoration as BoxDecoration;
      final aiBorder = aiBoxDec.border as Border;
      expect(aiBorder.top.color, AppShell.navFocusBorderColor);
      expect(aiBorder.top.width, 1.5);

      // Supported keyboard action: Activate AI Button with Enter navigates to AI Studio
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(AiStudioPage), findsOneWidget);

      // 4. Exercise Tab traversal to Notifications Button
      final notifFinder = find.byKey(const ValueKey('top_bar_notifications_action'));
      await tabUntilFocused(notifFinder);

      // Assert visible focus border on Notifications Button
      final notifContainer = tester.widget<Container>(
        find.descendant(of: notifFinder, matching: find.byType(Container)).first,
      );
      final notifBoxDec = notifContainer.decoration as BoxDecoration;
      final notifBorder = notifBoxDec.border as Border;
      expect(notifBorder.top.color, AppShell.navFocusBorderColor);
      expect(notifBorder.top.width, 1.5);

      // Supported keyboard action: Activate Notifications with Enter toggles Activity Drawer
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.byType(ActivityDrawer), findsOneWidget);
    });
  });
}
