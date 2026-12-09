// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/business/current_business_service.dart';
import '../../../../core/utils/money_parser.dart';
import '../../data/insights_repository.dart';
import '../../domain/models/insights_models.dart';
import 'insights_state_widgets.dart';

class LocationComparisonView extends StatefulWidget {
  final VoidCallback? onNavigateToTransfers;
  final VoidCallback? onNavigateToInventory;

  final LocationComparisonModel? initialModel;

  const LocationComparisonView({
    super.key,
    this.onNavigateToTransfers,
    this.onNavigateToInventory,
    this.initialModel,
  });

  @override
  State<LocationComparisonView> createState() => _LocationComparisonViewState();
}

class _LocationComparisonViewState extends State<LocationComparisonView> {
  String _selectedPeriod = 'Past 30 Days: Oct 1 - Oct 31';
  LocationComparisonModel? _model;
  bool _isLoading = true;
  String? _errorMessage;
  InsightsErrorKind? _errorKind;

  int _requestGeneration = 0;
  String? _inFlightRequestKey;
  String? _lastObservedBusinessId;

  @override
  void initState() {
    super.initState();
    CurrentBusinessService.instance.addListener(_onScopeChanged);
    _lastObservedBusinessId = CurrentBusinessService.instance.currentBusinessId;

    if (widget.initialModel != null) {
      _model = widget.initialModel;
      _isLoading = false;
    } else {
      _loadLocationComparison();
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_onScopeChanged);
    super.dispose();
  }

  void _onScopeChanged() {
    final currentBiz = CurrentBusinessService.instance.currentBusinessId;
    if (currentBiz != _lastObservedBusinessId) {
      _lastObservedBusinessId = currentBiz;
      _requestGeneration++;
      _inFlightRequestKey = null;

      setState(() {
        _model = null;
        if (currentBiz == null || currentBiz.isEmpty) {
          _isLoading = false;
          _errorMessage = null;
          _errorKind = InsightsErrorKind.missingBusiness;
        } else {
          _isLoading = true;
          _errorMessage = null;
          _errorKind = null;
        }
      });

      if (currentBiz != null && currentBiz.isNotEmpty) {
        _loadLocationComparison();
      }
    }
  }

  Future<void> _loadLocationComparison() async {
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    final period = _selectedPeriod;

    if (businessId == null || businessId.isEmpty) {
      _requestGeneration++;
      _inFlightRequestKey = null;
      setState(() {
        _model = null;
        _isLoading = false;
        _errorMessage = null;
        _errorKind = InsightsErrorKind.missingBusiness;
      });
      return;
    }

    final requestKey = '$businessId::$period';
    if (_inFlightRequestKey == requestKey) {
      return;
    }

    final int currentGen = ++_requestGeneration;
    final String capturedBiz = businessId;
    _inFlightRequestKey = requestKey;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _errorKind = null;
    });

    try {
      final model = await InsightsRepository.instance.getLocationComparison(
        businessId: businessId,
        period: period,
      );

      if (!mounted ||
          currentGen != _requestGeneration ||
          CurrentBusinessService.instance.currentBusinessId != capturedBiz) {
        return;
      }

      setState(() {
        _model = model;
        _isLoading = false;
        _errorMessage = null;
        _errorKind = null;
      });
    } catch (e) {
      if (!mounted ||
          currentGen != _requestGeneration ||
          CurrentBusinessService.instance.currentBusinessId != capturedBiz) {
        return;
      }

      final errorKind = classifyInsightsError(e);
      setState(() {
        if (errorKind == InsightsErrorKind.missingBusiness ||
            errorKind == InsightsErrorKind.authRequired ||
            errorKind == InsightsErrorKind.permissionDenied) {
          _model = null;
        }
        _isLoading = false;
        _errorMessage = e.toString();
        _errorKind = errorKind;
      });
    } finally {
      if (_inFlightRequestKey == requestKey && currentGen == _requestGeneration) {
        _inFlightRequestKey = null;
      }
      if (mounted &&
          currentGen == _requestGeneration &&
          CurrentBusinessService.instance.currentBusinessId == capturedBiz) {
        if (_isLoading) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    }
  }

  void _showFeedback(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Text(
              message,
              style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Page Header (Title + Subtitle on Left, Date Selector on Right)
          _buildHeader(),
          const SizedBox(height: 20),

          if (_isLoading)
            Center(
              child: Padding(
                padding: const EdgeInsets.all(48.0),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(
                      width: 32,
                      height: 32,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFBA8A55)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Aggregating Location Performance Metrics...',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF8C8377),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (_errorKind == InsightsErrorKind.missingBusiness)
            const Padding(
              padding: EdgeInsets.all(24.0),
              child: InsightsMissingBusinessCard(featureName: 'Location Comparison'),
            )
          else if (_errorKind == InsightsErrorKind.authRequired)
            const Padding(
              padding: EdgeInsets.all(24.0),
              child: InsightsAuthRequiredCard(),
            )
          else if (_errorKind == InsightsErrorKind.permissionDenied)
            const Padding(
              padding: EdgeInsets.all(24.0),
              child: InsightsPermissionDeniedCard(featureName: 'Location Comparison'),
            )
          else if (_errorMessage != null)
            Padding(
              padding: const EdgeInsets.all(24.0),
              child: InsightsTransientErrorCard(
                title: 'Failed to load Location Comparison',
                errorMessage: _errorMessage!,
                onRetry: _loadLocationComparison,
              ),
            )
          else if (_model != null) ...[
            if (_model!.cachedAt != null) ...[
              InsightsCacheSnapshotBanner(
                cachedAt: _model!.cachedAt!,
                scopeLabel: _model!.cacheScope ?? 'All Locations',
                isCoverageQualified: _model!.isCoverageQualified,
              ),
              const SizedBox(height: 16),
            ],
            if (!_model!.isCoverageQualified ||
                _model!.locations.any((l) => !l.isStockAvailable)) ...[
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 16),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFFDE68A)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.warning_amber_rounded,
                      size: 18,
                      color: Color(0xFFB45309),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Partial Data Notice: Stock metrics are unavailable for one or more locations. Comparative metrics reflect verified records only.',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF92400E),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            // 2. Location Cards (Grid / Row)
            _buildLocationCardsGrid(),
            const SizedBox(height: 20),

            // 3. Middle Section: Revenue Comparison Card
            _buildRevenueComparisonCard(),
            const SizedBox(height: 20),

            // 4. Bottom Section: Performance Matrix (Left) & Transfer Status (Right)
            LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 1020;
                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 58, child: _buildPerformanceTableCard()),
                      const SizedBox(width: 20),
                      Expanded(
                        flex: 42,
                        child: _buildTransferStatusCard(),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    _buildPerformanceTableCard(),
                    const SizedBox(height: 20),
                    _buildTransferStatusCard(),
                  ],
                );
              },
            ),
            const SizedBox(height: 24),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // 1. HEADER ROW
  // ===========================================================================
  Widget _buildHeader() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 750;

        final leftContent = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Location Comparison',
              style: GoogleFonts.inter(
                fontSize: 34,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181512),
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Compare sales velocity, demand patterns, and inventory volume across authorized stores.',
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF6B6358),
              ),
            ),
          ],
        );

        final rightContent = PopupMenuButton<String>(
          tooltip: 'Select date range',
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFEADBCA)),
          ),
          onSelected: (val) {
            setState(() => _selectedPeriod = val);
            _loadLocationComparison();
            _showFeedback('Period updated: $val');
          },
          itemBuilder: (context) =>
              [
                'Past 30 Days: Oct 1 - Oct 31',
                'Past 7 Days',
                'This Quarter (Q4)',
                'Year to Date (2024)',
              ]
                  .map(
                    (p) => PopupMenuItem(
                      value: p,
                      height: 38,
                      child: Text(
                        p,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: p == _selectedPeriod
                              ? FontWeight.w600
                              : FontWeight.w400,
                          color: p == _selectedPeriod
                              ? const Color(0xFFBA8A55)
                              : const Color(0xFF1E1C1A),
                        ),
                      ),
                    ),
                  )
                  .toList(),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5DACB)),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF2A231A).withOpacity(0.02),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 15,
                  color: Color(0xFF8B6B46),
                ),
                const SizedBox(width: 8),
                Text(
                  _selectedPeriod,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: const Color(0xFF1E1C1A),
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: Color(0xFF8B6B46),
                ),
              ],
            ),
          ),
        );

        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [leftContent, const SizedBox(height: 12), rightContent],
          );
        }

        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(child: leftContent),
            const SizedBox(width: 20),
            rightContent,
          ],
        );
      },
    );
  }

  // ===========================================================================
  // 2. LOCATION CARDS GRID
  // ===========================================================================
  Widget _buildLocationCardsGrid() {
    final model = _model!;
    final locations = model.locations;

    if (locations.isEmpty) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFEADBCA)),
        ),
        child: Column(
          children: [
            const Icon(Icons.storefront_outlined, size: 36, color: Color(0xFF8C8377)),
            const SizedBox(height: 10),
            Text(
              'No Locations Registered',
              style: GoogleFonts.inter(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Add store locations or warehouses in Settings to activate location comparison.',
              style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF8C8377)),
            ),
          ],
        ),
      );
    }

    if (model.isSingleLocation) {
      final single = locations.first;
      return Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            margin: const EdgeInsets.only(bottom: 16),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF7F2),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Row(
              children: [
                const Icon(Icons.info_outline_rounded, size: 18, color: Color(0xFFA86718)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Single-Location Business Detected',
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Viewing ${single.name}. Add secondary locations in Settings to unlock multi-store comparisons.',
                        style: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF5E574E)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          _buildLocationCard(single),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 950;
        final cardSpacing = 14.0;

        if (isCompact) {
          return Wrap(
            spacing: cardSpacing,
            runSpacing: cardSpacing,
            children: locations
                .map(
                  (loc) => SizedBox(
                    width: (constraints.maxWidth - cardSpacing) / 2,
                    child: _buildLocationCard(loc),
                  ),
                )
                .toList(),
          );
        }

        return Row(
          children: locations
              .asMap()
              .entries
              .map(
                (entry) => Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: entry.key == 0 ? 0 : cardSpacing / 2,
                      right: entry.key == locations.length - 1
                          ? 0
                          : cardSpacing / 2,
                    ),
                    child: _buildLocationCard(entry.value),
                  ),
                ),
              )
              .toList(),
        );
      },
    );
  }

  Widget _buildLocationCard(LocationComparisonItem data) {
    final revFormatted = '₹${MoneyParser.formatMinorToRupees(data.revenueMinor)}';
    final stockFormatted = '₹${MoneyParser.formatMinorToRupees(data.stockValueMinor)}';

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Location Icon + Name + Primary Badge
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF4EC),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFF0E5D4)),
                ),
                child: const Icon(Icons.storefront_outlined, size: 16, color: Color(0xFF8D6433)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181512),
                      ),
                    ),
                    if (data.isPrimary)
                      Text(
                        'Primary Location',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFA86718),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2x2 Metrics Grid
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Net Revenue',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF7E7569),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      revFormatted,
                      style: GoogleFonts.inter(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181512),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Orders',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF7E7569),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${data.ordersCount}',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF181512),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Stock Volume',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF7E7569),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.isStockAvailable ? '${data.stockUnits} units' : 'Unavailable',
                      style: GoogleFonts.inter(
                        fontSize: data.isStockAvailable ? 16 : 13,
                        fontWeight: FontWeight.w700,
                        color: data.isStockAvailable
                            ? const Color(0xFF181512)
                            : const Color(0xFF8C8377),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'Stock Valuation',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: const Color(0xFF7E7569),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      data.isStockAvailable ? stockFormatted : 'Unavailable',
                      style: GoogleFonts.inter(
                        fontSize: data.isStockAvailable ? 14 : 13,
                        fontWeight: FontWeight.w600,
                        color: data.isStockAvailable
                            ? const Color(0xFF181512)
                            : const Color(0xFF8C8377),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 3. REVENUE COMPARISON BREAKDOWN
  // ===========================================================================
  Widget _buildRevenueComparisonCard() {
    final locations = _model!.locations;
    int maxRev = 0;
    for (final l in locations) {
      if (l.revenueMinor > maxRev) maxRev = l.revenueMinor;
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Revenue & Volume Comparison',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Relative sales contribution across authorized business branches in the selected period.',
            style: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF7E7569)),
          ),
          const SizedBox(height: 16),

          ...locations.map((loc) {
            final fraction = maxRev > 0 ? (loc.revenueMinor / maxRev).clamp(0.05, 1.0) : 0.05;
            final revText = '₹${MoneyParser.formatMinorToRupees(loc.revenueMinor)}';

            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        loc.name,
                        style: GoogleFonts.inter(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181512),
                        ),
                      ),
                      Text(
                        '$revText • ${loc.ordersCount} orders',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFA86718),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: fraction,
                      minHeight: 8,
                      backgroundColor: const Color(0xFFFAF4EC),
                      valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFBA8A55)),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  // ===========================================================================
  // 4A. PERFORMANCE TABLE CARD
  // ===========================================================================
  Widget _buildPerformanceTableCard() {
    final locations = _model!.locations;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Location Performance Summary',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 14),

          Table(
            columnWidths: const {
              0: FlexColumnWidth(4),
              1: FlexColumnWidth(3),
              2: FlexColumnWidth(2),
              3: FlexColumnWidth(3),
            },
            children: [
              TableRow(
                decoration: const BoxDecoration(
                  border: Border(bottom: BorderSide(color: Color(0xFFEADBCA))),
                ),
                children: [
                  _tableHead('Location'),
                  _tableHead('Revenue'),
                  _tableHead('Orders'),
                  _tableHead('Stock Val.'),
                ],
              ),
              ...locations.map((loc) {
                return TableRow(
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Color(0xFFF5EFE6))),
                  ),
                  children: [
                    _tableCell(loc.name, isBold: true),
                    _tableCell('₹${MoneyParser.formatMinorToRupees(loc.revenueMinor)}'),
                    _tableCell('${loc.ordersCount}'),
                    _tableCell(
                      loc.isStockAvailable
                          ? '₹${MoneyParser.formatMinorToRupees(loc.stockValueMinor)}'
                          : 'Unavailable',
                    ),
                  ],
                );
              }),
            ],
          ),
        ],
      ),
    );
  }

  Widget _tableHead(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF8C8377),
        ),
      ),
    );
  }

  Widget _tableCell(String text, {bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 12.5,
          fontWeight: isBold ? FontWeight.w600 : FontWeight.w400,
          color: const Color(0xFF181512),
        ),
      ),
    );
  }

  // ===========================================================================
  // 4B. TRANSFER STATUS CARD
  // ===========================================================================
  Widget _buildTransferStatusCard() {
    final model = _model!;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2A231A).withOpacity(0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.swap_horiz_rounded,
                    size: 18,
                    color: Color(0xFF9B6E39),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Inter-Branch Inventory Balance',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF181512),
                    ),
                  ),
                ],
              ),
              if (widget.onNavigateToTransfers != null)
                InkWell(
                  onTap: widget.onNavigateToTransfers,
                  child: Text(
                    'Transfers',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF7C4E1F),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),

          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF8F5),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFF0E5D4)),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_outline, size: 20, color: Color(0xFF16A34A)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    model.isSingleLocation
                        ? 'Single store mode: Multi-location stock rebalancing activates when additional branches are configured.'
                        : 'Stock distribution is tracked against local demand. Initiate inter-store transfers when inventory imbalances occur.',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF5E574E),
                      height: 1.4,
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
}
