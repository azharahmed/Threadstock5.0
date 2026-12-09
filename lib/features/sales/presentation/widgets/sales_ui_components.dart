import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/widgets/safe_image.dart';
import '../../domain/models/sale_return.dart';

/// Reusable status badge across Sales, Returns, and Customer history.
class TransactionStatusBadge extends StatelessWidget {
  const TransactionStatusBadge({
    super.key,
    required this.status,
    this.fontSize = 11,
  });

  final String status;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final norm = status.trim();
    Color textColor;
    Color bgColor;

    if (norm == 'Completed') {
      textColor = const Color(0xFF1F7A46);
      bgColor = const Color(0xFFE9F6EE);
    } else if (norm == 'Partially Returned' || norm == 'partially_refunded') {
      textColor = const Color(0xFFB45309);
      bgColor = const Color(0xFFFEF3C7);
    } else if (norm == 'Returned' ||
        norm == 'refunded' ||
        norm == 'Fully returned') {
      textColor = const Color(0xFFC2410C);
      bgColor = const Color(0xFFFBEAE8);
    } else {
      textColor = const Color(0xFF6E6457);
      bgColor = const Color(0xFFF2EAE0);
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        norm,
        style: GoogleFonts.inter(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          color: textColor,
        ),
      ),
    );
  }
}

/// Reusable money amount with restrained coral styling for returns.
class MoneyAmount extends StatelessWidget {
  const MoneyAmount({
    super.key,
    this.amount,
    this.amountMinor,
    this.currencyCode = 'INR',
    this.isReturn = false,
    bool? isNegative,
    this.fontSize = 13,
    this.fontWeight = FontWeight.w700,
    this.style,
  }) : isReturnEffective = isNegative ?? isReturn;

  final double? amount;
  final int? amountMinor;
  final String currencyCode;
  final bool isReturn;
  final bool isReturnEffective;
  final double fontSize;
  final FontWeight fontWeight;
  final TextStyle? style;

  static String format(
    double val, {
    String currencyCode = 'INR',
    bool isReturn = false,
  }) {
    final symbol = currencyCode == 'USD'
        ? '\$'
        : (currencyCode == 'GBP' ? '£' : (currencyCode == 'EUR' ? '€' : '₹'));
    final absVal = val.abs();
    final formatted = absVal.toStringAsFixed(
      absVal.truncateToDouble() == absVal ? 0 : 2,
    );
    return isReturn ? '-$symbol$formatted' : '$symbol$formatted';
  }

  @override
  Widget build(BuildContext context) {
    final val = amount ?? ((amountMinor ?? 0) / 100.0);
    final text = format(
      val,
      currencyCode: currencyCode,
      isReturn: isReturnEffective,
    );

    final defaultStyle = GoogleFonts.inter(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: isReturnEffective
          ? const Color(0xFFC2410C)
          : const Color(0xFF1E1C1A),
    );

    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style != null
          ? style!.copyWith(
              color: isReturnEffective
                  ? const Color(0xFFC2410C)
                  : (style!.color ?? const Color(0xFF1E1C1A)),
            )
          : defaultStyle,
    );
  }
}

/// Rich product & variant thumbnail preview used across tables and modals.
class ProductVariantPreview extends StatelessWidget {
  const ProductVariantPreview({
    super.key,
    this.imageUrl,
    required this.productName,
    this.variantTitle,
    this.sku,
    this.quantity,
    this.moreCount = 0,
    this.isReturn = false,
    this.imageSize = 36,
  });

  final String? imageUrl;
  final String productName;
  final String? variantTitle;
  final String? sku;
  final int? quantity;
  final int moreCount;
  final bool isReturn;
  final double imageSize;

  @override
  Widget build(BuildContext context) {
    final vText = (variantTitle != null && variantTitle!.isNotEmpty)
        ? variantTitle!
        : ((sku != null && sku!.isNotEmpty) ? 'SKU: $sku' : '');

    final countSuffix = quantity != null && quantity! > 0
        ? (isReturn ? ' • Returned ×$quantity' : ' • ×$quantity')
        : '';

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Container(
            width: imageSize,
            height: imageSize,
            decoration: BoxDecoration(
              color: const Color(0xFFF5EFE6),
              border: Border.all(color: const Color(0xFFE8DFD3)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: SafeImage(
              source: imageUrl,
              fit: BoxFit.cover,
              fallback: Icon(
                Icons.inventory_2_outlined,
                size: imageSize * 0.5,
                color: const Color(0xFFBA8A55),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      productName.isNotEmpty ? productName : 'Item',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                  ),
                  if (moreCount > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 1.5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF2EAE0),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '+$moreCount more',
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6E6457),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              if (vText.isNotEmpty || countSuffix.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  '$vText$countSuffix',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Redesigned canonical Return Details modal for ThreadStock.
class ReturnDetailsDialog extends StatelessWidget {
  const ReturnDetailsDialog({
    super.key,
    required this.saleReturn,
    this.imagesMap = const {},
    this.onViewOriginalSale,
  });

  final SaleReturn saleReturn;
  final Map<String, String> imagesMap;
  final VoidCallback? onViewOriginalSale;

  static Future<void> show(
    BuildContext context, {
    required SaleReturn saleReturn,
    Map<String, String> imagesMap = const {},
    VoidCallback? onViewOriginalSale,
  }) async {
    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => ReturnDetailsDialog(
        saleReturn: saleReturn,
        imagesMap: imagesMap,
        onViewOriginalSale: onViewOriginalSale,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = saleReturn.currencyCode;
    final refundTotalFormatted = MoneyAmount.format(
      saleReturn.totalMinor / 100.0,
      currencyCode: currency,
    );

    // Calculate subtotal and tax splits from stored lines or return totals
    final subtotalMinor = saleReturn.lines.fold<int>(
      0,
      (sum, l) => sum + (l.totalMinor - l.taxMinor),
    );
    final taxMinor = saleReturn.lines.fold<int>(
      0,
      (sum, l) => sum + l.taxMinor,
    );
    final cgstMinor = taxMinor > 0 ? (taxMinor ~/ 2) : 0;
    final sgstMinor = taxMinor > 0 ? (taxMinor - cgstMinor) : 0;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: Center(
        child: Container(
          width: 580,
          constraints: const BoxConstraints(maxHeight: 740),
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
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 20, 20, 16),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFBEAE8),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        Icons.keyboard_return_rounded,
                        size: 20,
                        color: Color(0xFFC2410C),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Return ${saleReturn.number}',
                                  style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 10),
                              TransactionStatusBadge(status: saleReturn.status),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            DateFormat(
                              'MMM d, yyyy • h:mm a',
                            ).format(saleReturn.createdAt.toLocal()),
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: const Color(0xFF7E766B),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, size: 20),
                      color: const Color(0xFF8E7F72),
                      onPressed: () => Navigator.of(context).pop(),
                      splashRadius: 20,
                    ),
                  ],
                ),
              ),
              const Divider(color: Color(0xFFEDE5DA), height: 1),

              // Scrollable Body
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Key Information Grid
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFEDE5DA)),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _buildMetaCol(
                                    'ORIGINAL SALE',
                                    saleReturn.saleNumber.isNotEmpty
                                        ? saleReturn.saleNumber
                                        : '—',
                                    isHighlight: true,
                                  ),
                                ),
                                Expanded(
                                  child: _buildMetaCol(
                                    'CUSTOMER',
                                    saleReturn.customer.isNotEmpty
                                        ? saleReturn.customer
                                        : 'Walk-in',
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: _buildMetaCol(
                                    'LOCATION',
                                    saleReturn.location.isNotEmpty
                                        ? saleReturn.location
                                        : '—',
                                  ),
                                ),
                                Expanded(
                                  child: _buildMetaCol(
                                    'REASON',
                                    saleReturn.reason.isNotEmpty
                                        ? saleReturn.reason
                                        : 'Customer Return',
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Returned Items
                      Text(
                        'RETURNED ITEMS (${saleReturn.lines.length})',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8A8275),
                          letterSpacing: 0.5,
                        ),
                      ),
                      const SizedBox(height: 8),

                      Container(
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFEDE5DA)),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: saleReturn.lines.length,
                          separatorBuilder: (_, _) => const Divider(
                            color: Color(0xFFF1EAE0),
                            height: 1,
                          ),
                          itemBuilder: (context, idx) {
                            final line = saleReturn.lines[idx];
                            final item = line.originalItem;
                            final prodName = item.productNameSnapshot.isNotEmpty
                                ? item.productNameSnapshot
                                : 'Product Item';
                            final varTitle = item.variantTitleSnapshot ?? '';
                            final sku = item.skuSnapshot;
                            final imgUrl =
                                imagesMap[item.productId] ??
                                imagesMap[line.variantId];

                            final conditionLabel =
                                switch (line.restockCondition) {
                                  'available' => 'Return to Stock',
                                  'damaged' => 'Damaged',
                                  _ => 'Do Not Restock',
                                };

                            final linePrice = MoneyAmount.format(
                              line.totalMinor / 100.0,
                              currencyCode: currency,
                            );

                            return Padding(
                              padding: const EdgeInsets.all(12),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(6),
                                    child: Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF5EFE6),
                                        border: Border.all(
                                          color: const Color(0xFFE8DFD3),
                                        ),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: SafeImage(
                                        source: imgUrl,
                                        fit: BoxFit.cover,
                                        fallback: const Icon(
                                          Icons.inventory_2_outlined,
                                          size: 22,
                                          color: Color(0xFFBA8A55),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          prodName,
                                          style: GoogleFonts.inter(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: const Color(0xFF1E1C1A),
                                          ),
                                        ),
                                        if (varTitle.isNotEmpty) ...[
                                          const SizedBox(height: 1),
                                          Text(
                                            varTitle,
                                            style: GoogleFonts.inter(
                                              fontSize: 12,
                                              color: const Color(0xFF5E574E),
                                            ),
                                          ),
                                        ],
                                        if (sku.isNotEmpty) ...[
                                          const SizedBox(height: 1),
                                          Text(
                                            'SKU $sku',
                                            style: GoogleFonts.inter(
                                              fontSize: 11,
                                              color: const Color(0xFF8A8275),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: const Color(0xFFF2EAE0),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                'Qty returned ${line.quantity}',
                                                style: GoogleFonts.inter(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: const Color(
                                                    0xFF4A443C,
                                                  ),
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 6,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color:
                                                    line.restockCondition ==
                                                        'available'
                                                    ? const Color(0xFFE9F6EE)
                                                    : const Color(0xFFFEF3C7),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                conditionLabel,
                                                style: GoogleFonts.inter(
                                                  fontSize: 10.5,
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      line.restockCondition ==
                                                          'available'
                                                      ? const Color(0xFF1F7A46)
                                                      : const Color(0xFFB45309),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Text(
                                    linePrice,
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      color: const Color(0xFFC2410C),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Financial Summary
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFFEDE5DA)),
                        ),
                        child: Column(
                          children: [
                            _buildSummaryRow(
                              'Refund subtotal',
                              MoneyAmount.format(
                                (subtotalMinor > 0
                                        ? subtotalMinor
                                        : saleReturn.totalMinor) /
                                    100.0,
                                currencyCode: currency,
                              ),
                            ),
                            if (taxMinor > 0) ...[
                              const SizedBox(height: 8),
                              _buildSummaryRow(
                                'Refunded CGST',
                                MoneyAmount.format(
                                  cgstMinor / 100.0,
                                  currencyCode: currency,
                                ),
                              ),
                              const SizedBox(height: 8),
                              _buildSummaryRow(
                                'Refunded SGST',
                                MoneyAmount.format(
                                  sgstMinor / 100.0,
                                  currencyCode: currency,
                                ),
                              ),
                            ],
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 8),
                              child: Divider(
                                color: Color(0xFFF1EAE0),
                                height: 1,
                              ),
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Refund total',
                                  style: GoogleFonts.inter(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                ),
                                Text(
                                  refundTotalFormatted,
                                  style: GoogleFonts.inter(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                    color: const Color(0xFFC2410C),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Informational note (Requirement 10)
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF8F3),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFFDE6D2)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(
                              Icons.info_outline_rounded,
                              size: 16,
                              color: Color(0xFFC2410C),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Refund $refundTotalFormatted recorded to original payment method.\nNo external payment-provider refund is issued automatically.',
                                style: GoogleFonts.inter(
                                  fontSize: 11.5,
                                  color: const Color(0xFF9A3412),
                                  height: 1.35,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              const Divider(color: Color(0xFFEDE5DA), height: 1),

              // Actions (Requirement 11)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 14,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (onViewOriginalSale != null ||
                        saleReturn.saleNumber.isNotEmpty)
                      OutlinedButton(
                        onPressed: () {
                          Navigator.of(context).pop();
                          if (onViewOriginalSale != null) {
                            onViewOriginalSale!();
                          }
                        },
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF1E1C1A),
                          side: const BorderSide(color: Color(0xFFD4C8B8)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                        ),
                        child: Text(
                          'View Original Sale',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1E1C1A),
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                      ),
                      child: Text(
                        'Close',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMetaCol(String label, String value, {bool isHighlight = false}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF8A8275),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: isHighlight ? FontWeight.w700 : FontWeight.w500,
            color: const Color(0xFF1E1C1A),
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF5E574E),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF1E1C1A),
          ),
        ),
      ],
    );
  }
}
