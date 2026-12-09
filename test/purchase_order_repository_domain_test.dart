import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/purchasing/data/purchasing_repository.dart';

void main() {
  group('PurchaseOrderLineDetail Domain Model', () {
    test('Calculates remainingQuantity and LineReceivingState accurately', () {
      final lineAwaiting = PurchaseOrderLineDetail(
        id: 'line-1',
        purchaseOrderId: 'po-1',
        productName: 'Silk Shirt',
        sku: 'SS-WHT-S',
        orderedQuantity: 20,
        receivedQuantity: 0,
        unitCostCents: 250000,
        totalCostCents: 5000000,
      );

      expect(lineAwaiting.remainingQuantity, 20);
      expect(lineAwaiting.receivingState, LineReceivingState.awaitingReceipt);

      final linePartial = PurchaseOrderLineDetail(
        id: 'line-2',
        purchaseOrderId: 'po-1',
        productName: 'Silk Shirt',
        sku: 'SS-WHT-M',
        orderedQuantity: 20,
        receivedQuantity: 7,
        unitCostCents: 250000,
        totalCostCents: 5000000,
      );

      expect(linePartial.remainingQuantity, 13);
      expect(linePartial.receivingState, LineReceivingState.partiallyReceived);

      final lineFull = PurchaseOrderLineDetail(
        id: 'line-3',
        purchaseOrderId: 'po-1',
        productName: 'Silk Shirt',
        sku: 'SS-WHT-L',
        orderedQuantity: 20,
        receivedQuantity: 20,
        unitCostCents: 250000,
        totalCostCents: 5000000,
      );

      expect(lineFull.remainingQuantity, 0);
      expect(lineFull.receivingState, LineReceivingState.received);
    });

    test('Rejects invalid quantities and invariants', () {
      expect(
        () => PurchaseOrderLineDetail(
          id: 'line-1',
          purchaseOrderId: 'po-1',
          productName: 'Item',
          orderedQuantity: 0,
          receivedQuantity: 0,
          unitCostCents: 100,
          totalCostCents: 100,
        ),
        throwsA(isA<PurchasingDataValidationException>()),
      );

      expect(
        () => PurchaseOrderLineDetail(
          id: 'line-1',
          purchaseOrderId: 'po-1',
          productName: 'Item',
          orderedQuantity: 10,
          receivedQuantity: 15, // over-receipt in model instantiation
          unitCostCents: 100,
          totalCostCents: 100,
        ),
        throwsA(isA<PurchasingDataValidationException>()),
      );

      expect(
        () => PurchaseOrderLineDetail(
          id: 'line-1',
          purchaseOrderId: 'po-1',
          productName: 'Item',
          orderedQuantity: 10,
          receivedQuantity: -1,
          unitCostCents: 100,
          totalCostCents: 100,
        ),
        throwsA(isA<PurchasingDataValidationException>()),
      );
    });
  });

  group('PurchaseOrderDetail Domain Model', () {
    test('Maps header, lines, and aggregates correctly', () {
      final po = PurchaseOrderDetail(
        id: 'po-101',
        poNumber: 'PO-TEST-001',
        businessId: 'biz-1',
        supplierId: 'sup-1',
        supplierName: 'Milano Fabric Mill',
        destinationLocationId: 'loc-1',
        destinationLocationName: 'Central Warehouse',
        status: 'partially_received',
        totalAmountCents: 9000000,
        expectedDeliveryDate: '2026-11-01',
        reference: 'REF-2026-A',
        notes: 'Priority air freight',
        createdBy: 'user-admin',
        createdAt: DateTime.parse('2026-10-01T10:00:00Z'),
        lines: [
          PurchaseOrderLineDetail(
            id: 'line-1',
            purchaseOrderId: 'po-101',
            variantId: 'var-1',
            productName: 'Cashmere Blazer',
            sku: 'CB-NVY-40',
            barcode: '8901234567890',
            color: 'Navy',
            size: '40',
            orderedQuantity: 10,
            receivedQuantity: 4,
            unitCostCents: 500000,
            totalCostCents: 5000000,
          ),
          PurchaseOrderLineDetail(
            id: 'line-2',
            purchaseOrderId: 'po-101',
            variantId: 'var-2',
            productName: 'Cashmere Blazer',
            sku: 'CB-NVY-42',
            barcode: '8901234567891',
            color: 'Navy',
            size: '42',
            orderedQuantity: 8,
            receivedQuantity: 0,
            unitCostCents: 500000,
            totalCostCents: 4000000,
          ),
        ],
      );

      expect(po.poNumber, 'PO-TEST-001');
      expect(po.supplierName, 'Milano Fabric Mill');
      expect(po.destinationLocationName, 'Central Warehouse');
      expect(po.totalOrderedQuantity, 18);
      expect(po.totalReceivedQuantity, 4);
      expect(po.totalRemainingQuantity, 14);
      expect(po.isFullyReceived, isFalse);
      expect(po.isReceivable, isTrue);
      expect(po.lines[0].sku, 'CB-NVY-40');
      expect(po.lines[0].barcode, '8901234567890');
    });

    test('Validates required fields in PurchaseOrderDetail', () {
      expect(
        () => PurchaseOrderDetail(
          id: '',
          poNumber: 'PO-1',
          businessId: 'biz-1',
          status: 'ordered',
          totalAmountCents: 100,
          lines: [],
        ),
        throwsA(isA<PurchasingDataValidationException>()),
      );
    });
  });

  group('ReceivePurchaseOrderLineInput Request Model', () {
    test(
      'Serializes strictly to line_id and quantity (never extra fields)',
      () {
        final input = ReceivePurchaseOrderLineInput(
          lineId: 'e28bbd9f-9350-48e0-bb12-9c4c7b80a651',
          quantity: 5,
        );

        final json = input.toJson();
        expect(json.keys.toSet(), equals({'line_id', 'quantity'}));
        expect(json['line_id'], 'e28bbd9f-9350-48e0-bb12-9c4c7b80a651');
        expect(json['quantity'], 5);

        // Verify server-authoritative fields are absent
        expect(json.containsKey('business_id'), isFalse);
        expect(json.containsKey('destination_location_id'), isFalse);
        expect(json.containsKey('variant_id'), isFalse);
        expect(json.containsKey('sku'), isFalse);
        expect(json.containsKey('unit_cost_cents'), isFalse);
        expect(json.containsKey('status'), isFalse);
        expect(json.containsKey('actor_id'), isFalse);
      },
    );

    test('Rejects non-positive quantity and blank lineId', () {
      expect(
        () => ReceivePurchaseOrderLineInput(lineId: 'abc', quantity: 0),
        throwsA(isA<PurchasingDataValidationException>()),
      );
      expect(
        () => ReceivePurchaseOrderLineInput(lineId: '   ', quantity: 1),
        throwsA(isA<PurchasingDataValidationException>()),
      );
    });
  });

  group('PurchaseOrderReceiptResult Model', () {
    test('Maps normal and idempotent replay RPC responses', () {
      final normalJson = {
        'success': true,
        'idempotent_replay': false,
        'receipt_id': 'rec-1',
        'purchase_order_id': 'po-1',
        'purchase_order_status': 'partially_received',
        'received_at': '2026-10-09T23:00:00Z',
        'destination_location_id': 'loc-1',
        'lines': [
          {
            'line_id': 'line-1',
            'variant_id': 'var-1',
            'quantity_received_now': 5,
            'received_quantity': 5,
            'ordered_quantity': 20,
            'remaining_quantity': 15,
          },
        ],
      };

      final normalResult = PurchaseOrderReceiptResult.fromJson(normalJson);
      expect(normalResult.success, isTrue);
      expect(normalResult.idempotentReplay, isFalse);
      expect(normalResult.purchaseOrderStatus, 'partially_received');
      expect(normalResult.lines.length, 1);
      expect(normalResult.lines[0].quantityReceivedNow, 5);
      expect(normalResult.lines[0].remainingQuantity, 15);

      final replayJson = {
        'success': true,
        'idempotent_replay': true,
        'receipt_id': 'rec-1',
        'purchase_order_id': 'po-1',
        'purchase_order_status': 'partially_received',
        'received_at': '2026-10-09T23:00:00Z',
        'destination_location_id': 'loc-1',
        'lines': [
          {
            'line_id': 'line-1',
            'variant_id': 'var-1',
            'quantity_received_now': 5,
            'received_quantity': 5,
            'ordered_quantity': 20,
            'remaining_quantity': 15,
          },
        ],
      };

      final replayResult = PurchaseOrderReceiptResult.fromJson(replayJson);
      expect(replayResult.success, isTrue);
      expect(replayResult.idempotentReplay, isTrue);
    });
  });

  group('PurchaseOrderReceipt History Model', () {
    test('Maps receipt headers and lines', () {
      final receipt = PurchaseOrderReceipt(
        id: 'rec-1',
        purchaseOrderId: 'po-1',
        destinationLocationId: 'loc-1',
        destinationLocationName: 'Main Store',
        receivedBy: 'user-1',
        receivedByName: 'Store Manager',
        receivedAt: DateTime.parse('2026-10-09T22:30:00Z'),
        lines: [
          PurchaseOrderReceiptLine(
            id: 'rline-1',
            receiptId: 'rec-1',
            purchaseOrderLineId: 'poline-1',
            variantId: 'var-1',
            quantity: 5,
            unitCostCents: 200000,
            productName: 'Twill Trousers',
            sku: 'TT-BEI-32',
          ),
          PurchaseOrderReceiptLine(
            id: 'rline-2',
            receiptId: 'rec-1',
            purchaseOrderLineId: 'poline-2',
            variantId: 'var-2',
            quantity: 10,
            unitCostCents: 200000,
            productName: 'Twill Trousers',
            sku: 'TT-BEI-34',
          ),
        ],
      );

      expect(receipt.totalQuantityReceived, 15);
      expect(receipt.totalValueCents, 3000000);
      expect(receipt.lines[0].sku, 'TT-BEI-32');
    });
  });

  group('Purchasing Error Mapping', () {
    test('Maps 42501 to PurchasingPermissionDeniedException', () {
      const pErr = PostgrestException(
        message: 'Permission denied: purchasing.receive required',
        code: '42501',
      );
      final mapped = mapPurchasingError(pErr);
      expect(mapped, isA<PurchasingPermissionDeniedException>());
      expect(mapped.code, '42501');
    });

    test('Maps P0002 to PurchaseOrderNotFoundException', () {
      const pErr = PostgrestException(
        message: 'Purchase order not found',
        code: 'P0002',
      );
      final mapped = mapPurchasingError(pErr);
      expect(mapped, isA<PurchaseOrderNotFoundException>());
      expect(mapped.code, 'P0002');
    });

    test('Maps 23505 to PurchaseOrderConcurrencyConflictException', () {
      const pErr = PostgrestException(
        message:
            'Idempotency key has already been used for another purchase order',
        code: '23505',
      );
      final mapped = mapPurchasingError(pErr);
      expect(mapped, isA<PurchaseOrderConcurrencyConflictException>());
      expect(mapped.code, '23505');
    });

    test('Maps 22023 destination missing and inactive', () {
      const destMissingErr = PostgrestException(
        message:
            'Purchase order has no destination location. Set a Ship To location before receiving inventory.',
        code: '22023',
      );
      expect(
        mapPurchasingError(destMissingErr),
        isA<PurchaseOrderDestinationMissingException>(),
      );

      const destInactiveErr = PostgrestException(
        message:
            'Destination location loc-1 is inactive or does not belong to business biz-1',
        code: '22023',
      );
      expect(
        mapPurchasingError(destInactiveErr),
        isA<PurchaseOrderDestinationInactiveException>(),
      );
    });

    test('Maps 22023 over-receipt and lifecycle', () {
      const overReceiptErr = PostgrestException(
        message:
            'Cannot receive 999 units for line Item (SKU): only 20 units remain to be received',
        code: '22023',
      );
      expect(
        mapPurchasingError(overReceiptErr),
        isA<PurchaseOrderOverReceiptException>(),
      );

      const statusErr = PostgrestException(
        message: 'Cannot receive items for purchase order in "draft" status',
        code: '22023',
      );
      expect(
        mapPurchasingError(statusErr),
        isA<PurchaseOrderNotReceivableException>(),
      );
    });

    test('Maps network and connection failures', () {
      final netErr = Exception(
        'SocketException: Connection refused (OS Error: Connection refused)',
      );
      expect(mapPurchasingError(netErr), isA<PurchasingNetworkException>());
    });
  });

  group('PurchasingRepository API & Test Seams', () {
    tearDown(() {
      PurchasingRepository.clearTestingPurchasableVariants();
    });

    test('generateIdempotencyKey creates valid RFC 4122 v4 UUIDs', () {
      final k1 = PurchasingRepository.generateIdempotencyKey();
      final k2 = PurchasingRepository.generateIdempotencyKey();

      expect(k1, isNot(equals(k2)));
      final uuidRegex = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
      );
      expect(uuidRegex.hasMatch(k1), isTrue);
      expect(uuidRegex.hasMatch(k2), isTrue);
    });

    test(
      'getPurchaseOrderDetail invokes handler and returns domain model',
      () async {
        PurchasingRepository.testingPurchaseOrderDetailHandler = (poId) {
          return PurchaseOrderDetail(
            id: poId,
            poNumber: 'PO-MOCK-1',
            businessId: 'biz-1',
            supplierName: 'Mock Supplier',
            destinationLocationName: 'Main Store',
            status: 'ordered',
            totalAmountCents: 200000,
            lines: [
              PurchaseOrderLineDetail(
                id: 'line-mock-1',
                purchaseOrderId: poId,
                productName: 'Mock Denim',
                sku: 'MD-01',
                orderedQuantity: 10,
                receivedQuantity: 0,
                unitCostCents: 20000,
                totalCostCents: 200000,
              ),
            ],
          );
        };

        final detail = await PurchasingRepository.instance
            .getPurchaseOrderDetail('po-mock-id');
        expect(detail.id, 'po-mock-id');
        expect(detail.poNumber, 'PO-MOCK-1');
        expect(detail.lines.length, 1);
        expect(detail.lines[0].remainingQuantity, 10);
      },
    );

    test('getPurchaseOrderReceiptHistory handles empty vs non-empty', () async {
      PurchasingRepository.testingReceiptHistoryHandler = (poId) {
        if (poId == 'empty-po') return [];
        return [
          PurchaseOrderReceipt(
            id: 'r-1',
            purchaseOrderId: poId,
            destinationLocationId: 'loc-1',
            receivedAt: DateTime.now(),
            lines: [
              PurchaseOrderReceiptLine(
                id: 'rl-1',
                receiptId: 'r-1',
                purchaseOrderLineId: 'pol-1',
                variantId: 'var-1',
                quantity: 5,
                unitCostCents: 2000,
              ),
            ],
          ),
        ];
      };

      final emptyHistory = await PurchasingRepository.instance
          .getPurchaseOrderReceiptHistory('empty-po');
      expect(emptyHistory, isEmpty);

      final populatedHistory = await PurchasingRepository.instance
          .getPurchaseOrderReceiptHistory('pop-po');
      expect(populatedHistory.length, 1);
      expect(populatedHistory[0].totalQuantityReceived, 5);
    });

    test(
      'receivePurchaseOrderLines dispatches typed request and returns result',
      () async {
        PurchasingRepository.testingReceiveLinesHandler =
            ({
              required purchaseOrderId,
              required idempotencyKey,
              required items,
            }) {
              expect(purchaseOrderId, 'po-123');
              expect(idempotencyKey, 'idem-key-1');
              expect(items.length, 1);
              expect(items[0].lineId, 'line-1');
              expect(items[0].quantity, 5);

              return PurchaseOrderReceiptResult(
                success: true,
                idempotentReplay: false,
                receiptId: 'receipt-uuid',
                purchaseOrderId: purchaseOrderId,
                purchaseOrderStatus: 'partially_received',
                receivedAt: DateTime.now(),
                destinationLocationId: 'loc-1',
                lines: [
                  PurchaseOrderReceiptResultLine(
                    lineId: 'line-1',
                    variantId: 'var-1',
                    quantityReceivedNow: 5,
                    receivedQuantity: 5,
                    orderedQuantity: 10,
                    remainingQuantity: 5,
                  ),
                ],
              );
            };

        final res = await PurchasingRepository.instance
            .receivePurchaseOrderLines(
              purchaseOrderId: 'po-123',
              idempotencyKey: 'idem-key-1',
              items: [
                ReceivePurchaseOrderLineInput(lineId: 'line-1', quantity: 5),
              ],
            );

        expect(res.success, isTrue);
        expect(res.receiptId, 'receipt-uuid');
        expect(res.lines[0].remainingQuantity, 5);
      },
    );
  });
}
