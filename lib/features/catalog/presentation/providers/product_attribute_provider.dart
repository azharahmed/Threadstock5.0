import 'package:flutter/foundation.dart';
import '../../data/product_attribute_repository.dart';
import '../../domain/models/product_attribute_definition.dart';

class ProductAttributeProvider extends ChangeNotifier {
  final ProductAttributeRepository _repository;

  ProductAttributeProvider({ProductAttributeRepository? repository})
    : _repository = repository ?? ProductAttributeRepository();

  static ProductAttributeProvider? _sharedInstance;
  static ProductAttributeProvider get shared =>
      _sharedInstance ??= ProductAttributeProvider();

  @visibleForTesting
  static void setSharedInstance(ProductAttributeProvider provider) {
    _sharedInstance = provider;
  }

  @visibleForTesting
  static void resetSharedInstance() {
    _sharedInstance = null;
  }

  List<ProductAttributeDefinition> _attributes = [];
  List<ProductAttributeDefinition> get attributes =>
      List.unmodifiable(_attributes);

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  String? _error;
  String? get error => _error;

  String? _currentBusinessId;
  String? get currentBusinessId => _currentBusinessId;

  ProductAttributeRepository get repository => _repository;

  /// Loads custom attributes for the specified or current business.
  Future<List<ProductAttributeDefinition>> loadAttributes({
    String? businessId,
    bool forceRefresh = false,
  }) async {
    final targetBusinessId =
        businessId ?? await _repository.resolveCurrentBusinessId();
    if (!forceRefresh &&
        _currentBusinessId == targetBusinessId &&
        _attributes.isNotEmpty &&
        !_isLoading) {
      return _attributes;
    }

    _isLoading = true;
    _error = null;
    _currentBusinessId = targetBusinessId;
    notifyListeners();

    try {
      final list = await _repository.getAttributes(
        businessId: targetBusinessId,
      );
      _attributes = list;
      _isLoading = false;
      notifyListeners();
      return _attributes;
    } catch (e) {
      _isLoading = false;
      _error = e.toString();
      notifyListeners();
      return _attributes;
    }
  }

  /// Creates a new custom attribute definition, persists, and refreshes list.
  Future<ProductAttributeDefinition> createAttribute({
    required String name,
    required String dataType,
    required String appliesTo,
    List<String> options = const [],
    bool required = false,
    String? businessId,
  }) async {
    final targetBusinessId =
        businessId ??
        _currentBusinessId ??
        await _repository.resolveCurrentBusinessId();
    final newAttr = await _repository.createAttribute(
      name: name,
      dataType: dataType,
      appliesTo: appliesTo,
      options: options,
      required: required,
      businessId: targetBusinessId,
    );

    await loadAttributes(businessId: targetBusinessId, forceRefresh: true);
    return newAttr;
  }

  void clear() {
    _attributes = [];
    _isLoading = false;
    _error = null;
    _currentBusinessId = null;
    notifyListeners();
  }
}
