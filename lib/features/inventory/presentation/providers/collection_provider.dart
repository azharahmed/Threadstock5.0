import 'package:flutter/foundation.dart';
import '../../data/collection_repository.dart';
import '../../domain/models/product_collection.dart';

/// Single shared provider for Collection data across ThreadStock (Create Product, Catalog Manager, Filters).
class CollectionProvider extends ChangeNotifier {
  final CollectionRepository _repository;

  CollectionProvider({CollectionRepository? repository})
    : _repository = repository ?? CollectionRepository();

  static CollectionProvider? _sharedInstance;
  static CollectionProvider get shared =>
      _sharedInstance ??= CollectionProvider();

  @visibleForTesting
  static void setSharedInstance(CollectionProvider provider) {
    _sharedInstance = provider;
  }

  @visibleForTesting
  static void resetSharedInstance() {
    _sharedInstance = null;
  }

  List<ProductCollection> _collections = [];
  List<ProductCollection> get collections => List.unmodifiable(_collections);

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _error;
  String? get error => _error;

  String? _currentBusinessId;
  String? get currentBusinessId => _currentBusinessId;

  CollectionRepository get repository => _repository;

  /// Loads collections for the specified or current business.
  Future<List<ProductCollection>> loadCollections({
    String? businessId,
    bool forceRefresh = false,
  }) async {
    final targetBusinessId =
        businessId ?? await _repository.resolveCurrentBusinessId();
    if (!forceRefresh &&
        _currentBusinessId == targetBusinessId &&
        _collections.isNotEmpty &&
        !_isLoading) {
      return _collections;
    }

    _isLoading = true;
    _error = null;
    _currentBusinessId = targetBusinessId;
    notifyListeners();

    try {
      final list = await _repository.getCollections(
        businessId: targetBusinessId,
      );
      _collections = list;
      _isLoading = false;
      notifyListeners();
      return _collections;
    } catch (e) {
      _isLoading = false;
      _error = e.toString();
      notifyListeners();
      return _collections;
    }
  }

  /// Creates a new collection, persists, and refreshes the list.
  Future<ProductCollection> createCollection({
    required String name,
    String? season,
    String? businessId,
  }) async {
    final targetBusinessId =
        businessId ??
        _currentBusinessId ??
        await _repository.resolveCurrentBusinessId();
    final newCollection = await _repository.createCollection(
      name: name,
      season: season,
      businessId: targetBusinessId,
    );

    await loadCollections(businessId: targetBusinessId, forceRefresh: true);
    return newCollection;
  }

  /// Updates an existing collection.
  Future<ProductCollection> updateCollection({
    required String id,
    required String name,
    String? season,
    String? businessId,
  }) async {
    final targetBusinessId =
        businessId ??
        _currentBusinessId ??
        await _repository.resolveCurrentBusinessId();
    final updated = await _repository.updateCollection(
      id: id,
      name: name,
      season: season,
      businessId: targetBusinessId,
    );

    await loadCollections(businessId: targetBusinessId, forceRefresh: true);
    return updated;
  }

  /// Deletes a collection.
  Future<void> deleteCollection({
    required String id,
    String? businessId,
  }) async {
    final targetBusinessId =
        businessId ??
        _currentBusinessId ??
        await _repository.resolveCurrentBusinessId();
    await _repository.deleteCollection(id: id, businessId: targetBusinessId);

    await loadCollections(businessId: targetBusinessId, forceRefresh: true);
  }

  /// Clears cache.
  void clear() {
    _collections = [];
    _isLoading = false;
    _error = null;
    _currentBusinessId = null;
    notifyListeners();
  }
}
