// ignore_for_file: deprecated_member_use, unused_element_parameter, use_build_context_synchronously
part of '../catalog_manager_page.dart';

class _CategoryItem {
  final String id;
  final String name;
  final int products;
  final int variants;
  final bool isActive;
  final List<_CategoryItem> children;
  final String? description;
  final String? parent;
  final DateTime? createdOn;
  final DateTime? lastUpdated;

  const _CategoryItem({
    required this.id,
    required this.name,
    required this.products,
    required this.variants,
    this.isActive = true,
    this.children = const [],
    this.description,
    this.parent,
    this.createdOn,
    this.lastUpdated,
  });
}
