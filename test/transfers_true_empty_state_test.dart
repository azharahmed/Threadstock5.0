import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/auth/authorization_service.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';
import 'package:threadstock/features/transfers/presentation/pages/transfers_page.dart';

class FakeTransfersRepository extends TransfersRepository {
  FakeTransfersRepository({
    this.initialData = const [],
    this.shouldThrow = false,
    this.completer,
  });

  List<Map<String, dynamic>> initialData;
  bool shouldThrow;
  Completer<List<Map<String, dynamic>>>? completer;
  int callCount = 0;

  @override
  Future<List<Map<String, dynamic>>> getTransfers({
    String? businessId,
    String? destinationLocationId,
  }) async {
    callCount++;
    if (completer != null) {
      return completer!.future;
    }
    if (shouldThrow) {
      throw Exception('Network connection timed out');
    }
    return initialData;
  }
}

Widget createTestApp(Widget child) {
  return MaterialApp(
    theme: ThemeData(useMaterial3: true),
    home: Scaffold(body: child),
  );
}

void main() {
  setUp(() {
    AuthorizationService.instance.resetForTesting();
    AuthorizationService.instance.setPermissionsForTesting(isOwner: true);
  });

  tearDown(() {
    AuthorizationService.instance.resetForTesting();
  });

  testWidgets('0 total transfers -> empty state shown, filters, table, AI card hidden, exactly one CTA', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final repo = FakeTransfersRepository(initialData: []);
    String? changedTitle;

    await tester.pumpWidget(
      createTestApp(
        TransfersPage(
          initialMode: TransfersViewMode.overview,
          repository: repo,
          onTitleChanged: (t) => changedTitle = t,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 1. Normal page header remains
    expect(find.text('Transfers'), findsOneWidget);
    // Active count header is hidden when 0 transfers
    expect(find.text('0 transfers active'), findsNothing);

    // 2. True empty state card shown
    expect(find.text('No transfers yet'), findsOneWidget);
    expect(
      find.text('Move stock between your locations by creating your first transfer.'),
      findsOneWidget,
    );

    // 3. Filters & tabs hidden
    expect(find.text('Search transfer ID, warehouse or items...'), findsNothing);
    expect(find.text('From'), findsNothing);
    expect(find.text('To'), findsNothing);
    expect(find.text('Date Range'), findsNothing);
    expect(find.text('More Filters'), findsNothing);
    expect(find.text('All'), findsNothing);
    expect(find.text('In Transit'), findsNothing);

    // 4. Table & table headers hidden
    expect(find.text('ETA'), findsNothing);
    expect(find.text('0 transfers'), findsNothing);

    // 5. AI Auto-Replenishment card hidden
    expect(find.text('AI Auto-Replenishment'), findsNothing);

    // 6. Exactly ONE Create Transfer CTA on screen
    expect(find.text('Create Transfer'), findsOneWidget);
    final ctaFinder = find.byKey(const ValueKey('empty_state_create_transfer_btn'));
    expect(ctaFinder, findsOneWidget);
    expect(find.byKey(const ValueKey('header_create_transfer_btn')), findsNothing);

    // 7. Clicking CTA triggers canonical Create Transfer workflow
    final inkWell = tester.widget<InkWell>(ctaFinder);
    expect(inkWell.onTap, isNotNull);
    inkWell.onTap!();
    expect(changedTitle, equals('New Stock Transfer'));
  });

  testWidgets('1+ transfers -> normal Transfers UI shown with table, filters, tabs, AI card, header CTA', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final repo = FakeTransfersRepository(
      initialData: [
        {
          'id': 'TRF-001',
          'transfer_number': 'TR-1001',
          'status': 'in_transit',
          'source_location_name': 'Central Warehouse',
          'destination_location_name': 'Downtown Boutique',
          'total_items': 3,
          'total_units': 15,
          'created_at': '2026-10-10T10:00:00Z',
        },
      ],
    );

    await tester.pumpWidget(
      createTestApp(
        TransfersPage(
          initialMode: TransfersViewMode.overview,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Empty state card NOT shown
    expect(find.text('No transfers yet'), findsNothing);

    // Normal header with active count & header CTA
    expect(find.text('Transfers'), findsOneWidget);
    expect(find.text('1 transfer active'), findsOneWidget);
    expect(find.byKey(const ValueKey('header_create_transfer_btn')), findsOneWidget);

    // Tabs & filters shown
    expect(find.text('All'), findsOneWidget);
    expect(find.text('In Transit'), findsWidgets);
    expect(find.text('Search transfer ID, warehouse or items...'), findsOneWidget);
    expect(find.text('Date Range'), findsOneWidget);

    // Table rows and details shown
    expect(find.text('TR-1001'), findsWidgets);
    expect(find.text('Central Warehouse'), findsWidgets);
    expect(find.text('Downtown Boutique'), findsWidgets);

    // AI Auto-Replenishment card shown
    expect(find.text('AI Auto-Replenishment'), findsOneWidget);
  });

  testWidgets('transfers exist + filter returns zero -> filtered-empty state, not first-use state', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final repo = FakeTransfersRepository(
      initialData: [
        {
          'id': 'TRF-001',
          'transfer_number': 'TR-1001',
          'status': 'completed',
          'source_location_name': 'Central Warehouse',
          'destination_location_name': 'Downtown Boutique',
          'total_items': 2,
          'total_units': 10,
          'created_at': '2026-10-10T10:00:00Z',
        },
      ],
    );

    await tester.pumpWidget(
      createTestApp(
        TransfersPage(
          initialMode: TransfersViewMode.overview,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Select "In Transit" tab (index 1) which has 0 matches
    await tester.tap(find.text('In Transit'));
    await tester.pumpAndSettle();

    // Must NOT show "No transfers yet"
    expect(find.text('No transfers yet'), findsNothing);

    // Must show filtered empty message & Clear Filters
    expect(find.text('No transfers match the current filters.'), findsOneWidget);
    expect(find.text('Clear Filters'), findsOneWidget);
    expect(find.text('0 matching transfers'), findsOneWidget);

    // Tabs remain visible
    expect(find.text('All'), findsOneWidget);

    // Clicking Clear Filters restores the items
    await tester.tap(find.text('Clear Filters'));
    await tester.pumpAndSettle();

    expect(find.text('TR-1001'), findsWidgets);
    expect(find.text('No transfers match the current filters.'), findsNothing);
  });

  testWidgets('loading -> lightweight loading indicator, no false empty flash', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final completer = Completer<List<Map<String, dynamic>>>();
    final repo = FakeTransfersRepository(completer: completer);

    await tester.pumpWidget(
      createTestApp(
        TransfersPage(
          initialMode: TransfersViewMode.overview,
          repository: repo,
        ),
      ),
    );

    // Pump one frame during pending async fetch
    await tester.pump();

    // Verify loading state is shown
    expect(find.text('Loading transfers...'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // Must NOT briefly flash empty state or error
    expect(find.text('No transfers yet'), findsNothing);
    expect(find.text('Unable to load transfers'), findsNothing);

    // Complete with empty data
    completer.complete([]);
    await tester.pumpAndSettle();

    // Now empty state displays
    expect(find.text('Loading transfers...'), findsNothing);
    expect(find.text('No transfers yet'), findsOneWidget);
  });

  testWidgets('error -> Retry state shown, not empty state', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    final repo = FakeTransfersRepository(shouldThrow: true);

    await tester.pumpWidget(
      createTestApp(
        TransfersPage(
          initialMode: TransfersViewMode.overview,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Error state shown
    expect(find.text('Unable to load transfers'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    // Must NOT show empty state or table
    expect(find.text('No transfers yet'), findsNothing);

    // Clicking Retry attempts reload
    repo.shouldThrow = false;
    repo.initialData = [];
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('Unable to load transfers'), findsNothing);
    expect(find.text('No transfers yet'), findsOneWidget);
  });

  testWidgets('unauthorized user (lacks transfers.manage) -> no active Create Transfer CTA', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() => tester.view.resetPhysicalSize());

    // Grant only transfers.view, not transfers.manage
    AuthorizationService.instance.setPermissionsForTesting(
      permissions: {'transfers.view'},
      isOwner: false,
    );

    final repo = FakeTransfersRepository(initialData: []);

    await tester.pumpWidget(
      createTestApp(
        TransfersPage(
          initialMode: TransfersViewMode.overview,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Empty state shown
    expect(find.text('No transfers yet'), findsOneWidget);

    // No active Create Transfer button in empty state or header
    expect(find.byKey(const ValueKey('empty_state_create_transfer_btn')), findsNothing);
    expect(find.byKey(const ValueKey('header_create_transfer_btn')), findsNothing);
    expect(find.text('Create Transfer'), findsNothing);

    // Explanatory permission text shown
    expect(
      find.textContaining('Transfer management permissions required'),
      findsOneWidget,
    );
  });

  testWidgets('responsive layout -> renders without overflow on tablet and mobile viewports', (tester) async {
    // 1. Tablet viewport (768 x 1024)
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1.0;

    final repo = FakeTransfersRepository(initialData: []);

    await tester.pumpWidget(
      createTestApp(
        TransfersPage(
          initialMode: TransfersViewMode.overview,
          repository: repo,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Transfers'), findsOneWidget);
    expect(find.text('No transfers yet'), findsOneWidget);
    expect(find.text('Create Transfer'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // 2. Mobile viewport (390 x 844)
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();

    expect(find.text('Transfers'), findsOneWidget);
    expect(find.text('No transfers yet'), findsOneWidget);
    expect(find.text('Create Transfer'), findsOneWidget);
    expect(tester.takeException(), isNull);

    tester.view.resetPhysicalSize();
  });
}
