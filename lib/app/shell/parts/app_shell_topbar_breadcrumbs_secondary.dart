// ignore_for_file: deprecated_member_use
part of '../app_shell.dart';

extension _AppShellTopBarBreadcrumbsSecondary on AppShellState {
  List<Widget> _buildSecondaryTopBarBreadcrumbs() {
    return <Widget>[
                      if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'Location Details' ||
                              _inventoryTitle == 'SoHo Flagship Store'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  _updateState(() => _inventoryTitle = 'Locations'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Locations',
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
                                () => _inventoryTitle = 'Location Details',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Location Details',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w500,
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
                              'Inventory',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Locations')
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
                              'Locations',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 13.5,
                                fontWeight: FontWeight.w500,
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
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'New Adjustment' ||
                              _inventoryTitle == 'Stock Adjustment' ||
                              _inventoryTitle == 'Adjustments'))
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
                                () => _inventoryTitle = 'New Adjustment',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Adjustments',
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
                              'New Adjustment',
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
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Import Inventory')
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
                                  color: const Color(0xFF2563EB),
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
                              'Import Inventory',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Map & Validate Data')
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
                                  color: const Color(0xFF2563EB),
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
                                () => _inventoryTitle = 'Import Inventory',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Import Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Map & Validate Data',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Validate Rows')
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
                                  color: const Color(0xFF2563EB),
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
                                () => _inventoryTitle = 'Map & Validate Data',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Map & Validate',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Validate Rows',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Review & Import')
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
                                  color: const Color(0xFF2563EB),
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
                                () => _inventoryTitle = 'Validate Rows',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Validate Rows',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Review & Import',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'Damaged Stock & Quarantine' ||
                              _inventoryTitle == 'Damaged Stock'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _inventoryTitle = 'Inventory';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Damaged Stock & Quarantine',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          (_inventoryTitle == 'Stock Ageing Report' ||
                              _inventoryTitle == 'Inventory Ageing'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _inventoryTitle = 'Inventory';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Stock Ageing Report',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 1 &&
                          _inventoryTitle == 'Inventory Analytics')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _inventoryTitle = 'Inventory';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Inventory',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Inventory Analytics',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesSubSection == 'newSale')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _salesSubSection = 'overview';
                                _salesTitle = 'Sales';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'New Sale',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          (_salesSubSection == 'returnExchange' ||
                              _salesTitle == 'Return / Exchange'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _salesSubSection = 'overview';
                                _salesTitle = 'Sales';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Return / Exchange',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesSubSection == 'customers')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _salesSubSection = 'analytics';
                                _salesTitle = 'Sales Analytics';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Customers',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesSubSection == 'heldSales')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _salesSubSection = 'analytics';
                                _salesTitle = 'Sales Analytics';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Held Sales',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesSubSection == 'invoice')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _salesSubSection = 'analytics';
                                _salesTitle = 'Sales Analytics';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Sales',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Sale Invoice',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2 &&
                          _salesTitle == 'Sales Analytics')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sales Analytics',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181512),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            Text(
                              'All India Operations',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14.5,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF6B6358),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 2)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Sales',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 18 : 20,
                                fontWeight: FontWeight.w700,
                                color: const Color(0xFF181513),
                                letterSpacing: -0.4,
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 3 &&
                          _purchasingSubSection == 'createPo')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _purchasingSubSection = 'overview';
                                _purchasingTitle = 'Purchase Orders';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Purchasing',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Create Purchase Order',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 3 &&
                          _purchasingSubSection == 'poDetail')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(() {
                                _purchasingSubSection = 'overview';
                                _purchasingTitle = 'Purchase Orders';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Purchasing',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'PO Details',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'weekly_sales_summary' ||
                              _insightsTitle == 'Weekly Sales Summary'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              key: const ValueKey('breadcrumb_insights_to_report_studio'),
                              onTap: () => _updateState(() {
                                _insightsSubSection = 'report_studio';
                                _insightsTitle = 'Report Studio';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Report Studio',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop ? 13 : 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF2563EB),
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
                              'Weekly Sales Summary',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            _buildInsightsViewSelector(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'report_studio' ||
                              _insightsTitle == 'Report Studio'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Report Studio',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181512),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            _buildInsightsViewSelector(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          _insightsSubSection == 'dead_stock')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Dead Stock Analysis',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181512),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            Text(
                              'Stockage Age > 90 Days',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14.5,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF355E82),
                              ),
                            ),
                            const SizedBox(width: 14),
                            _buildInsightsViewSelector(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'restock_recommendation' ||
                              _insightsTitle == 'Restock Recommendation'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              key: const ValueKey('breadcrumb_restock_to_report_studio'),
                              onTap: () => _updateState(() {
                                _insightsSubSection = 'report_studio';
                                _insightsTitle = 'Report Studio';
                              }),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Report Studio',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: const Color(0xFF2563EB),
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
                              'Restock Recommendation',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                            const SizedBox(width: 14),
                            _buildInsightsViewSelector(),
                            const SizedBox(width: 10),
                            _buildLocationDropdown(),
                          ],
                        )
                      else if (_selectedIndex == 6 &&
                          (_insightsSubSection == 'profitability' ||
                              _insightsSubSection == 'locations' ||
                              _insightsSubSection == 'suppliers' ||
                              _insightsSubSection == 'forecast_accuracy'))
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Intelligence Hub',
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 15 : 17,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181512),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Container(
                              width: 1,
                              height: 18,
                              color: const Color(0xFFDCD2C3),
                            ),
                            const SizedBox(width: 14),
                            Text(
                              _insightsSubSection == 'locations'
                                  ? 'Location Comparison'
                                  : (_insightsSubSection == 'suppliers'
                                        ? 'Supplier Performance'
                                        : (_insightsSubSection ==
                                                  'forecast_accuracy'
                                              ? 'Forecast Accuracy'
                                              : 'Profitability Analysis')),
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14.5,
                                fontWeight: FontWeight.w400,
                                color: const Color(0xFF6B6358),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 3 &&
                          _purchasingSubSection == 'returnToSupplier')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              button: true,
                              label: 'Navigate to Purchasing',
                              child: InkWell(
                                key: const ValueKey('breadcrumb_purchasing_alt'),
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
                                key: const ValueKey('breadcrumb_pos_returns_alt'),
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
                                    'breadcrumb_return_to_supplier_alt',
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
                      else if (_selectedIndex == 4 &&
                          _transfersTitle == 'New Stock Transfer')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () =>
                                  _updateState(() => _transfersTitle = 'Transfers'),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Transfers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else if (_selectedIndex == 5 &&
                          _suppliersTitle == 'Partner Directory')
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            InkWell(
                              onTap: () => _updateState(
                                () => _suppliersTitle = 'Partner Directory',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Suppliers',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              'Partner Directory',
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
                            InkWell(
                              onTap: () => _updateState(
                                () => _catalogSubSection = 'categories',
                              ),
                              borderRadius: BorderRadius.circular(4),
                              child: Text(
                                'Catalog Manager',
                                style: GoogleFonts.inter(
                                  fontSize: context.isCompactDesktop
                                      ? 13
                                      : 13.5,
                                  fontWeight: FontWeight.w400,
                                  color: const Color(0xFF2563EB),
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
                              _catalogSubSection == 'brands'
                                  ? 'Brands'
                                  : (_catalogSubSection == 'collections'
                                        ? 'Collections'
                                        : (_catalogSubSection == 'attributes'
                                              ? 'Attributes'
                                              : 'Categories')),
                              style: GoogleFonts.inter(
                                fontSize: context.isCompactDesktop ? 13 : 14,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ],
                        )
                      else ...[
                        (_selectedIndex == 9 && _settingsTitle.contains(' > '))
                            ? _buildSettingsBreadcrumbTitle()
                            : Text(
                                _selectedIndex == 9
                                    ? _settingsTitle
                                    : _getPageTitle(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ThreadStockTypography.shellTitle(
                                  context,
                                ),
                              ),
                        if (!(_selectedIndex == 9 &&
                            _settingsTitle.contains(' > '))) ...[
                          const SizedBox(width: 14),
                          Container(
                            width: 1,
                            height: 20,
                            color: const Color(0xFFDCD2C3),
                          ),
                          const SizedBox(width: 14),
                        ],
                      ],
    ];
  }

  String _getPageTitle() {
    switch (_selectedIndex) {
      case 0:
        return _overviewTitle;
      case 1:
        return _inventoryTitle;
      case 2:
        return _salesTitle;
      case 3:
        return _purchasingTitle;
      case 4:
        return 'Transfers';
      case 5:
        return 'Suppliers';
      case 6:
        return _insightsTitle;
      case 7:
        return _aiStudioTitle;
      case 8:
        return _automationsTitle;
      case 9:
        return 'Settings';
      case 10:
        return 'My Profile';
      case 11:
        return 'Catalog Manager';
      case 12:
        return 'Collections';
      case 13:
        return 'Brands';
      case 14:
        return 'Attributes';
      case 15:
        return 'Customers';
      case 16:
        return _settingsTitle.isNotEmpty && _settingsTitle != 'Settings'
            ? _settingsTitle
            : 'Team & Access';
      default:
        return 'Operational Overview';
    }
  }

  Widget _buildSettingsBreadcrumbTitle() {
    final parts = _settingsTitle.split(' > ');
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (int i = 0; i < parts.length; i++) ...[
          if (i > 0) ...[
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Text(
                '›',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF9E958A),
                ),
              ),
            ),
          ],
          InkWell(
            onTap: () {
              if (i == 0) {
                if (parts[0] == 'Integrations') {
                  _updateState(() {
                    _settingsSection = 'integrations';
                    _settingsTitle = 'Settings > Integrations';
                    _settingsSubtitle =
                        'Link e-commerce channels, courier aggregators, and enterprise accounting software.';
                  });
                } else {
                  _updateState(() {
                    _settingsSection = 'system_settings';
                    _settingsTitle = 'Settings';
                    _settingsSubtitle = '';
                  });
                }
              } else if (i == 1 && parts[1] == 'System Status') {
                _updateState(() {
                  _settingsSection = 'system_settings';
                  _settingsTitle = 'Settings';
                  _settingsSubtitle = '';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Roles' || parts[1] == 'Roles & Permissions')) {
                _updateState(() {
                  _settingsSection = 'roles_permissions';
                  _settingsTitle = 'Roles & Permissions';
                  _settingsSubtitle =
                      'Manage workspace roles, permissions and granular system capabilities.';
                });
              } else if (i == 1 && parts[1] == 'Sales Channels') {
                _updateState(() {
                  _settingsSection = 'sales_channels';
                  _settingsTitle = 'Settings > Sales Channels';
                  _settingsSubtitle =
                      'Connect, manage and configure active physical or digital checkout points of sale.';
                });
              } else if (i == 1 && parts[1] == 'Integrations') {
                _updateState(() {
                  _settingsSection = 'integrations';
                  _settingsTitle = 'Settings > Integrations';
                  _settingsSubtitle =
                      'Link e-commerce channels, courier aggregators, and enterprise accounting software.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Notification Settings' ||
                      parts[1] == 'Notifications Schema' ||
                      parts[1] == 'Notification Preferences')) {
                _updateState(() {
                  _settingsSection = 'notification_settings';
                  _settingsTitle = 'Settings > Notification Settings';
                  _settingsSubtitle =
                      'Choose which alerts you wish to receive across each system channel.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Barcode & Printing' || parts[1] == 'Barcode')) {
                _updateState(() {
                  _settingsSection = 'barcode_printing';
                  _settingsTitle = 'Settings > Barcode & Printing';
                  _settingsSubtitle =
                      'Configure barcode settings, manage printers and customize label templates.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Inventory Rules' || parts[1] == 'Rules')) {
                _updateState(() {
                  _settingsSection = 'inventory_rules';
                  _settingsTitle = 'Settings > Inventory Rules';
                  _settingsSubtitle =
                      'Define stock thresholds, reorder logic, and additional inventory rules for your business.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Purchasing Defaults' ||
                      parts[1] == 'Purchasing')) {
                _updateState(() {
                  _settingsSection = 'purchasing_defaults';
                  _settingsTitle = 'Settings > Purchasing Defaults';
                  _settingsSubtitle =
                      'Configure buying, receiving and cost settings for your business.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Transfer Settings' ||
                      parts[1] == 'Transfers')) {
                _updateState(() {
                  _settingsSection = 'transfer_settings';
                  _settingsTitle = 'Settings > Transfer Settings';
                  _settingsSubtitle =
                      'Configure stock transfer workflows, transit times and receiving preferences.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'Import / Export Center' ||
                      parts[1] == 'Import / Export' ||
                      parts[1] == 'Import/Export Studio')) {
                _updateState(() {
                  _settingsSection = 'import_export';
                  _settingsTitle = 'Settings > Import / Export Center';
                  _settingsSubtitle =
                      'Import and export your business data with ease. Manage files, track history, and ensure data accuracy.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'API & Webhooks' ||
                      parts[1] == 'Webhooks' ||
                      parts[1] == 'API')) {
                _updateState(() {
                  _settingsSection = 'api_webhooks';
                  _settingsTitle = 'Settings > API & Webhooks';
                  _settingsSubtitle =
                      'Manage API access, configure webhooks, and integrate with external systems.';
                });
              } else if (i == 1 &&
                  (parts[1] == 'System Audit Log' ||
                      parts[1] == 'Audit Log' ||
                      parts[1] == 'Activity Logs')) {
                _updateState(() {
                  _settingsSection = 'audit_log';
                  _settingsTitle = 'Settings > System Audit Log';
                  _settingsSubtitle =
                      'Track all system changes, user actions, and important events across ThreadStock.';
                });
              }
            },
            borderRadius: BorderRadius.circular(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    parts[i],
                    style: i == parts.length - 1
                        ? GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF181614),
                          )
                        : GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF7E766B),
                          ),
                  ),
                  if (i == parts.length - 1 &&
                      (parts[i] == 'Notification Settings' ||
                          parts[i] == 'Notifications Schema' ||
                          parts[i] == 'Notification Preferences' ||
                          parts[i] == 'Barcode & Printing' ||
                          parts[i] == 'Barcode' ||
                          parts[i] == 'Inventory Rules' ||
                          parts[i] == 'Rules' ||
                          parts[i].contains('Warehouse') ||
                          parts[i].contains('Purchasing Defaults') ||
                          parts[i].contains('Transfer Settings') ||
                          parts[i].contains('Import / Export') ||
                          parts[i].contains('API & Webhooks') ||
                          parts[i].contains('Audit Log') ||
                          parts[i].contains('Sync'))) ...[
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: Color(0xFF181614),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
