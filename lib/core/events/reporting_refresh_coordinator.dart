import 'package:flutter/foundation.dart';

/// Application Reporting Refresh Coordinator.
///
/// Single authoritative event coordinator that invalidates cached read models
/// across all reporting surfaces (Sales Overview, Overview Dashboard, Sales Trend,
/// Returns, Customer Spend/History, Recent Activity, and Inventory-derived metrics).
class ReportingRefreshCoordinator extends ChangeNotifier {
  ReportingRefreshCoordinator._();
  static final ReportingRefreshCoordinator instance =
      ReportingRefreshCoordinator._();

  DateTime _lastInvalidatedAt = DateTime.now();
  DateTime get lastInvalidatedAt => _lastInvalidatedAt;

  String? _lastBusinessId;
  String? get lastBusinessId => _lastBusinessId;

  String? _lastLocationId;
  String? get lastLocationId => _lastLocationId;

  /// Emitted after a successful sale completion or return processing.
  void notifySalesDataChanged({
    required String businessId,
    String? locationId,
  }) {
    _lastBusinessId = businessId;
    _lastLocationId = locationId;
    _lastInvalidatedAt = DateTime.now();
    notifyListeners();
  }
}
