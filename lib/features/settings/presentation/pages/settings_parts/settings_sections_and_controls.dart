// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../settings_page.dart';

extension _SettingsSectionsAndControls on _SettingsPageState {
  void _notifyNavChanged(int index) {
    if (widget.onSubNavChanged == null) return;
    switch (index) {
      case 0:
        widget.onSubNavChanged!(
          'Preferences',
          'Tailor local interface preferences and defaults for this device.',
        );
        break;
      case 1:
        widget.onSubNavChanged!(
          'Subscription & Plan',
          'Workspace subscription and plan metering status.',
        );
        break;
      case 2:
        widget.onSubNavChanged!(
          'Billing',
          'Billing contact details and provider connection status.',
        );
        break;
      case 3:
        widget.onSubNavChanged!(
          'Help & Support',
          'Diagnostics export, keyboard shortcuts, and support channels.',
        );
        break;
      case 4:
      default:
        widget.onSubNavChanged!(
          'System Status',
          'Live client runtime diagnostics and sync connectivity.',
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
  // PREFERENCES PANEL (Persisted locally + honest read-only locks)
  // ========================================================
  Widget _buildPreferencesPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSettingsInfoNotice(
          'Editable preferences below are saved locally on this device for your active workspace. Controls marked read-only are not yet enabled in this release.',
        ),
        const SizedBox(height: 18),

        // Card 1: Appearance & Localization
        _buildCard(
          icon: Icons.wb_sunny_outlined,
          title: 'Appearance & Localization',
          subtitle:
              'Configure display formatting and view current interface capabilities.',
          children: [
            _buildSettingRow(
              title: 'Visual Theme',
              subtitle:
                  'ThreadStock currently uses Light Theme. Dark and system themes are not yet enabled.',
              control: _buildReadOnlyPill('Light Theme'),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Primary System Language',
              subtitle:
                  'English (Global US) is active. Additional locales are not yet enabled.',
              control: _buildReadOnlyPill('English (Global US)'),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Preferred Date Format',
              subtitle:
                  'Saved locally on this device for date formatting preferences.',
              control: _buildDropdown(
                value: _dateFormat,
                options: const ['DD/MM/YYYY', 'MM/DD/YYYY', 'YYYY-MM-DD'],
                onChanged: (val) {
                  _updateState(() => _dateFormat = val);
                  _persistLocalPreference(
                    (bizId) =>
                        AppPreferencesService.instance.setDateFormat(bizId, val),
                    label: 'Preferred Date Format',
                  );
                },
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'First Day of Week',
              subtitle:
                  'Saved locally on this device for calendar and report ranges.',
              control: _buildSegmentedControl(
                options: const ['Monday', 'Sunday'],
                selected: _firstDayOfWeek,
                onChanged: (val) {
                  _updateState(() => _firstDayOfWeek = val);
                  _persistLocalPreference(
                    (bizId) => AppPreferencesService.instance.setFirstDayOfWeek(
                      bizId,
                      val,
                    ),
                    label: 'First Day of Week',
                  );
                },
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
              'Configure local table density, page sizes, and desktop shortcut preferences.',
          children: [
            _buildSettingRow(
              title: 'Default Landing Dashboard',
              subtitle:
                  'Sign-in currently opens Global Executive Overview. Custom landing routing is not yet enabled.',
              control: _buildReadOnlyPill('Global Executive Overview'),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Preferred Table Density',
              subtitle: 'Saved locally on this device for workspace tables.',
              control: _buildSegmentedControl(
                options: const ['Comfortable View', 'Compact Density'],
                selected: _tableDensity,
                onChanged: (val) {
                  _updateState(() => _tableDensity = val);
                  _persistLocalPreference(
                    (bizId) => AppPreferencesService.instance.setTableDensity(
                      bizId,
                      val,
                    ),
                    label: 'Preferred Table Density',
                  );
                },
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Default Rows Per Page',
              subtitle: 'Saved locally on this device for paginated lists.',
              control: _buildDropdown(
                value: _defaultRowsPerPage,
                options: const [
                  '25 Items',
                  '50 Items',
                  '100 Items',
                  '250 Items',
                ],
                onChanged: (val) {
                  _updateState(() => _defaultRowsPerPage = val);
                  _persistLocalPreference(
                    (bizId) =>
                        AppPreferencesService.instance.setDefaultRowsPerPage(
                          bizId,
                          val,
                        ),
                    label: 'Default Rows Per Page',
                  );
                },
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Enable Quick Keyboard Shortcuts',
              subtitle:
                  'Saved locally on this device for faster desktop navigation.',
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
                    onChanged: (val) {
                      _updateState(() => _enableQuickKeyboardShortcuts = val);
                      _persistLocalPreference(
                        (bizId) => AppPreferencesService.instance
                            .setEnableQuickKeyboardShortcuts(bizId, val),
                        label: 'Enable Quick Keyboard Shortcuts',
                      );
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 22),

        // Card 3: Shared POS Terminal Security (SEC-9)
        _buildCard(
          icon: Icons.lock_clock_outlined,
          title: 'Shared POS Terminal Security',
          subtitle:
              'Protect shared Windows workstations with idle locking, password re-authentication, and automatic cache wiping on sign-out.',
          children: [
            _buildSettingRow(
              title: 'Idle Timeout',
              subtitle:
                  'Automatically lock or sign out this workstation after inactivity.',
              control: _buildDropdown(
                value: _idleTimeoutLabel(_terminalIdleTimeoutMinutes),
                options: const [
                  '5 Minutes',
                  '15 Minutes',
                  '30 Minutes',
                  '60 Minutes',
                  'Manual Only',
                ],
                onChanged: (val) {
                  final minutes = _idleTimeoutMinutesFromLabel(val);
                  _updateState(() => _terminalIdleTimeoutMinutes = minutes);
                  unawaited(
                    _persistLocalPreference(
                      (_) => TerminalSessionLockService.instance
                          .setIdleTimeoutMinutes(minutes),
                      label: 'Idle Timeout',
                    ),
                  );
                },
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Auto-Sign-Out on Idle',
              subtitle:
                  'Sign out and wipe local caches completely on idle timeout instead of showing the password lock screen.',
              control: _buildSwitch(
                value: _terminalAutoSignOutOnIdle,
                onChanged: (val) {
                  _updateState(() => _terminalAutoSignOutOnIdle = val);
                  unawaited(
                    _persistLocalPreference(
                      (_) => TerminalSessionLockService.instance
                          .setAutoSignOutOnIdle(val),
                      label: 'Auto-Sign-Out on Idle',
                    ),
                  );
                },
              ),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Quick Terminal Lock',
              subtitle:
                  'Lock this workstation immediately before stepping away from the POS counter.',
              control: OutlinedButton.icon(
                onPressed: () => TerminalSessionLockService.instance.lockNow(),
                icon: const Icon(Icons.lock_outline_rounded, size: 15),
                label: Text(
                  'Lock Terminal Now',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF181513),
                  side: const BorderSide(color: Color(0xFFDFD4C5)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _idleTimeoutLabel(int minutes) {
    switch (minutes) {
      case 0:
        return 'Manual Only';
      case 5:
        return '5 Minutes';
      case 30:
        return '30 Minutes';
      case 60:
        return '60 Minutes';
      case 15:
      default:
        return '15 Minutes';
    }
  }

  int _idleTimeoutMinutesFromLabel(String label) {
    switch (label) {
      case 'Manual Only':
        return 0;
      case '5 Minutes':
        return 5;
      case '30 Minutes':
        return 30;
      case '60 Minutes':
        return 60;
      case '15 Minutes':
      default:
        return 15;
    }
  }

  // ========================================================
  // SUBSCRIPTION & PLAN PANEL (Honest read-only state)
  // ========================================================
  Widget _buildSubscriptionPanel() {
    final activeBizId = CurrentBusinessService.instance.currentBusinessId;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Workspace Subscription Status Card
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2).withOpacity(0.95),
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
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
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
                            'Workspace Subscription',
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 24,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF161412),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        _buildReadOnlyPill('NOT CONNECTED'),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Subscription tier enforcement, renewal billing cycles, and automated plan upgrades are not yet connected to a live billing provider for this workspace.',
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        color: const Color(0xFF6B6358),
                        height: 1.4,
                      ),
                    ),
                    if (activeBizId != null && activeBizId.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Active workspace ID: $activeBizId',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF8C8478),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 22),

        // 2. Resource Allocation & Limits Card (Honest state)
        _buildCard(
          icon: Icons.bar_chart_outlined,
          title: 'Resource Allocation & Plan Quotas',
          subtitle:
              'Automated plan metering and API quota tracking for this workspace.',
          children: [
            _buildSettingRow(
              title: 'Locations & Team Seat Quotas',
              subtitle:
                  'Live plan limits are not yet enforced here. Manage active locations and staff under Settings > Locations and Team Directory.',
              control: _buildReadOnlyPill('Not configured'),
            ),
            _buildDivider(),
            _buildSettingRow(
              title: 'Catalog & API Metering',
              subtitle:
                  'Automated SKU capacity limits and weekly API call counters are not yet connected.',
              control: _buildReadOnlyPill('Unavailable'),
            ),
          ],
        ),
        const SizedBox(height: 18),

        // 3. Enterprise Contact Banner (Truthful clipboard action)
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
                        'Questions about workspace plans or enterprise deployments? Reach out to sales@threadstock.ai.',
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
              OutlinedButton.icon(
                onPressed: () => _copyTextWithFeedback(
                  'sales@threadstock.ai',
                  'Copied sales@threadstock.ai to clipboard.',
                ),
                icon: const Icon(
                  Icons.copy_rounded,
                  size: 15,
                  color: Color(0xFFBA8A55),
                ),
                label: Text(
                  'Copy Sales Email',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white.withOpacity(0.85),
                  foregroundColor: const Color(0xFF1E1C1A),
                  side: const BorderSide(color: Color(0xFFDECDB9), width: 1.1),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ========================================================
  // REUSABLE CARD, NOTICE, PILL & SETTING ROW BUILDERS
  // ========================================================
  Widget _buildSettingsInfoNotice(String message) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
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
              message,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF5A4E42),
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReadOnlyPill(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFFF5EFE6),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFDECDB9)),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF6B6358),
        ),
      ),
    );
  }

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

          // Right: Interactive or Read-Only Control
          control,
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return const Divider(color: Color(0xFFEDE5DA), height: 1);
  }

  // Segmented Control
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

  // Smooth warm caramel switch toggle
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
