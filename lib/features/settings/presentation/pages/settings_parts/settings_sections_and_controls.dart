// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../settings_page.dart';

extension _SettingsSectionsAndControls on _SettingsPageState {
  void _notifyNavChanged(int index) {
    if (widget.onSubNavChanged == null) return;
    switch (index) {
      case 0:
        widget.onSubNavChanged!(
          'Preferences',
          'Tailor the interface and default configurations for ThreadStock',
        );
        break;
      case 1:
        widget.onSubNavChanged!(
          'Subscription & Plan',
          'Manage billing cycles, system limits, and package upgrades.',
        );
        break;
      case 2:
        widget.onSubNavChanged!(
          'Billing',
          'Manage payment instruments, corporate GSTIN, and past statements.',
        );
        break;
      case 3:
        widget.onSubNavChanged!(
          'Help & Support',
          'Access resources, system guides, or open a ticket directly with technical support.',
        );
        break;
      case 4:
      default:
        widget.onSubNavChanged!(
          'System Status',
          'Live health logs and scheduled database maintenance updates',
        );
        break;
    }
  }

  void _onNavSelected(int index) {
    _updateState(() => _selectedNavIndex = index);
    _notifyNavChanged(index);
  }

  Widget _buildSelectedPanel() {
    switch (_selectedNavIndex) {
      case 0:
        return _buildPreferencesPanel();
      case 1:
        return _buildSubscriptionPanel();
      case 2:
        return _buildBillingPanel();
      case 3:
        return _buildHelpPanel();
      case 4:
      default:
        return _buildStatusPanel();
    }
  }

  // ========================================================
  // LEFT SUB-NAVIGATION
  // ========================================================
  Widget _buildSubNav() {
    return SizedBox(
      width: 224,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'SYSTEM SETTINGS',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                  color: const Color(0xFF8A8175),
                ),
              ),
            ),
            const SizedBox(height: 14),
            ...List.generate(_navItems.length, (index) {
              final item = _navItems[index];
              final isSelected = _selectedNavIndex == index;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _SubNavItemWidget(
                  item: item,
                  isSelected: isSelected,
                  onTap: () => _onNavSelected(index),
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  // ========================================================
  // PREFERENCES PANEL
  // ========================================================
  Widget _buildPreferencesPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Card 1: Appearance & Localization
        _buildCard(
          icon: Icons.wb_sunny_outlined,
          title: 'Appearance & Localization',
          subtitle:
              'Customize how ThreadStock looks and behaves for your workspace.',
          children: [
            _buildSettingRow(
              title: 'Visual Theme',
              subtitle: 'Choose the interface theme for your workspace.',
              control: _buildSegmentedControl(
                options: const ['Light Theme', 'Dark Theme', 'System Default'],
                selected: _visualTheme,
                onChanged: (val) => _updateState(() => _visualTheme = val),
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Primary System Language',
              subtitle: 'This will be used across the application.',
              control: _buildDropdown(
                value: _primaryLanguage,
                options: const [
                  'English (Global US)',
                  'English (UK)',
                  'French (Français)',
                  'Italian (Italiano)',
                  'Arabic (العربية)',
                  'Hindi (हिन्दी)',
                ],
                onChanged: (val) => _updateState(() => _primaryLanguage = val),
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Preferred Date Format',
              subtitle: 'Choose how dates appear across the application.',
              control: _buildDropdown(
                value: _dateFormat,
                options: const ['DD/MM/YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD'],
                onChanged: (val) => _updateState(() => _dateFormat = val),
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'First Day of Week',
              subtitle: 'Set the start day for calendar views and reports.',
              control: _buildSegmentedControl(
                options: const ['Monday', 'Sunday'],
                selected: _firstDayOfWeek,
                onChanged: (val) => _updateState(() => _firstDayOfWeek = val),
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Card 2: Operational Defaults
        _buildCard(
          icon: Icons.layers_outlined,
          title: 'Operational Defaults',
          subtitle:
              'Configure default behaviours for your day-to-day operations.',
          children: [
            _buildSettingRow(
              title: 'Default Landing Dashboard',
              subtitle: 'Choose which dashboard to show after sign in.',
              control: _buildDropdown(
                value: _defaultLandingDashboard,
                options: const [
                  'Global Executive Overview',
                  'Primary Location',
                ],
                onChanged: (val) =>
                    _updateState(() => _defaultLandingDashboard = val),
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Enable Guided Onboarding',
              subtitle: 'Show helpful guidance for new team members.',
              control: _buildSwitch(
                value: _enableGuidedOnboarding,
                onChanged: (val) =>
                    _updateState(() => _enableGuidedOnboarding = val),
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Preferred Table Density',
              subtitle: 'Adjust the density of tables across the application.',
              control: _buildSegmentedControl(
                options: const ['Comfortable View', 'Compact Density'],
                selected: _tableDensity,
                onChanged: (val) => _updateState(() => _tableDensity = val),
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Default Rows Per Page',
              subtitle: 'Set the default number of rows in tables.',
              control: _buildDropdown(
                value: _defaultRowsPerPage,
                options: const [
                  '25 Items',
                  '50 Items',
                  '100 Items',
                  '250 Items',
                ],
                onChanged: (val) => _updateState(() => _defaultRowsPerPage = val),
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Enable Quick Keyboard Shortcuts',
              subtitle: 'Use keyboard shortcuts for faster navigation.',
              control: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextButton(
                    onPressed: () => KeyboardShortcutsDialog.show(context),
                    style: TextButton.styleFrom(
                      foregroundColor: const Color(0xFF9E7744),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: Size.zero,
                    ),
                    child: Text(
                      'View shortcuts',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildSwitch(
                    value: _enableQuickKeyboardShortcuts,
                    onChanged: (val) =>
                        _updateState(() => _enableQuickKeyboardShortcuts = val),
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
  // SUBSCRIPTION & PLAN PANEL (Exact visual match to screenshot)
  // ========================================================
  Widget _buildSubscriptionPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Current Plan Highlight Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2).withOpacity(0.95),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFFCF9F4), Color(0xFFFAF6EE), Color(0xFFF7EFE1)],
            ),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2A231A).withOpacity(0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Left: Crown Icon + Plan Title + Active Badge + Renewal
              Expanded(
                child: Row(
                  children: [
                    // Circular Crown Icon
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: const Color(0xFFFDFBF7),
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFDECDB9)),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.workspace_premium_outlined,
                          size: 24,
                          color: Color(0xFFBA8A55),
                        ),
                      ),
                    ),
                    const SizedBox(width: 18),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  'Professional Plan',
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF161412),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFAF2E6),
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFDECDB9),
                                  ),
                                ),
                                child: Text(
                                  'ACTIVE PLAN',
                                  style: GoogleFonts.inter(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: 0.7,
                                    color: const Color(0xFF9E7744),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          RichText(
                            text: TextSpan(
                              style: GoogleFonts.inter(
                                fontSize: 13.5,
                                color: const Color(0xFF6B6358),
                              ),
                              children: [
                                const TextSpan(
                                  text: 'Your package renews automatically on ',
                                ),
                                TextSpan(
                                  text: 'October 15, 2024.',
                                  style: GoogleFonts.inter(
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF1E1C1A),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),

              // Right: Pricing Info
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '₹4,999',
                        style: GoogleFonts.inter(
                          fontSize: 34,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF161412),
                        ),
                      ),
                      Text(
                        ' /month',
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF6B6358),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Billed annually (Save 15%)',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF7A7268),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // 2. Resource Allocation & Limits Card
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2).withOpacity(0.92),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2A231A).withOpacity(0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Resource Allocation & Limits',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF161412),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Track your current usage across key resources.',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF6B6358),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'Last updated • Today, 10:24 AM',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF8C8478),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // 4 Resource Metric Cards
              Row(
                children: [
                  Expanded(
                    child: _buildResourceMetricCard(
                      icon: Icons.location_on_outlined,
                      label: 'Locations Accessed',
                      value: '3 / 5',
                      fraction: 3 / 5,
                      percentText: '60%',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildResourceMetricCard(
                      icon: Icons.people_outline_rounded,
                      label: 'Team Seats',
                      value: '5 / 15',
                      fraction: 5 / 15,
                      percentText: '33%',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildResourceMetricCard(
                      icon: Icons.all_inbox_outlined,
                      label: 'Catalog Products',
                      value: '1,247 / 10K',
                      fraction: 1247 / 10000,
                      percentText: '12%',
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: _buildResourceMetricCard(
                      icon: Icons.cloud_outlined,
                      label: 'Weekly API Calls',
                      value: '48K / 100K',
                      fraction: 48 / 100,
                      percentText: '48%',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // 3. Tier Comparison Matrix Card
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2).withOpacity(0.92),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF2A231A).withOpacity(0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Matrix Header with Upgrade CTA
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Tier Comparison Matrix',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF161412),
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Compare features across plans and find the right fit for your business.',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF6B6358),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 14),
                  ElevatedButton(
                    onPressed: _showEnterpriseInquiryDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1E1C1A),
                      foregroundColor: Colors.white,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 14,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Upgrade to Enterprise Plan',
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(Icons.arrow_forward_rounded, size: 16),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 22),

              // Comparison Table
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE8DFD3)),
                ),
                clipBehavior: Clip.antiAlias,
                child: Table(
                  columnWidths: const {
                    0: FlexColumnWidth(2.8),
                    1: FlexColumnWidth(2.0),
                    2: FlexColumnWidth(2.4),
                    3: FlexColumnWidth(2.0),
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  children: [
                    // Header Row
                    TableRow(
                      decoration: const BoxDecoration(color: Color(0xFFF7F2EB)),
                      children: [
                        _buildTableHeaderCell('CAPABILITIES', isLeft: true),
                        _buildTableHeaderCell('STARTER'),
                        _buildTableHeaderCell(
                          'PROFESSIONAL (CURRENT)',
                          isHighlighted: true,
                        ),
                        _buildTableHeaderCell('ENTERPRISE'),
                      ],
                    ),

                    // Row 1: Max Locations
                    _buildMatrixRow(
                      capability: 'Max Locations',
                      starter: '1 Node',
                      professional: '5 Nodes',
                      enterprise: 'Unlimited',
                      isProBold: true,
                    ),

                    // Row 2: Users / Members
                    _buildMatrixRow(
                      capability: 'Users / Members',
                      starter: '2 Seats',
                      professional: '15 Seats',
                      enterprise: 'Unlimited',
                      isProBold: true,
                    ),

                    // Row 3: Products Capacity
                    _buildMatrixRow(
                      capability: 'Products Capacity',
                      starter: '1,000 SKUs',
                      professional: '10,000 SKUs',
                      enterprise: 'Unlimited',
                      isProBold: true,
                    ),

                    // Row 4: ThreadStock AI Integration
                    _buildMatrixRow(
                      capability: 'ThreadStock AI Integration',
                      starter: 'Not Available',
                      professional: 'Standard AI Assistant',
                      enterprise: 'Fine-tuned models',
                      isProBold: false,
                    ),

                    // Row 5: API Capabilities
                    _buildMatrixRow(
                      capability: 'API Capabilities',
                      starter: 'Read-only access',
                      professional: 'Full REST Access',
                      enterprise: 'Webhooks & Web REST',
                      isProBold: true,
                    ),

                    // Row 6: Monthly Price
                    _buildMatrixRow(
                      capability: 'Monthly Price',
                      starter: '₹1,499',
                      professional: '₹4,999',
                      enterprise: 'Custom Quote',
                      isProBold: true,
                      isLast: true,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // 4. Contact Sales Bottom Banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2).withOpacity(0.92),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE8DFD3)),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: const Color(0xFFBA8A55),
                          width: 1.2,
                        ),
                      ),
                      child: const Center(
                        child: Text(
                          'i',
                          style: TextStyle(
                            color: Color(0xFFBA8A55),
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Need a custom plan? Contact our sales team for tailored solutions.',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF5E574E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton(
                onPressed: _showEnterpriseInquiryDialog,
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white.withOpacity(0.85),
                  foregroundColor: const Color(0xFF1E1C1A),
                  side: const BorderSide(color: Color(0xFFDECDB9), width: 1.1),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Contact Sales',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF1E1C1A),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 15,
                      color: Color(0xFFBA8A55),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // Helper: Top Quick Resource Card
  Widget _buildTopQuickCard({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF7F2).withOpacity(0.92),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.03),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF6F0),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFDECDB9)),
                ),
                child: Center(
                  child: Icon(icon, size: 18, color: const Color(0xFFBA8A55)),
                ),
              ),
              const Icon(
                Icons.arrow_forward_rounded,
                size: 15,
                color: Color(0xFFBA8A55),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF161412),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF6B6358),
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // REUSABLE CARD & SETTING ROW BUILDERS
  // ========================================================
  Widget _buildCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required List<Widget> children,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFAF7F2).withOpacity(0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card Header
          Padding(
            padding: const EdgeInsets.all(24),
            child: Row(
              children: [
                // Circular Icon
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFAF6F0),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFFDECDB9)),
                  ),
                  child: Center(
                    child: Icon(icon, size: 20, color: const Color(0xFFBA8A55)),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.inter(
                          fontSize: 22,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF161412),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF6B6358),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFEDE5DA), height: 1),

          // Setting Rows
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Column(children: children),
          ),
        ],
      ),
    );
  }

  Widget _buildSettingRow({
    required String title,
    required String subtitle,
    required Widget control,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          // Left: Label + Explanation
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 24),

          // Right: Interactive Control
          control,
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return const Divider(color: Color(0xFFEDE5DA), height: 1);
  }

  // Segmented Control (matches mockup with gold border on selected option)
  Widget _buildSegmentedControl({
    required List<String> options,
    required String selected,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      height: 38,
      decoration: BoxDecoration(
        color: const Color(0xFFFAF7F2),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE5DACD)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: options.map((option) {
          final isSelected = option == selected;
          return InkWell(
            onTap: () => onChanged(option),
            borderRadius: BorderRadius.circular(7),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 140),
              height: 38,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFFFBF7EE)
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(7),
                border: isSelected
                    ? Border.all(color: const Color(0xFFBA8A55), width: 1.2)
                    : null,
              ),
              child: Text(
                option,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                  color: isSelected
                      ? const Color(0xFF1E1C1A)
                      : const Color(0xFF6B6358),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  // Dropdown Box with chevron
  Widget _buildDropdown({
    required String value,
    required List<String> options,
    required ValueChanged<String> onChanged,
  }) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.85),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFDCCFBE)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: options.contains(value) ? value : options.first,
          icon: const Icon(
            Icons.keyboard_arrow_down_rounded,
            size: 18,
            color: Color(0xFF7A7268),
          ),
          dropdownColor: Colors.white,
          borderRadius: BorderRadius.circular(8),
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF1E1C1A),
          ),
          items: options.map((opt) {
            return DropdownMenuItem(value: opt, child: Text(opt));
          }).toList(),
          onChanged: (val) {
            if (val != null) {
              onChanged(val);
            }
          },
        ),
      ),
    );
  }

  // Smooth warm caramel switch toggle matching the mockup
  Widget _buildSwitch({
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return GestureDetector(
      onTap: () => onChanged(!value),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: 44,
          height: 24,
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            color: value ? const Color(0xFF553519) : const Color(0xFFD8CFBE),
          ),
          child: AnimatedAlign(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeInOut,
            alignment: value ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              width: 19,
              height: 19,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white,
                boxShadow: [
                  BoxShadow(
                    color: Color(0x33000000),
                    blurRadius: 3,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
