import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/events/reporting_refresh_coordinator.dart';
import '../../../../core/widgets/safe_image.dart';
import '../../data/sales_repository.dart';
import '../../domain/models/customer.dart';
import '../../domain/models/customer_metrics.dart';
import '../../domain/models/sale_item.dart';
import '../../domain/models/sale_return.dart';
import 'sales_ui_components.dart';
import 'package:threadstock/core/logging/app_logger.dart';

enum CustomerHistoryFilter { all, sales, returns }

sealed class _CustomerTimelineEvent {
  DateTime get date;
}

class _SaleTimelineEvent extends _CustomerTimelineEvent {
  final CustomerPurchaseRecord record;
  _SaleTimelineEvent(this.record);

  @override
  DateTime get date => record.date;
}

class _ReturnTimelineEvent extends _CustomerTimelineEvent {
  final SaleReturn saleReturn;
  final CustomerPurchaseRecord? originalSaleRecord;
  _ReturnTimelineEvent(this.saleReturn, [this.originalSaleRecord]);

  @override
  DateTime get date => saleReturn.createdAt;
}

class CustomerPurchaseHistoryDialog extends StatefulWidget {
  const CustomerPurchaseHistoryDialog({
    super.key,
    required this.businessId,
    required this.customer,
    this.repository,
  });

  final String businessId;
  final Customer customer;
  final SalesRepository? repository;

  static Future<void> show(
    BuildContext context, {
    required String businessId,
    required Customer customer,
    SalesRepository? repository,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => CustomerPurchaseHistoryDialog(
        businessId: businessId,
        customer: customer,
        repository: repository,
      ),
    );
  }

  @override
  State<CustomerPurchaseHistoryDialog> createState() =>
      _CustomerPurchaseHistoryDialogState();
}

class _CustomerPurchaseHistoryDialogState
    extends State<CustomerPurchaseHistoryDialog> {
  late final SalesRepository _repo;
  List<CustomerPurchaseRecord> _records = [];
  List<SaleReturn> _allReturns = [];
  final Map<String, String> _productImagesCache = {};
  bool _isLoading = true;
  String? _errorMessage;

  CustomerHistoryFilter _filter = CustomerHistoryFilter.all;

  // Track expanded purchase IDs
  final Set<String> _expandedSaleIds = {};

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? SalesRepository.instance;
    _loadHistory();
    SalesChangeNotifier.instance.addListener(_loadHistory);
    ReportingRefreshCoordinator.instance.addListener(_loadHistory);
  }

  @override
  void dispose() {
    SalesChangeNotifier.instance.removeListener(_loadHistory);
    ReportingRefreshCoordinator.instance.removeListener(_loadHistory);
    super.dispose();
  }

  Future<void> _loadHistory() async {
    if (!mounted) return;
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      final records = await _repo.getCustomerPurchaseHistory(
        businessId: widget.businessId,
        customerId: widget.customer.id,
      );

      List<SaleReturn> returns = [];
      try {
        returns = await _repo.getSaleReturns(businessId: widget.businessId);
      } catch (e) {
        AppLogger.warn('CustomerPurchaseHistory', 'Error fetching returns: $e');
      }

      // Collect product IDs across records and returns to pre-resolve images
      final productIds = <String>{};
      for (final r in records) {
        for (final item in r.items) {
          if (item.imageUrl == null && item.sku.isNotEmpty) {
            // will resolve or fallback
          }
        }
      }
      for (final ret in returns) {
        for (final line in ret.lines) {
          final pid = line.originalItem.productId;
          if (pid != null && pid.isNotEmpty) {
            productIds.add(pid);
          }
        }
      }

      if (productIds.isNotEmpty) {
        try {
          final images = await _repo.getReturnProductImages(
            businessId: widget.businessId,
            productIds: productIds.toList(),
          );
          _productImagesCache.addAll(images);
        } catch (error, stackTrace) {
          AppLogger.swallowed('CustomerPurchaseHistoryDialog', 'Handled exception in _loadHistory', error, stackTrace);
        }
      }

      if (!mounted) return;
      setState(() {
        _records = records;
        _allReturns = returns;
        _isLoading = false;
        // Expand all records by default for instant visibility of item snapshots
        for (final r in records) {
          _expandedSaleIds.add(r.saleId);
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = e.toString();
        _isLoading = false;
      });
    }
  }

  String _formatDate(DateTime dt) {
    return DateFormat('MMM d, yyyy').format(dt);
  }

  String _formatDateTime(DateTime dt) {
    return DateFormat('MMM d, yyyy • h:mm a').format(dt);
  }

  String _formatCurrency(double amount, String currencyCode) {
    final symbol = currencyCode == 'USD'
        ? '\$'
        : (currencyCode == 'GBP' ? '£' : (currencyCode == 'EUR' ? '€' : '₹'));
    if (amount >= 1000) {
      return '$symbol${amount.toStringAsFixed(0).replaceAllMapped(RegExp(r'(\d+?)(?=(\d\d)+(\d)(?!\d))'), (m) => '${m[1]},')}';
    }
    return '$symbol${amount.toStringAsFixed(0)}';
  }

  SaleReturn _findOrCreateSaleReturn(
    CustomerSaleReturnSummary retSummary,
    CustomerPurchaseRecord record,
  ) {
    final match = _allReturns
        .where(
          (r) =>
              r.id == retSummary.id ||
              r.number.trim() == retSummary.returnNumber.trim(),
        )
        .firstOrNull;
    if (match != null) return match;

    final lines = <SaleReturnLine>[];
    for (final item in record.items) {
      for (final retDetail in item.returns) {
        if (retDetail.returnId == retSummary.id ||
            retDetail.returnNumber.trim() == retSummary.returnNumber.trim()) {
          lines.add(
            SaleReturnLine(
              saleItemId: item.id ?? '',
              quantity: retDetail.quantity,
              restockCondition: retDetail.restockAction ?? 'available',
              totalMinor: retDetail.refundMinor,
              taxMinor: 0,
              originalItem: SaleItem(
                id: item.id ?? '',
                saleId: record.saleId,
                productId: null,
                productNameSnapshot: item.productName,
                variantTitleSnapshot: item.variantTitle,
                skuSnapshot: item.sku,
                quantity: item.quantity,
                unitPriceMinor: item.unitPriceMinor,
                taxMinor: 0,
                lineTotalMinor: item.lineTotalMinor,
                taxableAmountMinor: item.lineTotalMinor,
              ),
            ),
          );
        }
      }
    }

    return SaleReturn(
      id: retSummary.id,
      saleId: record.saleId,
      number: retSummary.returnNumber,
      saleNumber: record.saleNumber,
      customer: widget.customer.name,
      location: record.locationName,
      createdAt: retSummary.createdAt,
      status: 'completed',
      reason: retSummary.reason ?? '',
      currencyCode: record.currencyCode,
      totalMinor: retSummary.refundTotalMinor,
      lines: lines,
    );
  }

  List<_CustomerTimelineEvent> _buildTimelineEvents() {
    final customerSaleIds = _records.map((r) => r.saleId).toSet();
    final recordsBySaleId = {for (final r in _records) r.saleId: r};

    // Collect all customer return events uniquely
    final processedReturnNumbers = <String>{};
    final returnEvents = <_ReturnTimelineEvent>[];

    // 1. From all returns linked to customer's sales
    for (final ret in _allReturns) {
      final matchesSale = customerSaleIds.contains(ret.saleId);
      final matchesCustomer =
          ret.customer.trim().toLowerCase() ==
          widget.customer.name.trim().toLowerCase();
      if (matchesSale || matchesCustomer) {
        if (processedReturnNumbers.add(ret.number.trim())) {
          returnEvents.add(
            _ReturnTimelineEvent(ret, recordsBySaleId[ret.saleId]),
          );
        }
      }
    }

    // 2. From purchase record return summaries
    for (final rec in _records) {
      for (final retSummary in rec.returns) {
        if (processedReturnNumbers.add(retSummary.returnNumber.trim())) {
          final saleReturn = _findOrCreateSaleReturn(retSummary, rec);
          returnEvents.add(_ReturnTimelineEvent(saleReturn, rec));
        }
      }
    }

    final events = <_CustomerTimelineEvent>[];

    if (_filter == CustomerHistoryFilter.all ||
        _filter == CustomerHistoryFilter.sales) {
      for (final rec in _records) {
        events.add(_SaleTimelineEvent(rec));
      }
    }

    if (_filter == CustomerHistoryFilter.all ||
        _filter == CustomerHistoryFilter.returns) {
      events.addAll(returnEvents);
    }

    // Sort newest first
    events.sort((a, b) => b.date.compareTo(a.date));
    return events;
  }

  int get _salesCount => _records.length;
  int get _returnsCount {
    final customerSaleIds = _records.map((r) => r.saleId).toSet();
    final numbers = <String>{};
    for (final ret in _allReturns) {
      if (customerSaleIds.contains(ret.saleId) ||
          ret.customer.trim().toLowerCase() ==
              widget.customer.name.trim().toLowerCase()) {
        numbers.add(ret.number.trim());
      }
    }
    for (final rec in _records) {
      for (final ret in rec.returns) {
        numbers.add(ret.returnNumber.trim());
      }
    }
    return numbers.length;
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Center(
        child: Container(
          width: 660,
          constraints: const BoxConstraints(maxHeight: 760),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE8E0D5)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x1A000000),
                blurRadius: 28,
                offset: Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              _buildFilterBar(),
              const Divider(color: Color(0xFFEDE5DA), height: 1),
              Flexible(child: _buildBody()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 20, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Purchase History',
                  style: GoogleFonts.inter(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF1A1816),
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 3),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        widget.customer.name,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8E7F72),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (widget.customer.phone != null &&
                        widget.customer.phone!.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Text(
                        '· ${widget.customer.phone}',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFFA89A8B),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
            color: const Color(0xFF8E7F72),
            iconSize: 22,
            tooltip: 'Close',
          ),
        ],
      ),
    );
  }

  Widget _buildFilterBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
      child: Row(
        children: [
          _buildFilterChip(
            'All',
            CustomerHistoryFilter.all,
            count: _salesCount + _returnsCount,
          ),
          const SizedBox(width: 8),
          _buildFilterChip(
            'Sales',
            CustomerHistoryFilter.sales,
            count: _salesCount,
          ),
          const SizedBox(width: 8),
          _buildFilterChip(
            'Returns',
            CustomerHistoryFilter.returns,
            count: _returnsCount,
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(
    String label,
    CustomerHistoryFilter filter, {
    required int count,
  }) {
    final isSelected = _filter == filter;
    return InkWell(
      onTap: () {
        setState(() {
          _filter = filter;
        });
      },
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF1A1816) : Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF1A1816)
                : const Color(0xFFE2D7C9),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                color: isSelected ? Colors.white : const Color(0xFF5C5247),
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0x33FFFFFF)
                    : const Color(0xFFF1EAE0),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                '$count',
                style: GoogleFonts.inter(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: isSelected ? Colors.white : const Color(0xFF8E7F72),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const Padding(
        padding: EdgeInsets.all(48),
        child: Center(
          child: CircularProgressIndicator(
            color: Color(0xFF1A1816),
            strokeWidth: 2.5,
          ),
        ),
      );
    }

    if (_errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 40,
              color: Color(0xFFDC2626),
            ),
            const SizedBox(height: 12),
            Text(
              'Could not load purchase history',
              style: GoogleFonts.inter(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1A1816),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _errorMessage!,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF8E7F72),
              ),
            ),
            const SizedBox(height: 16),
            TextButton.icon(
              onPressed: _loadHistory,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: const Text('Try Again'),
              style: TextButton.styleFrom(
                foregroundColor: const Color(0xFF1A1816),
              ),
            ),
          ],
        ),
      );
    }

    final events = _buildTimelineEvents();

    if (events.isEmpty) {
      final emptyMessage = switch (_filter) {
        CustomerHistoryFilter.sales =>
          'This customer has no sales recorded yet.',
        CustomerHistoryFilter.returns =>
          'This customer has no completed returns.',
        CustomerHistoryFilter.all =>
          'This customer has not completed any purchases yet.',
      };

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: const Color(0xFFF1EAE0),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFE2D7C9)),
              ),
              child: const Icon(
                Icons.receipt_long_outlined,
                size: 26,
                color: Color(0xFF8E7F72),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _filter == CustomerHistoryFilter.returns
                  ? 'No returns found'
                  : 'No purchases yet',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF1A1816),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              emptyMessage,
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF8E7F72),
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(20),
      itemCount: events.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final ev = events[index];
        return switch (ev) {
          _SaleTimelineEvent(:final record) => _buildSaleCard(
            record,
            _expandedSaleIds.contains(record.saleId),
          ),
          _ReturnTimelineEvent(:final saleReturn, :final originalSaleRecord) =>
            _buildReturnEventCard(saleReturn, originalSaleRecord),
        };
      },
    );
  }

  Widget _buildSaleCard(CustomerPurchaseRecord record, bool isExpanded) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEAE2D8)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Row
          InkWell(
            onTap: () {
              setState(() {
                if (isExpanded) {
                  _expandedSaleIds.remove(record.saleId);
                } else {
                  _expandedSaleIds.add(record.saleId);
                }
              });
            },
            borderRadius: BorderRadius.vertical(
              top: const Radius.circular(12),
              bottom: isExpanded ? Radius.zero : const Radius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Date & Sale Number
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFF1EAE0),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: const Color(0xFFE2D7C9),
                                    ),
                                  ),
                                  child: Text(
                                    'SALE',
                                    style: GoogleFonts.inter(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.8,
                                      color: const Color(0xFF5C5247),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _formatDate(record.date),
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1A1816),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                Text(
                                  record.saleNumber,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF8E7F72),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Container(
                                  width: 3,
                                  height: 3,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFB5A89A),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    record.locationName,
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      color: const Color(0xFF8E7F72),
                                    ),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),

                      // Total & Status (Breakdown when returns exist)
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          if (record.hasReturns) ...[
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Original ${_formatCurrency(record.total, record.currencyCode)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w500,
                                    color: const Color(0xFF8E7F72),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Returned ${_formatCurrency(record.returnedTotal, record.currencyCode)}',
                                  style: GoogleFonts.inter(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFC2410C),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Net ${_formatCurrency(record.netTotal, record.currencyCode)}',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1A1816),
                              ),
                            ),
                          ] else ...[
                            Text(
                              'Total ${_formatCurrency(record.total, record.currencyCode)}',
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF1A1816),
                              ),
                            ),
                          ],
                          const SizedBox(height: 4),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              TransactionStatusBadge(
                                status: record.returnStatus,
                              ),
                              const SizedBox(width: 6),
                              Icon(
                                isExpanded
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                size: 18,
                                color: const Color(0xFF8E7F72),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),

                  // Payment method tag
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(
                        Icons.payment_outlined,
                        size: 13,
                        color: Color(0xFFA39587),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        record.paymentMethod,
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF8E7F72),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Expanded Purchased Items
          if (isExpanded) ...[
            const Divider(color: Color(0xFFF1EAE0), height: 1),
            Container(
              color: const Color(0xFFFAF7F2),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Purchased Items (${record.items.length})',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF8E7F72),
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                  for (final item in record.items) ...[
                    _buildItemRow(item, record),
                    if (item != record.items.last)
                      const Divider(color: Color(0xFFEFE8DE), height: 12),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildItemRow(
    CustomerPurchaseItem item,
    CustomerPurchaseRecord record,
  ) {
    final currencyCode = record.currencyCode;
    final titleParts = <String>[item.productName];
    if (item.variantTitle != null && item.variantTitle!.isNotEmpty) {
      titleParts.add(item.variantTitle!);
    }
    final fullTitle = '${titleParts.join(' — ')} ×${item.quantity}';

    return Container(
      decoration: BoxDecoration(
        color: item.isReturned ? const Color(0xFFFDFBF7) : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        border: item.isReturned
            ? Border.all(color: const Color(0xFFF3ECE1))
            : null,
      ),
      padding: item.isReturned
          ? const EdgeInsets.symmetric(horizontal: 8, vertical: 6)
          : const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Product Thumbnail
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFFEDE5DA),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFE2D7C9)),
                ),
                clipBehavior: Clip.antiAlias,
                child: SafeImage(
                  source: item.imageUrl,
                  fit: BoxFit.cover,
                  fallback: const Icon(
                    Icons.checkroom_rounded,
                    size: 18,
                    color: Color(0xFF8E7F72),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Title snapshot & SKU
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      fullTitle,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1A1816),
                      ),
                    ),
                    if (item.sku.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        'SKU: ${item.sku}',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: const Color(0xFF8E7F72),
                        ),
                      ),
                    ],
                    if (item.isReturned) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF7ED),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFFFFEDD5)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.keyboard_return_rounded,
                              size: 11,
                              color: Color(0xFFC2410C),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              item.isPartiallyReturned
                                  ? 'Returned ${item.returnedQuantity} of ${item.quantity}'
                                  : 'Returned ×${item.returnedQuantity}',
                              style: GoogleFonts.inter(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFFC2410C),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // Line total & refund
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    _formatCurrency(item.lineTotal, currencyCode),
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF1A1816),
                    ),
                  ),
                  if (item.isReturned) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Refund ${_formatCurrency(item.refund, currencyCode)}',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFC2410C),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),

          // Return details block
          if (item.isReturned && item.returns.isNotEmpty) ...[
            const SizedBox(height: 8),
            for (final ret in item.returns)
              Container(
                margin: const EdgeInsets.only(left: 48, bottom: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF7F2EA),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFEBE0D2)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        InkWell(
                          onTap: () {
                            final saleReturn = _findOrCreateSaleReturn(
                              CustomerSaleReturnSummary(
                                id: ret.returnId,
                                returnNumber: ret.returnNumber,
                                refundTotalMinor: ret.refundMinor,
                                reason: ret.reason,
                                restockAction: ret.restockAction,
                                createdAt: ret.returnedAt,
                              ),
                              record,
                            );
                            ReturnDetailsDialog.show(
                              context,
                              saleReturn: saleReturn,
                              imagesMap: _productImagesCache,
                            );
                          },
                          borderRadius: BorderRadius.circular(4),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                ret.returnNumber,
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1A1816),
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(
                                Icons.open_in_new_rounded,
                                size: 10.5,
                                color: Color(0xFF8E7F72),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '·  Returned ${DateFormat('MMM d, yyyy · h:mm a').format(ret.returnedAt.toLocal())}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: const Color(0xFF8E7F72),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 12,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Qty: ${ret.quantity} · Refund: ${_formatCurrency(ret.refund, currencyCode)}',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            color: const Color(0xFF5C5247),
                          ),
                        ),
                        if (ret.restockAction != null &&
                            ret.restockAction!.isNotEmpty)
                          Text(
                            'Restock: ${ret.restockAction}',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              color: const Color(0xFF5C5247),
                            ),
                          ),
                        if (ret.reason != null && ret.reason!.isNotEmpty)
                          Text(
                            'Reason: ${ret.reason}',
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontStyle: FontStyle.italic,
                              color: const Color(0xFF5C5247),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildReturnEventCard(
    SaleReturn saleReturn,
    CustomerPurchaseRecord? originalSaleRecord,
  ) {
    final currencyCode = saleReturn.currencyCode;
    final totalRefund = saleReturn.totalMinor / 100.0;

    return InkWell(
      onTap: () {
        ReturnDetailsDialog.show(
          context,
          saleReturn: saleReturn,
          imagesMap: _productImagesCache,
        );
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFFFEDD5)),
          boxShadow: const [
            BoxShadow(
              color: Color(0x06000000),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Top Row: Tag, Return Number, Date/Time, Amount & Status
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFF7ED),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(
                                color: const Color(0xFFFFEDD5),
                              ),
                            ),
                            child: Text(
                              'RETURN',
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: const Color(0xFFC2410C),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            saleReturn.number,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1A1816),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _formatDateTime(saleReturn.createdAt),
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF8E7F72),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Original Sale ${saleReturn.saleNumber}',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF5C5247),
                            ),
                          ),
                          if (saleReturn.location.isNotEmpty &&
                              saleReturn.location != '—') ...[
                            const SizedBox(width: 6),
                            Text(
                              '· ${saleReturn.location}',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF8E7F72),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),

                // Amount and status badge
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyAmount(
                      amount: totalRefund,
                      currencyCode: currencyCode,
                      isNegative: true,
                      style: GoogleFonts.inter(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const TransactionStatusBadge(status: 'Returned'),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 12),
            const Divider(color: Color(0xFFF3ECE1), height: 1),
            const SizedBox(height: 10),

            // Returned Item(s)
            for (final line in saleReturn.lines) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: const Color(0xFFEDE5DA),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFE2D7C9)),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: SafeImage(
                        source: line.originalItem.productId != null
                            ? _productImagesCache[line.originalItem.productId!]
                            : null,
                        fit: BoxFit.cover,
                        fallback: const Icon(
                          Icons.checkroom_rounded,
                          size: 16,
                          color: Color(0xFF8E7F72),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            line.originalItem.variantTitleSnapshot != null &&
                                    line
                                        .originalItem
                                        .variantTitleSnapshot!
                                        .isNotEmpty
                                ? '${line.originalItem.productNameSnapshot} — ${line.originalItem.variantTitleSnapshot} ×${line.quantity}'
                                : '${line.originalItem.productNameSnapshot} ×${line.quantity}',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF1A1816),
                            ),
                          ),
                          if (line.originalItem.skuSnapshot.isNotEmpty)
                            Text(
                              'SKU: ${line.originalItem.skuSnapshot}',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                color: const Color(0xFF8E7F72),
                              ),
                            ),
                        ],
                      ),
                    ),
                    MoneyAmount(
                      amount: line.totalMinor / 100.0,
                      currencyCode: currencyCode,
                      isNegative: true,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            if (saleReturn.reason.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                'Reason: ${saleReturn.reason}',
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontStyle: FontStyle.italic,
                  color: const Color(0xFF8E7F72),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
