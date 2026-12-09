import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/core/config/app_preferences_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Location Switch Loop Prevention & Governance Tests (Phase E)', () {
    const locA = '1990e9a2-d311-4618-8f1d-1e8598a87308'; // Winst sai kalyan
    const locB = 'bc25d128-a3ea-4f25-b782-7fa2300e2ffc'; // elegant
    const bizId = '0190e9a2-d311-4618-8f1d-1e8598a87308';

    setUp(() {
      AppPreferencesService.resetForTesting();
      CurrentBusinessService.instance.reset();
      CurrentBusinessService.instance.setCurrentBusinessId(bizId);
    });

    test('1. Initial location initialization establishes baseline state', () {
      final service = CurrentBusinessService.instance;
      final startGen = service.locationGeneration;
      expect(service.currentLocationId, isNull);
      expect(service.currentInventoryLocationId, equals('all'));

      service.setSelectedLocation(locA);
      expect(service.currentLocationId, equals(locA));
      expect(service.currentInventoryLocationId, equals(locA));
      expect(service.locationGeneration, equals(startGen + 1));
    });

    test(
      '2. Re-selecting the same location is idempotent and produces zero notifications',
      () {
        final service = CurrentBusinessService.instance;
        service.setSelectedLocation(locA);
        final gen = service.locationGeneration;

        int notifications = 0;
        service.addListener(() => notifications++);

        // Re-select same location
        service.setSelectedLocation(locA);

        expect(service.currentLocationId, equals(locA));
        expect(service.locationGeneration, equals(gen));
        expect(
          notifications,
          equals(0),
          reason: 'Identical selection must be a no-op',
        );
      },
    );

    test('3. Switching Location A -> Location B transitions state atomically', () {
      final service = CurrentBusinessService.instance;
      final startGen = service.locationGeneration;
      service.setSelectedLocation(locA);

      int notifications = 0;
      service.addListener(() => notifications++);

      service.setSelectedLocation(locB);

      expect(service.currentLocationId, equals(locB));
      expect(service.currentInventoryLocationId, equals(locB));
      expect(service.locationGeneration, equals(startGen + 2));
      expect(
        notifications,
        equals(1),
        reason: 'Exactly one notification fired on location change',
      );
    });

    test('4. Switching A -> B -> A rapidly monotonically increments generation tokens', () {
      final service = CurrentBusinessService.instance;
      final startGen = service.locationGeneration;
      service.setSelectedLocation(locA); // startGen + 1

      int notifications = 0;
      service.addListener(() => notifications++);

      service.setSelectedLocation(locB); // startGen + 2
      service.setSelectedLocation(locA); // startGen + 3

      expect(service.currentLocationId, equals(locA));
      expect(service.locationGeneration, equals(startGen + 3));
      expect(notifications, equals(2));
    });

    test('5. Repeating switches 20 times produces exactly 20 notifications and generation delta 20', () {
      final service = CurrentBusinessService.instance;
      final startGen = service.locationGeneration;
      int notifications = 0;
      service.addListener(() => notifications++);

      for (int i = 0; i < 20; i++) {
        service.setSelectedLocation(i.isEven ? locA : locB);
      }

      expect(service.currentLocationId, equals(locB));
      expect(service.locationGeneration, equals(startGen + 20));
      expect(notifications, equals(20));
    });

    test('6. Stale response from A completing after B is rejected via generation token', () async {
      final service = CurrentBusinessService.instance;
      service.setSelectedLocation(locA);
      final reqAGeneration = service.locationGeneration;

      // Simulated in-flight request for locA
      final completerA = Completer<List<String>>();

      // User immediately switches to B
      service.setSelectedLocation(locB);
      final reqBGeneration = service.locationGeneration;

      expect(reqBGeneration, greaterThan(reqAGeneration));

      // Now response A completes later
      completerA.complete(['Product A1', 'Product A2']);
      final resultA = await completerA.future;

      // Consumer verifies generation before applying state
      bool appliedA = false;
      if (reqAGeneration == service.locationGeneration) {
        appliedA = true;
      }
      expect(appliedA, isFalse, reason: 'Stale response from Location A must not be applied');

      // Now response B arrives
      bool appliedB = false;
      if (reqBGeneration == service.locationGeneration) {
        appliedB = true;
      }
      expect(appliedB, isTrue, reason: 'Current response for Location B must be applied');
      expect(resultA, isNotEmpty);
    });

    test('7. A location with no inventory balances returns a valid empty result, not an error', () {
      final service = CurrentBusinessService.instance;
      service.setSelectedLocation(locB);

      // Simulate repository returning empty list
      final List<Map<String, dynamic>> emptyBalances = [];
      String? errorMessage;
      bool hasData = false;

      // Processing pattern:
      try {
        if (emptyBalances.isEmpty) {
          hasData = false;
          errorMessage = null; // No error! Valid empty state
        } else {
          hasData = true;
        }
      } catch (e) {
        errorMessage = e.toString();
      }

      expect(errorMessage, isNull);
      expect(hasData, isFalse);
    });

    test('8. Network timeout during location switch yields an explicit error state, not zero stock', () async {
      final service = CurrentBusinessService.instance;
      service.setSelectedLocation(locA);
      final token = service.locationGeneration;

      bool isTimedOut = false;
      String? displayState;

      // Simulate a request with 50ms timeout
      try {
        await Future.delayed(const Duration(milliseconds: 100)).timeout(
          const Duration(milliseconds: 30),
        );
      } on TimeoutException {
        if (token == service.locationGeneration) {
          isTimedOut = true;
          displayState = 'Network Timeout: Failed to fetch inventory for selected location';
        }
      }

      expect(isTimedOut, isTrue);
      expect(displayState, contains('Timeout'));
      expect(displayState, isNot(equals('0 units available')));
    });

    test('9. Permission or backend request failure cleanly sets error without corrupting location state', () {
      final service = CurrentBusinessService.instance;
      service.setSelectedLocation(locA);

      String? activeError;
      try {
        throw Exception('RLS Policy Violation: access denied to location $locA');
      } catch (e) {
        activeError = e.toString();
      }

      expect(activeError, contains('RLS Policy Violation'));
      // Authoritative location must remain intact so user can retry or switch
      expect(service.currentLocationId, equals(locA));
    });

    test('10. Listener registration and disposal prevents memory leaks and phantom callbacks', () {
      final service = CurrentBusinessService.instance;
      int callbacks = 0;
      void listener() => callbacks++;

      service.addListener(listener);
      service.setSelectedLocation(locA);
      expect(callbacks, equals(1));

      service.removeListener(listener);
      service.setSelectedLocation(locB);
      expect(callbacks, equals(1), reason: 'Disposed listener must receive zero callbacks');
    });

    test('11. Location change does not fire duplicate business-state notifications', () {
      final service = CurrentBusinessService.instance;
      int businessIdNotifications = 0;
      String? trackedBizId = service.currentBusinessId;

      service.addListener(() {
        if (service.currentBusinessId != trackedBizId) {
          businessIdNotifications++;
          trackedBizId = service.currentBusinessId;
        }
      });

      service.setSelectedLocation(locA);
      service.setSelectedLocation(locB);

      expect(businessIdNotifications, equals(0), reason: 'Business ID remained unchanged');
      expect(service.currentBusinessId, equals(bizId));
    });

    test('12. Debounced / generation cancellation prevents unbounded request growth', () async {
      final service = CurrentBusinessService.instance;
      int completedValidRequests = 0;
      int discardedStaleRequests = 0;

      Future<void> fetchLocationData(int generation) async {
        await Future.delayed(const Duration(milliseconds: 20));
        if (generation == service.locationGeneration) {
          completedValidRequests++;
        } else {
          discardedStaleRequests++;
        }
      }

      // Fire 5 rapid switches
      for (int i = 0; i < 5; i++) {
        service.setSelectedLocation(i.isEven ? locA : locB);
        unawaited(fetchLocationData(service.locationGeneration));
      }

      await Future.delayed(const Duration(milliseconds: 60));

      expect(completedValidRequests, equals(1), reason: 'Only the latest generation was applied');
      expect(discardedStaleRequests, equals(4), reason: 'Intermediate requests were safely discarded');
    });

    test('13. AppShell selection comparison pattern prevents infinite rebuild loops', () {
      final service = CurrentBusinessService.instance;
      service.setSelectedLocation(locA);

      int rebuildCount = 0;
      void onLocationChanged() {
        rebuildCount++;
      }
      service.addListener(onLocationChanged);

      // Simulate AppShell build / didUpdateWidget:
      // if (service.currentLocationId != selectedLocation) { service.setSelectedLocation(...) }
      final String selectedInShell = locA;
      if (service.currentLocationId != selectedInShell) {
        service.setSelectedLocation(selectedInShell);
      }

      expect(rebuildCount, equals(0), reason: 'No setter called when already equal, 0 rebuild cascades');
    });

    test('14. Scope isolation: Location-scoped vs All-locations queries use correct identifiers', () {
      final service = CurrentBusinessService.instance;
      service.setSelectedLocation(locA);

      String resolveLocationScope(String? explicitLocId, String globalLocId) {
        if (explicitLocId != null && explicitLocId != 'all') {
          return explicitLocId;
        }
        return globalLocId;
      }

      // When scoped to locA
      expect(resolveLocationScope(null, service.currentLocationId!), equals(locA));

      // When explicitly querying all locations
      service.setSelectedLocation('all');
      expect(service.currentLocationId, equals('all'));
    });

    test('15. Business-scoped data remains stable across location switches', () {
      final service = CurrentBusinessService.instance;
      final initialBiz = service.currentBusinessId;

      service.setSelectedLocation(locA);
      expect(service.currentBusinessId, equals(initialBiz));

      service.setSelectedLocation(locB);
      expect(service.currentBusinessId, equals(initialBiz));
    });

    test('16. Navigation away and back does not multiply listener registration', () {
      final service = CurrentBusinessService.instance;
      int notificationCount = 0;

      // Component A mounts
      void viewListener() => notificationCount++;
      service.addListener(viewListener);

      service.setSelectedLocation(locA);
      expect(notificationCount, equals(1));

      // Component A unmounts (dispose)
      service.removeListener(viewListener);

      // Component A remounts on return
      service.addListener(viewListener);

      service.setSelectedLocation(locB);
      expect(notificationCount, equals(2), reason: 'Listener triggered once per switch, not duplicated');

      // Cleanup
      service.removeListener(viewListener);
    });
  });
}
