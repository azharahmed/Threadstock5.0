// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/business/current_business_service.dart';
import '../../data/sales_repository.dart';
import '../../domain/models/sale.dart';
import '../../domain/models/sale_return.dart';
import '../../domain/services/return_authorization_policy.dart';
import 'return_items_dialog.dart';
import 'sale_complete_modal.dart';
import 'package:threadstock/core/logging/app_logger.dart';

class SaleDetailView extends StatefulWidget {
  const SaleDetailView({
    super.key,
    required this.saleId,
    this.onBackToOverview,
  });

  final String saleId;
  final VoidCallback? onBackToOverview;

  @override
  State<SaleDetailView> createState() => _SaleDetailViewState();
}

class _SaleDetailViewState extends State<SaleDetailView> {
  Sale? _sale;
  bool _isLoading = true;
  String? _errorMessage;
  Map<String, String> _productImages = {};
  List<SaleReturn> _returns = [];

  final TextEditingController _noteController = TextEditingController();
  bool _isAddingNote = false;
  bool _isSavingNote = false;
  String? _savedNote;

  @override
  void initState() {
    super.initState();
    _loadSale();
  }

  @override
  void didUpdateWidget(covariant SaleDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.saleId != widget.saleId) {
      _loadSale();
    }
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadSale() async {
    final saleId = widget.saleId.trim();
    if (saleId.isEmpty) {
      if (mounted) {
        setState(() {
          _sale = null;
          _isLoading = false;
          _errorMessage = 'No sale ID provided';
        });
      }
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    }

    try {
      final businessId =
          CurrentBusinessService.instance.currentBusinessId ?? '';
      final sale = await SalesRepository.instance.getSaleWithDetails(
        businessId: businessId,
        saleId: saleId,
      );

      if (!mounted) return;

      if (sale == null) {
        setState(() {
          _sale = null;
          _isLoading = false;
          _errorMessage = "We couldn't load this sale.";
        });
        return;
      }

      // Load product images for real item thumbnails
      final productIds = sale.items
          .map((i) => i.productId)
          .where((id) => id != null && id.isNotEmpty)
          .cast<String>()
          .toSet()
          .toList();

      Map<String, String> productImages = {};
      if (productIds.isNotEmpty) {
        try {
          productImages = await SalesRepository.instance.getReturnProductImages(
            businessId: sale.businessId.isNotEmpty
                ? sale.businessId
                : businessId,
            productIds: productIds,
          );
        } catch (error, stackTrace) {
          AppLogger.swallowed('SaleDetailView', 'Handled exception in _loadSale', error, stackTrace);
        }
      }

      // Load returns for this sale
      List<SaleReturn> returns = [];
      try {
        returns = await SalesRepository.instance.getSaleReturns(
          businessId: sale.businessId.isNotEmpty ? sale.businessId : businessId,
          saleId: sale.id,
        );
      } catch (error, stackTrace) {
        AppLogger.swallowed('SaleDetailView', 'Handled exception in _loadSale', error, stackTrace);
      }

      if (mounted) {
        setState(() {
          _sale = sale;
          _productImages = productImages;
          _returns = returns;
          _savedNote = sale.note;
          _noteController.text = sale.note ?? '';
          _isLoading = false;
          _errorMessage = null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _sale = null;
          _isLoading = false;
          _errorMessage = "We couldn't load this sale.";
        });
      }
    }
  }

  void _showFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  String _formatMinor(int minorAmount) {
    final double amount = minorAmount / 100.0;
    if (amount == amount.roundToDouble()) {
      final int intAmount = amount.round();
      final str = intAmount.toString();
      if (str.length <= 3) return str;
      final lastThree = str.substring(str.length - 3);
      final rest = str.substring(0, str.length - 3);
      final buffer = StringBuffer();
      for (int i = 0; i < rest.length; i++) {
        if (i > 0 && (rest.length - i) % 2 == 0) {
          buffer.write(',');
        }
        buffer.write(rest[i]);
      }
      return '${buffer.toString()},$lastThree';
    } else {
      return amount.toStringAsFixed(2);
    }
  }

  Future<void> _printOrViewInvoice() async {
    if (_sale == null) return;
    final businessId =
        CurrentBusinessService.instance.currentBusinessId ?? _sale!.businessId;
    if (businessId.isEmpty) {
      _showFeedback('Please select a business first');
      return;
    }
    final inv = await SalesRepository.instance.loadInvoiceData(
      businessId: businessId,
      saleId: _sale!.id,
      preloadedSale: _sale,
    );
    if (inv != null && mounted) {
      unawaited(FullInvoicePreviewDialog.show(context: context, invoice: inv));
    } else if (mounted) {
      _showFeedback('Invoice record not found for ${_sale!.saleNumber}');
    }
  }

  Future<void> _saveNote() async {
    if (_sale == null) return;
    final newNote = _noteController.text.trim();
    setState(() => _isSavingNote = true);
    final businessId =
        CurrentBusinessService.instance.currentBusinessId ?? _sale!.businessId;
    final success = await SalesRepository.instance.updateSaleNote(
      businessId: businessId,
      saleId: _sale!.id,
      note: newNote,
    );
    if (mounted) {
      setState(() {
        _isSavingNote = false;
        _isAddingNote = false;
        if (success) {
          _savedNote = newNote.isNotEmpty ? newNote : null;
        }
      });
      _showFeedback(
        success ? 'Customer note updated' : 'Failed to update note',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: _buildLoadingState(),
      );
    }

    if (_errorMessage != null || _sale == null) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: _buildErrorState(),
      );
    }

    final sale = _sale!;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 20,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 1050;

            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left Column (~65% width)
                  Expanded(
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildBreadcrumbAndHeader(sale),
                          const SizedBox(height: 18),
                          _buildItemsCard(sale),
                          if (_returns.isNotEmpty) ...[
                            const SizedBox(height: 18),
                            _buildReturnHistoryCard(),
                          ],
                          const SizedBox(height: 18),
                          _buildTransactionActivityCard(sale),
                          const SizedBox(height: 18),
                          _buildCustomerNotesCard(sale),
                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 24),

                  // Right Column (~35% width, 380px)
                  SizedBox(
                    width: 380,
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildCustomerAndPaymentCard(sale),
                          const SizedBox(height: 18),
                          _buildMoreActionsCard(sale),
                          const SizedBox(height: 32),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            }

            // Stacked layout for compact screen
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildBreadcrumbAndHeader(sale),
                  const SizedBox(height: 18),
                  _buildItemsCard(sale),
                  if (_returns.isNotEmpty) ...[
                    const SizedBox(height: 18),
                    _buildReturnHistoryCard(),
                  ],
                  const SizedBox(height: 18),
                  _buildCustomerAndPaymentCard(sale),
                  const SizedBox(height: 18),
                  _buildTransactionActivityCard(sale),
                  const SizedBox(height: 18),
                  _buildCustomerNotesCard(sale),
                  const SizedBox(height: 18),
                  _buildMoreActionsCard(sale),
                  const SizedBox(height: 32),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // ========================================================
  // LOADING STATE
  // ========================================================
  Widget _buildLoadingState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 36,
            height: 36,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFBA8A55)),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Loading sale details...',
            style: GoogleFonts.inter(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF7A7268),
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // ERROR STATE
  // ========================================================
  Widget _buildErrorState() {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsets.all(32),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFE5DDD0)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF2A231A).withOpacity(0.04),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: Color(0xFFFDE8E8),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.error_outline_rounded,
                size: 28,
                color: Color(0xFFC0392B),
              ),
            ),
            const SizedBox(height: 18),
            Text(
              "We couldn't load this sale.",
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 22,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181513),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'The requested sale record was not found or could not be loaded.',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF7A7268),
              ),
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (widget.onBackToOverview != null) ...[
                  OutlinedButton.icon(
                    onPressed: widget.onBackToOverview,
                    icon: const Icon(Icons.arrow_back, size: 15),
                    label: const Text('Sales Register'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF4A4237),
                      side: const BorderSide(color: Color(0xFFDFD6C9)),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                ],
                ElevatedButton.icon(
                  onPressed: _loadSale,
                  icon: const Icon(Icons.refresh_rounded, size: 15),
                  label: const Text('Retry'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF1E1C1A),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ========================================================
  // 1. BREADCRUMBS & METADATA HEADER
  // ========================================================
  Widget _buildBreadcrumbAndHeader(Sale sale) {
    final completedAt = sale.completedAt ?? sale.createdAt;
    final dateStr = completedAt != null
        ? DateFormat('d MMM yyyy').format(completedAt.toLocal())
        : '—';
    final timeStr = completedAt != null
        ? DateFormat('h:mm a').format(completedAt.toLocal())
        : '—';
    final locationName =
        (sale.locationName != null && sale.locationName!.trim().isNotEmpty)
        ? sale.locationName!.trim()
        : '—';
    final cashierDisplay =
        (sale.cashierName != null && sale.cashierName!.trim().isNotEmpty)
        ? sale.cashierName!.trim()
        : '—';

    final isCompleted = sale.status.toLowerCase() == 'completed';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Breadcrumb and Action Buttons Row
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            // Breadcrumb: Sales > Sale TS-xxx
            Row(
              children: [
                InkWell(
                  onTap: widget.onBackToOverview,
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      'Sales',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF6E665B),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: Color(0xFF9E958A),
                ),
                const SizedBox(width: 8),
                Text(
                  'Sale ${sale.saleNumber}',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
              ],
            ),

            // Actions: [Print]
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _printOrViewInvoice,
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.9),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFDFD6C9)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.print_outlined,
                        size: 16,
                        color: Color(0xFF332D26),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Print',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF332D26),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),

        // Metadata row: Date, Time, Location, Cashier, Status
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 15,
                  color: Color(0xFF7A7268),
                ),
                const SizedBox(width: 6),
                Text(
                  dateStr,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF6B6358),
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(width: 6),
                const Text('•', style: TextStyle(color: Color(0xFF9E958A))),
                const SizedBox(width: 6),
                Text(
                  timeStr,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF6B6358),
                    fontWeight: FontWeight.w400,
                  ),
                ),
                const SizedBox(width: 6),
                const Text('•', style: TextStyle(color: Color(0xFF9E958A))),
                const SizedBox(width: 6),
                Text(
                  locationName,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF6B6358),
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
            Container(width: 1, height: 14, color: const Color(0xFFDFD6C9)),
            Text(
              'Cashier: $cashierDisplay',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF6B6358),
                fontWeight: FontWeight.w400,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: isCompleted
                    ? const Color(0xFFEAF7EE)
                    : const Color(0xFFFDF0ED),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isCompleted
                      ? const Color(0xFFC3E6CB)
                      : const Color(0xFFF5C6CB),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    isCompleted
                        ? Icons.check_circle_rounded
                        : Icons.info_outline_rounded,
                    size: 13,
                    color: isCompleted
                        ? const Color(0xFF1E7E34)
                        : const Color(0xFFC0392B),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isCompleted ? 'Completed' : sale.status.toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: isCompleted
                          ? const Color(0xFF1E7E34)
                          : const Color(0xFFC0392B),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ========================================================
  // 2. ITEMS TABLE CARD
  // ========================================================
  Widget _buildItemsCard(Sale sale) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5DDD0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Items (${sale.items.length})',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 16),

          // Table Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: Color(0xFFECE4D8))),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Text(
                    'Product',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'SKU',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Unit Price',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Quantity',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'Total',
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Table Rows
          if (sale.items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 32),
              child: Center(
                child: Text(
                  'No items recorded for this sale.',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF7A7268),
                  ),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: sale.items.length,
              separatorBuilder: (context, index) =>
                  const Divider(height: 1, color: Color(0xFFF1EAE0)),
              itemBuilder: (context, index) {
                final item = sale.items[index];
                final imageUrl = item.productId != null
                    ? _productImages[item.productId]
                    : null;

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 14,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      // Product Column
                      Expanded(
                        flex: 5,
                        child: Row(
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                width: 44,
                                height: 44,
                                color: const Color(0xFFF7F4EF),
                                child: (imageUrl != null && imageUrl.isNotEmpty)
                                    ? Image.network(
                                        imageUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder:
                                            (context, error, stackTrace) =>
                                                const Icon(
                                                  Icons.inventory_2_outlined,
                                                  size: 20,
                                                  color: Color(0xFF9E958A),
                                                ),
                                      )
                                    : const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 20,
                                        color: Color(0xFF9E958A),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.productNameSnapshot.isNotEmpty
                                        ? item.productNameSnapshot
                                        : 'Unnamed Product',
                                    style: GoogleFonts.inter(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF181513),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.variantTitleSnapshot != null &&
                                            item
                                                .variantTitleSnapshot!
                                                .isNotEmpty
                                        ? item.variantTitleSnapshot!
                                        : '—',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      color: const Color(0xFF7A7268),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // SKU Column
                      Expanded(
                        flex: 3,
                        child: Text(
                          item.skuSnapshot.isNotEmpty ? item.skuSnapshot : '—',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF4A4237),
                          ),
                        ),
                      ),

                      // Unit Price Column
                      Expanded(
                        flex: 3,
                        child: Text(
                          '₹${_formatMinor(item.unitPriceMinor)}',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF181513),
                          ),
                        ),
                      ),

                      // Quantity Column
                      Expanded(
                        flex: 2,
                        child: Text(
                          '${item.quantity}',
                          textAlign: TextAlign.center,
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF181513),
                          ),
                        ),
                      ),

                      // Total Column
                      Expanded(
                        flex: 3,
                        child: Text(
                          '₹${_formatMinor(item.lineTotalMinor)}',
                          textAlign: TextAlign.right,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF181513),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildReturnHistoryCard() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.1),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF3E8),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFEADBCA)),
                ),
                child: const Icon(
                  Icons.undo_rounded,
                  size: 14,
                  color: Color(0xFFC2410C),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'RETURN HISTORY',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.5,
                  color: const Color(0xFFC2410C),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 2.5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBEAE8),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '${_returns.length} ${_returns.length == 1 ? 'return' : 'returns'}',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFC2410C),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1, color: Color(0xFFEDE5DA)),
          const SizedBox(height: 12),
          for (final ret in _returns) ...[
            Container(
              padding: const EdgeInsets.all(12),
              margin: const EdgeInsets.only(bottom: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF7F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFE8DFD3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.keyboard_return_rounded,
                            size: 14,
                            color: Color(0xFFC2410C),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            ret.number,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF1E1C1A),
                            ),
                          ),
                        ],
                      ),
                      Text(
                        '-₹${_formatMinor(ret.totalMinor)} refunded',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFC2410C),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${ret.quantity} item${ret.quantity == 1 ? '' : 's'} · ${DateFormat('dd MMM yyyy, HH:mm').format(ret.createdAt.toLocal())}',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF6B6358),
                    ),
                  ),
                  if (ret.reason.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Reason: ${ret.reason}',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontStyle: FontStyle.italic,
                        color: const Color(0xFF8A8275),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ========================================================
  // 3. TRANSACTION ACTIVITY CARD (FACTUAL DATA ONLY)
  // ========================================================
  Widget _buildTransactionActivityCard(Sale sale) {
    // Generate factual milestones strictly from real persisted fields
    final steps = <_ActivityStep>[];

    // Milestone 1: Sale created
    if (sale.createdAt != null) {
      steps.add(
        _ActivityStep(
          title: 'Sale created',
          timestamp: DateFormat(
            'd MMM yyyy • h:mm a',
          ).format(sale.createdAt!.toLocal()),
          rightTagIcon: Icons.description_outlined,
          rightTagLabel: sale.saleNumber,
        ),
      );
    }

    // Milestone 2: Payment(s) recorded
    for (final payment in sale.payments) {
      final pDate = payment.createdAt ?? sale.completedAt ?? sale.createdAt;
      final timeLabel = pDate != null
          ? DateFormat('d MMM yyyy • h:mm a').format(pDate.toLocal())
          : 'Payment recorded';
      steps.add(
        _ActivityStep(
          title:
              'Payment recorded (${payment.paymentMethod.toUpperCase()} ₹${_formatMinor(payment.amountMinor)})',
          timestamp: timeLabel,
          rightTagIcon: Icons.payment_outlined,
          rightTagLabel: payment.status.toUpperCase() == 'COMPLETED'
              ? 'Paid'
              : payment.status.toUpperCase(),
        ),
      );
    }

    // Milestone 3: Sale completed
    if (sale.status.toLowerCase() == 'completed' && sale.completedAt != null) {
      steps.add(
        _ActivityStep(
          title: 'Sale completed',
          timestamp: DateFormat(
            'd MMM yyyy • h:mm a',
          ).format(sale.completedAt!.toLocal()),
          rightTagIcon: Icons.check_circle_outlined,
          rightTagLabel: 'Completed',
        ),
      );
    }

    // Milestone 4: Returns created
    for (final ret in _returns) {
      final rDate = DateFormat(
        'd MMM yyyy • h:mm a',
      ).format(ret.createdAt.toLocal());
      steps.add(
        _ActivityStep(
          title:
              'Return #${ret.number} created (₹${_formatMinor(ret.totalMinor)})',
          timestamp: rDate,
          rightTagIcon: Icons.assignment_return_outlined,
          rightTagLabel: ret.status.toUpperCase(),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5DDD0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Transaction Activity',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 20),

          if (steps.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'No activity events recorded for this transaction.',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF7A7268),
                ),
              ),
            )
          else
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: steps.length,
              itemBuilder: (context, index) {
                final s = steps[index];
                return _buildTimelineStep(
                  title: s.title,
                  timestamp: s.timestamp,
                  rightTagIcon: s.rightTagIcon,
                  rightTagLabel: s.rightTagLabel,
                  isFirst: index == 0,
                  isLast: index == steps.length - 1,
                );
              },
            ),
        ],
      ),
    );
  }

  Widget _buildTimelineStep({
    required String title,
    required String timestamp,
    required IconData rightTagIcon,
    required String rightTagLabel,
    required bool isFirst,
    required bool isLast,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left side Step Icon & Connector line
        Column(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: const Color(0xFFFAF7F2),
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFDFD6C9)),
              ),
              child: const Icon(
                Icons.check,
                size: 13,
                color: Color(0xFFBA8A55),
              ),
            ),
            if (!isLast)
              Container(width: 2, height: 38, color: const Color(0xFFECE4D8)),
          ],
        ),
        const SizedBox(width: 14),

        // Text Info
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  timestamp,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF7A7268),
                  ),
                ),
                if (!isLast) const SizedBox(height: 14),
              ],
            ),
          ),
        ),
        const SizedBox(width: 14),

        // Right side Reference Badge
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(rightTagIcon, size: 15, color: const Color(0xFF7A7268)),
            const SizedBox(width: 6),
            Text(
              rightTagLabel,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF5A5248),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ========================================================
  // 4. CUSTOMER NOTES CARD
  // ========================================================
  Widget _buildCustomerNotesCard(Sale sale) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5DDD0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.note_alt_outlined,
                    size: 18,
                    color: Color(0xFFBA8A55),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Customer Notes',
                    style: GoogleFonts.inter(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ],
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: () => setState(() => _isAddingNote = !_isAddingNote),
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFDFD6C9)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _savedNote?.isNotEmpty == true
                              ? Icons.edit_outlined
                              : Icons.add_rounded,
                          size: 15,
                          color: const Color(0xFF332D26),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _savedNote?.isNotEmpty == true
                              ? 'Edit Note'
                              : 'Add Note',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF332D26),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Input or Display Box
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5DDD0)),
            ),
            child: _isAddingNote
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      TextField(
                        controller: _noteController,
                        maxLines: 3,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF181513),
                        ),
                        decoration: InputDecoration(
                          hintText: 'Add a note to this sale...',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 13,
                            color: const Color(0xFFA1978A),
                          ),
                          border: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () =>
                                setState(() => _isAddingNote = false),
                            child: Text(
                              'Cancel',
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                color: const Color(0xFF7A7268),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF1E1C1A),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(6),
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 8,
                              ),
                            ),
                            onPressed: _isSavingNote ? null : _saveNote,
                            child: _isSavingNote
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    'Save',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Text(
                    _savedNote?.isNotEmpty == true
                        ? _savedNote!
                        : 'No notes recorded for this sale.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: _savedNote?.isNotEmpty == true
                          ? const Color(0xFF181513)
                          : const Color(0xFFA1978A),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 5. RIGHT COLUMN: CUSTOMER & PAYMENT CARD
  // ========================================================
  Widget _buildCustomerAndPaymentCard(Sale sale) {
    final hasCustomer =
        sale.customerId != null && sale.customerId!.trim().isNotEmpty;
    final customerDisplayName = hasCustomer
        ? (sale.customerName?.isNotEmpty == true
              ? sale.customerName!
              : 'Customer')
        : 'Walk-in Customer';
    final customerSubtitle = hasCustomer
        ? (sale.customerPhone?.isNotEmpty == true
              ? sale.customerPhone!
              : 'No contact details recorded')
        : 'No contact details recorded';

    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5DDD0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Customer & Payment
          Text(
            'Customer & Payment',
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 16),

          // Customer Info: Avatar + Details
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              ClipOval(
                child: Container(
                  width: 52,
                  height: 52,
                  color: const Color(0xFFFAF7F2),
                  child: const Icon(
                    Icons.person,
                    size: 28,
                    color: Color(0xFF9E958A),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      customerDisplayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      customerSubtitle,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        color: const Color(0xFF7A7268),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFEAE1D5)),
          const SizedBox(height: 14),

          // Pricing Breakdown
          _buildDetailSummaryRow(
            label: 'Subtotal',
            value: '₹${_formatMinor(sale.subtotalMinor)}',
          ),
          const SizedBox(height: 8),
          _buildDetailSummaryRow(
            label: 'Discount',
            value: '₹${_formatMinor(sale.discountMinor)}',
            valueColor: sale.discountMinor > 0
                ? const Color(0xFF1E7E34)
                : const Color(0xFF181513),
          ),
          const SizedBox(height: 8),
          _buildDetailSummaryRow(
            label: 'GST',
            value: '₹${_formatMinor(sale.taxMinor)}',
          ),
          const SizedBox(height: 14),
          const Divider(height: 1, color: Color(0xFFEAE1D5)),
          const SizedBox(height: 12),

          // Total Charged (large bold)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Charged',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
              Text(
                '₹${_formatMinor(sale.totalMinor)}',
                style: GoogleFonts.inter(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF181513),
                  letterSpacing: -0.5,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Divider(height: 1, color: Color(0xFFEAE1D5)),
          const SizedBox(height: 14),

          // Payment Method Row(s)
          Text(
            'Payment Method',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF7A7268),
            ),
          ),
          const SizedBox(height: 8),
          if (sale.payments.isEmpty)
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '—',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    color: const Color(0xFF7A7268),
                  ),
                ),
                Text(
                  sale.status.toUpperCase(),
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF7A7268),
                  ),
                ),
              ],
            )
          else
            ...sale.payments.map((p) {
              final isCompleted = p.status.toLowerCase() == 'completed';
              final methodUpper = p.paymentMethod.toUpperCase();
              final isCash = p.paymentMethod.toLowerCase() == 'cash';
              final isUpi = p.paymentMethod.toLowerCase() == 'upi';

              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF9EFE4),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Icon(
                            isCash
                                ? Icons.payments_outlined
                                : (isUpi
                                      ? Icons.qr_code_rounded
                                      : Icons.credit_card_rounded),
                            size: 16,
                            color: const Color(0xFFB57E42),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$methodUpper ₹${_formatMinor(p.amountMinor)}',
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF181513),
                          ),
                        ),
                      ],
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isCompleted
                            ? const Color(0xFFEAF7EE)
                            : const Color(0xFFFAF7F2),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isCompleted
                              ? const Color(0xFFC3E6CB)
                              : const Color(0xFFDFD6C9),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (isCompleted) ...[
                            const Icon(
                              Icons.check_circle_rounded,
                              size: 13,
                              color: Color(0xFF1E7E34),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Text(
                            isCompleted ? 'Paid' : p.status.toUpperCase(),
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isCompleted
                                  ? const Color(0xFF1E7E34)
                                  : const Color(0xFF5A5248),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 16),

          // Action 1: Print Receipt
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: _printOrViewInvoice,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: double.infinity,
                height: 44,
                decoration: BoxDecoration(
                  color: const Color(0xFF382718),
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1E1C1A).withOpacity(0.15),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.print_outlined,
                      size: 16,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Print Receipt',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Action 2: Email Receipt
          Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                _showFeedback(
                  'No email delivery service configured for ${sale.customerName ?? 'this sale'}',
                );
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                width: double.infinity,
                height: 42,
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFDFD6C9)),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(
                      Icons.email_outlined,
                      size: 16,
                      color: Color(0xFF332D26),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Email Receipt',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF332D26),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),

          // Action 3: Return Items (Single authoritative entry point with ReturnAuthorizationPolicy)
          Builder(
            builder: (context) {
              final authPolicy = ReturnAuthorizationPolicy.instance.evaluate(
                sale: sale,
                returns: _returns,
              );
              final canReturn = authPolicy.canInitiateReturn;
              final tooltipMsg = authPolicy.disabledReason;

              final buttonContent = Container(
                width: double.infinity,
                height: 42,
                decoration: BoxDecoration(
                  color: canReturn
                      ? Colors.white.withOpacity(0.9)
                      : const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: canReturn
                        ? const Color(0xFFF5C6CB)
                        : const Color(0xFFE2E8F0),
                  ),
                ),
                alignment: Alignment.center,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      canReturn
                          ? Icons.assignment_return_outlined
                          : Icons.lock_outline_rounded,
                      size: 16,
                      color: canReturn
                          ? const Color(0xFFC0392B)
                          : const Color(0xFF94A3B8),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      authPolicy.isLoading
                          ? 'Verifying Permissions…'
                          : 'Return Items',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: canReturn
                            ? const Color(0xFFC0392B)
                            : const Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              );

              final interactiveButton = Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: canReturn
                      ? () async {
                          final bizId =
                              CurrentBusinessService.instance.currentBusinessId ??
                              sale.businessId;
                          if (bizId.isEmpty) {
                            _showFeedback('No business selected');
                            return;
                          }
                          final res = await ReturnItemsDialog.show(
                            context,
                            businessId: bizId,
                            saleId: sale.id,
                          );
                          if (res != null && mounted) {
                            unawaited(_loadSale());
                          }
                        }
                      : null,
                  borderRadius: BorderRadius.circular(8),
                  child: buttonContent,
                ),
              );

              if (tooltipMsg != null && !canReturn) {
                return Tooltip(
                  message: tooltipMsg,
                  waitDuration: const Duration(milliseconds: 300),
                  child: interactiveButton,
                );
              }
              return interactiveButton;
            },
          ),
        ],
      ),
    );
  }

  Widget _buildDetailSummaryRow({
    required String label,
    required String value,
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            color: const Color(0xFF6B6358),
            fontWeight: FontWeight.w400,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: valueColor ?? const Color(0xFF181513),
          ),
        ),
      ],
    );
  }

  // ========================================================
  // 6. RIGHT COLUMN: MORE ACTIONS CARD
  // ========================================================
  Widget _buildMoreActionsCard(Sale sale) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE5DDD0)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'More Actions',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 12),

          // View Invoice
          _buildMoreActionTile(
            icon: Icons.description_outlined,
            title: 'View Invoice',
            onTap: _printOrViewInvoice,
          ),
        ],
      ),
    );
  }

  Widget _buildMoreActionTile({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFEADBCA)),
          ),
          child: Row(
            children: [
              Icon(icon, size: 17, color: const Color(0xFFBA8A55)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF332D26),
                  ),
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                size: 16,
                color: Color(0xFF9E958A),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ActivityStep {
  final String title;
  final String timestamp;
  final IconData rightTagIcon;
  final String rightTagLabel;

  const _ActivityStep({
    required this.title,
    required this.timestamp,
    required this.rightTagIcon,
    required this.rightTagLabel,
  });
}
