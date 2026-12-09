import '../../../core/auth/auth_service.dart';
import '../../../core/auth/authorization_service.dart';
import '../../../core/business/current_business_service.dart';
import 'insights_snapshot_store.dart';

/// Bridges the pure Dart file store to existing, verified application access.
/// A repository's supplied user ID is never an authentication source.
void bindInsightsSnapshotAccess() {
  InsightsSnapshotStore.configureApplicationAccess(
    principalResolver: () {
      final auth = AuthService.instance;
      return auth.hasValidSessionAccess ? auth.currentUser?.id : null;
    },
    businessAuthorizer: (businessId, locationId, reportType) {
      if (CurrentBusinessService.instance.currentBusinessId != businessId)
        return false;
      final auth = AuthorizationService.instance;
      final permission = reportType == 'dead_stock'
          ? 'inventory.view'
          : 'insights.view';
      if (!auth.can(permission)) return false;
      if (locationId == null)
        return auth.isOwner || auth.locationScope == 'all';
      return auth.hasLocationAccess(locationId, businessId: businessId);
    },
  );
}
