// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/widgets/threadstock_hover_row.dart';
import '../../data/transfers_repository.dart';

class InboundShipmentItem {
  InboundShipmentItem({
    required this.transferNumber,
    String? poNumber,
    String? supplierCode,
    String? supplierName,
    String? sourceLocationCode,
    String? sourceLocationName,
    this.sourceLocationId,
    this.destinationLocationId,
    this.destinationLocationName,
    String? createdDate,
    DateTime? createdAt,
    String? expectedDatePrimary,
    String? expectedDateSecondary,
    required this.itemsCount,
    required this.status,
    this.domainStatus,
    String? trackingId,
    this.isSelected = false,
    this.transferId,
  })  : poNumber = poNumber ?? transferNumber,
        supplierCode = supplierCode ?? sourceLocationCode ?? 'TRF',
        supplierName = supplierName ?? sourceLocationName ?? 'Source',
        sourceLocationCode = sourceLocationCode ?? supplierCode ?? 'TRF',
        sourceLocationName = sourceLocationName ?? supplierName ?? 'Source',
        createdDate = createdDate ?? (createdAt != null ? '' : '—'),
        expectedDatePrimary = expectedDatePrimary ??
            (createdDate != null && createdDate.isNotEmpty && createdDate != '—'
                ? createdDate
                : '—'),
        expectedDateSecondary = expectedDateSecondary ?? '—',
        trackingId = trackingId ?? '—',
        createdAt = createdAt ??
            (createdDate != null &&
                    createdDate != '—' &&
                    createdDate.isNotEmpty
                ? DateTime.tryParse(createdDate)
                : null);

  final String? transferId;
  final String? sourceLocationId;
  final String? destinationLocationId;
  final String poNumber;
  final String supplierCode;
  final String supplierName;
  final String transferNumber;
  final String sourceLocationCode;
  final String sourceLocationName;
  final String? destinationLocationName;
  final String createdDate;
  final DateTime? createdAt;
  final String expectedDatePrimary;
  final String expectedDateSecondary;
  final String itemsCount;
  final String status;
  final String? domainStatus;
  final String trackingId;
  bool isSelected;
}

class ReceivingQueueView extends StatefulWidget {
  const ReceivingQueueView({
    super.key,
    this.shipments,
    this.initialShipments,
    this.destinationLocationId,
    this.isLoading = false,
    this.hasError = false,
    this.errorMessage,
    this.onRetry,
    this.repository,
    this.clock,
    this.onSelectPo,
    this.onSelectTransfer,
    this.onLogReceipt,
    this.onDateRangeSelected,
  });

  final List<InboundShipmentItem>? shipments;
  final List<InboundShipmentItem>? initialShipments;
  final String? destinationLocationId;
  final bool isLoading;
  final bool hasError;
  final String? errorMessage;
  final VoidCallback? onRetry;
  final TransfersRepository? repository;
  final DateTime Function()? clock;
  final ValueChanged<String>? onSelectPo;
  final ValueChanged<String>? onSelectTransfer;
  final VoidCallback? onLogReceipt;
  final ValueChanged<String>? onDateRangeSelected;

  @override
  State<ReceivingQueueView> createState() => _ReceivingQueueViewState();
}

class _ReceivingQueueViewState extends State<ReceivingQueueView> {
  int _selectedTab = 0; // 0: All Inbound, 1: In Transit, 2: Pending, 3: Received
  final TextEditingController _searchController = TextEditingController();
  bool _selectAll = false;
  late String _selectedDateRange;
  DateTime? _startDate;
  DateTime? _endDate;

  List<InboundShipmentItem> _shipments = [];

  bool get _isLoadingEffective => widget.isLoading;
  bool get _hasErrorEffective => widget.hasError;
  String? get _errorMessageEffective => widget.errorMessage;
  VoidCallback? get _onRetryEffective => widget.onRetry;

  DateTime get _now => widget.clock != null ? widget.clock!() : DateTime.now();

  static const _monthNames = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
  ];

  static const _monthFullNames = [
    'January', 'February', 'March', 'April', 'May', 'June',
    'July', 'August', 'September', 'October', 'November', 'December'
  ];

  int _daysInMonth(int year, int month) {
    return DateTime.utc(year, month + 1, 0).day;
  }

  String _formatMonthRange(DateTime d) {
    final m = _monthNames[d.month - 1];
    final lastDay = _daysInMonth(d.year, d.month);
    return '$m 01, ${d.year} – $m $lastDay, ${d.year}';
  }

  String _formatShort(DateTime d) {
    final m = _monthNames[d.month - 1];
    final day = d.day.toString().padLeft(2, '0');
    return '$m $day, ${d.year}';
  }

  List<InboundShipmentItem> get _destinationFilteredShipments {
    final destId = widget.destinationLocationId;
    if (destId == null || destId.isEmpty) {
      return _shipments;
    }
    return _shipments.where((item) {
      if (item.destinationLocationId != null &&
          item.destinationLocationId!.isNotEmpty) {
        return item.destinationLocationId == destId;
      }
      return false;
    }).toList();
  }

  List<InboundShipmentItem> get _dateFilteredShipments {
    return _destinationFilteredShipments.where((item) {
      if (_startDate != null && _endDate != null) {
        if (item.createdAt == null) {
          // Unknown/missing dates are excluded from specific date range intervals
          return false;
        }
        final itemCreated =
            item.createdAt!.isUtc ? item.createdAt! : item.createdAt!.toUtc();
        // Half-open interval [startUtc, endUtc)
        if (itemCreated.isBefore(_startDate!) ||
            !itemCreated.isBefore(_endDate!)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  int get _inTransitCount => _dateFilteredShipments
      .where((s) => s.status == 'In Transit' || s.domainStatus == 'in_transit')
      .length;
  int get _pendingCount => _dateFilteredShipments
      .where((s) => s.status == 'Pending' || s.domainStatus == 'pending')
      .length;
  int get _receivedCount => _dateFilteredShipments
      .where((s) =>
          s.status == 'Received' ||
          s.status == 'Completed' ||
          s.domainStatus == 'received' ||
          s.domainStatus == 'completed' ||
          s.status == 'Partial Receipt')
      .length;

  @override
  void initState() {
    super.initState();
    final now = _now;
    final nowUtc = now.isUtc ? now : now.toUtc();
    _selectedDateRange = _formatMonthRange(nowUtc);
    // UTC Half-open interval: [startOfMonthUtc, startOfNextMonthUtc)
    _startDate = DateTime.utc(nowUtc.year, nowUtc.month, 1);
    _endDate = DateTime.utc(nowUtc.year, nowUtc.month + 1, 1);

    final supplied = widget.shipments ?? widget.initialShipments;
    _shipments = List<InboundShipmentItem>.from(supplied ?? []);
  }

  @override
  void didUpdateWidget(ReceivingQueueView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final supplied = widget.shipments ?? widget.initialShipments;
    final oldSupplied = oldWidget.shipments ?? oldWidget.initialShipments;
    if (supplied != oldSupplied) {
      setState(() {
        _shipments = List<InboundShipmentItem>.from(supplied ?? []);
      });
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<InboundShipmentItem> get _filteredShipments {
    final query = _searchController.text.trim().toLowerCase();
    return _dateFilteredShipments.where((item) {
      if (_selectedTab == 1 &&
          item.status != 'In Transit' &&
          item.domainStatus != 'in_transit') {
        return false;
      }
      if (_selectedTab == 2 &&
          item.status != 'Pending' &&
          item.domainStatus != 'pending') {
        return false;
      }
      if (_selectedTab == 3 &&
          item.status != 'Received' &&
          item.status != 'Completed' &&
          item.domainStatus != 'received' &&
          item.domainStatus != 'completed' &&
          item.status != 'Partial Receipt') {
        return false;
      }

      if (query.isNotEmpty) {
        final matches = item.transferNumber.toLowerCase().contains(query) ||
            item.sourceLocationName.toLowerCase().contains(query) ||
            (item.destinationLocationName?.toLowerCase().contains(query) ??
                false) ||
            item.status.toLowerCase().contains(query);
        if (!matches) return false;
      }
      return true;
    }).toList();
  }

  void _toggleSelectAll(bool? val) {
    setState(() {
      _selectAll = val ?? false;
      for (final s in _shipments) {
        s.isSelected = _selectAll;
      }
    });
  }

  void _showDatePickerModal() {
    final now = _now;
    final nowUtc = now.isUtc ? now : now.toUtc();
    final currMonth = _formatMonthRange(nowUtc);
    final last30Start = nowUtc.subtract(const Duration(days: 30));
    final last30Range = '${_formatShort(last30Start)} – ${_formatShort(nowUtc)}';

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Text(
          'Select Receiving Window',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: Colors.transparent,
              child: ListTile(
                title: Text(
                  '${_monthFullNames[nowUtc.month - 1]} ${nowUtc.year} (Current Month)',
                ),
                subtitle: Text(currMonth),
                leading: const Icon(
                  Icons.calendar_month,
                  color: Color(0xFFB45309),
                ),
                onTap: () {
                  setState(() {
                    _selectedDateRange = currMonth;
                    _startDate = DateTime.utc(nowUtc.year, nowUtc.month, 1);
                    _endDate = DateTime.utc(nowUtc.year, nowUtc.month + 1, 1);
                  });
                  widget.onDateRangeSelected?.call(currMonth);
                  Navigator.of(ctx).pop();
                },
              ),
            ),
            Material(
              color: Colors.transparent,
              child: ListTile(
                title: const Text('Last 30 Days'),
                subtitle: Text(last30Range),
                leading: const Icon(Icons.date_range, color: Color(0xFF64748B)),
                onTap: () {
                  setState(() {
                    _selectedDateRange = last30Range;
                    _startDate = DateTime.utc(
                      last30Start.year,
                      last30Start.month,
                      last30Start.day,
                    );
                    _endDate = DateTime.utc(
                      nowUtc.year,
                      nowUtc.month,
                      nowUtc.day,
                    ).add(const Duration(days: 1));
                  });
                  widget.onDateRangeSelected?.call(last30Range);
                  Navigator.of(ctx).pop();
                },
              ),
            ),
            Material(
              color: Colors.transparent,
              child: ListTile(
                title: const Text('All Inbound Dates'),
                subtitle: const Text('Show all records regardless of date'),
                leading:
                    const Icon(Icons.all_inclusive, color: Color(0xFF64748B)),
                onTap: () {
                  setState(() {
                    _selectedDateRange = 'All Inbound Dates';
                    _startDate = null;
                    _endDate = null;
                  });
                  widget.onDateRangeSelected?.call('All Inbound Dates');
                  Navigator.of(ctx).pop();
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showAiInsightsModal() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: const Icon(
                Icons.auto_awesome,
                color: Color(0xFFD97706),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Text(
              'AI Receiving Intelligence Guide',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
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
                'ThreadStock AI continuously syncs your inbound supply chain with real-time delivery telemetry:',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF4B5563),
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 16),
              _buildInsightBullet(
                'Auto-Match POs',
                'Advanced Optical Character Recognition (OCR) and barcode reading cross-reference packing lists with purchase orders automatically.',
              ),
              const SizedBox(height: 12),
              _buildInsightBullet(
                'Discrepancy Resolution',
                'Instantly flags quantity shortages, lot misallocations, or fabric flaws before merchandise enters sellable stock.',
              ),
              const SizedBox(height: 12),
              _buildInsightBullet(
                'Automated Ledger Entries',
                'Double-entry inventory events are drafted in real time, pending warehouse floor manager sign-off.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Close',
              style: GoogleFonts.inter(color: const Color(0xFF64748B)),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInsightBullet(String title, String desc) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(
          Icons.check_circle_outline_rounded,
          color: Color(0xFF16A34A),
          size: 18,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                desc,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF6B7280),
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Top Header
          _buildHeader(),
          const SizedBox(height: 20),

          // 2. Metrics Cards Row
          _buildMetricsRow(),
          const SizedBox(height: 28),

          // 3. Inbound Inventory Queue Section
          _buildQueueSection(),
          const SizedBox(height: 24),

          // 4. AI Receiving Insights Bottom Banner
          _buildAiInsightsBanner(),
          const SizedBox(height: 32),
        ],
      ),
    );
  }

  // 1. Header
  Widget _buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Receiving',
                style: GoogleFonts.inter(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Track and manage inbound shipments, receipts and inventory availability.',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF6B7280),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Row(
          children: [
            // Date Picker Dropdown Pill
            InkWell(
              key: const ValueKey('queue_date_filter_btn'),
              onTap: _showDatePickerModal,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFD1D5DB)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.calendar_today_outlined,
                      size: 15,
                      color: Color(0xFF4B5563),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _selectedDateRange,
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF111827),
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 16,
                      color: Color(0xFF6B7280),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),

            // + Log Receipt Primary Button
            ElevatedButton.icon(
              onPressed: widget.onLogReceipt ??
                  (widget.onSelectTransfer != null
                      ? null
                      : () => widget.onSelectPo?.call('PO-0847')),
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Log Receipt'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                textStyle: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // 2. Metrics Cards Row
  Widget _buildMetricsRow() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 900;
        final card1 = _buildMetricCard(
          icon: Icons.schedule_outlined,
          iconBg: const Color(0xFFF1F5F9),
          iconColor: const Color(0xFF64748B),
          label: 'Expected Today',
          value: 'Unavailable',
          badgeText: 'Not tracked for transfers',
          badgeBg: const Color(0xFFF1F5F9),
          badgeColor: const Color(0xFF64748B),
        );
        final card2 = _buildMetricCard(
          icon: Icons.local_shipping_outlined,
          iconBg: const Color(0xFFEFF6FF),
          iconColor: const Color(0xFF2563EB),
          label: 'In Transit',
          value: _inTransitCount == 1 ? '1 Transfer' : '$_inTransitCount Transfers',
          badgeText: 'Awaiting Arrival',
          badgeBg: const Color(0xFFEFF6FF),
          badgeColor: const Color(0xFF2563EB),
        );
        final card3 = _buildMetricCard(
          icon: Icons.check_circle_outline_rounded,
          iconBg: const Color(0xFFDCFCE7),
          iconColor: const Color(0xFF16A34A),
          label: 'Received',
          value: _receivedCount == 1 ? '1 Transfer' : '$_receivedCount Transfers',
          badgeText: 'Completed',
          badgeBg: const Color(0xFFDCFCE7),
          badgeColor: const Color(0xFF15803D),
        );
        final card4 = _buildMetricCard(
          icon: Icons.pending_actions_outlined,
          iconBg: const Color(0xFFFEF3C7),
          iconColor: const Color(0xFFD97706),
          label: 'Pending Dispatch',
          value: _pendingCount == 1 ? '1 Transfer' : '$_pendingCount Transfers',
          badgeText: _pendingCount > 0 ? 'Requires Action' : 'All Dispatched',
          badgeBg: const Color(0xFFFFFBEB),
          badgeColor: const Color(0xFFB45309),
        );

        if (isCompact) {
          return Column(
            children: [
              Row(
                children: [
                  Expanded(child: card1),
                  const SizedBox(width: 14),
                  Expanded(child: card2),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(child: card3),
                  const SizedBox(width: 14),
                  Expanded(child: card4),
                ],
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: card1),
            const SizedBox(width: 16),
            Expanded(child: card2),
            const SizedBox(width: 16),
            Expanded(child: card3),
            const SizedBox(width: 16),
            Expanded(child: card4),
          ],
        );
      },
    );
  }

  Widget _buildMetricCard({
    required IconData icon,
    required Color iconBg,
    required Color iconColor,
    required String label,
    required String value,
    required String badgeText,
    required Color badgeBg,
    required Color badgeColor,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(color: iconBg, shape: BoxShape.circle),
            child: Icon(icon, color: iconColor, size: 21),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B7280),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF111827),
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      badgeText,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: badgeColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // 3. Queue Section
  Widget _buildQueueSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Title + Search + Filter
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          runSpacing: 10,
          children: [
            Text(
              'Inbound Inventory Queue',
              style: GoogleFonts.inter(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
            Row(
              children: [
                // Search field
                Container(
                  width: 280,
                  height: 38,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFD1D5DB)),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.search_rounded,
                        size: 18,
                        color: Color(0xFF9CA3AF),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          key: const ValueKey('queue_search_input'),
                          controller: _searchController,
                          style: GoogleFonts.inter(fontSize: 13),
                          decoration: const InputDecoration(
                            hintText: 'Search PO, supplier, or tracking ID...',
                            hintStyle: TextStyle(
                              color: Color(0xFF9CA3AF),
                              fontSize: 12.5,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),

                // Filter button
                OutlinedButton.icon(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Filter options: All locations and suppliers active.',
                        ),
                        backgroundColor: Color(0xFF181513),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  icon: const Icon(Icons.filter_list_rounded, size: 16),
                  label: const Text('Filter'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF374151),
                    side: const BorderSide(color: Color(0xFFD1D5DB)),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    textStyle: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),

        // Filter Tabs
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _buildFilterPill(
                label: 'All Inbound',
                count: _dateFilteredShipments.length,
                index: 0,
              ),
              const SizedBox(width: 10),
              _buildFilterPill(
                label: 'In Transit',
                count: _inTransitCount,
                index: 1,
              ),
              const SizedBox(width: 10),
              _buildFilterPill(
                label: 'Pending',
                count: _pendingCount,
                index: 2,
              ),
              const SizedBox(width: 10),
              _buildFilterPill(
                label: 'Received',
                count: _receivedCount,
                index: 3,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),

        // Queue Table Card
        Container(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 28,
                      child: Checkbox(
                        value: _selectAll,
                        onChanged: _toggleSelectAll,
                        activeColor: const Color(0xFFD97706),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'TRANSFER NUMBER',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Text(
                        'SOURCE LOCATION',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              'DATE CREATED',
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF6B7280),
                              ),
                            ),
                          ),
                          const SizedBox(width: 4),
                          const Icon(
                            Icons.arrow_downward_rounded,
                            size: 13,
                            color: Color(0xFF6B7280),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'ITEMS COUNT',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'STATUS',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'TRACKING ID',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF6B7280),
                        ),
                      ),
                    ),
                    const SizedBox(
                      width: 40,
                      child: Text(
                        'ACTIONS',
                        textAlign: TextAlign.end,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF6B7280),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Color(0xFFF1F5F9)),

              // Rows
              if (_isLoadingEffective)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 48),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      const SizedBox(
                        width: 28,
                        height: 28,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Color(0xFFBA8A55),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'Loading inbound transfers...',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                )
              else if (_hasErrorEffective)
                Container(
                  padding:
                      const EdgeInsets.symmetric(vertical: 40, horizontal: 20),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      const Icon(
                        Icons.error_outline_rounded,
                        size: 36,
                        color: Color(0xFFDC2626),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Failed to load receiving queue',
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _errorMessageEffective ??
                            'An error occurred while retrieving inbound transfers.',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton.icon(
                        key: const ValueKey('receiving_queue_retry_btn'),
                        onPressed: _onRetryEffective,
                        icon: const Icon(Icons.refresh_rounded, size: 16),
                        label: Text(
                          'Retry',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF1E1C1A),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else if (_filteredShipments.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  alignment: Alignment.center,
                  child: Column(
                    children: [
                      const Icon(
                        Icons.inventory_2_outlined,
                        size: 36,
                        color: Color(0xFFCBD5E1),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'No inbound shipments queued',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF475569),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Confirmed and in-transit stock transfers will appear here for receiving inspection.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: const Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                )
              else
                for (final item in _filteredShipments) ...[
                  _buildQueueRow(item),
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
                ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildFilterPill({
    required String label,
    required int count,
    required int index,
  }) {
    final isSelected = _selectedTab == index;
    return InkWell(
      onTap: () => setState(() => _selectedTab = index),
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF181513) : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF181513)
                : const Color(0xFFE2E8F0),
          ),
        ),
        child: Text(
          '$label  ($count)',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            color: isSelected ? Colors.white : const Color(0xFF4B5563),
          ),
        ),
      ),
    );
  }

  Widget _buildQueueRow(InboundShipmentItem item) {
    return ThreadStockHoverRow(
      isSelected: item.isSelected,
      onTap: () {
        if (widget.onSelectTransfer != null) {
          final tid = item.transferId?.trim();
          if (tid == null ||
              tid.isEmpty ||
              !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(tid)) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Cannot open receiving: transfer is missing a valid transfer UUID.',
                ),
                backgroundColor: Color(0xFFDC2626),
                behavior: SnackBarBehavior.floating,
              ),
            );
            return;
          }
          widget.onSelectTransfer!(tid);
        } else if (widget.onSelectPo != null) {
          widget.onSelectPo!(item.poNumber);
        }
      },
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          // Checkbox
          SizedBox(
            width: 28,
            child: Checkbox(
              value: item.isSelected,
              onChanged: (val) {
                setState(() {
                  item.isSelected = val ?? false;
                  _selectAll = _shipments.every((s) => s.isSelected);
                });
              },
              activeColor: const Color(0xFFD97706),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Transfer Number
          Expanded(
            flex: 3,
            child: Text(
              item.transferNumber,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF111827),
              ),
            ),
          ),

          // Source Location / Supplier
          Expanded(
            flex: 4,
            child: Row(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: const BoxDecoration(
                    color: Color(0xFFFBF4EB),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    item.sourceLocationCode.isNotEmpty
                        ? item.sourceLocationCode
                        : item.supplierCode,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.sourceLocationName.isNotEmpty
                        ? item.sourceLocationName
                        : item.supplierName,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF1F2937),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),

          // Date Created
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  item.createdDate.isNotEmpty && item.createdDate != '—'
                      ? item.createdDate
                      : (item.createdAt != null
                          ? _formatShort(item.createdAt!)
                          : '—'),
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF111827),
                  ),
                ),
                if (item.destinationLocationName != null &&
                    item.destinationLocationName!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'To: ${item.destinationLocationName}',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      color: const Color(0xFF6B7280),
                    ),
                  ),
                ],
              ],
            ),
          ),

          // Items Count
          Expanded(
            flex: 3,
            child: Text(
              item.itemsCount,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF374151),
              ),
            ),
          ),

          // Status Pill
          Expanded(
            flex: 3,
            child: Align(
              alignment: Alignment.centerLeft,
              child: _buildStatusPill(item.status),
            ),
          ),

          // Tracking ID
          Expanded(
            flex: 3,
            child: Text(
              item.trackingId,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                color: const Color(0xFF4B5563),
              ),
            ),
          ),

          // Actions Menu (...)
          SizedBox(
            width: 40,
            child: Align(
              alignment: Alignment.centerRight,
              child: PopupMenuButton<String>(
                icon: const Icon(
                  Icons.more_horiz_rounded,
                  color: Color(0xFF6B7280),
                  size: 20,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                color: Colors.white,
                onSelected: (val) {
                  if (val == 'receive') {
                    if (widget.onSelectTransfer != null) {
                      final tid = item.transferId?.trim();
                      if (tid == null ||
                          tid.isEmpty ||
                          !RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(tid)) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text(
                              'Cannot open receiving: transfer is missing a valid transfer UUID.',
                            ),
                            backgroundColor: Color(0xFFDC2626),
                            behavior: SnackBarBehavior.floating,
                          ),
                        );
                        return;
                      }
                      widget.onSelectTransfer!(tid);
                    } else if (widget.onSelectPo != null) {
                      widget.onSelectPo!(item.poNumber);
                    }
                  } else if (val == 'track') {
                    final tracking = item.trackingId.trim();
                    if (tracking == '—' || tracking.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'No external carrier tracking number assigned for this stock transfer.',
                          ),
                          backgroundColor: Color(0xFF4B5563),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    } else {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'Tracking $tracking via Freight Carrier API...',
                          ),
                          backgroundColor: const Color(0xFF181513),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  }
                },
                itemBuilder: (ctx) => [
                  PopupMenuItem(
                    value: 'receive',
                    child: Text(
                      'Process Receipt',
                      style: GoogleFonts.inter(fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'track',
                    child: Text(
                      'Track Carrier Live',
                      style: GoogleFonts.inter(fontSize: 13),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'packing_list',
                    child: Text(
                      'View Packing Manifest',
                      style: GoogleFonts.inter(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStatusPill(String status) {
    if (status == 'Expected Today') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.access_time_rounded,
              size: 13,
              color: Color(0xFFB45309),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                'Expected Today',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFB45309),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (status == 'In Transit') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFEFF6FF),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFBFDBFE)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.local_shipping_outlined,
              size: 13,
              color: Color(0xFF2563EB),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                'In Transit',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF2563EB),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (status == 'Received') {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFFDCFCE7),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFFBBF7D0)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.check_circle_rounded,
              size: 13,
              color: Color(0xFF16A34A),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                'Received',
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF15803D),
                ),
              ),
            ),
          ],
        ),
      );
    }

    // Partial Receipt
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFFFEE2E2),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 13,
            color: Color(0xFFDC2626),
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              'Partial Receipt',
              overflow: TextOverflow.ellipsis,
              maxLines: 1,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFFDC2626),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 4. AI Receiving Insights Banner
  Widget _buildAiInsightsBanner() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB).withOpacity(0.55),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Banner Top Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.auto_awesome,
                      color: Color(0xFFD97706),
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'AI Receiving Insights',
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Get intelligent recommendations to process receipts faster and accurately.',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: const Color(0xFF6B7280),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _showAiInsightsModal,
                icon: const Icon(Icons.open_in_new_rounded, size: 14),
                label: const Text('Learn More'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFB45309),
                  side: const BorderSide(color: Color(0xFFF59E0B)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  textStyle: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // 3 Feature Columns
          Row(
            children: [
              Expanded(
                child: _buildBannerFeatureItem(
                  icon: Icons.description_outlined,
                  title: 'Auto-match POs',
                  subtitle:
                      'Automatically match incoming items with purchase orders.',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildBannerFeatureItem(
                  icon: Icons.inventory_2_outlined,
                  title: 'Detect discrepancies',
                  subtitle:
                      'Identify quantity, variant or damaged item mismatches.',
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: _buildBannerFeatureItem(
                  icon: Icons.access_time_rounded,
                  title: 'Speed up processing',
                  subtitle: 'Reduce manual work with AI-assisted verification.',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBannerFeatureItem({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: const BoxDecoration(
            color: Color(0xFFFBF4EB),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, size: 19, color: const Color(0xFF92400E)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF111827),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF6B7280),
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
