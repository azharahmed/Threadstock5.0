import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../inventory/data/product_media_repository.dart';
import '../../domain/models/sale_return.dart';
import 'sales_ui_components.dart';

class SaleReturnsTable extends StatelessWidget {
  const SaleReturnsTable({
    super.key,
    required this.returns,
    required this.loading,
    required this.onRetry,
    this.error,
    this.search = '',
    this.imagesMap = const {},
    this.onViewOriginalSale,
  });

  final List<SaleReturn> returns;
  final bool loading;
  final String? error;
  final String search;
  final Map<String, String> imagesMap;
  final void Function(String saleId)? onViewOriginalSale;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Color(0xFFBA8A55),
          ),
        ),
      );
    }

    if (error != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "We couldn't load returns.",
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E293B),
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: onRetry,
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF8D6433),
                  side: const BorderSide(color: Color(0xFFE5DACD)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }

    final query = search.trim().toLowerCase();
    final rows = returns.where((r) {
      if (query.isEmpty) return true;
      final matchMeta =
          '${r.number} ${r.saleNumber} ${r.customer} ${r.location}'
              .toLowerCase();
      if (matchMeta.contains(query)) return true;
      for (final line in r.lines) {
        final it = line.originalItem;
        if (it.productNameSnapshot.toLowerCase().contains(query) ||
            (it.variantTitleSnapshot?.toLowerCase().contains(query) ?? false) ||
            it.skuSnapshot.toLowerCase().contains(query)) {
          return true;
        }
      }
      return false;
    }).toList();

    if (rows.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: Color(0xFFFBEAE8),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.keyboard_return_rounded,
                  size: 24,
                  color: Color(0xFFC2410C),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'No return records found',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF1E1C1A),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                query.isEmpty
                    ? 'Completed customer returns and exchanges will appear here.'
                    : 'No returns match your search query "$search".',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF7E766B),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, tableConstraints) {
        const minWidth = 980.0;
        final targetWidth = tableConstraints.maxWidth > minWidth
            ? tableConstraints.maxWidth
            : minWidth;

        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: targetWidth,
            child: Column(
              children: [
                // Table Header
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFFFAF7F2),
                    border: Border(
                      bottom: BorderSide(color: Color(0xFFEDE5DA), width: 1.0),
                    ),
                  ),
                  child: Row(
                    children: [
                      _buildTh('Return', flex: 3),
                      _buildTh('Original Sale', flex: 2),
                      _buildTh('Customer', flex: 2),
                      _buildTh('Returned Items', flex: 5),
                      _buildTh('Location', flex: 2),
                      _buildTh('Refund', flex: 2),
                      _buildTh('Status', flex: 2),
                      _buildTh('Time', flex: 2),
                      const SizedBox(
                        width: 44,
                        child: Center(
                          child: Text(
                            'Action',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF8A8275),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 14), // 14px right padding
                    ],
                  ),
                ),

                // Table Rows
                for (final record in rows) _buildReturnRow(context, record),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTh(String title, {required int flex}) {
    return Expanded(
      flex: flex,
      child: Text(
        title,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF8A8275),
          letterSpacing: 0.2,
        ),
      ),
    );
  }

  Widget _buildReturnRow(BuildContext context, SaleReturn record) {
    String prodName = 'Returned Item';
    String? varTitle;
    String? sku;
    int qty = record.quantity;
    String? imgUrl;

    if (record.lines.isNotEmpty) {
      final firstLine = record.lines.first;
      final orig = firstLine.originalItem;
      prodName = orig.productNameSnapshot.isNotEmpty
          ? orig.productNameSnapshot
          : 'Returned Item';
      varTitle = orig.variantTitleSnapshot;
      sku = orig.skuSnapshot;
      qty = firstLine.quantity;

      final pid = orig.productId;
      if (pid != null && pid.isNotEmpty) {
        imgUrl = imagesMap[pid];
        if (imgUrl == null || imgUrl.isEmpty) {
          final local = ProductMediaRepository.instance.getMediaForProduct(pid);
          if (local.isNotEmpty) {
            imgUrl = local.first.remoteUrl ?? local.first.storagePath;
          }
        }
      }
    }

    final dateFormat = DateFormat('MMM d, yyyy • h:mm a');
    final formattedTime = dateFormat.format(record.createdAt.toLocal());

    return Material(
      color: Colors.white,
      child: InkWell(
        hoverColor: const Color(0xFFFAF7F2),
        onTap: () {
          ReturnDetailsDialog.show(
            context,
            saleReturn: record,
            imagesMap: imagesMap,
            onViewOriginalSale: () {
              if (onViewOriginalSale != null && record.saleId.isNotEmpty) {
                onViewOriginalSale!(record.saleId);
              }
            },
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: const BoxDecoration(
            border: Border(
              bottom: BorderSide(color: Color(0xFFF1EAE0), width: 1.0),
            ),
          ),
          child: Row(
            children: [
              // 1. Return
              Expanded(
                flex: 3,
                child: Row(
                  children: [
                    const Icon(
                      Icons.keyboard_return_rounded,
                      size: 14,
                      color: Color(0xFFC2410C),
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        record.number,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFC2410C),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // 2. Original Sale
              Expanded(
                flex: 2,
                child: Text(
                  record.saleNumber.isNotEmpty ? record.saleNumber : '—',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
              ),

              // 3. Customer
              Expanded(
                flex: 2,
                child: Text(
                  record.customer.isNotEmpty ? record.customer : 'Walk-in',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF2A2520),
                  ),
                ),
              ),

              // 4. Returned Items
              Expanded(
                flex: 5,
                child: ProductVariantPreview(
                  imageUrl: imgUrl,
                  productName: prodName,
                  variantTitle: varTitle,
                  sku: sku,
                  quantity: qty,
                  moreCount: record.lines.length > 1
                      ? record.lines.length - 1
                      : 0,
                  isReturn: true,
                ),
              ),

              // 5. Location
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.storefront_outlined,
                        size: 13,
                        color: Color(0xFFBA8A55),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          record.location,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF4A443C),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 6. Refund
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: MoneyAmount(
                    amountMinor: record.totalMinor,
                    currencyCode: record.currencyCode,
                    isReturn: true,
                  ),
                ),
              ),

              // 7. Status
              Expanded(
                flex: 2,
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TransactionStatusBadge(status: record.status),
                ),
              ),

              // 8. Time
              Expanded(
                flex: 2,
                child: Text(
                  formattedTime,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF7E766B),
                  ),
                ),
              ),

              // 9. Dedicated Trailing Action
              const Padding(
                padding: EdgeInsets.only(right: 14),
                child: SizedBox(
                  width: 44,
                  child: Center(
                    child: Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: Color(0xFF8A8275),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
