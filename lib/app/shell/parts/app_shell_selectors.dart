// ignore_for_file: deprecated_member_use
part of '../app_shell.dart';

extension _AppShellSelectors on AppShellState {
  Widget _buildInsightsViewSelector() {
    return PopupMenuButton<String>(
      key: const ValueKey('topbar_insights_view_dropdown'),
      tooltip: 'Switch Insights View',
      offset: const Offset(0, 36),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      onSelected: (val) {
        _updateState(() {
          _insightsSubSection = val;
          if (val == 'report_studio') {
            _insightsTitle = 'Report Studio';
          } else if (val == 'weekly_sales_summary') {
            _insightsTitle = 'Weekly Sales Summary';
          } else if (val == 'restock_recommendation') {
            _insightsTitle = 'Restock Recommendation';
          } else if (val == 'dead_stock') {
            _insightsTitle = 'Dead Stock Analysis';
          } else if (val == 'anomaly_center') {
            _insightsTitle = 'Anomaly Center';
          } else if (val == 'forecast_accuracy') {
            _insightsTitle = 'Forecast Accuracy';
          } else if (val == 'profitability') {
            _insightsTitle = 'Profitability Analysis';
          } else if (val == 'locations') {
            _insightsTitle = 'Location Comparison';
          } else if (val == 'suppliers') {
            _insightsTitle = 'Supplier Performance';
          }
        });
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          key: const ValueKey('insights_menu_report_studio'),
          value: 'report_studio',
          child: Row(
            children: [
              const Icon(Icons.bar_chart_rounded, size: 16, color: Color(0xFF8D6433)),
              const SizedBox(width: 8),
              Text(
                'Report Studio',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'report_studio' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('insights_menu_weekly_sales'),
          value: 'weekly_sales_summary',
          child: Row(
            children: [
              const Icon(Icons.table_chart_outlined, size: 16, color: Color(0xFF2662A6)),
              const SizedBox(width: 8),
              Text(
                'Weekly Sales Summary',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'weekly_sales_summary' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('insights_menu_restock'),
          value: 'restock_recommendation',
          child: Row(
            children: [
              const Icon(Icons.auto_awesome_outlined, size: 16, color: Color(0xFF2E6E38)),
              const SizedBox(width: 8),
              Text(
                'Restock Recommendation',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'restock_recommendation' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('insights_menu_dead_stock'),
          value: 'dead_stock',
          child: Row(
            children: [
              const Icon(Icons.archive_outlined, size: 16, color: Color(0xFF6B6358)),
              const SizedBox(width: 8),
              Text(
                'Dead Stock Analysis',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'dead_stock' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
        PopupMenuItem(
          key: const ValueKey('insights_menu_anomalies'),
          value: 'anomaly_center',
          child: Row(
            children: [
              const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFB45309)),
              const SizedBox(width: 8),
              Text(
                'Anomaly Center',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: _insightsSubSection == 'anomaly_center' ? FontWeight.w600 : FontWeight.w400,
                  color: const Color(0xFF181513),
                ),
              ),
            ],
          ),
        ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFF1EBE4),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFDED5CA)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Views',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF1E293B),
              ),
            ),
            const SizedBox(width: 4),
            const Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 14,
              color: Color(0xFF64748B),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLocationDropdown() {
    final business = CurrentBusinessService.instance;
    final businessId = business.currentBusinessId;
    final canSelectAll =
        businessId != null && business.canSelectAllLocations(businessId);
    if (_availableLocations.isEmpty) {
      return Row(
        key: const ValueKey('topbar_location_empty_state'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: const Color(0xFFF3ECE2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFDFD4C5)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.location_off_outlined,
                  size: 14,
                  color: Color(0xFF8C8478),
                ),
                const SizedBox(width: 6),
                Text(
                  _locationStateLabel,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF6B6358),
                  ),
                ),
              ],
            ),
          ),
          if (_locationStateLabel == 'No location configured' &&
              AuthorizationService.instance.can('settings.manage')) ...[
            const SizedBox(width: 8),
            InkWell(
              onTap: () {
                _updateState(() {
                  _selectedIndex = 9;
                  _settingsSection = 'add_location';
                  _settingsTitle = 'Add Location';
                });
              },
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFD4AF37).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: const Color(0xFFD4AF37).withOpacity(0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.add_rounded,
                      size: 14,
                      color: Color(0xFF997A15),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Add Location',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF997A15),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    }

    return ThreadStockTooltip.fromKey(
      TooltipKey.locationSelector,
      suppressNotifier: _locationTooltipSuppressed,
      child: ThreadStockDropdown<String>(
        key: const ValueKey('topbar_location_dropdown'),
        value: _selectedLocation,
        isBorderless: true,
        menuWidth: 260,
        triggerLabel: (item) => item.title,
        onMenuStateChanged: (isOpen) {
          _locationTooltipSuppressed.value = isOpen;
        },
        items: [
          if (canSelectAll)
            const ThreadStockDropdownItem(
              value: 'all',
              title: 'All Locations',
              icon: Icons.storefront_outlined,
            ),
          ..._availableLocations.map(
            (l) => ThreadStockDropdownItem(
              value: l.id,
              title: (l.city != null && l.city!.trim().isNotEmpty)
                  ? '${l.name} (${l.city!.trim()})'
                  : l.name,
              subtitle: l.locationType == 'warehouse'
                  ? 'Warehouse'
                  : 'Retail Store',
              icon: Icons.warehouse_outlined,
            ),
          ),
        ],
        onChanged: (val) {
          if (businessId != business.currentBusinessId || businessId == null)
            return;
          if ((val == 'all' && business.canSelectAllLocations(businessId)) ||
              _availableLocations.any(
                (location) =>
                    location.id == val &&
                    AuthorizationService.instance.hasLocationAccess(
                      val,
                      businessId: businessId,
                    ),
              )) {
            _updateState(() => _selectedLocation = val);
            CurrentBusinessService.instance.setSelectedLocation(val);
          }
        },
        footerAction: ThreadStockDropdownAction(
          label: 'Manage locations',
          icon: Icons.settings_outlined,
          onTap: () {
            _updateState(() => _selectedIndex = 9);
          },
        ),
      ),
    );
  }
}
