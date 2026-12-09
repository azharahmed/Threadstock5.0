// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../settings_page.dart';

extension _SettingsBilling on _SettingsPageState {
  Widget _buildBillingPanel() {
    final hasBillingEmail = _billingContactEmail.trim().isNotEmpty;
    return _buildCard(
      icon: Icons.receipt_long_outlined,
      title: 'Billing & Invoicing',
      subtitle:
          'Online billing provider integration and automated statements for this workspace.',
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 8),
          child: _buildSettingsInfoNotice(
            'Online subscription billing, payment instruments, corporate GSTIN invoicing, and past statements are not yet connected to a live billing provider.',
          ),
        ),
        _buildSettingRow(
          title: 'Payment Method',
          subtitle:
              'No payment method on file — live billing provider is not yet connected.',
          control: _buildReadOnlyPill('Not connected'),
        ),
        _buildDivider(),
        _buildSettingRow(
          title: 'Billing Contact Email',
          subtitle: hasBillingEmail
              ? '$_billingContactEmail (Saved locally on this device)'
              : 'Not configured (Saved locally on this device)',
          control: OutlinedButton(
            onPressed: _showEditBillingEmailDialog,
            style: OutlinedButton.styleFrom(
              foregroundColor: const Color(0xFF1E1C1A),
              side: const BorderSide(color: Color(0xFFDECDB9)),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Text(hasBillingEmail ? 'Edit Email' : 'Set Email'),
          ),
        ),
        _buildDivider(),
        _buildSettingRow(
          title: 'Invoices & Statements',
          subtitle: 'No billing statements are recorded for this workspace.',
          control: _buildReadOnlyPill('Unavailable'),
        ),
      ],
    );
  }
}
