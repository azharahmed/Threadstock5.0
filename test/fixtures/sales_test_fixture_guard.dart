/// Test-Scoped Fixture Protection and Provenance Boundary
///
/// This file resides exclusively in the test infrastructure directory [test/fixtures/].
/// It ensures that integration tests and automated suites NEVER mutate protected
/// production or baseline fixtures, while keeping production business logic
/// ([SalesRepository]) completely free of hardcoded QA fixture identifiers.
library;

class ProtectedFixtureMutationException implements Exception {
  final String message;
  final String identifier;
  const ProtectedFixtureMutationException(this.message, {required this.identifier});

  @override
  String toString() => 'ProtectedFixtureMutationException: $message (identifier: $identifier)';
}

enum FixtureProvenance {
  /// Newly published synthetic item created specifically for the active test run.
  runOwned,

  /// Pre-existing seeded synthetic catalog item in synthetic business 88889999-...
  seededSyntheticCatalog,

  /// Protected baseline fixture that must NEVER be mutated under any circumstances.
  protectedBaseline,
}

class SalesTestFixtureGuard {
  static const String protectedSilkProductId = 'cccc9999-dddd-eeee-ffff-179198600006';
  static const String protectedSilkVariantId = 'dddd9999-eeee-ffff-0000-179198600006';

  static const Set<String> protectedProductIds = {
    protectedSilkProductId,
  };

  static const Set<String> protectedVariantIds = {
    protectedSilkVariantId,
  };

  /// Known seeded synthetic catalog fixtures (non-protected, but established baselines).
  static const Set<String> seededSyntheticVariantIds = {
    'ffff9999-0000-1111-2222-179198600006', // Tailored Linen Trouser (S6-TROUSER-LINEN)
    '3859b91a-fb95-41c2-8336-79a971347829', // Closeout Test Tunic
  };

  /// Unconditional guard: Throws [ProtectedFixtureMutationException] if any item in [items]
  /// targets a protected baseline fixture.
  /// Must be invoked at the test boundary BEFORE calling any mutating API.
  static void assertSafeForMutation({
    required Iterable<dynamic> items,
    required String operationName,
  }) {
    for (final it in items) {
      final pId = (it is Map ? (it['product_id'] ?? it['productId']) : null)?.toString() ?? '';
      final vId = (it is Map ? (it['variant_id'] ?? it['variantId'] ?? it['product_variant_id']) : null)?.toString() ?? '';

      if (protectedVariantIds.contains(vId)) {
        throw ProtectedFixtureMutationException(
          'Blocked attempt in test to execute $operationName on protected variant fixture: $vId',
          identifier: vId,
        );
      }
      if (protectedProductIds.contains(pId)) {
        throw ProtectedFixtureMutationException(
          'Blocked attempt in test to execute $operationName on protected product fixture: $pId',
          identifier: pId,
        );
      }
    }
  }

  /// Classifies the provenance of a given variant to ensure tests do not falsely assume
  /// pre-existing seeded catalog items are freshly run-owned.
  static FixtureProvenance classifyProvenance(String variantId, {bool isExplicitlyRunOwned = false}) {
    if (protectedVariantIds.contains(variantId)) {
      return FixtureProvenance.protectedBaseline;
    }
    if (isExplicitlyRunOwned) {
      return FixtureProvenance.runOwned;
    }
    if (seededSyntheticVariantIds.contains(variantId)) {
      return FixtureProvenance.seededSyntheticCatalog;
    }
    return FixtureProvenance.runOwned;
  }

  /// Validates fixture selection and stops test execution before RPC dispatch
  /// if a protected fixture is supplied or if provenance violates the test requirements.
  static void validateFixtureSelection({
    required String variantId,
    required String productId,
    required String testScenario,
    bool requireFreshRunOwned = false,
  }) {
    if (protectedVariantIds.contains(variantId) || protectedProductIds.contains(productId)) {
      throw ProtectedFixtureMutationException(
        'CRITICAL: Scenario "$testScenario" selected protected fixture (product: $productId, variant: $variantId). '
        'Test execution stopped before checkout/return submission.',
        identifier: protectedVariantIds.contains(variantId) ? variantId : productId,
      );
    }

    if (requireFreshRunOwned) {
      final provenance = classifyProvenance(variantId, isExplicitlyRunOwned: false);
      if (provenance != FixtureProvenance.runOwned) {
        throw StateError(
          'Scenario "$testScenario" required a newly run-owned fixture, but received $provenance ($variantId).',
        );
      }
    }
  }
}
