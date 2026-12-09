import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/ai_studio/data/demand_forecast_repository.dart';
import '../../features/automations/data/automation_repository.dart';
import '../../features/catalog/data/catalog_search_repository.dart';
import '../../features/insights/data/insights_repository.dart';
import '../../features/inventory/data/inventory_repository.dart';
import '../../features/inventory/data/location_repository.dart';
import '../../features/inventory/data/product_repository.dart';
import '../../features/inventory/data/stock_ageing_repository.dart';
import '../../features/profile/data/user_session_service.dart';
import '../../features/purchasing/data/purchasing_repository.dart';
import '../../features/sales/data/sales_repository.dart';
import '../../features/settings/data/business_profile_repository.dart';
import '../../features/transfers/data/transfers_repository.dart';
import '../auth/auth_service.dart';
import '../auth/authorization_service.dart';
import '../auth/terminal_session_lock_service.dart';
import '../business/current_business_service.dart';
import '../logging/rpc_telemetry.dart';
import '../network/realtime_sync_service.dart';
import '../storage/signed_media_url_service.dart';

/// Core singleton & repository dependency providers for ThreadStock.
///
/// Using Riverpod providers allows feature controllers and decomposed widgets
/// to declare explicit dependencies that can be overridden cleanly in tests
/// via `ProviderScope(overrides: ...)` or `ProviderContainer(overrides: ...)`.
final authServiceProvider = Provider<AuthService>(
  (ref) => AuthService.instance,
);

final authorizationServiceProvider = Provider<AuthorizationService>(
  (ref) => AuthorizationService.instance,
);

final currentBusinessServiceProvider =
    ChangeNotifierProvider<CurrentBusinessService>(
      (ref) => CurrentBusinessService.instance,
    );

/// Reactive active tenant business ID. Recomputes whenever the user switches
/// businesses in [CurrentBusinessService].
final currentBusinessIdProvider = Provider<String?>(
  (ref) => ref.watch(currentBusinessServiceProvider).currentBusinessId,
);

/// Reactive active tenant location ID (`'all'` / `null` or specific UUID).
final currentLocationIdProvider = Provider<String?>(
  (ref) => ref.watch(currentBusinessServiceProvider).currentLocationId,
);

final realtimeSyncServiceProvider = Provider<RealtimeSyncService>(
  (ref) => RealtimeSyncService.instance,
);

/// Reactive indicator of whether the tenant Supabase Realtime channel is
/// currently subscribed.
final realtimeSyncConnectedProvider = Provider<bool>((ref) {
  final service = ref.watch(realtimeSyncServiceProvider);
  void listener() => ref.invalidateSelf();
  service.isConnected.addListener(listener);
  ref.onDispose(() => service.isConnected.removeListener(listener));
  return service.isConnected.value;
});

final signedMediaUrlServiceProvider = Provider<SignedMediaUrlService>(
  (ref) => SignedMediaUrlService.instance,
);

final userSessionServiceProvider = Provider<UserSessionService>(
  (ref) => UserSessionService.instance,
);

final salesRepositoryProvider = Provider<SalesRepository>(
  (ref) => SalesRepository.instance,
);

final inventoryRepositoryProvider = Provider<InventoryRepository>(
  (ref) => InventoryRepository(),
);

final productRepositoryProvider = Provider<ProductRepository>(
  (ref) => ProductRepository(),
);

final locationRepositoryProvider = Provider<LocationRepository>(
  (ref) => LocationRepository(),
);

final transfersRepositoryProvider = Provider<TransfersRepository>(
  (ref) => TransfersRepository.instance,
);

final insightsRepositoryProvider = Provider<InsightsRepository>(
  (ref) => InsightsRepository.instance,
);

final stockAgeingRepositoryProvider = Provider<StockAgeingRepository>(
  (ref) => StockAgeingRepository(
    businessId: ref.watch(currentBusinessIdProvider),
  ),
);

final purchasingRepositoryProvider = Provider<PurchasingRepository>(
  (ref) => PurchasingRepository.instance,
);

final businessProfileRepositoryProvider = Provider<BusinessProfileRepository>(
  (ref) => BusinessProfileRepository(),
);

final automationRepositoryProvider = Provider<AutomationRepository>(
  (ref) => AutomationRepository.instance,
);

final demandForecastRepositoryProvider = Provider<DemandForecastRepository>(
  (ref) => DemandForecastRepository(),
);

final catalogSearchRepositoryProvider = Provider<CatalogSearchRepository>(
  (ref) => CatalogSearchRepository(),
);

final rpcTelemetryProvider = Provider<RpcTelemetry>(
  (ref) => RpcTelemetry.instance,
);

final terminalSessionLockServiceProvider =
    ChangeNotifierProvider<TerminalSessionLockService>(
      (ref) => TerminalSessionLockService.instance,
    );

/// Reads [provider] from the active [ProviderScope] when available (production
/// app and Riverpod widget tests), falling back to [fallback] when a legacy
/// widget test mounts a screen directly without a wrapping [ProviderScope].
T readProviderOrFallback<T>(
  BuildContext context,
  ProviderListenable<T> provider,
  T Function() fallback,
) {
  try {
    return ProviderScope.containerOf(context, listen: false).read(provider);
  } on StateError {
    return fallback();
  }
}
