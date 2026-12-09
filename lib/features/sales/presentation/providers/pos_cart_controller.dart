import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/money/money_minor.dart';
import '../../../../core/storage/signed_media_url_service.dart';

/// Immutable POS cart line item with exact integer minor-unit pricing.
@immutable
class PosCartLine {
  const PosCartLine({
    required this.lineKey,
    required this.productId,
    required this.variantId,
    required this.title,
    required this.sku,
    required this.unitPriceMinor,
    required this.quantity,
    this.lineDiscountMinor = 0,
    this.taxBasisPoints = 0,
  });

  final String lineKey;
  final String productId;
  final String variantId;
  final String title;
  final String sku;
  final int unitPriceMinor;
  final int quantity;
  final int lineDiscountMinor;
  final int taxBasisPoints;

  int get grossMinor => MoneyMinor.multiply(unitPriceMinor, quantity);

  int get netBeforeTaxMinor {
    final clampedDiscount = lineDiscountMinor.clamp(0, grossMinor);
    return grossMinor - clampedDiscount;
  }

  int get taxMinor =>
      MoneyMinor.applyBasisPoints(netBeforeTaxMinor, taxBasisPoints);

  int get lineTotalMinor => netBeforeTaxMinor + taxMinor;

  PosCartLine copyWith({
    int? quantity,
    int? unitPriceMinor,
    int? lineDiscountMinor,
    int? taxBasisPoints,
  }) {
    return PosCartLine(
      lineKey: lineKey,
      productId: productId,
      variantId: variantId,
      title: title,
      sku: sku,
      unitPriceMinor: unitPriceMinor ?? this.unitPriceMinor,
      quantity: quantity ?? this.quantity,
      lineDiscountMinor: lineDiscountMinor ?? this.lineDiscountMinor,
      taxBasisPoints: taxBasisPoints ?? this.taxBasisPoints,
    );
  }
}

/// Immutable split-payment tender entry in exact integer minor units.
@immutable
class PosTenderEntry {
  const PosTenderEntry({
    required this.method,
    required this.amountMinor,
    this.reference,
  });

  final String method;
  final int amountMinor;
  final String? reference;
}

/// Immutable POS cart & checkout state computed purely in integer minor units.
@immutable
class PosCartState {
  const PosCartState({
    required this.idempotencyKey,
    this.lines = const <PosCartLine>[],
    this.orderDiscountMinor = 0,
    this.customerId,
    this.tenders = const <PosTenderEntry>[],
  });

  final String idempotencyKey;
  final List<PosCartLine> lines;
  final int orderDiscountMinor;
  final String? customerId;
  final List<PosTenderEntry> tenders;

  int get totalUnits => lines.fold<int>(0, (sum, line) => sum + line.quantity);

  int get subtotalMinor =>
      lines.fold<int>(0, (sum, line) => sum + line.netBeforeTaxMinor);

  int get effectiveOrderDiscountMinor =>
      orderDiscountMinor.clamp(0, subtotalMinor);

  int get taxTotalMinor =>
      lines.fold<int>(0, (sum, line) => sum + line.taxMinor);

  int get grandTotalMinor =>
      (subtotalMinor - effectiveOrderDiscountMinor) + taxTotalMinor;

  int get tenderedTotalMinor =>
      tenders.fold<int>(0, (sum, tender) => sum + tender.amountMinor);

  int get balanceDueMinor {
    final diff = grandTotalMinor - tenderedTotalMinor;
    return diff > 0 ? diff : 0;
  }

  int get changeDueMinor {
    final diff = tenderedTotalMinor - grandTotalMinor;
    return diff > 0 ? diff : 0;
  }

  bool get canCompleteCheckout => lines.isNotEmpty && balanceDueMinor == 0;

  PosCartState copyWith({
    String? idempotencyKey,
    List<PosCartLine>? lines,
    int? orderDiscountMinor,
    String? customerId,
    bool clearCustomer = false,
    List<PosTenderEntry>? tenders,
  }) {
    return PosCartState(
      idempotencyKey: idempotencyKey ?? this.idempotencyKey,
      lines: lines ?? this.lines,
      orderDiscountMinor: orderDiscountMinor ?? this.orderDiscountMinor,
      customerId: clearCustomer ? null : (customerId ?? this.customerId),
      tenders: tenders ?? this.tenders,
    );
  }
}

/// Riverpod controller for POS cart calculations and idempotent checkout state.
class PosCartController extends Notifier<PosCartState> {
  @override
  PosCartState build() => PosCartState(
    idempotencyKey: SignedMediaUrlService.generateUuidV4(),
  );

  void addLine(PosCartLine line) {
    if (line.quantity <= 0) return;
    final updated = List<PosCartLine>.from(state.lines);
    final idx = updated.indexWhere((e) => e.lineKey == line.lineKey);
    if (idx >= 0) {
      final existing = updated[idx];
      updated[idx] = existing.copyWith(
        quantity: existing.quantity + line.quantity,
      );
    } else {
      updated.add(line);
    }
    state = state.copyWith(lines: updated);
  }

  void updateQuantity(String lineKey, int newQuantity) {
    if (newQuantity <= 0) {
      removeLine(lineKey);
      return;
    }
    final updated = state.lines
        .map(
          (line) =>
              line.lineKey == lineKey ? line.copyWith(quantity: newQuantity) : line,
        )
        .toList();
    state = state.copyWith(lines: updated);
  }

  void removeLine(String lineKey) {
    state = state.copyWith(
      lines: state.lines.where((l) => l.lineKey != lineKey).toList(),
    );
  }

  void setOrderDiscountMinor(int discountMinor) {
    state = state.copyWith(
      orderDiscountMinor: discountMinor < 0 ? 0 : discountMinor,
    );
  }

  void setCustomer(String? customerId) {
    state = state.copyWith(
      customerId: customerId,
      clearCustomer: customerId == null,
    );
  }

  void setTenders(List<PosTenderEntry> tenders) {
    state = state.copyWith(tenders: List<PosTenderEntry>.unmodifiable(tenders));
  }

  /// Resets cart after completed checkout and rotates the idempotency key so
  /// subsequent checkouts never collide with the settled invoice.
  void clearForNextSale() {
    state = PosCartState(
      idempotencyKey: SignedMediaUrlService.generateUuidV4(),
    );
  }
}

final posCartControllerProvider =
    NotifierProvider<PosCartController, PosCartState>(PosCartController.new);
