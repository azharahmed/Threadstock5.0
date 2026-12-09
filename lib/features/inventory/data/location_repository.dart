import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../core/network/unconfirmed_write.dart';
import '../../../core/auth/auth_service.dart';
import '../../../core/business/current_business_service.dart';
import '../../../core/services/json_response_helper.dart';
import '../domain/inventory_change_notifier.dart';
import '../domain/models/stock_location.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class LocationRepository {
  final SupabaseClient? client;

  LocationRepository({this.client});

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  // In-memory local fallback store by businessId
  static final Map<String, List<StockLocation>>
  _localFallbackLocationsByBusiness = {};

  static final Map<String, String> _lastSavedPayloadByBusiness = {};

  @visibleForTesting
  static void setLocationsForTesting(
    String businessId,
    List<StockLocation> locations,
  ) {
    _localFallbackLocationsByBusiness[businessId] = List.from(locations);
  }

  @visibleForTesting
  static void clearTestingLocations() {
    _localFallbackLocationsByBusiness.clear();
    _lastSavedPayloadByBusiness.clear();
  }

  /// Returns cached locations synchronously if available in memory or disk cache.
  List<StockLocation> getCachedLocations({
    String? businessId,
    bool onlyActive = true,
  }) {
    final resolvedBusinessId =
        businessId ?? CurrentBusinessService.instance.currentBusinessId;
    if (resolvedBusinessId == null || resolvedBusinessId.isEmpty) {
      return const [];
    }

    if (!_localFallbackLocationsByBusiness.containsKey(resolvedBusinessId)) {
      final diskList = _loadFromDiskCache(resolvedBusinessId);
      if (diskList != null) {
        _localFallbackLocationsByBusiness[resolvedBusinessId] = diskList;
      }
    }

    final all =
        _localFallbackLocationsByBusiness[resolvedBusinessId] ?? const [];
    return onlyActive
        ? all.where((l) => l.status == 'active').toList()
        : List<StockLocation>.from(all);
  }

  // Persistent disk cache file for surviving restarts in offline / local development mode
  @visibleForTesting
  static File? customCacheFileForTesting;

  static File? _resolveCacheFile() {
    if (customCacheFileForTesting != null) {
      return customCacheFileForTesting;
    }
    try {
      final configDir = Directory('config');
      if (!configDir.existsSync()) {
        configDir.createSync(recursive: true);
      }
      return File('config/locations_cache.json');
    } catch (_) {
      return null;
    }
  }

  static void _saveToDiskCache(
    String businessId,
    List<StockLocation> locations,
  ) {
    try {
      SupabaseClient? sb;
      try {
        sb = Supabase.instance.client;
      } catch (error, stackTrace) {
        AppLogger.swallowed('LocationRepository', 'Handled exception in _saveToDiskCache', error, stackTrace);
      }
      if (sb != null && sb.auth.currentUser == null) {
        return;
      }

      final serializedLocations = jsonEncode(
        locations.map((l) => l.toJson()).toList(),
      );
      if (_lastSavedPayloadByBusiness[businessId] == serializedLocations) {
        return;
      }

      final file = _resolveCacheFile();
      if (file == null) return;

      Map<String, dynamic> data = {};
      if (file.existsSync()) {
        try {
          final content = file.readAsStringSync();
          final parsed =
              JsonResponseHelper.decodeOptionalJsonResponse<
                Map<String, dynamic>
              >(content, source: 'LocationRepository.saveToDiskCache');
          if (parsed != null) {
            data = parsed;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('LocationRepository', 'Handled exception in _saveToDiskCache', error, stackTrace);
        }
      }

      data[businessId] = locations.map((l) => l.toJson()).toList();
      file.writeAsStringSync(jsonEncode(data), flush: true);
      _lastSavedPayloadByBusiness[businessId] = serializedLocations;
    } catch (e) {
      AppLogger.warn('LocationRepository', 'Error saving locations cache: $e');
    }
  }

  static List<StockLocation>? _loadFromDiskCache(String businessId) {
    try {
      final file = _resolveCacheFile();
      if (file == null || !file.existsSync()) return null;

      final content = file.readAsStringSync();
      final data =
          JsonResponseHelper.decodeOptionalJsonResponse<Map<String, dynamic>>(
            content,
            source: 'LocationRepository.loadFromDiskCache',
          );
      if (data == null) return null;

      final listJson = data[businessId] as List<dynamic>?;
      if (listJson == null) return null;

      return listJson
          .map(
            (row) =>
                StockLocation.fromJson(Map<String, dynamic>.from(row as Map)),
          )
          .toList();
    } catch (e) {
      AppLogger.warn('LocationRepository', 'Error loading locations cache: $e');
      return null;
    }
  }

  /// Resolves the active business ID for the current authenticated user or returns fallback.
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
    if (user == null) {
      try {
        final biz = await sb
            .from('businesses')
            .select('id')
            .limit(1)
            .maybeSingle();
        final id = biz?['id'] as String?;
        if (id != null && id.isNotEmpty) return id;
      } catch (error, stackTrace) {
        AppLogger.swallowed('LocationRepository', 'Handled exception in resolveCurrentBusinessId', error, stackTrace);
      }
      return 'default_business';
    }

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
      AppLogger.warn('LocationRepository', 'Error resolving business_id: $e');
      return 'default_business';
    }
  }

  /// Fetches all active locations for the specified business. Starts with 0 locations.
  Future<List<StockLocation>> getLocations({
    String? businessId,
    bool onlyActive = true,
    bool requireFresh = false,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;

    // Load from disk cache if not already in memory
    if (!_localFallbackLocationsByBusiness.containsKey(resolvedBusinessId)) {
      final diskList = _loadFromDiskCache(resolvedBusinessId);
      if (diskList != null) {
        _localFallbackLocationsByBusiness[resolvedBusinessId] = diskList;
      }
    }

    if (sb == null || sb.auth.currentUser == null) {
      if (requireFresh) throw StateError('Authoritative locations unavailable');
      final all =
          _localFallbackLocationsByBusiness[resolvedBusinessId] ?? const [];
      return onlyActive
          ? all.where((l) => l.status == 'active').toList()
          : List<StockLocation>.from(all);
    }

    try {
      var query = sb
          .from('locations')
          .select()
          .eq('business_id', resolvedBusinessId);

      if (onlyActive) {
        query = query.eq('status', 'active');
      }

      final response = await query.order('name', ascending: true);
      final remoteList = (response as List)
          .map((row) => StockLocation.fromJson(row as Map<String, dynamic>))
          .toList();
      _localFallbackLocationsByBusiness[resolvedBusinessId] = remoteList;
      _saveToDiskCache(resolvedBusinessId, remoteList);
      return remoteList;
    } catch (e) {
      AppLogger.warn('LocationRepository', 'Error fetching locations from Supabase: $e');
      if (requireFresh) rethrow;
      final all =
          _localFallbackLocationsByBusiness[resolvedBusinessId] ?? const [];
      return onlyActive
          ? all.where((l) => l.status == 'active').toList()
          : List<StockLocation>.from(all);
    }
  }

  static String normalizeLocationType(String type) {
    final lower = type
        .trim()
        .toLowerCase()
        .replaceAll('-', '_')
        .replaceAll(' ', '_');
    if (lower.contains('store') ||
        lower.contains('retail') ||
        lower.contains('flagship') ||
        lower.contains('boutique')) {
      return 'retail_store';
    }
    if (lower.contains('showroom')) {
      return 'showroom';
    }
    if (lower.contains('hub') || lower.contains('distribution')) {
      return 'distribution_hub';
    }
    if (lower.contains('pop')) {
      return 'pop_up';
    }
    if (lower.contains('office') || lower.contains('headquarters')) {
      return 'office';
    }
    if (lower.contains('warehouse') ||
        lower.contains('stockroom') ||
        lower.contains('storage')) {
      return 'warehouse';
    }
    const allowed = [
      'retail_store',
      'warehouse',
      'showroom',
      'distribution_hub',
      'pop_up',
      'office',
    ];
    if (allowed.contains(lower)) return lower;
    return 'retail_store';
  }

  Map<String, dynamic> _locationPayload({
    required String businessId,
    required String name,
    required String locationType,
    String? streetAddress,
    String? city,
    String? postalCode,
    String? countryCode,
    String? timezone,
  }) => {
    'business_id': businessId,
    'name': name.trim(),
    'location_type': normalizeLocationType(locationType),
    'status': 'active',
    if (streetAddress?.trim().isNotEmpty ?? false)
      'street_address': streetAddress!.trim(),
    if (city?.trim().isNotEmpty ?? false) 'city': city!.trim(),
    if (postalCode?.trim().isNotEmpty ?? false)
      'postal_code': postalCode!.trim(),
    if (countryCode?.trim().isNotEmpty ?? false)
      'country_code': countryCode!.trim().toUpperCase(),
    if (timezone?.trim().isNotEmpty ?? false) 'timezone': timezone!.trim(),
  };

  static const unconfirmedLocationWrite =
      'Could not confirm the location change. Check Locations before trying again.';

  /// Saves a Settings location and requires the authoritative row.
  Future<StockLocation> createConfirmedLocation({
    required String businessId,
    required String name,
    required String locationType,
    required bool Function() isCurrentRequest,
    String? streetAddress,
    String? city,
    String? postalCode,
    String? countryCode,
    String? timezone,
  }) async {
    final payload = _locationPayload(
      businessId: businessId,
      name: name,
      locationType: locationType,
      streetAddress: streetAddress,
      city: city,
      postalCode: postalCode,
      countryCode: countryCode,
      timezone: timezone,
    );
    final locationName = name.trim();
    if (locationName.isEmpty) throw StateError('Enter a location name.');

    return _confirmLocationWrite(businessId, payload, isCurrentRequest, (
      sb,
      isCurrent,
    ) async {
      final existing = await sb
          .from('locations')
          .select('name')
          .eq('business_id', businessId);
      if (!isCurrent()) throw UnconfirmedWrite(unconfirmedLocationWrite);
      if (existing.any(
        (row) =>
            (row['name'] as String).trim().toLowerCase() ==
            locationName.toLowerCase(),
      )) {
        throw StateError('A location with this name already exists.');
      }
      return sb.from('locations').insert(payload).select();
    });
  }

  /// Changes only a matching location that still has the displayed status.
  Future<StockLocation> changeConfirmedLocationStatus({
    required String businessId,
    required String locationId,
    required String previousStatus,
    required bool Function() isCurrentRequest,
  }) {
    final status = switch (previousStatus) {
      'active' => 'inactive',
      'inactive' => 'active',
      _ => throw StateError('This location status cannot be changed here.'),
    };
    return _confirmLocationWrite(
      businessId,
      {'id': locationId, 'business_id': businessId, 'status': status},
      isCurrentRequest,
      (sb, _) => sb
          .from('locations')
          .update({'status': status})
          .eq('business_id', businessId)
          .eq('id', locationId)
          .eq('status', previousStatus)
          .select(),
    );
  }

  Future<StockLocation> _confirmLocationWrite(
    String businessId,
    Map<String, dynamic> expected,
    bool Function() isCurrentRequest,
    Future<List<Map<String, dynamic>>> Function(
      SupabaseClient sb,
      bool Function() isCurrent,
    )
    write,
  ) async {
    final sb = _resolvedClient;
    final actor = sb?.auth.currentUser?.id;
    final authGeneration = AuthService.authGeneration;
    final business = CurrentBusinessService.instance;
    if (sb == null || actor == null) {
      throw StateError('Sign in to manage locations.');
    }
    bool isCurrent() =>
        business.currentBusinessId == businessId &&
        AuthService.authGeneration == authGeneration &&
        sb.auth.currentUser?.id == actor &&
        isCurrentRequest();
    if (!isCurrent()) throw UnconfirmedWrite(unconfirmedLocationWrite);

    final List<Map<String, dynamic>> rows;
    try {
      rows = await write(sb, isCurrent);
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        throw StateError('You do not have permission to change locations.');
      }
      if (e.code == '23505') {
        throw StateError('A location with this name already exists.');
      }
      throw UnconfirmedWrite(unconfirmedLocationWrite);
    } on StateError {
      rethrow;
    } catch (_) {
      throw UnconfirmedWrite(unconfirmedLocationWrite);
    }
    final row = rows.length == 1 ? rows.single : null;
    final id = row?['id'];
    if (row == null ||
        id is! String ||
        !RegExp(
          r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
          caseSensitive: false,
        ).hasMatch(id) ||
        !expected.entries.every((field) => row[field.key] == field.value)) {
      throw UnconfirmedWrite(unconfirmedLocationWrite);
    }
    final StockLocation location;
    try {
      location = StockLocation.fromJson(row);
    } catch (_) {
      throw UnconfirmedWrite(unconfirmedLocationWrite);
    }
    if (location.name.trim().isEmpty) {
      throw UnconfirmedWrite(unconfirmedLocationWrite);
    }
    if (!isCurrent()) throw UnconfirmedWrite(unconfirmedLocationWrite);
    final list = _localFallbackLocationsByBusiness[businessId];
    // A single confirmed row cannot replace an unread directory.
    if (list != null) {
      list.removeWhere((item) => item.id == location.id);
      list.add(location);
      list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      _saveToDiskCache(businessId, list);
    }
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return location;
  }

  /// Creates a new location for the business in Supabase.
  Future<StockLocation> createLocation({
    required String name,
    String locationType = 'warehouse',
    String? businessId,
    String? streetAddress,
    String? city,
    String? postalCode,
    String? countryCode,
    String? timezone,
    String? googlePlaceId,
    double? latitude,
    double? longitude,
    String? formattedAddress,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Enter a location name.');
    }

    final normalizedType = normalizeLocationType(locationType);
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';

    // Verify duplicate within same business (case-insensitive and trimmed)
    final currentLocations = await getLocations(
      businessId: resolvedBusinessId,
      onlyActive: false,
    );
    if (currentLocations.any(
      (l) => l.name.trim().toLowerCase() == trimmedName.toLowerCase(),
    )) {
      throw StateError('A location with this name already exists.');
    }

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final payload = _locationPayload(
          businessId: resolvedBusinessId,
          name: trimmedName,
          locationType: locationType,
          streetAddress: streetAddress,
          city: city,
          postalCode: postalCode,
          countryCode: countryCode,
          timezone: timezone,
        );
        if (googlePlaceId != null && googlePlaceId.trim().isNotEmpty) {
          payload['google_place_id'] = googlePlaceId.trim();
        }
        if (latitude != null) {
          payload['latitude'] = latitude;
        }
        if (longitude != null) {
          payload['longitude'] = longitude;
        }
        if (formattedAddress != null && formattedAddress.trim().isNotEmpty) {
          payload['formatted_address'] = formattedAddress.trim();
        }

        Map<String, dynamic>? inserted;
        try {
          inserted = await sb
              .from('locations')
              .insert(payload)
              .select()
              .single();
        } on PostgrestException catch (pe) {
          // If remote schema does not yet have Google columns (migration prepared but not deployed),
          // fallback to inserting standard columns
          if (pe.code == '42703' ||
              pe.message.toLowerCase().contains('column')) {
            final fallbackPayload = Map<String, dynamic>.from(payload)
              ..remove('google_place_id')
              ..remove('latitude')
              ..remove('longitude')
              ..remove('formatted_address');
            inserted = await sb
                .from('locations')
                .insert(fallbackPayload)
                .select()
                .single();
          } else {
            rethrow;
          }
        }

        var location = StockLocation.fromJson(inserted);
        // Ensure local instance retains coordinates and place identity
        location = location.copyWith(
          googlePlaceId: googlePlaceId?.trim(),
          latitude: latitude,
          longitude: longitude,
          formattedAddress: formattedAddress?.trim(),
        );

        final list = _localFallbackLocationsByBusiness.putIfAbsent(
          resolvedBusinessId,
          () => [],
        );
        list.removeWhere((l) => l.id == location.id);
        list.add(location);
        list.sort(
          (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
        );
        _saveToDiskCache(resolvedBusinessId, list);
        InventoryChangeNotifier.instance.notifyInventoryChanged();
        return location;
      } on PostgrestException catch (pe) {
        AppLogger.debug('LocationRepository', 'PostgrestException insert location: ${pe.code} - ${pe.message}');
        if (pe.code == '23505' ||
            pe.message.toLowerCase().contains('unique') ||
            pe.message.toLowerCase().contains('duplicate')) {
          throw StateError('A location with this name already exists.');
        }
        throw Exception("We couldn't save this location. Please try again.");
      } catch (e) {
        AppLogger.warn('LocationRepository', 'Supabase insert location error: $e');
        if (e is StateError || e is ArgumentError) rethrow;
        throw Exception("We couldn't save this location. Please try again.");
      }
    }

    // Fallback when Supabase client is not configured (e.g. unit tests without remote connection)
    final newLocation = StockLocation(
      id: 'loc_${DateTime.now().millisecondsSinceEpoch}',
      businessId: resolvedBusinessId,
      name: trimmedName,
      locationType: normalizedType,
      status: 'active',
      streetAddress: streetAddress?.trim(),
      city: city?.trim(),
      postalCode: postalCode?.trim(),
      countryCode: countryCode?.trim().toUpperCase(),
      timezone: timezone?.trim(),
      googlePlaceId: googlePlaceId?.trim(),
      latitude: latitude,
      longitude: longitude,
      formattedAddress: formattedAddress?.trim(),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    final list = _localFallbackLocationsByBusiness.putIfAbsent(
      resolvedBusinessId,
      () => [],
    );
    list.add(newLocation);
    list.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _saveToDiskCache(resolvedBusinessId, list);
    InventoryChangeNotifier.instance.notifyInventoryChanged();
    return newLocation;
  }

  /// Updates status of a location and notifies listeners across the app.
  Future<void> updateLocationStatus({
    required String locationId,
    required String status,
    String? businessId,
  }) async {
    final resolvedBusinessId =
        businessId ?? await resolveCurrentBusinessId() ?? 'default_business';
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        await sb
            .from('locations')
            .update({
              'status': status,
              'updated_at': DateTime.now().toIso8601String(),
            })
            .eq('id', locationId)
            .eq('business_id', resolvedBusinessId);
      } catch (e) {
        AppLogger.warn('LocationRepository', 'Supabase update location error: $e');
        rethrow;
      }
    }

    final list = _localFallbackLocationsByBusiness[resolvedBusinessId];
    if (list != null) {
      final idx = list.indexWhere((l) => l.id == locationId);
      if (idx >= 0) {
        list[idx] = list[idx].copyWith(status: status);
        _saveToDiskCache(resolvedBusinessId, list);
      }
    }
    InventoryChangeNotifier.instance.notifyInventoryChanged();
  }

  @visibleForTesting
  static void setMockLocations(
    String businessId,
    List<StockLocation> locations,
  ) {
    _localFallbackLocationsByBusiness[businessId] = List.from(locations);
    _saveToDiskCache(businessId, locations);
    InventoryChangeNotifier.instance.notifyInventoryChanged();
  }

  /// Synchronous reset method for logout.
  static void reset() => clearCache();

  /// Purges in-memory location fallback store and disk cache across sign-out.
  static void clearCache() => clearLocalState();

  @visibleForTesting
  static void clearLocalState() {
    _localFallbackLocationsByBusiness.clear();
    _lastSavedPayloadByBusiness.clear();
    try {
      final file = _resolveCacheFile();
      if (file != null && file.existsSync()) {
        file.deleteSync();
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed('LocationRepository', 'Handled exception in clearLocalState', error, stackTrace);
    }
  }
}
