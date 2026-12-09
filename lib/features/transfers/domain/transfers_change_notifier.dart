import 'package:flutter/foundation.dart';

/// Singleton change notifier emitted when stock transfers mutate locally or
/// arrive via Supabase Realtime (`public.stock_transfers`).
///
/// Mirrors [InventoryChangeNotifier] and [SalesChangeNotifier] so multi-PC
/// transfer screens refresh cleanly without polling.
class TransfersChangeNotifier extends ChangeNotifier {
  TransfersChangeNotifier._();
  static final TransfersChangeNotifier instance = TransfersChangeNotifier._();

  int _version = 0;
  String? _lastBusinessId;
  String? _lastLocationId;

  int get version => _version;
  String? get lastBusinessId => _lastBusinessId;
  String? get lastLocationId => _lastLocationId;

  void notifyTransfersChanged({String? businessId, String? locationId}) {
    _version++;
    _lastBusinessId = businessId;
    _lastLocationId = locationId;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTesting() {
    _version = 0;
    _lastBusinessId = null;
    _lastLocationId = null;
  }
}
