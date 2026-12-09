import 'package:flutter_test/flutter_test.dart';
import 'fixtures/sales_test_fixture_guard.dart';

void main() {
  group('THREADSTOCK 5.0 — Test Fixture Isolation & Provenance Guards', () {
    const protectedProductId = SalesTestFixtureGuard.protectedSilkProductId;
    const protectedVariantId = SalesTestFixtureGuard.protectedSilkVariantId;
    const seededTrouserVariantId = 'ffff9999-0000-1111-2222-179198600006';
    const seededTrouserProductId = 'eeee9999-ffff-0000-1111-179198600006';
    const safeSyntheticProductId = 'safe-prod-1111-2222-3333-444455556666';
    const safeSyntheticVariantId = 'safe-var-1111-2222-3333-444455556666';

    test('1. assertSafeForMutation throws ProtectedFixtureMutationException when variant matches protected Silk Trench',
        () {
      expect(
        () => SalesTestFixtureGuard.assertSafeForMutation(
          items: [
            {
              'product_id': safeSyntheticProductId,
              'variant_id': protectedVariantId,
              'quantity': 1,
              'unit_price': 15000.0,
            }
          ],
          operationName: 'completeSale',
        ),
        throwsA(
          isA<ProtectedFixtureMutationException>().having(
            (e) => e.identifier,
            'identifier',
            protectedVariantId,
          ),
        ),
      );
    });

    test('2. assertSafeForMutation throws ProtectedFixtureMutationException when product matches protected Silk Trench',
        () {
      expect(
        () => SalesTestFixtureGuard.assertSafeForMutation(
          items: [
            {
              'product_id': protectedProductId,
              'variant_id': safeSyntheticVariantId,
              'quantity': 1,
              'unit_price': 15000.0,
            }
          ],
          operationName: 'completeSale',
        ),
        throwsA(
          isA<ProtectedFixtureMutationException>().having(
            (e) => e.identifier,
            'identifier',
            protectedProductId,
          ),
        ),
      );
    });

    test('3. assertSafeForMutation allows permitted synthetic items without throwing', () {
      expect(
        () => SalesTestFixtureGuard.assertSafeForMutation(
          items: [
            {
              'product_id': safeSyntheticProductId,
              'variant_id': safeSyntheticVariantId,
              'quantity': 1,
            }
          ],
          operationName: 'completeSale',
        ),
        returnsNormally,
      );
    });

    test('4. validateFixtureSelection stops execution before RPC submission if protected variant chosen', () {
      expect(
        () => SalesTestFixtureGuard.validateFixtureSelection(
          variantId: protectedVariantId,
          productId: safeSyntheticProductId,
          testScenario: 'Live Checkout Walkthrough',
        ),
        throwsA(isA<ProtectedFixtureMutationException>()),
      );
    });

    test('5. Provenance classification correctly distinguishes seeded catalog from run-owned items', () {
      // Protected Silk Trench
      expect(
        SalesTestFixtureGuard.classifyProvenance(protectedVariantId),
        equals(FixtureProvenance.protectedBaseline),
      );

      // Tailored Linen Trouser is seeded synthetic catalog, not falsely assumed run-owned
      expect(
        SalesTestFixtureGuard.classifyProvenance(seededTrouserVariantId),
        equals(FixtureProvenance.seededSyntheticCatalog),
      );

      // Explicitly run-owned variant created in active test run
      expect(
        SalesTestFixtureGuard.classifyProvenance(
          'dynamic-run-var-1792080000000',
          isExplicitlyRunOwned: true,
        ),
        equals(FixtureProvenance.runOwned),
      );
    });

    test('6. validateFixtureSelection enforces provenance when newly run-owned fixture is strictly required', () {
      // Rejects seeded catalog item when fresh run-owned is required
      expect(
        () => SalesTestFixtureGuard.validateFixtureSelection(
          variantId: seededTrouserVariantId,
          productId: seededTrouserProductId,
          testScenario: 'Isolated Stock Depletion Test',
          requireFreshRunOwned: true,
        ),
        throwsA(isA<StateError>()),
      );

      // Accepts genuinely run-owned fixture
      expect(
        () => SalesTestFixtureGuard.validateFixtureSelection(
          variantId: 'run-owned-var-123',
          productId: 'run-owned-prod-123',
          testScenario: 'Isolated Stock Depletion Test',
          requireFreshRunOwned: false,
        ),
        returnsNormally,
      );
    });
  });
}
