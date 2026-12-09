// ignore_for_file: deprecated_member_use
part of '../app_shell.dart';

extension _AppShellTopBarBreadcrumbsPrimary on AppShellState {
  List<Widget>? _tryBuildPrimaryTopBarBreadcrumbs() {
    final items = <Widget>[
                      if (_selectedIndex == 3 &&
                          (_purchasingSubSection == 'returnToSupplier' ||
                              _purchasingTitle == 'Return to Supplier'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              button: true,
                              label: 'Navigate to Purchasing',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_purchasing'),
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _safeSetState(() {
                                  _purchasingSubSection = 'overview';
                                  _purchasingTitle = 'Purchase Orders';
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'Purchasing',
                                    style: GoogleFonts.inter(
                                      fontSize: context.isCompactDesktop
                                          ? 13
                                          : 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Semantics(
                              button: true,
                              label: 'Navigate to POs and Returns',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_pos_returns'),
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _safeSetState(() {
                                  _purchasingSubSection = 'overview';
                                  _purchasingTitle = 'Purchase Orders';
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'POs / Returns',
                                    style: GoogleFonts.inter(
                                      fontSize: context.isCompactDesktop
                                          ? 13
                                          : 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Semantics(
                              label: 'Current page: Return to Supplier',
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Text(
                                  'Return to Supplier',
                                  key: const ValueKey(
                                    'breadcrumb_return_to_supplier',
                                  ),
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 14,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 3 &&
                          _purchasingTitle == 'POs / Returns')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              button: true,
                              label: 'Navigate to Purchasing',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_purchasing'),
                                mouseCursor: SystemMouseCursors.click,
                                borderRadius: BorderRadius.circular(4),
                                onTap: () => _safeSetState(() {
                                  _purchasingSubSection = 'overview';
                                  _purchasingTitle = 'Purchase Orders';
                                }),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 4,
                                  ),
                                  child: Text(
                                    'Purchasing',
                                    style: GoogleFonts.inter(
                                      fontSize: context.isCompactDesktop
                                          ? 13
                                          : 13.5,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 4),
                            Semantics(
                              label: 'Current page: POs / Returns',
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 4,
                                ),
                                child: Text(
                                  'POs / Returns',
                                  key: const ValueKey('breadcrumb_pos_returns'),
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 14,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF181513),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 4 &&
                          _transfersTitle == 'New Stock Transfer')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                _updateState(() => _transfersTitle = 'Stock Transfers');
                              },
                              child: Text(
                                'Transfers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'New Stock Transfer',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 13.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF1E293B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  'Inter-Location Replenishment Ledger',
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 13.5,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 16,
                                  color: Color(0xFF64748B),
                                ),
                              ],
                            ),
                          ],
                        )
                      else if (_selectedIndex == 4 &&
                          (_transfersTitle == 'Receiving' ||
                              _transfersTitle ==
                                  'Inbound Logistics & Shipments' ||
                              _transfersTitle == 'Receiving Workflow' ||
                              _transfersTitle == 'Receive Transfer TR-1042' ||
                              _transfersTitle == 'Dispatch Transfer TR-1042' ||
                              _transfersTitle == 'TR-1042' ||
                              _transfersTitle == 'Active' ||
                              _transfersTitle == 'Transfer Order'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                _updateState(() => _transfersTitle = 'Stock Transfers');
                              },
                              child: Text(
                                'Transfers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            if (_transfersTitle == 'Receiving' ||
                                _transfersTitle ==
                                    'Inbound Logistics & Shipments') ...[
                              InkWell(
                                onTap: () {
                                  _updateState(() => _transfersTitle = 'Receiving');
                                },
                                child: Text(
                                  'Receiving',
                                  style: GoogleFonts.inter(
                                    fontSize: context.isCompactDesktop
                                        ? 13
                                        : 13.5,
                                    fontWeight: FontWeight.w400,
                                    color: const Color(0xFF64748B),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: Color(0xFF94A3B8),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      'Inbound Logistics & Shipments',
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF1E293B),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: Color(0xFF64748B),
                                    ),
                                  ],
                                ),
                              ),
                            ] else if (_transfersTitle ==
                                    'Receiving Workflow' ||
                                _transfersTitle ==
                                    'Receive Transfer TR-1042') ...[
                              Text(
                                'Receiving Workflow',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                              const SizedBox(width: 14),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: const Color(0xFFE2E8F0),
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      _currentLocationDisplay,
                                      style: GoogleFonts.inter(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        color: const Color(0xFF1E293B),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      size: 16,
                                      color: Color(0xFF64748B),
                                    ),
                                  ],
                                ),
                              ),
                            ] else ...[
                              Text(
                                _transfersTitle == 'Dispatch Transfer TR-1042'
                                    ? 'Prepare'
                                    : 'Active',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                              const SizedBox(width: 8),
                              const Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: Color(0xFF94A3B8),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                _transfersTitle == 'Dispatch Transfer TR-1042'
                                    ? 'Dispatch Transfer TR-1042'
                                    : 'TR-1042',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 14,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ],
                          ],
                        )
                      else if (_selectedIndex == 5)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                _updateState(
                                  () => _suppliersTitle = 'Partner Directory',
                                );
                              },
                              child: Text(
                                'Suppliers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _suppliersTitle,
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 8)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Automations',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _automationsTitle,
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'shrinkage_investigation' ||
                              _insightsSubSection == 'investigation'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () {
                                _updateState(() {
                                  _insightsSubSection = 'anomaly_center';
                                  _insightsTitle = 'Anomaly Center';
                                });
                              },
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Insights',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 14,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () {
                                _updateState(() {
                                  _insightsSubSection = 'anomaly_center';
                                  _insightsTitle = 'Anomaly Center';
                                });
                              },
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Anomalies',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 14,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Shrinkage Investigation',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'anomaly_center' ||
                              _insightsSubSection == 'anomalies'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Intelligence',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Anomaly Center',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 7 &&
                          (_aiStudioSubSection == 'proposal_detail' ||
                              _aiStudioTitle == 'Proposal Detail'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Proposal Detail',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 16 : 18,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 7 &&
                          (_aiStudioSubSection == 'demand_forecast' ||
                              _aiStudioTitle == 'Demand Forecast' ||
                              _aiStudioSubSection == 'ai_history' ||
                              _aiStudioTitle == 'AI History' ||
                              _aiStudioSubSection == 'ai_actions' ||
                              _aiStudioTitle == 'AI Actions' ||
                              _aiStudioTitle == 'AI Studio'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'AI Studio',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 16 : 18,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 7)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'AI Studio',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Forecasts',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Demand Forecast',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 6),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex >= 11 && _selectedIndex <= 14)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Catalog Setup',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 13.5,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _selectedIndex == 11
                                  ? 'Categories'
                                  : (_selectedIndex == 12
                                        ? 'Collections'
                                        : (_selectedIndex == 13
                                              ? 'Brands'
                                              : 'Attributes')),
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 0)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Overview',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 18 : 20,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Product details')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  _updateState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Product details',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 13.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Variant Matrix Configurator')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  _updateState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            InkWell(
                              onTap: () => _updateState(
                                () => _inventoryTitle = 'Add Product',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Add Product',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Matrix Setup',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'Create New Product' ||
                              _inventoryTitle == 'Add Product'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  _updateState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Add Product',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Stock Count Reconciliation')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  _updateState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Stock Count Reconciliation',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Q3 Full Inventory Count — Audit Workspace',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Active Stock Count')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  _updateState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Active Stock Count',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Q3 Full Inventory Count — Zone A',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 9 &&
                          (_settingsSection == 'roles_permissions' ||
                              _settingsTitle == 'Roles & Permissions'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _settingsSection = 'system_settings';
                                _settingsTitle = 'System Settings';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Settings',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Roles & Permissions',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: Color(0xFF94A3B8),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _currentLocationDisplay,
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 9 &&
                          (_settingsSection == 'team_directory' ||
                              _settingsTitle == 'Team & Access'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Settings',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 18 : 20,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                                letterSpacing: -0.4,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFE2E8F0),
                            ),
                            const SizedBox(width: 14),
                            InkWell(
                              onTap: () {
                                _updateState(() {
                                  _selectedIndex = 9;
                                  _settingsSection = 'locations';
                                  _settingsTitle = 'Locations';
                                });
                              },
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _currentLocationDisplay,
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF475569),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Labels')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  _updateState(() => _inventoryTitle = 'Inventory'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF64748B),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '/',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF94A3B8),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Labels',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 5,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0xFFE2E8F0),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'All Locations',
                                    style: GoogleFonts.inter(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                      color: const Color(0xFF1E293B),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  const Icon(
                                    Icons.keyboard_arrow_down_rounded,
                                    size: 16,
                                    color: Color(0xFF64748B),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        )
    ];
    return items.isEmpty ? null : items;
  }
}
