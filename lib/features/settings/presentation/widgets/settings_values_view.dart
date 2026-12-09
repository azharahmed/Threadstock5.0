import 'package:flutter/material.dart';

import '../../../../core/logging/app_logger.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/widgets/threadstock_page_header.dart';
import '../../data/business_profile_repository.dart';
import '../../data/team_roles_repository.dart';
import 'settings_read_scope.dart';

enum SettingsValues {
  taxes,
  documents,
  security,
  audit,
  dataRetention,
  purchasingDefaults,
  transferSettings,
  importExport,
  apiWebhooks,
  syncQueue,
  inventoryRules,
  barcodePrinting,
  notifications,
  integrations,
  shopifyConnector,
  salesChannels,
  posChannel,
  paymentsGateway,
  receiptPos,
  pricingPromotions,
}

class SettingsValuesView extends StatefulWidget {
  const SettingsValuesView(
    this.section, {
    this.onBackToSettings,
    super.key,
  });

  final SettingsValues section;
  final VoidCallback? onBackToSettings;

  @override
  State<SettingsValuesView> createState() => _SettingsValuesViewState();
}

class _SettingsValuesViewState extends State<SettingsValuesView>
    with SettingsReadScope<SettingsValuesView> {
  bool _loading = false;
  bool _failed = false;
  Map<String, dynamic> _taxes = const {};
  List<AuthAuditEvent> _events = const [];

  @override
  void initState() {
    super.initState();
    reloadSettingsScope();
  }

  @override
  void didUpdateWidget(covariant SettingsValuesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.section != widget.section) reloadSettingsScope();
  }

  @override
  Future<void> reloadSettingsScope() async {
    final revision = beginSettingsRead();
    final section = widget.section;
    final bizId = settingsBusinessId;
    setState(() {
      _failed = false;
      _loading =
          bizId != null &&
          (section == SettingsValues.taxes || section == SettingsValues.audit);
      _taxes = const {};
      _events = const [];
    });
    if (!_loading || bizId == null) return;
    try {
      final taxes = section == SettingsValues.taxes
          ? await BusinessProfileRepository().loadProfile(businessId: bizId)
          : null;
      final events = section == SettingsValues.audit
          ? await TeamRolesRepository.instance.getAuditEvents(businessId: bizId)
          : const <AuthAuditEvent>[];
      if (!isCurrentSettingsRead(revision)) return;
      setState(() {
        _taxes =
            taxes?['verified_tax_settings'] as Map<String, dynamic>? ??
            const {};
        _failed = taxes?['profile_read_status'] == 'unavailable';
        _events = events;
        _loading = false;
      });
    } catch (error, stackTrace) {
      AppLogger.warn(
        'SettingsValuesView',
        'Failed loading settings section ${section.name}',
        error: error,
        stackTrace: stackTrace,
      );
      if (!isCurrentSettingsRead(revision)) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = switch (widget.section) {
      SettingsValues.taxes => 'Taxes & Currency',
      SettingsValues.documents => 'Document Settings',
      SettingsValues.security => 'Security & Authentication',
      SettingsValues.audit => 'System Audit Log',
      SettingsValues.dataRetention => 'Data Retention & Privacy',
      SettingsValues.purchasingDefaults => 'Purchasing Defaults',
      SettingsValues.transferSettings => 'Transfer Settings',
      SettingsValues.importExport => 'Import / Export Center',
      SettingsValues.apiWebhooks => 'API & Webhooks',
      SettingsValues.syncQueue => 'Integration Sync Queue',
      SettingsValues.inventoryRules => 'Inventory Rules',
      SettingsValues.barcodePrinting => 'Barcode & Printing',
      SettingsValues.notifications => 'Notification Preferences',
      SettingsValues.integrations => 'Integrations',
      SettingsValues.shopifyConnector => 'Shopify Connector',
      SettingsValues.salesChannels => 'Sales Channels',
      SettingsValues.posChannel => 'In-Store POS Channel',
      SettingsValues.paymentsGateway => 'Payments & Gateway',
      SettingsValues.receiptPos => 'Receipt & POS Settings',
      SettingsValues.pricingPromotions => 'Pricing & Promotions',
    };
    final registration = _taxes['gst_registered'];
    return DesktopContentConstraint(
      child: ListView(
        children: [
          if (widget.onBackToSettings != null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: widget.onBackToSettings,
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: const Text('Back to Settings'),
              ),
            ),
          ThreadStockPageHeader(title: title),
          const SizedBox(height: 16),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_failed) ...[
            Text('Could not load $title.'),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed: reloadSettingsScope,
                child: const Text('Retry'),
              ),
            ),
          ] else if (settingsBusinessId == null)
            const Text('Select a business to view these settings.')
          else
            ...switch (widget.section) {
              SettingsValues.taxes => [
                _value('Primary currency', _taxes['currency']),
                _value('Registered country', _taxes['country']),
                _value('Tax system', _taxes['tax_system']),
                _value(
                  'GST registration',
                  registration is bool
                      ? (registration ? 'Registered' : 'Not registered')
                      : null,
                ),
                _value('GSTIN', _taxes['gstin']),
                _value('Currency formatting and tax overrides', null),
              ],
              SettingsValues.documents => [
                _value('Document sequence settings', null),
                _value('Document templates', null),
              ],
              SettingsValues.security => [
                _value('Workspace authentication and session policies', null),
              ],
              SettingsValues.audit => [
                const Text(
                  'This view covers authorization activity. Other system activity is unavailable.',
                ),
                if (_events.isEmpty)
                  const ListTile(
                    title: Text('No authorization events recorded.'),
                  ),
                for (final event in _events)
                  ListTile(
                    title: Text(event.eventType),
                    subtitle: Text(
                      [
                        event.actorName,
                        event.roleName,
                        event.createdAt.toLocal().toString(),
                      ].where((value) => value.isNotEmpty).join(' · '),
                    ),
                  ),
              ],
              SettingsValues.dataRetention => _comingSoonItems(
                'Data retention policies and automated archive schedules are not yet configured for this workspace.',
                ['Retention windows', 'Export & erasure requests'],
              ),
              SettingsValues.purchasingDefaults => _comingSoonItems(
                'Workspace purchasing defaults and PO approval thresholds are not yet configured.',
                ['Default payment terms', 'Receiving tolerances & approval rules'],
              ),
              SettingsValues.transferSettings => _comingSoonItems(
                'Stock transfer defaults and transit-time preferences are not yet configured.',
                ['Default transit SLA', 'Transfer receiving rules'],
              ),
              SettingsValues.importExport => _comingSoonItems(
                'Scheduled import/export center jobs are not yet configured here. Use Inventory > Import CSV/Excel for live catalog imports.',
                ['Scheduled exports', 'Import history archive'],
              ),
              SettingsValues.apiWebhooks => _comingSoonItems(
                'Workspace API keys and outbound webhooks are not yet enabled for this workspace.',
                ['API key management', 'Outbound webhook endpoints'],
              ),
              SettingsValues.syncQueue => _comingSoonItems(
                'External integration sync monitoring is unavailable until an external channel is connected.',
                ['Integration sync queue', 'Retry schedule'],
              ),
              SettingsValues.inventoryRules => _comingSoonItems(
                'Global inventory rule templates are not yet configured here. Use Automations to configure live low-stock rules.',
                ['Global threshold defaults', 'Automated replenishment templates'],
              ),
              SettingsValues.barcodePrinting => _comingSoonItems(
                'Barcode label printer templates and hardware profiles are not yet configured for this workspace.',
                ['Label templates', 'Connected thermal printers'],
              ),
              SettingsValues.notifications => _comingSoonItems(
                'Workspace notification channel routing (email, SMS, Slack) is not yet configured.',
                ['Low-stock alerts', 'Operational digests'],
              ),
              SettingsValues.integrations => _comingSoonItems(
                'Third-party e-commerce, courier, and accounting connectors are not yet connected for this workspace.',
                ['E-commerce channels', 'Accounting & logistics connectors'],
              ),
              SettingsValues.shopifyConnector => _comingSoonItems(
                'The Shopify connector is not yet enabled for this workspace.',
                ['Store connection', 'Bidirectional catalog & stock sync'],
              ),
              SettingsValues.salesChannels => _comingSoonItems(
                'Multi-channel storefront configuration is not yet enabled. In-store POS checkout is active under Sales.',
                ['Online storefronts', 'Marketplace listings'],
              ),
              SettingsValues.posChannel => _comingSoonItems(
                'Advanced POS terminal hardware presets are not yet configured. Active store checkout runs under Sales > New Sale.',
                ['Receipt hardware profiles', 'Cash drawer policies'],
              ),
              SettingsValues.paymentsGateway => _comingSoonItems(
                'External payment gateway integrations (card terminals, UPI links, online gateways) are not yet connected for this workspace. Manual tender recording is active under Sales > New Sale.',
                ['Connected payment gateways', 'Settlement & payout rules'],
              ),
              SettingsValues.receiptPos => _comingSoonItems(
                'Custom receipt templates and POS hardware presets are not yet configured for this workspace.',
                ['Thermal receipt layout', 'Register print rules'],
              ),
              SettingsValues.pricingPromotions => _comingSoonItems(
                'Automated campaign promotions and multi-tier price lists are not yet configured. Line-item discounts can be applied during checkout under Sales > New Sale.',
                ['Price lists & markdown schedules', 'Coupon & promotion rules'],
              ),
            },
        ],
      ),
    );
  }

  List<Widget> _comingSoonItems(String notice, List<String> items) => [
    Container(
      padding: const EdgeInsets.all(14),
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF6F0),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE5D8C6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 18,
            color: Color(0xFF9E7744),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              notice,
              style: const TextStyle(
                fontSize: 13,
                color: Color(0xFF5A4E42),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    ),
    for (final item in items) _value(item, 'Not yet configured'),
  ];

  Widget _value(String title, Object? value) => ListTile(
    title: Text(title),
    subtitle: Text(
      value == null || value.toString().trim().isEmpty
          ? 'Unavailable'
          : value.toString(),
    ),
  );
}
