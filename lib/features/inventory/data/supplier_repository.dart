import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/business/current_business_service.dart';
import '../domain/models/supplier.dart';
import '../domain/models/supplier_summary.dart';
import '../../purchasing/data/purchasing_repository.dart';
import 'package:threadstock/core/logging/app_logger.dart';
import 'package:threadstock/core/network/supabase_pagination.dart';

class SupplierRepository {
  final SupabaseClient? client;
  SupplierRepository({this.client});

  @visibleForTesting
  static List<Supplier>? testingSuppliers;

  @visibleForTesting
  static List<SupplierSummary>? testingSupplierSummaries;

  @visibleForTesting
  static Object? testingError;

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  static final Map<String, List<Supplier>> _localFallbackSuppliersByBusiness =
      {};

  static String _generateUuid() {
    final random = math.Random();
    String hex(int len) =>
        List.generate(len, (_) => random.nextInt(16).toRadixString(16)).join();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-a${hex(3)}-${hex(12)}';
  }

  Future<String?> resolveCurrentBusinessId() async {
    final centralId = CurrentBusinessService.instance.currentBusinessId;
    if (centralId != null &&
        centralId.isNotEmpty &&
        !centralId.startsWith('biz_')) {
      return centralId;
    }

    final sb = _resolvedClient;
    if (sb == null) return 'default_business';
    final user = sb.auth.currentUser;
    if (user == null) return 'default_business';

    try {
      final membership = await sb
          .from('memberships')
          .select('business_id')
          .eq('user_id', user.id)
          .eq('status', 'active')
          .limit(1)
          .maybeSingle();

      final businessId = membership?['business_id'] as String?;
      if (businessId != null && businessId.isNotEmpty) {
        return businessId;
      }

      final business = await sb
          .from('businesses')
          .select('id')
          .eq('owner_user_id', user.id)
          .limit(1)
          .maybeSingle();

      return business?['id'] as String? ?? 'default_business';
    } catch (e) {
      AppLogger.warn('SupplierRepository', 'Error resolving business_id: $e');
      return 'default_business';
    }
  }

  Future<List<Supplier>> getSuppliers({String? businessId}) async {
    if (testingSuppliers != null) {
      return List<Supplier>.from(testingSuppliers!);
    }

    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;

    if (sb == null || sb.auth.currentUser == null) {
      final existing = _localFallbackSuppliersByBusiness[resolvedBusinessId];
      if (existing != null) return List<Supplier>.from(existing);
      // No seeded mock suppliers. Fresh state returns empty list.
      return const [];
    }

    try {
      final response = await SupabasePagination.fetchAllPaged(
        (from, to) => sb
            .from('suppliers')
            .select()
            .eq('business_id', resolvedBusinessId)
            .order('name', ascending: true)
            .order('id')
            .range(from, to),
        tag: 'SupplierRepository',
        entity: 'suppliers',
      );

      final remoteList = response.map(Supplier.fromJson).toList();
      _localFallbackSuppliersByBusiness[resolvedBusinessId] = remoteList;
      return remoteList;
    } catch (e) {
      AppLogger.warn('SupplierRepository', 'Error fetching suppliers from Supabase: $e');
      return List<Supplier>.from(
        _localFallbackSuppliersByBusiness[resolvedBusinessId] ?? const [],
      );
    }
  }

  /// Fetches suppliers combined with their real purchase order metrics
  /// into authoritative [SupplierSummary] items.
  Future<List<SupplierSummary>> getSupplierSummaries({
    String? businessId,
  }) async {
    if (testingError != null) {
      throw testingError!;
    }

    if (testingSupplierSummaries != null) {
      return List<SupplierSummary>.from(testingSupplierSummaries!);
    }

    final suppliers = await getSuppliers(businessId: businessId);
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';

    List<Map<String, dynamic>> orders = [];
    try {
      orders = await PurchasingRepository(client: _resolvedClient).getPurchaseOrders(
        businessId: resolvedBusinessId,
      );
    } catch (e) {
      AppLogger.warn('SupplierRepository.getSupplierSummaries', 'error fetching orders: $e');
    }

    return suppliers
        .map(
          (s) => SupplierSummary.fromSupplierAndOrders(
            supplier: s,
            orders: orders,
          ),
        )
        .toList();
  }

  Future<void> updateSupplier({
    required String id,
    String? name,
    String? contactEmail,
    String? contactPhone,
    String? status,
  }) async {
    final sb = _resolvedClient;
    final updates = <String, dynamic>{
      'updated_at': DateTime.now().toIso8601String(),
    };
    if (name != null) updates['name'] = name.trim();
    if (contactEmail != null) updates['contact_email'] = contactEmail.trim();
    if (contactPhone != null) updates['contact_phone'] = contactPhone.trim();
    if (status != null) updates['status'] = status;

    if (sb != null && sb.auth.currentUser != null) {
      try {
        await sb.from('suppliers').update(updates).eq('id', id);
      } catch (e) {
        AppLogger.warn('SupplierRepository.updateSupplier', 'error: $e');
        rethrow;
      }
    }

    // Also update local fallback cache if present
    for (final list in _localFallbackSuppliersByBusiness.values) {
      final idx = list.indexWhere((s) => s.id == id);
      if (idx != -1) {
        final existing = list[idx];
        list[idx] = existing.copyWith(
          name: name ?? existing.name,
          contactEmail: contactEmail ?? existing.contactEmail,
          contactPhone: contactPhone ?? existing.contactPhone,
          status: status ?? existing.status,
          updatedAt: DateTime.now(),
        );
      }
    }
  }

  Future<void> deactivateSupplier(String id) async {
    await updateSupplier(id: id, status: 'inactive');
  }

  Future<void> activateSupplier(String id) async {
    await updateSupplier(id: id, status: 'active');
  }

  Future<Supplier> createSupplier({
    required String name,
    String? businessId,
    String? contactEmail,
    String? contactPhone,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter a supplier name.');
    }
    final trimmedEmail = contactEmail?.trim();
    final trimmedPhone = contactPhone?.trim();

    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;

    if (sb != null &&
        resolvedBusinessId != 'default_business' &&
        sb.auth.currentUser != null) {
      try {
        final inserted = await sb
            .from('suppliers')
            .insert({
              'business_id': resolvedBusinessId,
              'name': trimmedName,
              if (trimmedEmail != null && trimmedEmail.isNotEmpty)
                'contact_email': trimmedEmail,
              if (trimmedPhone != null && trimmedPhone.isNotEmpty)
                'contact_phone': trimmedPhone,
            })
            .select()
            .single();

        final supplier = Supplier.fromJson(inserted);
        final list = _localFallbackSuppliersByBusiness.putIfAbsent(
          resolvedBusinessId,
          () => [],
        );
        list.removeWhere((s) => s.id == supplier.id);
        list.add(supplier);
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        return supplier;
      } on PostgrestException catch (pe) {
        final code = pe.code;
        final message = pe.message;
        final details = pe.details?.toString() ?? '';
        AppLogger.debug('SupplierRepository.createSupplier', 'PostgrestException: code=$code, message=$message, details=$details');
        if (code == '23505' ||
            message.toLowerCase().contains('unique') ||
            message.toLowerCase().contains('duplicate') ||
            details.toLowerCase().contains('already exists')) {
          throw StateError('A supplier named "$trimmedName" already exists.');
        }
        throw Exception("We couldn't save this supplier. Please try again.");
      } catch (e, st) {
        AppLogger.warn('SupplierRepository.createSupplier', 'Unexpected error: $e\n$st');
        if (e is StateError || e is ArgumentError) rethrow;
        throw Exception("We couldn't save this supplier. Please try again.");
      }
    }

    // In-memory fallback: generates genuine UUID format (never 'sup_...')
    final list = _localFallbackSuppliersByBusiness.putIfAbsent(
      resolvedBusinessId,
      () => [],
    );
    if (list.any(
      (s) => s.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    )) {
      throw StateError('A supplier named "$trimmedName" already exists.');
    }

    final fallbackId = _generateUuid();
    final newSupplier = Supplier(
      id: fallbackId,
      businessId: resolvedBusinessId,
      name: trimmedName,
      contactEmail: trimmedEmail,
      contactPhone: trimmedPhone,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    list.removeWhere((s) => s.id == newSupplier.id);
    list.add(newSupplier);
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return newSupplier;
  }

  @visibleForTesting
  static void setTestingSuppliers(String businessId, List<Supplier> suppliers) {
    _localFallbackSuppliersByBusiness[businessId] = List.from(suppliers);
  }

  @visibleForTesting
  static void clearLocalState() {
    _localFallbackSuppliersByBusiness.clear();
    testingError = null;
    testingSuppliers = null;
    testingSupplierSummaries = null;
  }
}
