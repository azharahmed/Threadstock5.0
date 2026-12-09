// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:threadstock/core/auth/authorization_service.dart';

/// Clean, compact Quick Actions widget for high-frequency operations.
class QuickActionsWidget extends StatelessWidget {
  final VoidCallback? onNewSale;
  final VoidCallback? onAddProduct;
  final VoidCallback? onAdjustStock;
  final VoidCallback? onCreatePO;
  final VoidCallback? onCreateTransfer;
  final VoidCallback? onAddCustomer;

  const QuickActionsWidget({
    super.key,
    this.onNewSale,
    this.onAddProduct,
    this.onAdjustStock,
    this.onCreatePO,
    this.onCreateTransfer,
    this.onAddCustomer,
  });

  @override
  Widget build(BuildContext context) {
    final auth = AuthorizationService.instance;
    final isOwner = auth.isOwner || (auth.roleName?.toLowerCase() == 'owner');
    final canNewSale = isOwner || auth.can('sales.create');
    final canAddProduct =
        isOwner || auth.can('inventory.manage') || auth.can('inventory.view');
    final canAdjustStock =
        isOwner || auth.can('inventory.adjust') || auth.can('inventory.manage');
    final canCreatePO =
        isOwner || auth.can('purchasing.manage') || auth.can('purchasing.create');
    final canCreateTransfer =
        isOwner || auth.can('transfers.manage') || auth.can('transfers.create');
    final canAddCustomer =
        isOwner || auth.can('customers.manage') || auth.can('customers.view');

    return Container(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFFFBF8F4),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE5DACD)),
                ),
                child: const Icon(
                  Icons.flash_on_rounded,
                  size: 18,
                  color: Color(0xFFBA8A55),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Quick Actions',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      'Frequent daily operations',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF6B7280),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Actions Grid
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _buildActionButton(
                label: 'New Sale',
                icon: Icons.point_of_sale_rounded,
                color: const Color(0xFF059669),
                bgColor: const Color(0xFFD1FAE5),
                onTap: canNewSale ? onNewSale : null,
                disabledReason: 'Requires sales permissions',
              ),
              _buildActionButton(
                label: 'Add Product',
                icon: Icons.add_box_outlined,
                color: const Color(0xFF2563EB),
                bgColor: const Color(0xFFDBEAFE),
                onTap: canAddProduct ? onAddProduct : null,
                disabledReason: 'Requires inventory permissions',
              ),
              _buildActionButton(
                label: 'Adjust Stock',
                icon: Icons.tune_rounded,
                color: const Color(0xFFD97706),
                bgColor: const Color(0xFFFEF3C7),
                onTap: canAdjustStock ? onAdjustStock : null,
                disabledReason: 'Requires stock adjustment permissions',
              ),
              _buildActionButton(
                label: 'Create PO',
                icon: Icons.receipt_long_outlined,
                color: const Color(0xFF7C3AED),
                bgColor: const Color(0xFFEDE9FE),
                onTap: canCreatePO ? onCreatePO : null,
                disabledReason: 'Requires purchasing permissions',
              ),
              _buildActionButton(
                label: 'Transfer',
                icon: Icons.local_shipping_outlined,
                color: const Color(0xFF0284C7),
                bgColor: const Color(0xFFE0F2FE),
                onTap: canCreateTransfer ? onCreateTransfer : null,
                disabledReason: 'Requires transfer permissions',
              ),
              _buildActionButton(
                label: 'Add Customer',
                icon: Icons.person_add_outlined,
                color: const Color(0xFF4B5563),
                bgColor: const Color(0xFFF3F4F6),
                onTap: canAddCustomer ? onAddCustomer : null,
                disabledReason: 'Requires customer permissions',
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionButton({
    required String label,
    required IconData icon,
    required Color color,
    required Color bgColor,
    VoidCallback? onTap,
    String? disabledReason,
  }) {
    final isDisabled = onTap == null;
    Widget button = Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        mouseCursor: isDisabled
            ? SystemMouseCursors.forbidden
            : SystemMouseCursors.click,
        borderRadius: BorderRadius.circular(8),
        child: Opacity(
          opacity: isDisabled ? 0.45 : 1.0,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: isDisabled
                  ? const Color(0xFFF3F4F6)
                  : const Color(0xFFFAF7F2).withOpacity(0.5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: isDisabled
                    ? const Color(0xFFE5E7EB)
                    : const Color(0xFFE5DACD).withOpacity(0.6),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: isDisabled ? const Color(0xFFE5E7EB) : bgColor,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Icon(
                    icon,
                    size: 14,
                    color: isDisabled ? const Color(0xFF9CA3AF) : color,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: isDisabled
                        ? const Color(0xFF9CA3AF)
                        : const Color(0xFF374151),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (isDisabled && disabledReason != null) {
      return Tooltip(
        message: disabledReason,
        child: button,
      );
    }
    return button;
  }
}
