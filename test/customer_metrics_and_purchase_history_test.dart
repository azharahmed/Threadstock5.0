import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/business/current_business_service.dart';
import 'package:threadstock/features/business/domain/models/business.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';
import 'package:threadstock/features/sales/domain/models/sale.dart';
import 'package:threadstock/features/sales/domain/models/sale_item.dart';
import 'package:threadstock/features/sales/domain/models/sale_payment.dart';
import 'package:threadstock/features/sales/domain/models/sale_return.dart';
import 'package:threadstock/features/sales/presentation/widgets/customers_view.dart';

void main() {
  const testBizId = 'biz-customer-metrics-test';

  setUp(() {
    SalesRepository.clearLocalSalesForTesting();
    SalesRepository.clearLocalCustomersForTesting();
    CurrentBusinessService.instance.clear();
    CurrentBusinessService.instance.setCurrentBusiness(
      Business(
        id: testBizId,
        ownerUserId: 'owner-test-01',
        legalName: 'ThreadStock Atelier',
        businessType: 'retail',
        countryCode: 'IN',
        currencyCode: 'INR',
        locationRange: '1-5',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
  });

  group('Customer Metrics & Purchase History Core Logic', () {
    test(
      '1. Customer with 0 purchases shows Orders: 0, Spend: ₹0, Last Purchase: —, Repeat Rate: —',
      () async {
        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar',
          phone: '+919988776655',
          email: 'azhar@threadstock.io',
        );
        expect(cust, isNotNull);

        final metrics = await SalesRepository.instance.getCustomerMetrics(
          businessId: testBizId,
        );

        expect(metrics.totalCustomers, 1);
        expect(metrics.totalOrders, 0);
        expect(metrics.avgLifetimeSpendMinor, 0);
        expect(metrics.repeatPurchaseRate, isNull);

        final history = await SalesRepository.instance
            .getCustomerPurchaseHistory(
              businessId: testBizId,
              customerId: cust!.id,
            );
        expect(history, isEmpty);
      },
    );

    test(
      '2. Customer with 1 completed sale -> Repeat Rate is 0% (NOT —), Total Orders = 1, Spend = ₹600',
      () async {
        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar',
          phone: '+919988776655',
        );

        // Complete a sale for Azhar
        final completedAt = DateTime(2026, 10, 7, 14, 30);
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-001',
            businessId: testBizId,
            locationId: 'loc-main',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000001',
            customerId: cust!.id,
            customerName: cust.name,
            status: 'completed',
            subtotalMinor: 60000,
            totalMinor: 60000,
            currencyCode: 'INR',
            completedAt: completedAt,
            createdAt: completedAt,
            items: const [
              SaleItem(
                id: 'item-1',
                saleId: 'sale-001',
                skuSnapshot: 'PROD1-WHT-S',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / S',
                quantity: 1,
                unitPriceMinor: 30000,
                taxableAmountMinor: 30000,
                lineTotalMinor: 30000,
              ),
              SaleItem(
                id: 'item-2',
                saleId: 'sale-001',
                skuSnapshot: 'PROD1-WHT-XS',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / XS',
                quantity: 1,
                unitPriceMinor: 30000,
                taxableAmountMinor: 30000,
                lineTotalMinor: 30000,
              ),
            ],
            payments: const [
              SalePayment(
                id: 'pay-1',
                saleId: 'sale-001',
                businessId: testBizId,
                paymentMethod: 'Cash',
                amountMinor: 60000,
              ),
            ],
          ),
        );

        final metrics = await SalesRepository.instance.getCustomerMetrics(
          businessId: testBizId,
        );

        expect(metrics.totalCustomers, 1);
        expect(metrics.totalOrders, 1);
        expect(metrics.avgLifetimeSpendMinor, 60000);
        expect(metrics.avgLifetimeSpend, 600.0);
        // Repeat Purchase Rate must be exactly 0.0, NOT null
        expect(metrics.repeatPurchaseRate, 0.0);

        final summary = metrics.customerSummaries[cust.id];
        expect(summary, isNotNull);
        expect(summary!.orders, 1);
        expect(summary.lifetimeSpendMinor, 60000);
        expect(summary.lifetimeSpend, 600.0);
        expect(summary.aovMinor, 60000);
        expect(summary.lastPurchaseDate, completedAt);

        // Purchase history
        final history = await SalesRepository.instance
            .getCustomerPurchaseHistory(
              businessId: testBizId,
              customerId: cust.id,
            );
        expect(history.length, 1);
        final rec = history.first;
        expect(rec.saleNumber, 'TS-2026-000001');
        expect(rec.locationName, 'Winst sai kalyan');
        expect(rec.totalMinor, 60000);
        expect(rec.total, 600.0);
        expect(rec.paymentMethod, 'Cash');
        expect(rec.returnStatus, 'Completed');
        expect(rec.items.length, 2);
        expect(rec.items[0].productName, 'product1');
        expect(rec.items[0].variantTitle, 'White / S');
        expect(rec.items[1].productName, 'product1');
        expect(rec.items[1].variantTitle, 'White / XS');
      },
    );

    test(
      '3. SECOND PURCHASE TEST: 2nd purchase for same customer increases orders to 2, spend to ₹1,400, repeat rate = 100%',
      () async {
        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar',
        );

        // 1st sale
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-001',
            businessId: testBizId,
            locationId: 'loc-main',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000001',
            customerId: cust!.id,
            status: 'completed',
            subtotalMinor: 60000,
            totalMinor: 60000,
            completedAt: DateTime(2026, 10, 7, 10, 0),
            createdAt: DateTime(2026, 10, 7, 10, 0),
          ),
        );

        // 2nd sale (newer)
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-002',
            businessId: testBizId,
            locationId: 'loc-flagship',
            locationName: 'Flagship Boutique',
            saleNumber: 'TS-2026-000002',
            customerId: cust.id,
            status: 'completed',
            subtotalMinor: 80000,
            totalMinor: 80000,
            completedAt: DateTime(2026, 10, 7, 16, 0),
            createdAt: DateTime(2026, 10, 7, 16, 0),
            items: const [
              SaleItem(
                id: 'item-3',
                saleId: 'sale-002',
                skuSnapshot: 'SILK-DRS-M',
                productNameSnapshot: 'Silk Dress',
                variantTitleSnapshot: 'Emerald / M',
                quantity: 1,
                unitPriceMinor: 80000,
                taxableAmountMinor: 80000,
                lineTotalMinor: 80000,
              ),
            ],
            payments: const [
              SalePayment(
                id: 'pay-2',
                saleId: 'sale-002',
                businessId: testBizId,
                paymentMethod: 'UPI',
                amountMinor: 80000,
              ),
            ],
          ),
        );

        final metrics = await SalesRepository.instance.getCustomerMetrics(
          businessId: testBizId,
        );

        expect(metrics.totalOrders, 2);
        expect(metrics.avgLifetimeSpendMinor, 140000); // 1 customer, 1400 total
        expect(metrics.avgLifetimeSpend, 1400.0);
        // Repeat Purchase Rate: 1 with 2+ / 1 with 1+ = 100.0%
        expect(metrics.repeatPurchaseRate, 100.0);

        final summary = metrics.customerSummaries[cust.id];
        expect(summary!.orders, 2);
        expect(summary.lifetimeSpend, 1400.0);
        expect(summary.aov, 700.0);
        expect(summary.lastPurchaseDate, DateTime(2026, 10, 7, 16, 0));

        // Purchase history must be chronological: newest first
        final history = await SalesRepository.instance
            .getCustomerPurchaseHistory(
              businessId: testBizId,
              customerId: cust.id,
            );
        expect(history.length, 2);
        expect(history[0].saleNumber, 'TS-2026-000002'); // Newer
        expect(history[1].saleNumber, 'TS-2026-000001'); // Older
      },
    );

    test(
      '4. Return status: Fully Returned & Partially Returned derived from sale_returns',
      () async {
        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar',
        );

        // Sale with 2 items
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-ret-test',
            businessId: testBizId,
            locationId: 'loc-main',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000099',
            customerId: cust!.id,
            status: 'completed',
            subtotalMinor: 100000,
            totalMinor: 100000,
            completedAt: DateTime(2026, 10, 7, 12, 0),
            items: const [
              SaleItem(
                id: 'item-a',
                saleId: 'sale-ret-test',
                skuSnapshot: 'SKU-A',
                productNameSnapshot: 'Item A',
                quantity: 1,
                unitPriceMinor: 50000,
                taxableAmountMinor: 50000,
                lineTotalMinor: 50000,
              ),
              SaleItem(
                id: 'item-b',
                saleId: 'sale-ret-test',
                skuSnapshot: 'SKU-B',
                productNameSnapshot: 'Item B',
                quantity: 1,
                unitPriceMinor: 50000,
                taxableAmountMinor: 50000,
                lineTotalMinor: 50000,
              ),
            ],
          ),
        );

        // Initial check: Completed
        var history = await SalesRepository.instance.getCustomerPurchaseHistory(
          businessId: testBizId,
          customerId: cust.id,
        );
        expect(history.first.returnStatus, 'Completed');

        // Add partial return (1 of 2 items returned)
        SalesRepository.addLocalSaleReturnForTesting(
          SaleReturn(
            id: 'ret-01',
            saleId: 'sale-ret-test',
            number: 'RET-20261007-0001',
            saleNumber: 'TS-2026-000099',
            customer: 'Azhar',
            location: 'Winst sai kalyan',
            createdAt: DateTime.now(),
            status: 'completed',
            reason: 'Size issue',
            currencyCode: 'INR',
            totalMinor: 50000,
            lines: const [
              SaleReturnLine(
                saleItemId: 'item-a',
                quantity: 1,
                restockCondition: 'available',
                totalMinor: 50000,
                taxMinor: 0,
                originalItem: SaleItem(
                  id: 'item-a',
                  saleId: 'sale-ret-test',
                  skuSnapshot: 'SKU-A',
                  productNameSnapshot: 'Item A',
                  quantity: 1,
                  unitPriceMinor: 50000,
                  taxableAmountMinor: 50000,
                  lineTotalMinor: 50000,
                ),
              ),
            ],
          ),
        );

        history = await SalesRepository.instance.getCustomerPurchaseHistory(
          businessId: testBizId,
          customerId: cust.id,
        );
        expect(history.first.returnStatus, 'Partially Returned');

        // Add remaining return (total returned = 2 items)
        SalesRepository.addLocalSaleReturnForTesting(
          SaleReturn(
            id: 'ret-02',
            saleId: 'sale-ret-test',
            number: 'RET-20261007-0002',
            saleNumber: 'TS-2026-000099',
            customer: 'Azhar',
            location: 'Winst sai kalyan',
            createdAt: DateTime.now(),
            status: 'completed',
            reason: 'Defect',
            currencyCode: 'INR',
            totalMinor: 50000,
            lines: const [
              SaleReturnLine(
                saleItemId: 'item-b',
                quantity: 1,
                restockCondition: 'damaged',
                totalMinor: 50000,
                taxMinor: 0,
                originalItem: SaleItem(
                  id: 'item-b',
                  saleId: 'sale-ret-test',
                  skuSnapshot: 'SKU-B',
                  productNameSnapshot: 'Item B',
                  quantity: 1,
                  unitPriceMinor: 50000,
                  taxableAmountMinor: 50000,
                  lineTotalMinor: 50000,
                ),
              ),
            ],
          ),
        );

        history = await SalesRepository.instance.getCustomerPurchaseHistory(
          businessId: testBizId,
          customerId: cust.id,
        );
        expect(history.first.returnStatus, 'Returned');
        expect(history.first.totalMinor, 100000);
        expect(history.first.returnedTotalMinor, 100000);
        expect(history.first.netTotalMinor, 0);
      },
    );

    test(
      '4b. LIVE REPRO TEST: Azhar sale TS-2026-000001 (₹600) + completed return RET-20261007-0001 (₹300)',
      () async {
        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar',
        );

        final completedAt = DateTime(2026, 10, 7, 14, 0);
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-001',
            businessId: testBizId,
            locationId: 'loc-main',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000001',
            customerId: cust!.id,
            customerName: 'Azhar',
            status: 'completed',
            subtotalMinor: 60000,
            totalMinor: 60000,
            currencyCode: 'INR',
            completedAt: completedAt,
            createdAt: completedAt,
            items: const [
              SaleItem(
                id: 'item-1',
                saleId: 'sale-001',
                skuSnapshot: 'PROD1-WHT-S',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / S',
                quantity: 1,
                unitPriceMinor: 30000,
                taxableAmountMinor: 30000,
                lineTotalMinor: 30000,
              ),
              SaleItem(
                id: 'item-2',
                saleId: 'sale-001',
                skuSnapshot: 'PROD1-WHT-XS',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / XS',
                quantity: 1,
                unitPriceMinor: 30000,
                taxableAmountMinor: 30000,
                lineTotalMinor: 30000,
              ),
            ],
            payments: const [
              SalePayment(
                id: 'pay-1',
                saleId: 'sale-001',
                businessId: testBizId,
                paymentMethod: 'Cash',
                amountMinor: 60000,
              ),
            ],
          ),
        );

        // Add completed return RET-20261007-0001 for exact item-1 (White / S)
        final returnedAt = DateTime(2026, 10, 7, 16, 30);
        SalesRepository.addLocalSaleReturnForTesting(
          SaleReturn(
            id: 'ret-azhar-01',
            saleId: 'sale-001',
            number: 'RET-20261007-0001',
            saleNumber: 'TS-2026-000001',
            customer: 'Azhar',
            location: 'Winst sai kalyan',
            createdAt: returnedAt,
            status: 'completed',
            reason: 'Wrong size',
            currencyCode: 'INR',
            totalMinor: 30000,
            lines: const [
              SaleReturnLine(
                saleItemId: 'item-1',
                quantity: 1,
                restockCondition: 'available',
                totalMinor: 30000,
                taxMinor: 0,
                originalItem: SaleItem(
                  id: 'item-1',
                  saleId: 'sale-001',
                  skuSnapshot: 'PROD1-WHT-S',
                  productNameSnapshot: 'product1',
                  variantTitleSnapshot: 'White / S',
                  quantity: 1,
                  unitPriceMinor: 30000,
                  taxableAmountMinor: 30000,
                  lineTotalMinor: 30000,
                ),
              ),
            ],
          ),
        );

        // 1. Verify Purchase History
        final history = await SalesRepository.instance
            .getCustomerPurchaseHistory(
              businessId: testBizId,
              customerId: cust.id,
            );
        expect(history.length, 1);
        final rec = history.first;
        expect(rec.saleNumber, 'TS-2026-000001');
        expect(rec.totalMinor, 60000); // Original ₹600 preserved
        expect(rec.total, 600.0);
        expect(rec.returnedTotalMinor, 30000); // Returned ₹300
        expect(rec.returnedTotal, 300.0);
        expect(rec.netTotalMinor, 30000); // Net ₹300
        expect(rec.netTotal, 300.0);
        expect(rec.returnStatus, 'Partially Returned');

        // Items check: exact item-1 is returned
        expect(rec.items.length, 2);
        final returnedItem = rec.items.firstWhere((it) => it.id == 'item-1');
        expect(returnedItem.productName, 'product1');
        expect(returnedItem.variantTitle, 'White / S');
        expect(returnedItem.isReturned, isTrue);
        expect(returnedItem.returnedQuantity, 1);
        expect(returnedItem.refundMinor, 30000);
        expect(returnedItem.refund, 300.0);
        expect(returnedItem.returns.length, 1);
        expect(returnedItem.returns.first.returnNumber, 'RET-20261007-0001');
        expect(returnedItem.returns.first.restockAction, 'Return to Stock');
        expect(returnedItem.returns.first.reason, 'Wrong size');
        expect(returnedItem.returns.first.returnedAt, returnedAt);

        // Non-returned item (White / XS) is unaffected
        final unreturnedItem = rec.items.firstWhere((it) => it.id == 'item-2');
        expect(unreturnedItem.productName, 'product1');
        expect(unreturnedItem.variantTitle, 'White / XS');
        expect(unreturnedItem.isReturned, isFalse);
        expect(unreturnedItem.returnedQuantity, 0);
        expect(unreturnedItem.refundMinor, 0);

        // 2. Verify Customer Metrics: Net Lifetime Spend is ₹300
        final metrics = await SalesRepository.instance.getCustomerMetrics(
          businessId: testBizId,
        );
        expect(metrics.totalOrders, 1);
        final summary = metrics.customerSummaries[cust.id];
        expect(summary, isNotNull);
        expect(summary!.orders, 1);
        expect(summary.grossSpendMinor, 60000);
        expect(summary.grossSpend, 600.0);
        expect(summary.totalRefundsMinor, 30000);
        expect(summary.totalRefunds, 300.0);
        expect(summary.lifetimeSpendMinor, 30000); // Net ₹300
        expect(summary.lifetimeSpend, 300.0);
        expect(
          summary.aovMinor,
          60000,
        ); // AOV preserved based on original completed order amount
        expect(summary.returnCount, 1);
      },
    );

    test('4c. MULTIPLE RETURNS & PARTIAL QUANTITIES on same sale', () async {
      final cust = await SalesRepository.instance.createCustomer(
        businessId: testBizId,
        name: 'MultiReturn Cust',
      );

      SalesRepository.addLocalSaleForTesting(
        Sale(
          id: 'sale-multi',
          businessId: testBizId,
          locationId: 'loc-main',
          locationName: 'Winst sai kalyan',
          saleNumber: 'TS-2026-000088',
          customerId: cust!.id,
          status: 'completed',
          subtotalMinor: 100000,
          totalMinor: 100000, // ₹1,000
          items: const [
            SaleItem(
              id: 'line-1',
              saleId: 'sale-multi',
              skuSnapshot: 'BLK-M',
              productNameSnapshot: 'Shirt',
              variantTitleSnapshot: 'Black / M',
              quantity: 3,
              unitPriceMinor: 20000,
              taxableAmountMinor: 60000,
              lineTotalMinor: 60000,
            ),
            SaleItem(
              id: 'line-2',
              saleId: 'sale-multi',
              skuSnapshot: 'BLU-L',
              productNameSnapshot: 'Shirt',
              variantTitleSnapshot: 'Blue / L',
              quantity: 2,
              unitPriceMinor: 20000,
              taxableAmountMinor: 40000,
              lineTotalMinor: 40000,
            ),
          ],
        ),
      );

      // Return 1: 1 of line-1 (₹200)
      SalesRepository.addLocalSaleReturnForTesting(
        SaleReturn(
          id: 'ret-m-1',
          saleId: 'sale-multi',
          number: 'RET-001',
          saleNumber: 'TS-2026-000088',
          customer: cust.name,
          location: 'Main',
          createdAt: DateTime(2026, 10, 7, 12, 0),
          status: 'completed',
          reason: '',
          currencyCode: 'INR',
          totalMinor: 20000,
          lines: const [
            SaleReturnLine(
              saleItemId: 'line-1',
              quantity: 1,
              restockCondition: 'available',
              totalMinor: 20000,
              taxMinor: 0,
              originalItem: SaleItem(
                id: 'line-1',
                saleId: 'sale-multi',
                skuSnapshot: 'BLK-M',
                productNameSnapshot: 'Shirt',
                quantity: 3,
                unitPriceMinor: 20000,
                taxableAmountMinor: 60000,
                lineTotalMinor: 60000,
              ),
            ),
          ],
        ),
      );

      // Return 2: 1 of line-2 (₹200)
      SalesRepository.addLocalSaleReturnForTesting(
        SaleReturn(
          id: 'ret-m-2',
          saleId: 'sale-multi',
          number: 'RET-002',
          saleNumber: 'TS-2026-000088',
          customer: cust.name,
          location: 'Main',
          createdAt: DateTime(2026, 10, 8, 10, 0),
          status: 'completed',
          reason: '',
          currencyCode: 'INR',
          totalMinor: 20000,
          lines: const [
            SaleReturnLine(
              saleItemId: 'line-2',
              quantity: 1,
              restockCondition: 'damaged',
              totalMinor: 20000,
              taxMinor: 0,
              originalItem: SaleItem(
                id: 'line-2',
                saleId: 'sale-multi',
                skuSnapshot: 'BLU-L',
                productNameSnapshot: 'Shirt',
                quantity: 2,
                unitPriceMinor: 20000,
                taxableAmountMinor: 40000,
                lineTotalMinor: 40000,
              ),
            ),
          ],
        ),
      );

      // Also add a CANCELLED return (should be ignored!)
      SalesRepository.addLocalSaleReturnForTesting(
        SaleReturn(
          id: 'ret-m-cancelled',
          saleId: 'sale-multi',
          number: 'RET-003',
          saleNumber: 'TS-2026-000088',
          customer: cust.name,
          location: 'Main',
          createdAt: DateTime(2026, 10, 8, 11, 0),
          status: 'cancelled',
          reason: 'Ignored',
          currencyCode: 'INR',
          totalMinor: 40000,
          lines: const [],
        ),
      );

      final history = await SalesRepository.instance.getCustomerPurchaseHistory(
        businessId: testBizId,
        customerId: cust.id,
      );
      final rec = history.first;
      expect(rec.totalMinor, 100000);
      expect(rec.returnedTotalMinor, 40000); // 20000 + 20000
      expect(rec.netTotalMinor, 60000); // 100000 - 40000
      expect(rec.returnStatus, 'Partially Returned');

      // Partial quantity check on line-1
      final line1 = rec.items.firstWhere((it) => it.id == 'line-1');
      expect(line1.quantity, 3);
      expect(line1.returnedQuantity, 1);
      expect(line1.remainingQuantity, 2);
      expect(line1.isPartiallyReturned, isTrue);
      expect(line1.isFullyReturned, isFalse);
    });
  });

  group('CustomersView UI End-to-End Tests', () {
    testWidgets(
      '5. Top cards show live metrics, profile panel shows commerce stats, View Purchase History opens dialog with snapshots',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar',
          phone: '+919988776655',
          email: 'azhar@threadstock.io',
        );

        final completedAt = DateTime(2026, 10, 7, 14, 30);
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-ui-001',
            businessId: testBizId,
            locationId: 'loc-sai',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000001',
            customerId: cust!.id,
            customerName: cust.name,
            status: 'completed',
            subtotalMinor: 60000,
            totalMinor: 60000,
            completedAt: completedAt,
            createdAt: completedAt,
            items: const [
              SaleItem(
                id: 'it-1',
                saleId: 'sale-ui-001',
                skuSnapshot: 'P1-W-S',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / S',
                quantity: 1,
                unitPriceMinor: 30000,
                taxableAmountMinor: 30000,
                lineTotalMinor: 30000,
              ),
              SaleItem(
                id: 'it-2',
                saleId: 'sale-ui-001',
                skuSnapshot: 'P1-W-XS',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / XS',
                quantity: 1,
                unitPriceMinor: 30000,
                taxableAmountMinor: 30000,
                lineTotalMinor: 30000,
              ),
            ],
            payments: const [
              SalePayment(
                id: 'pay-ui-1',
                saleId: 'sale-ui-001',
                businessId: testBizId,
                paymentMethod: 'Cash',
                amountMinor: 60000,
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: CustomersView())),
        );
        await tester.pumpAndSettle();

        // 1. Verify Top metrics strip
        expect(find.text('Total Customers'), findsOneWidget);
        expect(find.text('Repeat Purchase Rate'), findsOneWidget);
        expect(find.text('Avg. Lifetime Spend'), findsOneWidget);
        expect(find.text('Total Orders'), findsOneWidget);

        // Repeat Purchase Rate: 1 customer with 1 purchase -> must be 0%, NOT '—'
        expect(find.text('0%'), findsOneWidget);
        // Avg Lifetime Spend: ₹600
        expect(find.text('₹600'), findsWidgets);
        // Total Orders: 1 (not '—')
        expect(find.text('1'), findsWidgets);

        // 2. Select customer row to open profile panel
        expect(find.text('Azhar'), findsOneWidget);
        await tester.tap(find.text('Azhar'));
        await tester.pumpAndSettle();

        // 3. Verify Customer Profile Panel commerce metrics
        expect(find.text('Customer Profile'), findsOneWidget);
        expect(find.text('Orders'), findsWidgets);
        expect(find.text('Lifetime Spend'), findsWidgets);
        expect(find.text('Last Purchase'), findsOneWidget);
        expect(find.text('Avg. Order'), findsOneWidget);

        // Last purchase formatted e.g. Oct 7, 2026
        expect(find.text('Oct 7, 2026'), findsWidgets);

        // 4. Verify View Purchase History button is active and opens dialog
        final viewHistoryBtn = find.text('View Purchase History');
        expect(viewHistoryBtn, findsOneWidget);
        await tester.tap(viewHistoryBtn);
        await tester.pumpAndSettle();

        // 5. Verify Purchase History dialog content
        expect(find.text('Purchase History'), findsOneWidget);
        expect(find.text('TS-2026-000001'), findsOneWidget);
        expect(find.text('Winst sai kalyan'), findsOneWidget);
        expect(find.text('Total ₹600'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);

        // Item snapshots
        expect(find.textContaining('product1 — White / S ×1'), findsOneWidget);
        expect(find.textContaining('product1 — White / XS ×1'), findsOneWidget);
      },
    );

    testWidgets('6. Post-sale refresh updates Customers page without restart', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final cust = await SalesRepository.instance.createCustomer(
        businessId: testBizId,
        name: 'Sarah',
        phone: '+919876543210',
      );

      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: CustomersView())),
      );
      await tester.pumpAndSettle();

      // Initially 0 orders, repeat rate —
      expect(find.text('Total Orders'), findsOneWidget);
      expect(find.text('0'), findsWidgets);
      expect(find.text('—'), findsWidgets);

      // Complete sale via repository
      await SalesRepository.instance.completeSale(
        businessId: testBizId,
        locationId: 'loc-main',
        customerId: cust!.id,
        currencyCode: 'INR',
        subtotal: 500.0,
        discount: 0.0,
        tax: 0.0,
        total: 500.0,
        items: [
          {
            'product_id': 'prod-01',
            'variant_id': 'var-01',
            'sku_snapshot': 'SARAH-01',
            'product_name_snapshot': 'Sarah Outfit',
            'variant_title_snapshot': 'Blue / M',
            'quantity': 1,
            'unit_price_minor': 50000,
            'line_total_minor': 50000,
            'taxable_amount_minor': 50000,
          },
        ],
        payments: [
          {'payment_method': 'Cash', 'amount_minor': 50000},
        ],
      );

      // Pump to let notifier refresh CustomersView
      await tester.pumpAndSettle();

      // Now Total Orders should be 1, Spend should be ₹500, Repeat Rate should be 0%
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('₹500'), findsWidgets);
    });

    testWidgets(
      '7. Customer without purchases opens dialog and displays No purchases yet empty state',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Zero Purchase Customer',
          phone: '+919123456789',
        );

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: CustomersView())),
        );
        await tester.pumpAndSettle();

        expect(find.text('Zero Purchase Customer'), findsOneWidget);
        await tester.tap(find.text('Zero Purchase Customer'));
        await tester.pumpAndSettle();

        // Commerce metrics in profile panel should show 0 orders, ₹0 spend, — last purchase, — avg order
        expect(find.text('Orders'), findsWidgets);
        expect(find.text('₹0'), findsWidgets);

        // Click View Purchase History
        await tester.tap(find.text('View Purchase History'));
        await tester.pumpAndSettle();

        // Dialog should show No purchases yet
        expect(find.text('No purchases yet'), findsOneWidget);
        expect(
          find.text('This customer has not completed any purchases yet.'),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      '8. Search by name, phone, and email preserves customer row and metrics',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar Ahmed',
          phone: '+919988776655',
          email: 'azhar@threadstock.io',
        );
        await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Priya Sharma',
          phone: '+918877665544',
          email: 'priya@example.com',
        );

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: CustomersView())),
        );
        await tester.pumpAndSettle();

        expect(find.text('Azhar Ahmed'), findsOneWidget);
        expect(find.text('Priya Sharma'), findsOneWidget);

        // Search by phone partial digits
        final searchField = find.byType(TextField);
        await tester.enterText(searchField, '9988');
        await tester.pumpAndSettle();

        expect(find.text('Azhar Ahmed'), findsOneWidget);
        expect(find.text('Priya Sharma'), findsNothing);

        // Search by email prefix
        await tester.enterText(searchField, 'priya@');
        await tester.pumpAndSettle();

        expect(find.text('Azhar Ahmed'), findsNothing);
        expect(find.text('Priya Sharma'), findsOneWidget);
      },
    );

    test(
      '9. Multi-location purchases: each purchase displays its distinct store location',
      () async {
        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar',
        );

        // Store 1: Winst sai kalyan
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-loc-1',
            businessId: testBizId,
            locationId: 'loc-1',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000001',
            customerId: cust!.id,
            status: 'completed',
            subtotalMinor: 60000,
            totalMinor: 60000,
            completedAt: DateTime(2026, 10, 7, 10, 0),
          ),
        );

        // Store 2: High Street Mall
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-loc-2',
            businessId: testBizId,
            locationId: 'loc-2',
            locationName: 'High Street Mall',
            saleNumber: 'TS-2026-000002',
            customerId: cust.id,
            status: 'completed',
            subtotalMinor: 90000,
            totalMinor: 90000,
            completedAt: DateTime(2026, 10, 7, 15, 0),
          ),
        );

        final history = await SalesRepository.instance
            .getCustomerPurchaseHistory(
              businessId: testBizId,
              customerId: cust.id,
            );

        expect(history.length, 2);
        expect(history[0].locationName, 'High Street Mall');
        expect(history[1].locationName, 'Winst sai kalyan');
      },
    );

    testWidgets(
      '10. CustomersView & Purchase History Dialog End-to-End: Azhar partial return shows net spend, return header breakdown, exact returned item badges, and return details popup',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Azhar',
          phone: '+919988776655',
        );

        final completedAt = DateTime(2026, 10, 7, 14, 0);
        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-001',
            businessId: testBizId,
            locationId: 'loc-main',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000001',
            customerId: cust!.id,
            customerName: 'Azhar',
            status: 'completed',
            subtotalMinor: 60000,
            totalMinor: 60000,
            currencyCode: 'INR',
            completedAt: completedAt,
            createdAt: completedAt,
            items: const [
              SaleItem(
                id: 'item-1',
                saleId: 'sale-001',
                skuSnapshot: 'PROD1-WHT-S',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / S',
                quantity: 1,
                unitPriceMinor: 30000,
                taxableAmountMinor: 30000,
                lineTotalMinor: 30000,
              ),
              SaleItem(
                id: 'item-2',
                saleId: 'sale-001',
                skuSnapshot: 'PROD1-WHT-XS',
                productNameSnapshot: 'product1',
                variantTitleSnapshot: 'White / XS',
                quantity: 1,
                unitPriceMinor: 30000,
                taxableAmountMinor: 30000,
                lineTotalMinor: 30000,
              ),
            ],
            payments: const [
              SalePayment(
                id: 'pay-1',
                saleId: 'sale-001',
                businessId: testBizId,
                paymentMethod: 'Cash',
                amountMinor: 60000,
              ),
            ],
          ),
        );

        // Add return for item-1
        SalesRepository.addLocalSaleReturnForTesting(
          SaleReturn(
            id: 'ret-01',
            saleId: 'sale-001',
            number: 'RET-20261007-0001',
            saleNumber: 'TS-2026-000001',
            customer: 'Azhar',
            location: 'Winst sai kalyan',
            createdAt: DateTime(2026, 10, 7, 16, 0),
            status: 'completed',
            reason: 'Defective zipper',
            currencyCode: 'INR',
            totalMinor: 30000,
            lines: const [
              SaleReturnLine(
                saleItemId: 'item-1',
                quantity: 1,
                restockCondition: 'available',
                totalMinor: 30000,
                taxMinor: 0,
                originalItem: SaleItem(
                  id: 'item-1',
                  saleId: 'sale-001',
                  skuSnapshot: 'PROD1-WHT-S',
                  productNameSnapshot: 'product1',
                  variantTitleSnapshot: 'White / S',
                  quantity: 1,
                  unitPriceMinor: 30000,
                  taxableAmountMinor: 30000,
                  lineTotalMinor: 30000,
                ),
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: CustomersView())),
        );
        await tester.pumpAndSettle();

        // Click customer row to open profile panel
        expect(find.text('Azhar'), findsOneWidget);
        await tester.tap(find.text('Azhar'));
        await tester.pumpAndSettle();

        // 1. Verify Profile Panel metrics
        // Lifetime Spend must be Net: ₹300 (₹600 gross - ₹300 return)
        expect(find.text('₹300'), findsWidgets);
        expect(find.text('1 • ₹300'), findsOneWidget); // Returns row

        // 2. Open Purchase History Dialog
        final viewBtn = find.text('View Purchase History');
        expect(viewBtn, findsOneWidget);
        await tester.tap(viewBtn);
        await tester.pumpAndSettle();

        // 3. Verify Dialog Header: Original ₹600, Returned ₹300, Net ₹300, Partially Returned
        expect(find.text('Purchase History'), findsOneWidget);
        expect(find.text('TS-2026-000001'), findsOneWidget);
        expect(find.text('Original ₹600'), findsOneWidget);
        expect(find.text('Returned ₹300'), findsOneWidget);
        expect(find.text('Net ₹300'), findsOneWidget);
        expect(find.text('Partially Returned'), findsOneWidget);

        // 4. Verify Returned line items
        expect(find.text('product1 — White / S ×1'), findsWidgets);
        expect(find.text('Returned ×1'), findsWidgets);
        expect(find.text('Refund ₹300'), findsWidgets);
        expect(find.text('RET-20261007-0001'), findsWidgets);
        expect(find.textContaining('Return to Stock'), findsWidgets);
        expect(find.textContaining('Defective zipper'), findsWidgets);

        // 5. Verify Unreturned line item is normally displayed
        expect(find.text('product1 — White / XS ×1'), findsOneWidget);

        // 6. Click Return Number to open details popup
        await tester.tap(find.text('RET-20261007-0001').first);
        await tester.pumpAndSettle();

        expect(find.text('Return RET-20261007-0001'), findsOneWidget);
        expect(find.text('Return to Stock'), findsWidgets);

        // Close details popup
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      },
    );

    testWidgets(
      '11. Clean layout for sale with NO returns: shows Total ₹600 and Completed without Returned ₹0',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        final cust = await SalesRepository.instance.createCustomer(
          businessId: testBizId,
          name: 'Clean Cust',
        );

        SalesRepository.addLocalSaleForTesting(
          Sale(
            id: 'sale-clean',
            businessId: testBizId,
            locationId: 'loc-main',
            locationName: 'Winst sai kalyan',
            saleNumber: 'TS-2026-000099',
            customerId: cust!.id,
            status: 'completed',
            subtotalMinor: 60000,
            totalMinor: 60000,
            items: const [
              SaleItem(
                id: 'item-c1',
                saleId: 'sale-clean',
                skuSnapshot: 'CLEAN-1',
                productNameSnapshot: 'Shirt Clean',
                quantity: 1,
                unitPriceMinor: 60000,
                taxableAmountMinor: 60000,
                lineTotalMinor: 60000,
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: CustomersView())),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Clean Cust'));
        await tester.pumpAndSettle();

        // Profile panel should not show Returns row
        expect(find.text('Returns'), findsNothing);

        await tester.tap(find.text('View Purchase History'));
        await tester.pumpAndSettle();

        expect(find.text('Total ₹600'), findsOneWidget);
        expect(find.text('Completed'), findsOneWidget);
        expect(find.text('Returned ₹0'), findsNothing);
        expect(find.text('Original ₹600'), findsNothing);
      },
    );
  });
}
