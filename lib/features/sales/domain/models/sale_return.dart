import 'sale.dart';
import 'sale_item.dart';

enum ReturnAccountingStatus {
  /// All financial components reconcile: subtotalMinor + taxMinor == totalMinor (or lines sum correctly).
  verified,
  /// Subtotal or tax had to be inferred canonically because one was missing.
  partiallyVerified,
  /// Inconsistent header: subtotalMinor + taxMinor != totalMinor. Unverified discrepancy.
  discrepancy,
  /// Both subtotal and tax missing without lines: indeterminate.
  indeterminate,
}

enum RefundResolutionSource {
  /// Calculated strictly from itemized child lines.
  childLines,
  /// Derived from authoritative header subtotal (no child lines).
  headerSubtotal,
  /// Inferred from header total minus tax (no child lines).
  headerTotalMinusTax,
  /// Both subtotal and tax are missing with no child lines.
  indeterminate,
}

class ReturnableSaleItem {
  const ReturnableSaleItem({
    required this.item,
    required this.returnedQuantity,
    required this.returnableQuantity,
  });

  final SaleItem item;
  final int returnedQuantity;
  final int returnableQuantity;

  factory ReturnableSaleItem.fromJson(Map<String, dynamic> json) =>
      ReturnableSaleItem(
        item: SaleItem.fromJson(json),
        returnedQuantity: (json['returned_quantity'] as num).toInt(),
        returnableQuantity: (json['returnable_quantity'] as num).toInt(),
      );
}

class SaleReturnQuote {
  const SaleReturnQuote({
    required this.saleId,
    required this.saleNumber,
    required this.currencyCode,
    required this.token,
    required this.items,
    required this.subtotalMinor,
    required this.taxMinor,
    required this.totalMinor,
    required this.paymentMethods,
  });

  final String saleId;
  final String saleNumber;
  final String currencyCode;
  final String token;
  final List<ReturnableSaleItem> items;
  final int subtotalMinor;
  final int taxMinor;
  final int totalMinor;
  final List<String> paymentMethods;

  factory SaleReturnQuote.fromJson(Map<String, dynamic> json) =>
      SaleReturnQuote(
        saleId: json['sale_id'] as String,
        saleNumber: json['sale_number'] as String,
        currencyCode: json['currency_code'] as String,
        token: json['quote_token'] as String,
        items: (json['sale_items'] as List)
            .map(
              (row) => ReturnableSaleItem.fromJson(
                Map<String, dynamic>.from(row as Map),
              ),
            )
            .toList(),
        subtotalMinor: (json['refund_subtotal_minor'] as num).toInt(),
        taxMinor: (json['refund_tax_minor'] as num).toInt(),
        totalMinor: (json['refund_total_minor'] as num).toInt(),
        paymentMethods: (json['payment_methods'] as List).cast<String>(),
      );
}

class SaleReturnLine {
  const SaleReturnLine({
    required this.saleItemId,
    required this.quantity,
    required this.restockCondition,
    required this.totalMinor,
    required this.taxMinor,
    required this.originalItem,
  });

  final String saleItemId;
  final int quantity;
  final String restockCondition;
  final int totalMinor;
  final int taxMinor;
  final SaleItem originalItem;

  String? get variantId => originalItem.variantId;

  factory SaleReturnLine.fromJson(Map<String, dynamic> json) {
    final saleItemRaw = json['sale_items'];
    SaleItem item;
    if (saleItemRaw is Map) {
      item = SaleItem.fromJson(Map<String, dynamic>.from(saleItemRaw));
    } else if (saleItemRaw is List &&
        saleItemRaw.isNotEmpty &&
        saleItemRaw.first is Map) {
      item = SaleItem.fromJson(
        Map<String, dynamic>.from(saleItemRaw.first as Map),
      );
    } else {
      final total = (json['total_amount_minor'] as num?)?.toInt() ?? 0;
      final tax = (json['tax_amount_minor'] as num?)?.toInt() ?? 0;
      final qty = (json['quantity'] as num?)?.toInt() ?? 1;
      final unitPrice =
          (json['unit_price_minor'] as num?)?.toInt() ??
          (qty > 0 ? (total ~/ qty) : total);
      item = SaleItem(
        id: json['sale_item_id']?.toString() ?? '',
        saleId: json['sale_id']?.toString() ?? '',
        productId:
            json['product_id']?.toString() ?? json['productId']?.toString(),
        variantId:
            json['variant_id']?.toString() ?? json['variantId']?.toString(),
        productNameSnapshot:
            json['product_name_snapshot']?.toString() ??
            json['product_name']?.toString() ??
            json['productName']?.toString() ??
            'Item',
        variantTitleSnapshot:
            json['variant_title_snapshot']?.toString() ??
            json['variant_title']?.toString() ??
            json['variantTitle']?.toString(),
        skuSnapshot:
            json['sku_snapshot']?.toString() ?? json['sku']?.toString() ?? '',
        quantity: qty,
        unitPriceMinor: unitPrice,
        taxMinor: tax,
        lineTotalMinor: total,
        taxableAmountMinor: total - tax,
      );
    }

    return SaleReturnLine(
      saleItemId: json['sale_item_id']?.toString() ?? '',
      quantity: (json['quantity'] as num?)?.toInt() ?? 0,
      restockCondition: json['restock_condition']?.toString() ?? 'available',
      totalMinor: (json['total_amount_minor'] as num?)?.toInt() ?? 0,
      taxMinor: (json['tax_amount_minor'] as num?)?.toInt() ?? 0,
      originalItem: item,
    );
  }

  Map<String, dynamic> toJson() => {
    'sale_item_id': saleItemId,
    'quantity': quantity,
    'restock_condition': restockCondition,
    'total_amount_minor': totalMinor,
    'tax_amount_minor': taxMinor,
    'original_item': originalItem.toJson(),
  };
}

class SaleReturn {
  const SaleReturn({
    required this.id,
    required this.saleId,
    required this.number,
    required this.saleNumber,
    required this.customer,
    required this.location,
    this.locationId,
    required this.createdAt,
    required this.status,
    required this.reason,
    required this.currencyCode,
    required this.totalMinor,
    required this.lines,
    this.subtotalMinor,
    this.taxMinor,
  });

  final String id;
  final String saleId;
  final String number;
  final String saleNumber;
  final String customer;
  final String location;
  final String? locationId;
  final DateTime createdAt;
  final String status;
  final String reason;
  final String currencyCode;
  final int totalMinor;
  final List<SaleReturnLine> lines;
  final int? subtotalMinor;
  final int? taxMinor;

  /// Resolves the reliable location ID for this return record.
  ///
  /// Contract:
  /// - Returns [locationId] if specified.
  /// - If [locationId] is not specified, returns [location] ONLY if [location]
  ///   is itself a canonical UUID/ID (not a human display name like "Main Store").
  /// - Returns null if identity cannot be reliably established.
  String? get reliableLocationId {
    if (locationId != null && locationId!.trim().isNotEmpty) {
      return locationId!.trim();
    }
    final trimmed = location.trim();
    if (_uuidRegex.hasMatch(trimmed)) {
      return trimmed;
    }
    return null;
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  int get quantity => lines.fold(0, (sum, line) => sum + line.quantity);

  /// Resolves the merchandise refund subtotal in minor units (paise).
  ///
  /// Mathematical precedence:
  /// 1. Authoritative child lines: sum of `(line.totalMinor - line.taxMinor)`.
  /// 2. Header subtotal: [subtotalMinor] if non-null.
  /// 3. Canonical mathematical deduction: `totalMinor - taxMinor` if [taxMinor] is non-null.
  /// 4. Throws [StateError] if neither subtotal nor tax can be determined.
  ///    Tax-inclusive [totalMinor] is NEVER silently substituted for merchandise return subtotal,
  ///    nor is 0 invented.
  int resolveMerchandiseRefundMinor() {
    final resolved = tryResolveMerchandiseRefundMinor();
    if (resolved == null) {
      throw StateError(
        'Cannot resolve merchandise refund subtotal for return $id ($number): '
        'Child lines are empty, and both subtotalMinor and taxMinor are missing. '
        'Refusing to substitute tax-inclusive totalMinor or invent zero.',
      );
    }
    return resolved;
  }

  /// Safe resolution of merchandise refund subtotal, returning null if indeterminate.
  int? tryResolveMerchandiseRefundMinor() {
    if (lines.isNotEmpty) {
      return lines.fold<int>(0, (sum, l) => sum + (l.totalMinor - l.taxMinor));
    }
    if (subtotalMinor != null) {
      return subtotalMinor;
    }
    if (taxMinor != null) {
      return totalMinor - taxMinor!;
    }
    return null;
  }

  /// Resolves the refunded tax in minor units (paise).
  int resolveRefundedTaxMinor() {
    if (lines.isNotEmpty) {
      return lines.fold<int>(0, (sum, l) => sum + l.taxMinor);
    }
    if (taxMinor != null) {
      return taxMinor!;
    }
    if (subtotalMinor != null) {
      return totalMinor - subtotalMinor!;
    }
    return 0;
  }

  /// Whether the financial components of this return reconcile:
  /// (subtotalMinor + taxMinor == totalMinor) when both are present.
  bool get isReconciled => !hasAccountingAnomaly;

  /// Detects whether this return has an inconsistent financial header
  /// (e.g. subtotalMinor + taxMinor != totalMinor).
  bool get hasAccountingAnomaly {
    if (subtotalMinor != null && taxMinor != null) {
      return (subtotalMinor! + taxMinor!) != totalMinor;
    }
    return false;
  }

  /// Categorized financial accounting integrity state of the return record.
  ReturnAccountingStatus get accountingStatus {
    if (hasAccountingAnomaly) {
      return ReturnAccountingStatus.discrepancy;
    }
    if (lines.isNotEmpty || (subtotalMinor != null && taxMinor != null)) {
      return ReturnAccountingStatus.verified;
    }
    if (subtotalMinor != null || taxMinor != null) {
      return ReturnAccountingStatus.partiallyVerified;
    }
    return ReturnAccountingStatus.indeterminate;
  }

  /// Identifies the authoritative source used to derive this return's merchandise refund.
  RefundResolutionSource get resolutionSource {
    if (lines.isNotEmpty) return RefundResolutionSource.childLines;
    if (subtotalMinor != null) return RefundResolutionSource.headerSubtotal;
    if (taxMinor != null) return RefundResolutionSource.headerTotalMinusTax;
    return RefundResolutionSource.indeterminate;
  }

  /// Truthful, explicit accounting warning description describing the exact source path.
  String get accountingWarningDescription {
    if (!hasAccountingAnomaly) return '';
    switch (resolutionSource) {
      case RefundResolutionSource.childLines:
        return 'Return $number has inconsistent refund header ($totalMinor != $subtotalMinor + $taxMinor). Values calculated from ${lines.length} child return lines.';
      case RefundResolutionSource.headerSubtotal:
        return 'Return $number has inconsistent refund header ($totalMinor != $subtotalMinor + $taxMinor) with no child lines. Merchandise refund derived from header subtotal ($subtotalMinor).';
      case RefundResolutionSource.headerTotalMinusTax:
        return 'Return $number has inconsistent refund header with no child lines. Merchandise refund derived from header total minus tax ($totalMinor - $taxMinor).';
      case RefundResolutionSource.indeterminate:
        return 'Return $number has inconsistent financial fields and no child lines. Refund cannot be safely determined.';
    }
  }

  factory SaleReturn.fromJson(Map<String, dynamic> json) {
    final saleRaw = json['sales'];
    final sale = saleRaw is Map
        ? Map<String, dynamic>.from(saleRaw)
        : (saleRaw is List && saleRaw.isNotEmpty && saleRaw.first is Map
              ? Map<String, dynamic>.from(saleRaw.first as Map)
              : null);
    final customerRaw = sale?['customers'];
    final customer = customerRaw is Map
        ? customerRaw
        : (customerRaw is List &&
                  customerRaw.isNotEmpty &&
                  customerRaw.first is Map
              ? customerRaw.first as Map
              : null);
    final locationRaw = json['locations'];
    final location = locationRaw is Map
        ? locationRaw
        : (locationRaw is List &&
                  locationRaw.isNotEmpty &&
                  locationRaw.first is Map
              ? locationRaw.first as Map
              : null);

    final rawLines =
        (json['sale_return_items'] ?? json['items']) as List<dynamic>? ??
        const [];
    final lines = rawLines
        .whereType<Map>()
        .map((row) => SaleReturnLine.fromJson(Map<String, dynamic>.from(row)))
        .toList();

    DateTime parsedDate;
    try {
      final dateRaw = json['created_at'] ?? json['event_at'];
      parsedDate = DateTime.parse(dateRaw as String).toLocal();
    } catch (_) {
      parsedDate = DateTime.now();
    }

    final refundTotal =
        (json['refund_total_minor'] as num?)?.toInt() ??
        (json['total_minor'] as num?)?.toInt() ??
        (json['returned_total_minor'] as num?)?.toInt() ??
        (json['transaction_amount_minor'] != null
            ? (json['transaction_amount_minor'] as num).abs().toInt()
            : 0);

    return SaleReturn(
      id: json['id']?.toString() ?? json['return_id']?.toString() ?? '',
      saleId: json['sale_id']?.toString() ?? '',
      number:
          json['return_number']?.toString() ?? json['number']?.toString() ?? '',
      saleNumber:
          sale?['sale_number']?.toString() ??
          json['sale_number']?.toString() ??
          '',
      customer:
          customer?['name']?.toString() ??
          json['customer_name']?.toString() ??
          'Walk-in',
      location:
          location?['name']?.toString() ??
          json['location_name']?.toString() ??
          'Original sale location',
      locationId: json['location_id']?.toString() ??
          location?['id']?.toString() ??
          (json['locationId']?.toString()),
      createdAt: parsedDate,
      status:
          json['status']?.toString() ??
          json['display_status']?.toString() ??
          'completed',
      reason: json['reason']?.toString() ?? 'Customer Return',
      currencyCode:
          sale?['currency_code']?.toString() ??
          json['currency_code']?.toString() ??
          'INR',
      totalMinor: refundTotal,
      subtotalMinor: (json['refund_subtotal_minor'] as num?)?.toInt() ??
          (json['subtotal_minor'] as num?)?.toInt(),
      taxMinor: (json['refund_tax_minor'] as num?)?.toInt() ??
          (json['tax_minor'] as num?)?.toInt(),
      lines: lines,
    );
  }
}

String deriveSaleLifecycleStatus({
  required String rawSaleStatus,
  required int totalPurchasedQty,
  required int totalReturnedQty,
  required int returnedAmountMinor,
}) {
  if (rawSaleStatus == 'refunded' ||
      (totalReturnedQty >= totalPurchasedQty && totalPurchasedQty > 0)) {
    return 'Returned';
  } else if (rawSaleStatus == 'partially_refunded' ||
      totalReturnedQty > 0 ||
      returnedAmountMinor > 0) {
    return 'Partially Returned';
  }
  return rawSaleStatus == 'completed'
      ? 'Completed'
      : rawSaleStatus
            .replaceAll('_', ' ')
            .split(' ')
            .map(
              (w) =>
                  w.isNotEmpty ? '${w[0].toUpperCase()}${w.substring(1)}' : w,
            )
            .join(' ');
}

String deriveSaleLifecycleStatusForSale(
  Sale sale,
  Iterable<SaleReturn> returns,
) {
  final matchingReturns = returns
      .where(
        (r) =>
            (r.saleId == sale.id || r.saleNumber == sale.saleNumber) &&
            r.status == 'completed',
      )
      .toList();
  final totalReturnedQty = matchingReturns.fold<int>(
    0,
    (sum, r) =>
        sum + r.lines.fold<int>(0, (lSum, line) => lSum + line.quantity),
  );
  final returnedAmountMinor = matchingReturns.fold<int>(
    0,
    (sum, r) => sum + r.totalMinor,
  );
  final totalPurchasedQty = sale.items.fold<int>(
    0,
    (sum, it) => sum + it.quantity,
  );
  return deriveSaleLifecycleStatus(
    rawSaleStatus: sale.status,
    totalPurchasedQty: totalPurchasedQty,
    totalReturnedQty: totalReturnedQty,
    returnedAmountMinor: returnedAmountMinor,
  );
}

String saleReturnStatus(
  Iterable<SaleReturn> returns,
  String saleId,
  Map<String, int> purchased,
) {
  final quantities = <String, int>{};
  for (final record in returns.where(
    (r) =>
        (r.saleId == saleId || r.saleNumber == saleId) &&
        r.status == 'completed',
  )) {
    for (final line in record.lines) {
      quantities.update(
        line.saleItemId,
        (value) => value + line.quantity,
        ifAbsent: () => line.quantity,
      );
      if (line.variantId != null && line.variantId!.isNotEmpty) {
        quantities.update(
          line.variantId!,
          (value) => value + line.quantity,
          ifAbsent: () => line.quantity,
        );
      }
    }
  }
  if (quantities.isEmpty) return 'No returns';
  return purchased.isNotEmpty &&
          purchased.entries.every(
            (entry) => (quantities[entry.key] ?? 0) >= entry.value,
          )
      ? 'Fully returned'
      : 'Partially returned';
}
