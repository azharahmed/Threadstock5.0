// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../settings_page.dart';

extension _SettingsBilling on _SettingsPageState {
  TableRow _buildMatrixRow({
    required String capability,
    required String starter,
    required String professional,
    required String enterprise,
    bool isProBold = false,
    bool isLast = false,
  }) {
    return TableRow(
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: Color(0xFFEDE5DA), width: 1.0),
              ),
      ),
      children: [
        // Capabilities (Left)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Text(
            capability,
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF1E1C1A),
            ),
          ),
        ),

        // Starter (Center)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Center(
            child: Text(
              starter,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF5E574E),
              ),
            ),
          ),
        ),

        // Professional (Center - Highlighted column background)
        Container(
          color: const Color(0xFFFAF5EC),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Center(
            child: Text(
              professional,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: isProBold ? FontWeight.w700 : FontWeight.w500,
                color: const Color(0xFF161412),
              ),
            ),
          ),
        ),

        // Enterprise (Center)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
          child: Center(
            child: Text(
              enterprise,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF5E574E),
              ),
            ),
          ),
        ),
      ],
    );
  }

  // ========================================================
  // OTHER SUB-TABS (Clean and interactive)
  // ========================================================
  Widget _buildBillingPanel() {
    return _buildCard(
      icon: Icons.receipt_long_outlined,
      title: 'Billing & Invoicing',
      subtitle:
          'Manage payment instruments, corporate GSTIN, and past statements.',
      children: [
        _buildSettingRow(
          title: 'Payment Method',
          subtitle: 'Corporate Visa ending in •••• 4242 (Expires 08/29)',
          control: Text(
            'Primary Default',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF2E6B4B),
            ),
          ),
        ),
        _buildDivider(),
        _buildSettingRow(
          title: 'Billing Contact Email',
          subtitle: '$_billingContactEmail (Receives invoices and receipts)',
          control: OutlinedButton(
            onPressed: _showEditBillingEmailDialog,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF1E1C1A),
              side: const BorderSide(color: Color(0xFFDECDB9)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Edit Email'),
          ),
        ),
      ],
    );
  }
}
