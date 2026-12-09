part of '../sales_repository.dart';

extension SalesRepositorySales on SalesRepository {
  /// Fetches recent sales for the specified business with explicit pagination bounds.
  Future<List<Sale>> getSales({
    String? businessId,
    int limit = 200,
    int offset = 0,
  }) async {
    final resolvedBusinessId = businessId ?? await resolveCurrentBusinessId();
    if (resolvedBusinessId == null) return SalesRepository._localSales;

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final safeLimit = limit.clamp(1, 500);
        final safeOffset = offset < 0 ? 0 : offset;
        final rows = await sb
            .from('sales')
            .select('*, sale_items(*), sale_payments(*)')
            .eq('business_id', resolvedBusinessId)
            .order('created_at', ascending: false)
            .range(safeOffset, safeOffset + safeLimit - 1);

        return (rows as List)
            .map((r) => Sale.fromJson(r as Map<String, dynamic>))
            .toList();
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error fetching sales: $e');
      }
    }
    return SalesRepository._localSales
        .where((s) => s.businessId == resolvedBusinessId)
        .toList();
  }

  /// Fetches a single completed sale with all items, payments, customer and location snapshots.
  /// Scoped to [businessId] for strict cross-business security. Returns null if not found or unauthorized.
  Future<Sale?> getSaleWithDetails({
    String? businessId,
    required String saleId,
  }) async {
    if (saleId.isEmpty) return null;

    final resolvedBusinessId = (businessId != null && businessId.isNotEmpty)
        ? businessId
        : (CurrentBusinessService.instance.currentBusinessId ?? '');

    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb
            .from('sales')
            .select(
              '*, sale_items(*), sale_payments(*), customers(*), locations(*)',
            )
            .eq('id', saleId);

        if (resolvedBusinessId.isNotEmpty) {
          query = query.eq('business_id', resolvedBusinessId);
        }

        final row = await query.maybeSingle();

        if (row != null) {
          final data = Map<String, dynamic>.from(row as Map);
          if (data['created_by'] != null) {
            try {
              final profileRow = await sb
                  .from('profiles')
                  .select('full_name, email')
                  .eq('id', data['created_by'])
                  .maybeSingle();
              if (profileRow != null) {
                final map = Map<String, dynamic>.from(profileRow as Map);
                data['cashier_name'] = map['full_name'] ?? map['email'];
              }
            } catch (error, stackTrace) {
              AppLogger.swallowed('SalesRepository', 'Handled exception in getSaleWithDetails', error, stackTrace);
            }
          }
          return Sale.fromJson(data);
        }
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error fetching sale with details: $e');
      }
    }

    try {
      return SalesRepository._localSales.firstWhere(
        (s) =>
            s.id == saleId &&
            (resolvedBusinessId.isEmpty || s.businessId == resolvedBusinessId),
      );
    } catch (_) {
      return null;
    }
  }

  /// Updates the customer/audit note for a sale record in the database.
  Future<bool> updateSaleNote({
    required String businessId,
    required String saleId,
    required String note,
  }) async {
    if (saleId.isEmpty) return false;
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        var query = sb.from('sales').update({'note': note}).eq('id', saleId);
        if (businessId.isNotEmpty) {
          query = query.eq('business_id', businessId);
        }
        await query;
        return true;
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error updating sale note: $e');
        return false;
      }
    }
    return true;
  }

  /// Loads full authoritative invoice data for a completed persisted sale.
  /// Enforces cross-business isolation: returns null if the sale belongs to another business.
  /// Tax values are taken strictly from snapshots (never recalculated).
  Future<InvoiceData?> loadInvoiceData({
    required String businessId,
    required String saleId,
    Sale? preloadedSale,
  }) async {
    if (businessId.isEmpty) return null;

    Sale? sale = preloadedSale;
    if (sale != null) {
      if (sale.businessId != businessId) {
        // Strict cross-business check
        AppLogger.warn('SalesRepository', 'Denied cross-business invoice access for sale $saleId');
        return null;
      }
    } else {
      sale = await getSaleWithDetails(businessId: businessId, saleId: saleId);
    }

    if (sale == null) return null;

    // 1. Business profile & commerce profile (for GSTIN)
    final bizRepo = BusinessProfileRepository(client: _resolvedClient);
    final profile = await bizRepo.loadProfile(businessId: businessId);

    bool isGstRegistered = false;
    String? gstin;
    final sb = _resolvedClient;
    if (sb != null && sb.auth.currentUser != null) {
      try {
        final commerceRow = await sb
            .from('business_commerce_profiles')
            .select('gst_registered, gstin')
            .eq('business_id', businessId)
            .maybeSingle();
        if (commerceRow != null) {
          isGstRegistered = commerceRow['gst_registered'] == true;
          gstin = commerceRow['gstin'] as String?;
        }
      } catch (e) {
        AppLogger.warn('SalesRepository', 'Error loading commerce profile: $e');
      }
    } else {
      final localCommerce = SalesRepository._localCommerceProfiles[businessId];
      if (localCommerce != null) {
        isGstRegistered = localCommerce['gst_registered'] == true;
        gstin = localCommerce['gstin'] as String?;
      }
    }

    final bizInfo = InvoiceBusinessInfo(
      id: businessId,
      displayName: (profile['display_name'] as String?)?.isNotEmpty == true
          ? profile['display_name'] as String
          : (CurrentBusinessService.instance.currentBusiness?.legalName ??
                'ThreadStock'),
      legalName: (profile['legal_entity_name'] as String?) ?? '',
      logoUrl: profile['logo_url'] as String?,
      streetAddress: profile['street_address'] as String?,
      city: profile['city'] as String?,
      postalCode: profile['postal_code'] as String?,
      phone: profile['phone'] as String?,
      email: profile['email'] as String?,
      website: profile['website'] as String?,
      isGstRegistered: isGstRegistered,
      gstin: (isGstRegistered && gstin != null && gstin.trim().isNotEmpty)
          ? gstin.trim()
          : null,
    );

    // 2. Location
    String locName = sale.locationName ?? '';
    String? locStreet;
    String? locCity;
    String? locPostal;

    if (locName.isEmpty && sale.locationId.isNotEmpty) {
      if (sb != null && sb.auth.currentUser != null) {
        try {
          final locRow = await sb
              .from('locations')
              .select('name, street_address, city, postal_code')
              .eq('id', sale.locationId)
              .maybeSingle();
          if (locRow != null) {
            locName = locRow['name'] as String? ?? '';
            locStreet = locRow['street_address'] as String?;
            locCity = locRow['city'] as String?;
            locPostal = locRow['postal_code'] as String?;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('SalesRepository', 'Handled exception in operation', error, stackTrace);
        }
      } else {
        try {
          final locRepo = LocationRepository(client: _resolvedClient);
          final locs = await locRepo.getLocations(
            businessId: businessId,
            onlyActive: false,
          );
          final match = locs.where((l) => l.id == sale!.locationId).firstOrNull;
          if (match != null) {
            locName = match.name;
            locStreet = match.streetAddress;
            locCity = match.city;
            locPostal = match.postalCode;
          }
        } catch (error, stackTrace) {
          AppLogger.swallowed('SalesRepository', 'Handled exception in operation', error, stackTrace);
        }
      }
    }
    if (locName.isEmpty) {
      locName = 'Store Location';
    }

    final locInfo = InvoiceLocationInfo(
      id: sale.locationId,
      name: locName,
      streetAddress: locStreet,
      city: locCity,
      postalCode: locPostal,
    );

    // 3. Customer
    InvoiceCustomerInfo custInfo;
    if (sale.customerId == null || sale.customerId!.isEmpty) {
      custInfo = InvoiceCustomerInfo.walkIn();
    } else {
      String custName = sale.customerName ?? '';
      String? custPhone = sale.customerPhone;
      String? custEmail;

      if (custName.isEmpty || custPhone == null || custPhone.isEmpty) {
        final cust = await getCustomers(businessId: businessId);
        final found = cust.cast<Customer?>().firstWhere(
          (c) => c?.id == sale!.customerId,
          orElse: () => null,
        );
        if (found != null) {
          if (custName.isEmpty) custName = found.name;
          custPhone ??= found.phone;
          custEmail ??= found.email;
        }
      }

      custInfo = InvoiceCustomerInfo(
        id: sale.customerId,
        name: custName.isNotEmpty ? custName : 'Customer',
        phone: custPhone,
        email: custEmail,
        isWalkIn: false,
      );
    }

    return InvoiceData(
      sale: sale,
      items: sale.items,
      payments: sale.payments,
      business: bizInfo,
      location: locInfo,
      customer: custInfo,
      cashierName: sale.createdBy ?? 'Cashier',
    );
  }
}
