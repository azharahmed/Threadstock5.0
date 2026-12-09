// ignore_for_file: deprecated_member_use
part of '../app_shell.dart';

extension _AppShellTopBar on AppShellState {
  // Top Bar with responsive desktop layout
  Widget _buildTopBar() {
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(
            horizontal: context.responsiveHorizontalMargin,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2).withOpacity(0.48),
            border: const Border(
              bottom: BorderSide(color: Color(0xFFEADBCA), width: 1.0),
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2A231A).withOpacity(0.02),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Left: Page Title + Divider + Location Dropdown
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ...(_tryBuildPrimaryTopBarBreadcrumbs() ??
                          _buildSecondaryTopBarBreadcrumbs()),
                      ..._buildTopBarLeftContextControls(),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),
              _buildTopBarRightActions(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildTopBarLeftContextControls() {
    return <Widget>[
                      if (_selectedIndex == 9 &&
                          _settingsSection != 'system_settings' &&
                          _settingsSection != 'settings_search' &&
                          _settingsSection != 'data_retention' &&
                          _settingsSection != 'taxes_currency' &&
                          _settingsSection != 'documents_templates' &&
                          _settingsSection != 'team_directory' &&
                          _settingsSection != 'roles_permissions' &&
                          _settingsSection != 'edit_role' &&
                          _settingsSection != 'security_sso' &&
                          _settingsSection != 'security' &&
                          _settingsSection != 'sales_channels' &&
                          _settingsSection != 'integrations' &&
                          _settingsSection != 'shopify_connector' &&
                          _settingsSection != 'notification_settings' &&
                          _settingsSection != 'notifications_schema' &&
                          _settingsSection != 'barcode_printing' &&
                          _settingsSection != 'barcode' &&
                          _settingsSection != 'inventory_rules' &&
                          _settingsSection != 'rules' &&
                          _settingsSection != 'purchasing_defaults' &&
                          _settingsSection != 'purchasing' &&
                          _settingsSection != 'transfer_settings' &&
                          _settingsSection != 'transfer_defaults' &&
                          _settingsSection != 'import_export' &&
                          _settingsSection != 'import_export_studio' &&
                          _settingsSection != 'import_export_center' &&
                          _settingsSection != 'api_webhooks' &&
                          _settingsSection != 'webhooks' &&
                          _settingsSection != 'api' &&
                          _settingsSection != 'audit_log' &&
                          _settingsSection != 'system_audit_log' &&
                          _settingsSection != 'activity_logs' &&
                          !_settingsTitle.contains(' > '))
                        ThreadStockDropdown<String>(
                          value: _settingsSection,
                          isBorderless: true,
                          menuWidth: 260,
                          triggerLabel: (item) {
                            if (_settingsSection == 'system_settings') {
                              return 'Settings';
                            }
                            if (_settingsSection == 'add_location') {
                              return 'Settings → Locations → Add Location';
                            }
                            return 'Settings > ${item.title}';
                          },
                          items: const [
                            ThreadStockDropdownItem(
                              value: 'system_settings',
                              title: 'System Settings',
                              subtitle: 'Overview & Hub',
                              icon: Icons.settings_suggest_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'add_location',
                              title: 'Add Location',
                              subtitle: 'New Operational Node',
                              icon: Icons.add_business_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'locations',
                              title: 'Locations',
                              subtitle: 'Stores & Warehouses',
                              icon: Icons.storefront_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'business_profile',
                              title: 'Business Profile',
                              subtitle: 'Identity & Registry',
                              icon: Icons.business_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'taxes_currency',
                              title: 'Taxes & Currency',
                              subtitle: 'Fiscal & Localization',
                              icon: Icons.toll_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'documents_templates',
                              title: 'Document Settings',
                              subtitle: 'Sequences & PDF Layout',
                              icon: Icons.description_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'team_directory',
                              title: 'Team & Access',
                              subtitle: 'Staff & Roles',
                              icon: Icons.people_outline_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'roles_permissions',
                              title: 'Roles & Permissions',
                              subtitle: 'Access Matrix',
                              icon: Icons.admin_panel_settings_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'security_sso',
                              title: 'Security',
                              subtitle: 'SSO & Access Rules',
                              icon: Icons.security_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'sales_channels',
                              title: 'Sales Channels',
                              subtitle: 'Physical & Online POS',
                              icon: Icons.point_of_sale_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'integrations',
                              title: 'Integrations',
                              subtitle: 'APIs & Ecosystem',
                              icon: Icons.extension_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'notification_settings',
                              title: 'Notification Settings',
                              subtitle: 'Alerts & Channels',
                              icon: Icons.notifications_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'barcode_printing',
                              title: 'Barcode & Printing',
                              subtitle: 'Hardware & Labels',
                              icon: Icons.print_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'inventory_rules',
                              title: 'Inventory Rules',
                              subtitle: 'Thresholds & Reordering',
                              icon: Icons.inventory_2_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'purchasing_defaults',
                              title: 'Purchasing Defaults',
                              subtitle: 'Terms & Approvals',
                              icon: Icons.shopping_cart_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'transfer_settings',
                              title: 'Transfer Settings',
                              subtitle: 'Workflows & Transit',
                              icon: Icons.swap_horiz_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'import_export',
                              title: 'Import / Export Center',
                              subtitle: 'Data Hub & Logs',
                              icon: Icons.file_upload_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'api_webhooks',
                              title: 'API & Webhooks',
                              subtitle: 'Access & Endpoints',
                              icon: Icons.link_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'audit_log',
                              title: 'System Audit Log',
                              subtitle: 'Activity & Audit Trail',
                              icon: Icons.article_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'sync_queue',
                              title: 'System Integration Sync',
                              subtitle: 'Integration Sync Status',
                              icon: Icons.sync_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'preferences',
                              title: 'Preferences',
                              subtitle: 'Local Workspace Defaults',
                              icon: Icons.grid_view_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'subscription',
                              title: 'Subscription & Plan',
                              subtitle: 'Plan & Quota Status',
                              icon: Icons.subtitles_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'billing',
                              title: 'Billing',
                              subtitle: 'Billing Contact & Status',
                              icon: Icons.receipt_long_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'account',
                              title: 'Account',
                              subtitle: 'Profile & Security',
                              icon: Icons.person_outline_rounded,
                            ),
                          ],
                          onChanged: (val) {
                            if (val == 'account') {
                              _updateState(() => _selectedIndex = 10);
                            } else {
                              _updateState(() {
                                _settingsSection = val;
                                if (val == 'system_settings') {
                                  _settingsTitle = 'Settings';
                                  _settingsSubtitle = '';
                                } else if (val == 'add_location') {
                                  _settingsTitle = 'Add Location';
                                  _settingsSubtitle =
                                      'Settings → Locations → Add Location';
                                } else if (val == 'locations') {
                                  _settingsTitle = 'Locations';
                                  _settingsSubtitle = 'Settings > Locations';
                                } else if (val == 'business_profile') {
                                  _settingsTitle = 'Business Profile';
                                  _settingsSubtitle =
                                      'Settings > Business Profile';
                                } else if (val == 'taxes_currency') {
                                  _settingsTitle = 'Taxes & Currency';
                                  _settingsSubtitle =
                                      'Manage your default currency, display formats, tax profiles, and calculation rules.';
                                } else if (val == 'documents_templates') {
                                  _settingsTitle = 'Document Settings';
                                  _settingsSubtitle =
                                      'Configure document formats, serial numbers, and brand elements for system-generated and external PDFs.';
                                } else if (val == 'team_directory') {
                                  _settingsTitle = 'Team & Access';
                                  _settingsSubtitle =
                                      'Manage your team, node allocations, and access permissions.';
                                } else if (val == 'roles_permissions') {
                                  _settingsTitle = 'Roles & Permissions';
                                  _settingsSubtitle =
                                      'Manage workspace roles, permissions and granular system capabilities.';
                                } else if (val == 'security_sso' ||
                                    val == 'security') {
                                  _settingsTitle = 'Settings > Security';
                                  _settingsSubtitle =
                                      'Enforce strong security policies, session handling and review active team session logs.';
                                } else if (val == 'sales_channels') {
                                  _settingsTitle = 'Settings > Sales Channels';
                                  _settingsSubtitle =
                                      'Connect, manage and configure active physical or digital checkout points of sale.';
                                } else if (val == 'integrations') {
                                  _settingsTitle = 'Settings > Integrations';
                                  _settingsSubtitle =
                                      'Link e-commerce channels, courier aggregators, and enterprise accounting software.';
                                } else if (val == 'notification_settings' ||
                                    val == 'notifications_schema') {
                                  _settingsTitle =
                                      'Settings > Notification Settings';
                                  _settingsSubtitle =
                                      'Choose which alerts you wish to receive across each system channel.';
                                } else if (val == 'barcode_printing' ||
                                    val == 'barcode') {
                                  _settingsTitle =
                                      'Settings > Barcode & Printing';
                                  _settingsSubtitle =
                                      'Configure barcode settings, manage printers and customize label templates.';
                                } else if (val == 'inventory_rules' ||
                                    val == 'rules') {
                                  _settingsTitle = 'Settings > Inventory Rules';
                                  _settingsSubtitle =
                                      'Define stock thresholds, reorder logic, and additional inventory rules for your business.';
                                } else if (val == 'purchasing_defaults' ||
                                    val == 'purchasing') {
                                  _settingsTitle =
                                      'Settings > Purchasing Defaults';
                                  _settingsSubtitle =
                                      'Configure buying, receiving and cost settings for your business.';
                                } else if (val == 'transfer_settings' ||
                                    val == 'transfer_defaults') {
                                  _settingsTitle =
                                      'Settings > Transfer Settings';
                                  _settingsSubtitle =
                                      'Configure stock transfer workflows, transit times and receiving preferences.';
                                } else if (val == 'import_export' ||
                                    val == 'import_export_studio' ||
                                    val == 'import_export_center') {
                                  _settingsTitle =
                                      'Settings > Import / Export Center';
                                  _settingsSubtitle =
                                      'Import and export your business data with ease. Manage files, track history, and ensure data accuracy.';
                                } else if (val == 'api_webhooks' ||
                                    val == 'webhooks' ||
                                    val == 'api') {
                                  _settingsTitle = 'Settings > API & Webhooks';
                                  _settingsSubtitle =
                                      'Manage API access, configure webhooks, and integrate with external systems.';
                                } else if (val == 'audit_log' ||
                                    val == 'system_audit_log' ||
                                    val == 'activity_logs') {
                                  _settingsTitle =
                                      'Settings > System Audit Log';
                                  _settingsSubtitle =
                                      'Track all system changes, user actions, and important events across ThreadStock.';
                                } else if (val == 'sync_queue' ||
                                    val == 'system_integration_sync') {
                                  _settingsTitle =
                                      'Sync Queue > System Status > Sync';
                                  _settingsSubtitle =
                                      'Monitor real-time data flows between ThreadStock and connected external integrations.';
                                } else if (val == 'preferences') {
                                  _settingsTitle = 'Preferences';
                                  _settingsSubtitle =
                                      'Tailor the interface and default configurations for ThreadStock';
                                } else if (val == 'subscription') {
                                  _settingsTitle = 'Subscription & Plan';
                                  _settingsSubtitle =
                                      'Manage billing cycles, system limits, and package upgrades.';
                                } else if (val == 'billing') {
                                  _settingsTitle = 'Billing';
                                  _settingsSubtitle =
                                      'Manage payment instruments, corporate GSTIN, and past statements.';
                                }
                              });
                            }
                          },
                        )
                      else if (_selectedIndex == 10)
                        ThreadStockDropdown<String>(
                          value: 'account',
                          isBorderless: true,
                          menuWidth: 260,
                          triggerLabel: (_) => 'Settings → Account',
                          items: const [
                            ThreadStockDropdownItem(
                              value: 'account',
                              title: 'Settings → Account',
                              subtitle: 'Profile & Security',
                              icon: Icons.person_outline_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'preferences',
                              title: 'Settings → Preferences',
                              subtitle: 'Theme & Language',
                              icon: Icons.grid_view_rounded,
                            ),
                            ThreadStockDropdownItem(
                              value: 'subscription',
                              title: 'Settings → Plan',
                              subtitle: 'Subscription & Tier',
                              icon: Icons.subtitles_outlined,
                            ),
                            ThreadStockDropdownItem(
                              value: 'billing',
                              title: 'Settings → Billing',
                              subtitle: 'Invoices & Payment',
                              icon: Icons.receipt_long_outlined,
                            ),
                          ],
                          onChanged: (val) {
                            if (val == 'account') {
                              _safeSetState(() => _selectedIndex = 10);
                            } else {
                              _safeSetState(() => _selectedIndex = 9);
                            }
                          },
                        )
                      else if (!(_selectedIndex == 0) &&
                          !(_selectedIndex == 7) &&
                          !(_selectedIndex == 3 &&
                              (_purchasingTitle == 'Return to Supplier' ||
                                  _purchasingTitle == 'POs / Returns')) &&
                          !(_selectedIndex == 4 &&
                              (_transfersTitle == 'New Stock Transfer' ||
                                  _transfersTitle == 'TR-1042' ||
                                  _transfersTitle == 'Active' ||
                                  _transfersTitle == 'Transfer Order')) &&
                          !(_selectedIndex == 9 &&
                              (_settingsSection == 'roles_permissions' ||
                                  _settingsTitle == 'Roles & Permissions' ||
                                  _settingsSection == 'team_directory' ||
                                  _settingsTitle == 'Team & Access' ||
                                  _settingsTitle.contains(' > '))) &&
                          !(_selectedIndex == 2 &&
                              _salesTitle == 'Sales Analytics') &&
                          !(_selectedIndex == 1 &&
                              (_inventoryTitle == 'Product details' ||
                                  _inventoryTitle ==
                                      'Variant Matrix Configurator' ||
                                  _inventoryTitle == 'Create New Product' ||
                                  _inventoryTitle ==
                                      'Stock Count Reconciliation' ||
                                  _inventoryTitle == 'Active Stock Count' ||
                                  _inventoryTitle == 'Labels' ||
                                  _inventoryTitle == 'Location Details' ||
                                  _inventoryTitle == 'SoHo Flagship Store' ||
                                  _inventoryTitle == 'Locations' ||
                                  _inventoryTitle ==
                                      'Damaged Stock & Quarantine' ||
                                  _inventoryTitle == 'Damaged Stock' ||
                                  _inventoryTitle == 'Stock Ageing Report')) &&
                          !(_selectedIndex == 6 &&
                              (_insightsSubSection ==
                                      'restock_recommendation' ||
                                  _insightsSubSection == 'anomaly_center' ||
                                  _insightsSubSection == 'anomalies' ||
                                  _insightsSubSection == 'profitability' ||
                                  _insightsSubSection == 'locations' ||
                                  _insightsSubSection == 'suppliers' ||
                                  _insightsSubSection == 'forecast_accuracy' ||
                                  _insightsSubSection == 'dead_stock')))
                        _buildLocationDropdown(),
    ];
  }

  Widget _buildTopBarRightActions() {
    return // Right: Search Bar + ThreadStock AI Button + Notification
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Search Bar with ⌘ K badge
                  Focus(
                    onFocusChange: (hasFocus) {
                      if (mounted) _updateState(() => _isSearchFocused = hasFocus);
                    },
                    onKeyEvent: (node, event) {
                      if (event is KeyDownEvent &&
                          (event.logicalKey == LogicalKeyboardKey.enter ||
                           event.logicalKey == LogicalKeyboardKey.space)) {
                        _openCommandPalette();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: InkWell(
                      key: const ValueKey('top_bar_search_action'),
                      onTap: _openCommandPalette,
                      canRequestFocus: false, // Single focus stop on parent Focus widget
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: context.screenWidth < 900
                            ? 160
                            : (context.isCompactDesktop ? 220 : 290),
                        height: 38,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.85),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: _isSearchFocused
                                ? AppShell.navFocusBorderColor
                                : const Color(0xFFDFD4C5),
                            width: _isSearchFocused ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.search_rounded,
                              size: 18,
                              color: Color(0xFF8C8478),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: TextField(
                                readOnly: true,
                                canRequestFocus: false, // Prevent duplicate focus stop inside search bar
                                controller:
                                    (_selectedIndex == 9 &&
                                        _settingsSection == 'settings_search')
                                    ? _settingsSearchPreviewController
                                    : null,
                                onTap: _openCommandPalette,
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF181513),
                                ),
                                decoration: InputDecoration(
                                  hintText: _getSearchHint(),
                                  hintStyle: GoogleFonts.inter(
                                    fontSize: 12.5,
                                    color: const Color(0xFF9E958A),
                                    fontWeight: FontWeight.w400,
                                  ),
                                  border: InputBorder.none,
                                  isDense: true,
                                  contentPadding: EdgeInsets.zero,
                                ),
                              ),
                            ),
                            if (_selectedIndex == 9 &&
                                _settingsSection == 'settings_search')
                              InkWell(
                                onTap: () {
                                  _updateState(() {
                                    _settingsSection = 'system_settings';
                                    _settingsTitle = 'System Settings';
                                  });
                                },
                                borderRadius: BorderRadius.circular(12),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 15,
                                    color: Color(0xFF7A7267),
                                  ),
                                ),
                              )
                            else
                              ThreadStockTooltip.fromKey(
                                TooltipKey.searchShortcut,
                                child: InkWell(
                                  onTap: _openCommandPalette,
                                  canRequestFocus: false,
                                  borderRadius: BorderRadius.circular(4),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF3ECE1),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(
                                        color: const Color(0xFFDCCFBD),
                                      ),
                                    ),
                                    child: Text(
                                      defaultTargetPlatform ==
                                              TargetPlatform.macOS
                                          ? '⌘ K'
                                          : 'Ctrl K',
                                      style: GoogleFonts.inter(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF7A7267),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Dark Mode / Theme Toggle (Inactive - do not introduce dummy focus stop)
                  ThreadStockTooltip.fromKey(
                    TooltipKey.themeToggle,
                    child: Focus(
                      canRequestFocus: false,
                      child: InkWell(
                        onTap: () {
                          ScaffoldMessenger.of(context).hideCurrentSnackBar();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Dark mode is not yet enabled for this workspace.',
                              ),
                            ),
                          );
                        },
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.85),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFDFD4C5)),
                          ),
                          child: const Icon(
                            Icons.dark_mode_outlined,
                            size: 18,
                            color: Color(0xFF3A352F),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // ThreadStock AI Action Button
                  ThreadStockTooltip.fromKey(
                    TooltipKey.threadStockAi,
                    child: Focus(
                      onFocusChange: (hasFocus) {
                        if (mounted) _updateState(() => _isAiButtonFocused = hasFocus);
                      },
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            (event.logicalKey == LogicalKeyboardKey.enter ||
                             event.logicalKey == LogicalKeyboardKey.space)) {
                          _updateState(() {
                            _selectedIndex = 7;
                            _aiStudioTitle = 'AI Studio';
                          });
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: InkWell(
                        key: const ValueKey('top_bar_ai_action'),
                        onTap: () {
                          _updateState(() {
                            _selectedIndex = 7;
                            _aiStudioTitle = 'AI Studio';
                          });
                        },
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          height: 38,
                          padding: EdgeInsets.symmetric(
                            horizontal: context.isCompactDesktop ? 10 : 14,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF7EFE4).withOpacity(0.9),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _isAiButtonFocused
                                  ? AppShell.navFocusBorderColor
                                  : const Color(0xFFDECDB9),
                              width: _isAiButtonFocused ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.auto_awesome_outlined,
                                size: 16,
                                color: Color(0xFFBA8A55),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                context.isCompactDesktop
                                    ? 'AI'
                                    : (_selectedIndex == 7 &&
                                              (_aiStudioSubSection ==
                                                      'demand_forecast' ||
                                                  _aiStudioTitle ==
                                                      'Demand Forecast' ||
                                                  _aiStudioSubSection ==
                                                      'ai_history' ||
                                                  _aiStudioTitle == 'AI History' ||
                                                  _aiStudioSubSection ==
                                                      'ai_actions' ||
                                                  _aiStudioSubSection ==
                                                      'proposal_detail' ||
                                                  _aiStudioTitle ==
                                                      'Proposal Detail' ||
                                                  _aiStudioTitle == 'AI Actions' ||
                                                  _aiStudioTitle == 'AI Studio')
                                          ? 'AI Studio Active'
                                          : (_selectedIndex == 6 &&
                                                    (_insightsSubSection ==
                                                            'profitability' ||
                                                        _insightsSubSection ==
                                                            'locations' ||
                                                        _insightsSubSection ==
                                                            'suppliers' ||
                                                        _insightsSubSection ==
                                                            'forecast_accuracy')
                                                ? 'AI Agent'
                                                : 'ThreadStock AI')),
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color:
                                      (_selectedIndex == 6 &&
                                          (_insightsSubSection == 'profitability' ||
                                              _insightsSubSection == 'locations' ||
                                              _insightsSubSection == 'suppliers' ||
                                              _insightsSubSection ==
                                                  'forecast_accuracy'))
                                      ? const Color(0xFF1E1C1A)
                                      : const Color(0xFF946A36),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),

                  // Bell Notification Icon with Toggle & Unread Dot
                  ThreadStockTooltip.fromKey(
                    TooltipKey.notifications,
                    child: Focus(
                      onFocusChange: (hasFocus) {
                        if (mounted) _updateState(() => _isNotificationsFocused = hasFocus);
                      },
                      onKeyEvent: (node, event) {
                        if (event is KeyDownEvent &&
                            (event.logicalKey == LogicalKeyboardKey.enter ||
                             event.logicalKey == LogicalKeyboardKey.space)) {
                          _updateState(() {
                            _isActivityDrawerOpen = !_isActivityDrawerOpen;
                          });
                          return KeyEventResult.handled;
                        }
                        return KeyEventResult.ignored;
                      },
                      child: InkWell(
                        key: const ValueKey('top_bar_notifications_action'),
                        onTap: () {
                          _updateState(() {
                            _isActivityDrawerOpen = !_isActivityDrawerOpen;
                          });
                        },
                        canRequestFocus: false,
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: _isActivityDrawerOpen
                                ? const Color(0xFFF3ECE2)
                                : Colors.white.withOpacity(0.85),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _isNotificationsFocused
                                  ? AppShell.navFocusBorderColor
                                  : (_isActivityDrawerOpen
                                      ? const Color(0xFFBA8A55)
                                      : const Color(0xFFDFD4C5)),
                              width: _isNotificationsFocused ? 1.5 : 1.0,
                            ),
                          ),
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              const Icon(
                                Icons.notifications_none_rounded,
                                size: 18,
                                color: Color(0xFF3A352F),
                              ),
                              Positioned(
                                top: 8,
                                right: 8,
                                child: Container(
                                  width: 6.5,
                                  height: 6.5,
                                  decoration: const BoxDecoration(
                                    color: Color(0xFFBA8A55),
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (!(_selectedIndex == 2 &&
                          _salesTitle == 'Sales Analytics') &&
                      !(_selectedIndex == 1 &&
                          _inventoryTitle == 'Inventory Analytics')) ...[
                    const SizedBox(width: 10),

                    // User Profile Avatar & Switch Business Popup
                    PopupMenuButton<String>(
                      tooltip:
                          '${_resolvedUserName ?? "User"} • ${_resolvedWorkspaceName ?? "Workspace"}',
                      offset: const Offset(0, 46),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: const BorderSide(
                          color: Color(0xFFEADBCA),
                          width: 1,
                        ),
                      ),
                      color: Colors.white,
                      elevation: 8,
                      onSelected: (val) async {
                        if (val == 'switch_business') {
                          unawaited(SwitchBusinessDialog.show(
                            context,
                            onBusinessSelected: _handleBusinessSwitch,
                          ));
                        } else if (val == 'profile') {
                          _updateState(() => _selectedIndex = 10);
                        } else if (val == 'shortcuts') {
                          unawaited(KeyboardShortcutsDialog.show(context));
                        } else if (val == 'lock_terminal') {
                          TerminalSessionLockService.instance.lockNow();
                        } else if (val == 'sign_out') {
                          AppLogger.debug('Logout', 'tapped');
                          AppLogger.debug('Logout', 'calling Supabase signOut');
                          await AuthService.instance.signOut();
                          AppLogger.debug('Logout', 'Supabase signOut returned');
                        }
                      },
                      itemBuilder: (context) => [
                        if (_accessibleBusinessesState ==
                                AccessibleBusinessesState.failure ||
                            (_accessibleBusinessesState ==
                                    AccessibleBusinessesState.success &&
                                _accessibleBusinessCount > 1)) ...[
                          PopupMenuItem<String>(
                            value: 'switch_business',
                            height: 38,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.apartment_rounded,
                                  size: 17,
                                  color: _accessibleBusinessesState ==
                                          AccessibleBusinessesState.failure
                                      ? const Color(0xFFC04438)
                                      : const Color(0xFF8D6433),
                                ),
                                const SizedBox(width: 10),
                                Text(
                                  _accessibleBusinessesState ==
                                          AccessibleBusinessesState.failure
                                      ? 'Switch Business (Retry)'
                                      : 'Switch Business',
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const PopupMenuDivider(height: 1),
                        ],
                        PopupMenuItem<String>(
                          value: 'profile',
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.person_outline_rounded,
                                size: 17,
                                color: Color(0xFF5E574E),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'My Profile',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(height: 1),
                        PopupMenuItem<String>(
                          value: 'shortcuts',
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.keyboard_outlined,
                                size: 17,
                                color: Color(0xFF5E574E),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Keyboard Shortcuts',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(height: 1),
                        PopupMenuItem<String>(
                          value: 'lock_terminal',
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.lock_outline_rounded,
                                size: 17,
                                color: Color(0xFF5E574E),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Lock Terminal',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const PopupMenuDivider(height: 1),
                        PopupMenuItem<String>(
                          value: 'sign_out',
                          height: 38,
                          child: Row(
                            children: [
                              const Icon(
                                Icons.logout_rounded,
                                size: 17,
                                color: Color(0xFF9E4738),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                'Sign Out',
                                style: GoogleFonts.inter(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF9E4738),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(19),
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: const Color(0xFF8D7B38),
                            borderRadius: BorderRadius.circular(19),
                            border: Border.all(
                              color: const Color(0xFFDFD4C5),
                              width: 1,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Text(
                            _resolvedUserInitials ?? 'TS',
                            style: GoogleFonts.inter(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              );
  }
}
