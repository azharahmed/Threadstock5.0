import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum InventorySortField {
  name,
  sku,
  stock,
  price,
  updatedAt,
}

@immutable
class InventoryCatalogState {
  const InventoryCatalogState({
    this.searchQuery = '',
    this.statusFilter = 'All',
    this.categoryFilter = 'All Categories',
    this.stockFilter = 'All Stock',
    this.sortField = InventorySortField.updatedAt,
    this.sortAscending = false,
    this.currentPage = 0,
    this.pageSize = 50,
    this.selectedProductIds = const <String>{},
  });

  final String searchQuery;
  final String statusFilter;
  final String categoryFilter;
  final String stockFilter;
  final InventorySortField sortField;
  final bool sortAscending;
  final int currentPage;
  final int pageSize;
  final Set<String> selectedProductIds;

  bool get hasActiveFilters =>
      searchQuery.trim().isNotEmpty ||
      statusFilter != 'All' ||
      categoryFilter != 'All Categories' ||
      stockFilter != 'All Stock';

  InventoryCatalogState copyWith({
    String? searchQuery,
    String? statusFilter,
    String? categoryFilter,
    String? stockFilter,
    InventorySortField? sortField,
    bool? sortAscending,
    int? currentPage,
    int? pageSize,
    Set<String>? selectedProductIds,
  }) {
    return InventoryCatalogState(
      searchQuery: searchQuery ?? this.searchQuery,
      statusFilter: statusFilter ?? this.statusFilter,
      categoryFilter: categoryFilter ?? this.categoryFilter,
      stockFilter: stockFilter ?? this.stockFilter,
      sortField: sortField ?? this.sortField,
      sortAscending: sortAscending ?? this.sortAscending,
      currentPage: currentPage ?? this.currentPage,
      pageSize: pageSize ?? this.pageSize,
      selectedProductIds: selectedProductIds ?? this.selectedProductIds,
    );
  }
}

/// Manages inventory catalog search, filtering, deterministic sorting,
/// pagination (default 50 rows/page), and bulk-selection state.
class InventoryCatalogController extends Notifier<InventoryCatalogState> {
  @override
  InventoryCatalogState build() => const InventoryCatalogState();

  void setSearchQuery(String query) {
    if (query == state.searchQuery) return;
    state = state.copyWith(searchQuery: query, currentPage: 0);
  }

  void setStatusFilter(String status) {
    if (status == state.statusFilter) return;
    state = state.copyWith(statusFilter: status, currentPage: 0);
  }

  void setCategoryFilter(String category) {
    if (category == state.categoryFilter) return;
    state = state.copyWith(categoryFilter: category, currentPage: 0);
  }

  void setStockFilter(String stockFilter) {
    if (stockFilter == state.stockFilter) return;
    state = state.copyWith(stockFilter: stockFilter, currentPage: 0);
  }

  void setSort(InventorySortField field) {
    if (state.sortField == field) {
      state = state.copyWith(
        sortAscending: !state.sortAscending,
        currentPage: 0,
      );
    } else {
      state = state.copyWith(
        sortField: field,
        sortAscending: true,
        currentPage: 0,
      );
    }
  }

  void setPage(int page) {
    final safePage = page < 0 ? 0 : page;
    if (safePage == state.currentPage) return;
    state = state.copyWith(currentPage: safePage);
  }

  void toggleSelection(String productId) {
    final updated = Set<String>.from(state.selectedProductIds);
    if (!updated.add(productId)) {
      updated.remove(productId);
    }
    state = state.copyWith(selectedProductIds: updated);
  }

  void clearSelection() {
    if (state.selectedProductIds.isEmpty) return;
    state = state.copyWith(selectedProductIds: const <String>{});
  }

  void resetFilters() {
    state = const InventoryCatalogState();
  }
}

final inventoryCatalogControllerProvider =
    NotifierProvider<InventoryCatalogController, InventoryCatalogState>(
      InventoryCatalogController.new,
    );
