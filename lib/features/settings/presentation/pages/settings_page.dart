// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../app/widgets/keyboard_shortcuts_dialog.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/config/app_preferences_service.dart';
import '../widgets/add_location_view.dart';
import '../widgets/business_profile_view.dart';
import '../widgets/locations_view.dart';
import '../widgets/roles_permissions_view.dart';
import '../widgets/settings_search_results_view.dart';
import '../widgets/system_settings_view.dart';
import '../widgets/team_access_view.dart';

import '../widgets/settings_values_view.dart';

part 'settings_parts/settings_widgets.dart';
part 'settings_parts/settings_billing.dart';
part 'settings_parts/settings_support_status.dart';
part 'settings_parts/settings_sections_and_controls.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    this.initialSection = 'system_settings',
    this.onSubNavChanged,
  });

  final String initialSection;
  final void Function(String title, String subtitle)? onSubNavChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  void _updateState(VoidCallback fn) => setState(fn);
  late String _currentSection;
  int _selectedNavIndex = 0;

  // Preferences: Appearance & Localization
  String _visualTheme = 'Light Theme';
  String _primaryLanguage = 'English (Global US)';
  String _dateFormat = 'DD/MM/YYYY';
  String _firstDayOfWeek = 'Monday';

  // Preferences: Operational Defaults
  String _defaultLandingDashboard = 'Global Executive Overview';
  bool _enableGuidedOnboarding = true;
  String _tableDensity = 'Compact Density';
  String _defaultRowsPerPage = '50 Items';
  bool _enableQuickKeyboardShortcuts = true;

  // Help & Support form state
  final TextEditingController _supportSubjectController =
      TextEditingController();
  String _selectedSupportCategory = 'Inventory Reconciliation & Auditing';
  final TextEditingController _supportDescController = TextEditingController();

  @override
  void dispose() {
    _supportSubjectController.dispose();
    _supportDescController.dispose();
    super.dispose();
  }

  final List<_SettingsNavItem> _navItems = const [
    _SettingsNavItem(label: 'Preferences', icon: Icons.grid_view_rounded),
    _SettingsNavItem(
      label: 'Subscription & Plan',
      icon: Icons.subtitles_outlined,
    ),
    _SettingsNavItem(label: 'Billing', icon: Icons.receipt_long_outlined),
    _SettingsNavItem(label: 'Help & Support', icon: Icons.help_outline_rounded),
    _SettingsNavItem(label: 'System Status', icon: Icons.show_chart_rounded),
  ];

  String _billingContactEmail = 'finance@threadstock.ai';

  @override
  void initState() {
    super.initState();
    _currentSection = widget.initialSection;
    final activeBizId =
        CurrentBusinessService.instance.currentBusinessId ?? 'default';
    _billingContactEmail = AppPreferencesService.instance
        .getBillingContactEmail(activeBizId);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_currentSection == 'settings_search' || _currentSection == 'search') {
        widget.onSubNavChanged?.call('Settings Search', '');
      } else if (_currentSection == 'system_settings' ||
          _currentSection == 'data_retention') {
        widget.onSubNavChanged?.call('System Settings', '');
      } else if (_currentSection == 'add_location') {
        widget.onSubNavChanged?.call(
          'Add Location',
          'Settings → Locations → Add Location',
        );
      } else if (_currentSection == 'locations') {
        widget.onSubNavChanged?.call('Locations', 'Settings > Locations');
      } else if (_currentSection == 'business_profile') {
        widget.onSubNavChanged?.call(
          'Business Profile',
          'Settings > Business Profile',
        );
      } else if (_currentSection == 'taxes_currency') {
        widget.onSubNavChanged?.call(
          'Taxes & Currency',
          'Manage your default currency, display formats, tax profiles, and calculation rules.',
        );
      } else if (_currentSection == 'documents_templates') {
        widget.onSubNavChanged?.call(
          'Document Settings',
          'Configure document formats, serial numbers, and brand elements for system-generated and external PDFs.',
        );
      } else if (_currentSection == 'team_directory') {
        widget.onSubNavChanged?.call(
          'Team & Access',
          'Manage your team, node allocations, and access permissions.',
        );
      } else if (_currentSection == 'roles_permissions') {
        widget.onSubNavChanged?.call(
          'Roles & Permissions',
          'Manage workspace roles, permissions and granular system capabilities.',
        );
      } else if (_currentSection == 'edit_role') {
        widget.onSubNavChanged?.call('Settings > Roles & Permissions', '');
      } else if (_currentSection == 'security_sso' ||
          _currentSection == 'security') {
        widget.onSubNavChanged?.call(
          'Settings > Security',
          'Enforce strong security policies, session handling and review active team session logs.',
        );
      } else if (_currentSection == 'sales_channels') {
        widget.onSubNavChanged?.call(
          'Settings > Sales Channels',
          'Connect, manage and configure active physical or digital checkout points of sale.',
        );
      } else if (_currentSection == 'pos_channel' ||
          _currentSection == 'instore_pos') {
        widget.onSubNavChanged?.call(
          'Settings > Sales Channels > In-Store POS',
          '',
        );
      } else if (_currentSection == 'integrations') {
        widget.onSubNavChanged?.call(
          'Settings > Integrations',
          'Link e-commerce channels, courier aggregators, and enterprise accounting software.',
        );
      } else if (_currentSection == 'shopify_connector' ||
          _currentSection == 'shopify') {
        widget.onSubNavChanged?.call(
          'Integrations > Shopify Connector',
          'Connect your Shopify store to sync products, inventory and orders with ThreadStock.',
        );
      } else if (_currentSection == 'notifications_schema' ||
          _currentSection == 'notification_settings' ||
          _currentSection == 'notifications') {
        widget.onSubNavChanged?.call(
          'Settings > Notification Settings',
          'Choose which alerts you wish to receive across each system channel.',
        );
      } else if (_currentSection == 'barcode_printing' ||
          _currentSection == 'barcode' ||
          _currentSection == 'printing') {
        widget.onSubNavChanged?.call(
          'Settings > Barcode & Printing',
          'Configure barcode settings, manage printers and customize label templates.',
        );
      } else if (_currentSection == 'inventory_rules' ||
          _currentSection == 'rules' ||
          _currentSection == 'stock_rules') {
        widget.onSubNavChanged?.call(
          'Settings > Inventory Rules',
          'Define stock thresholds, reorder logic, and additional inventory rules for your business.',
        );
      } else if (_currentSection == 'purchasing_defaults' ||
          _currentSection == 'purchasing' ||
          _currentSection == 'po_defaults') {
        widget.onSubNavChanged?.call(
          'Settings > Purchasing Defaults',
          'Configure buying, receiving and cost settings for your business.',
        );
      } else if (_currentSection == 'transfer_settings' ||
          _currentSection == 'transfer_defaults' ||
          _currentSection == 'transfers_schema') {
        widget.onSubNavChanged?.call(
          'Settings > Transfer Settings',
          'Configure stock transfer workflows, transit times and receiving preferences.',
        );
      } else if (_currentSection == 'import_export' ||
          _currentSection == 'import_export_studio' ||
          _currentSection == 'import_export_center') {
        widget.onSubNavChanged?.call(
          'Settings > Import / Export Center',
          'Import and export your business data with ease. Manage files, track history, and ensure data accuracy.',
        );
      } else if (_currentSection == 'api_webhooks' ||
          _currentSection == 'webhooks' ||
          _currentSection == 'api') {
        widget.onSubNavChanged?.call(
          'Settings > API & Webhooks',
          'Manage API access, configure webhooks, and integrate with external systems.',
        );
      } else if (_currentSection == 'audit_log' ||
          _currentSection == 'system_audit_log' ||
          _currentSection == 'activity_logs') {
        widget.onSubNavChanged?.call(
          'Settings > System Audit Log',
          'Track all system changes, user actions, and important events across ThreadStock.',
        );
      } else if (_currentSection == 'sync_queue' ||
          _currentSection == 'system_integration_sync' ||
          _currentSection == 'integration_sync') {
        widget.onSubNavChanged?.call(
          'Sync Queue > System Status > Sync',
          'Monitor real-time data flows between ThreadStock and connected external integrations.',
        );
      } else {
        _notifyNavChanged(0);
      }
    });
  }

  @override
  void didUpdateWidget(SettingsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      setState(() {
        _currentSection = widget.initialSection;
      });
    }
  }


  @override
  Widget build(BuildContext context) {
    if (_currentSection == 'settings_search' || _currentSection == 'search') {
      return SettingsSearchResultsView(
        searchQuery: 'tax',
        onClearSearch: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('System Settings', '');
        },
        onBrowseAllSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('System Settings', '');
        },
        onSelectSection: (sec) {
          setState(() {
            _currentSection = sec;
            if (sec == 'taxes_currency') {
              widget.onSubNavChanged?.call(
                'Taxes & Currency',
                'Manage your default currency, display formats, tax profiles, and calculation rules.',
              );
            } else if (sec == 'locations') {
              widget.onSubNavChanged?.call('Locations', 'Settings > Locations');
            } else if (sec == 'roles_permissions') {
              widget.onSubNavChanged?.call(
                'Roles & Permissions',
                'Manage workspace roles, permissions and granular system capabilities.',
              );
            } else if (sec == 'sales_channels') {
              widget.onSubNavChanged?.call(
                'Settings > Sales Channels',
                'Connect, manage and configure active physical or digital checkout points of sale.',
              );
            } else if (sec == 'general_settings' || sec == 'system_settings') {
              _currentSection = 'system_settings';
              widget.onSubNavChanged?.call('System Settings', '');
            } else if (sec == 'data_retention') {
              widget.onSubNavChanged?.call('System Settings', '');
            } else if (sec == 'integrations') {
              widget.onSubNavChanged?.call(
                'Settings > Integrations',
                'Link e-commerce channels, courier aggregators, and enterprise accounting software.',
              );
            }
          });
        },
      );
    }
    if (_currentSection == 'data_retention') {
      return SettingsValuesView(
        SettingsValues.dataRetention,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('System Settings', '');
        },
      );
    }
    if (_currentSection == 'system_settings') {
      return SystemSettingsView(
        onSelectSection: (section) {
          setState(() {
            _currentSection = section;
            if (section == 'preferences') {
              _selectedNavIndex = 0;
              _notifyNavChanged(0);
            } else if (section == 'subscription') {
              _selectedNavIndex = 1;
              _notifyNavChanged(1);
            } else if (section == 'billing') {
              _selectedNavIndex = 2;
              _notifyNavChanged(2);
            } else if (section == 'help') {
              _selectedNavIndex = 3;
              _notifyNavChanged(3);
            } else if (section == 'business_profile') {
              widget.onSubNavChanged?.call(
                'Business Profile',
                'Settings > Business Profile',
              );
            } else if (section == 'locations') {
              widget.onSubNavChanged?.call('Locations', 'Settings > Locations');
            } else if (section == 'add_location') {
              widget.onSubNavChanged?.call(
                'Add Location',
                'Settings → Locations → Add Location',
              );
            } else if (section == 'taxes_currency') {
              widget.onSubNavChanged?.call(
                'Taxes & Currency',
                'Manage your default currency, display formats, tax profiles, and calculation rules.',
              );
            } else if (section == 'documents_templates') {
              widget.onSubNavChanged?.call(
                'Document Settings',
                'Configure document formats, serial numbers, and brand elements for system-generated and external PDFs.',
              );
            } else if (section == 'team_directory') {
              widget.onSubNavChanged?.call(
                'Team & Access',
                'Manage your team, node allocations, and access permissions.',
              );
            } else if (section == 'roles_permissions') {
              widget.onSubNavChanged?.call(
                'Roles & Permissions',
                'Manage workspace roles, permissions and granular system capabilities.',
              );
            } else if (section == 'edit_role') {
              widget.onSubNavChanged?.call(
                'Settings > Roles & Permissions',
                '',
              );
            } else if (section == 'security_sso' || section == 'security') {
              widget.onSubNavChanged?.call(
                'Settings > Security',
                'Enforce strong security policies, session handling and review active team session logs.',
              );
            } else if (section == 'sales_channels') {
              widget.onSubNavChanged?.call(
                'Settings > Sales Channels',
                'Connect, manage and configure active physical or digital checkout points of sale.',
              );
            } else if (section == 'integrations') {
              widget.onSubNavChanged?.call(
                'Settings > Integrations',
                'Link e-commerce channels, courier aggregators, and enterprise accounting software.',
              );
            } else if (section == 'notifications_schema' ||
                section == 'notification_settings' ||
                section == 'notifications') {
              widget.onSubNavChanged?.call(
                'Settings > Notification Settings',
                'Choose which alerts you wish to receive across each system channel.',
              );
            } else if (section == 'barcode_printing' ||
                section == 'barcode' ||
                section == 'printing') {
              widget.onSubNavChanged?.call(
                'Settings > Barcode & Printing',
                'Configure barcode settings, manage printers and customize label templates.',
              );
            } else if (section == 'inventory_rules' ||
                section == 'rules' ||
                section == 'stock_rules') {
              widget.onSubNavChanged?.call(
                'Settings > Inventory Rules',
                'Define stock thresholds, reorder logic, and additional inventory rules for your business.',
              );
            } else if (section == 'purchasing_defaults' ||
                section == 'purchasing' ||
                section == 'po_defaults') {
              widget.onSubNavChanged?.call(
                'Settings > Purchasing Defaults',
                'Configure buying, receiving and cost settings for your business.',
              );
            } else if (section == 'transfer_settings' ||
                section == 'transfer_defaults' ||
                section == 'transfers_schema') {
              widget.onSubNavChanged?.call(
                'Settings > Transfer Settings',
                'Configure stock transfer workflows, transit times and receiving preferences.',
              );
            } else if (section == 'import_export' ||
                section == 'import_export_studio' ||
                section == 'import_export_center') {
              widget.onSubNavChanged?.call(
                'Settings > Import / Export Center',
                'Import and export your business data with ease. Manage files, track history, and ensure data accuracy.',
              );
            } else if (section == 'api_webhooks' ||
                section == 'webhooks' ||
                section == 'api') {
              widget.onSubNavChanged?.call(
                'Settings > API & Webhooks',
                'Manage API access, configure webhooks, and integrate with external systems.',
              );
            } else if (section == 'audit_log' ||
                section == 'system_audit_log' ||
                section == 'activity_logs') {
              widget.onSubNavChanged?.call(
                'Settings > System Audit Log',
                'Track all system changes, user actions, and important events across ThreadStock.',
              );
            } else if (section == 'sync_queue' ||
                section == 'system_integration_sync' ||
                section == 'integration_sync') {
              widget.onSubNavChanged?.call(
                'Sync Queue > System Status > Sync',
                'Monitor real-time data flows between ThreadStock and connected external integrations.',
              );
            }
          });
        },
      );
    }
    if (_currentSection == 'purchasing_defaults' ||
        _currentSection == 'purchasing' ||
        _currentSection == 'po_defaults') {
      return SettingsValuesView(
        SettingsValues.purchasingDefaults,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'transfer_settings' ||
        _currentSection == 'transfer_defaults' ||
        _currentSection == 'transfers_schema') {
      return SettingsValuesView(
        SettingsValues.transferSettings,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'import_export' ||
        _currentSection == 'import_export_studio' ||
        _currentSection == 'import_export_center') {
      return SettingsValuesView(
        SettingsValues.importExport,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'api_webhooks' ||
        _currentSection == 'webhooks' ||
        _currentSection == 'api') {
      return SettingsValuesView(
        SettingsValues.apiWebhooks,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'audit_log' ||
        _currentSection == 'system_audit_log' ||
        _currentSection == 'activity_logs') {
      return const SettingsValuesView(SettingsValues.audit);
    }

    if (_currentSection == 'sync_queue' ||
        _currentSection == 'system_integration_sync' ||
        _currentSection == 'integration_sync') {
      return SettingsValuesView(
        SettingsValues.syncQueue,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'inventory_rules' ||
        _currentSection == 'rules' ||
        _currentSection == 'stock_rules') {
      return SettingsValuesView(
        SettingsValues.inventoryRules,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'barcode_printing' ||
        _currentSection == 'barcode' ||
        _currentSection == 'printing') {
      return SettingsValuesView(
        SettingsValues.barcodePrinting,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'notifications_schema' ||
        _currentSection == 'notification_settings' ||
        _currentSection == 'notifications') {
      return SettingsValuesView(
        SettingsValues.notifications,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'integrations') {
      return SettingsValuesView(
        SettingsValues.integrations,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'shopify_connector' ||
        _currentSection == 'shopify') {
      return SettingsValuesView(
        SettingsValues.shopifyConnector,
        onBackToSettings: () {
          setState(() => _currentSection = 'integrations');
          widget.onSubNavChanged?.call(
            'Settings > Integrations',
            'Link e-commerce channels, courier aggregators, and enterprise accounting software.',
          );
        },
      );
    }
    if (_currentSection == 'sales_channels') {
      return SettingsValuesView(
        SettingsValues.salesChannels,
        onBackToSettings: () {
          setState(() => _currentSection = 'system_settings');
          widget.onSubNavChanged?.call('Settings', '');
        },
      );
    }
    if (_currentSection == 'pos_channel' || _currentSection == 'instore_pos') {
      return SettingsValuesView(
        SettingsValues.posChannel,
        onBackToSettings: () {
          setState(() => _currentSection = 'sales_channels');
          widget.onSubNavChanged?.call(
            'Settings > Sales Channels',
            'Connect, manage and configure active physical or digital checkout points of sale.',
          );
        },
      );
    }
    if (_currentSection == 'security_sso' || _currentSection == 'security') {
      return const SettingsValuesView(SettingsValues.security);
    }

    if (_currentSection == 'roles_permissions' ||
        _currentSection == 'edit_role') {
      return RolesPermissionsView(
        onSubNavChanged: (title, subtitle) {
          widget.onSubNavChanged?.call(title, subtitle);
        },
        onNavigateToSection: (section) {
          setState(() => _currentSection = section);
          if (section == 'team_directory') {
            widget.onSubNavChanged?.call(
              'Team Directory',
              'Manage your team members, roles and access across all locations.',
            );
          } else if (section == 'locations') {
            widget.onSubNavChanged?.call(
              'Locations',
              'Manage locations and inventory nodes.',
            );
          }
        },
      );
    }
    if (_currentSection == 'team_directory') {
      return TeamAccessView(
        onTabChanged: (section) {
          setState(() => _currentSection = section);
          if (section == 'roles_permissions') {
            widget.onSubNavChanged?.call(
              'Roles & Permissions',
              'Manage workspace roles, permissions and granular system capabilities.',
            );
          } else if (section == 'locations') {
            widget.onSubNavChanged?.call(
              'Locations',
              'Manage locations and inventory nodes.',
            );
          } else if (section == 'team_directory') {
            widget.onSubNavChanged?.call(
              'Team Directory',
              'Manage your team members, roles and access across all locations.',
            );
          }
        },
      );
    }
    if (_currentSection == 'documents_templates') {
      return const SettingsValuesView(SettingsValues.documents);
    }
    if (_currentSection == 'taxes_currency') {
      return const SettingsValuesView(SettingsValues.taxes);
    }
    if (_currentSection == 'add_location') {
      return AddLocationView(
        onCancel: () {
          setState(() => _currentSection = 'locations');
          widget.onSubNavChanged?.call('Locations', 'Settings > Locations');
        },
        onCreated: (name) {
          setState(() => _currentSection = 'locations');
          widget.onSubNavChanged?.call('Locations', 'Settings > Locations');
        },
      );
    }
    if (_currentSection == 'locations') {
      return LocationsView(
        onAddLocation: () {
          setState(() => _currentSection = 'add_location');
          widget.onSubNavChanged?.call(
            'Add Location',
            'Settings → Locations → Add Location',
          );
        },
        onNavigateToSection: (section) {
          setState(() => _currentSection = section);
          if (section == 'team_directory') {
            widget.onSubNavChanged?.call(
              'Team Directory',
              'Manage your team members, roles and access across all locations.',
            );
          } else if (section == 'roles_permissions') {
            widget.onSubNavChanged?.call(
              'Roles & Permissions',
              'Manage workspace roles, permissions and granular system capabilities.',
            );
          }
        },
      );
    }
    if (_currentSection == 'business_profile') {
      return const BusinessProfileView();
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Left Sub-Navigation Menu
        _buildSubNav(),

        // Vertical Hairline Divider
        Container(
          width: 1,
          height: double.infinity,
          color: const Color(0xFFEADBCA),
        ),

        // Right Main Content Panel
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(
              left: 28,
              right: 36,
              top: 24,
              bottom: 40,
            ),
            child: _buildSelectedPanel(),
          ),
        ),
      ],
    );
  }


  // ========================================================
  // MATRIX HELPER BUILDERS
  // ========================================================
  Widget _buildTableHeaderCell(
    String label, {
    bool isLeft = false,
    bool isHighlighted = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      color: isHighlighted ? const Color(0xFFFAF5EC) : Colors.transparent,
      alignment: isLeft ? Alignment.centerLeft : Alignment.center,
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
          color: isHighlighted
              ? const Color(0xFFBA8A55)
              : const Color(0xFF6B6358),
        ),
      ),
    );
  }


  void _showEnterpriseInquiryDialog() {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final notesCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Color(0xFFDECDB9)),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFAF2E6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.business_center_outlined,
                color: Color(0xFFB45309),
                size: 22,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'Enterprise Workspace Inquiry',
              style: GoogleFonts.inter(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF1E1C1A),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 480,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'ThreadStock Enterprise offers dedicated database sharding, custom ERP/Tally connectors, multi-region failover, and dedicated 24/7 account management.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF6B6358),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Contact Name',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: nameCtrl,
                decoration: InputDecoration(
                  hintText: 'Your Full Name',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Work Email',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: emailCtrl,
                decoration: InputDecoration(
                  hintText: 'e.g. founder@brand.com',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Operational Scale / Requirements',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF374151),
                ),
              ),
              const SizedBox(height: 4),
              TextField(
                controller: notesCtrl,
                maxLines: 2,
                decoration: InputDecoration(
                  hintText: 'Locations, SKU volume, POS terminals needed...',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(
              'Cancel',
              style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    'Enterprise inquiry received. Our solutions team will contact ${emailCtrl.text.isNotEmpty ? emailCtrl.text.trim() : "you"} within 24 hours.',
                  ),
                  backgroundColor: const Color(0xFF1E1C1A),
                  behavior: SnackBarBehavior.floating,
                ),
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1C1A),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: const Text('Submit Inquiry'),
          ),
        ],
      ),
    );
  }

  void _showEditBillingEmailDialog() {
    final activeBizId =
        CurrentBusinessService.instance.currentBusinessId ?? 'default';
    final ctrl = TextEditingController(text: _billingContactEmail);
    String? errorText;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFFDECDB9)),
          ),
          title: Text(
            'Edit Billing Contact Email',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF1E1C1A),
            ),
          ),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Invoices, tax receipts, and payment renewal notifications will be sent to this verified address.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF6B6358),
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: ctrl,
                  decoration: InputDecoration(
                    labelText: 'Billing Email Address',
                    errorText: errorText,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text(
                'Cancel',
                style: GoogleFonts.inter(color: const Color(0xFF6B7280)),
              ),
            ),
            ElevatedButton(
              onPressed: () async {
                final text = ctrl.text.trim();
                final emailRegex = RegExp(r'^[\w-\.]+@([\w-]+\.)+[\w-]{2,4}$');
                if (!emailRegex.hasMatch(text)) {
                  setDialogState(() {
                    errorText = 'Please enter a valid email address';
                  });
                  return;
                }

                final nav = Navigator.of(ctx);
                final messenger = ScaffoldMessenger.of(context);
                await AppPreferencesService.instance.setBillingContactEmail(
                  activeBizId,
                  text,
                );
                nav.pop();
                if (mounted) {
                  setState(() {
                    _billingContactEmail = text;
                  });
                  messenger.showSnackBar(
                    SnackBar(
                      content: Text('Billing contact email updated to $text.'),
                      backgroundColor: const Color(0xFF1E1C1A),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1E1C1A),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: const Text('Save Email'),
            ),
          ],
        ),
      ),
    );
  }


}


