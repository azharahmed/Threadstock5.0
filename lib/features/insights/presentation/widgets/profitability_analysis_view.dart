// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/business/current_business_service.dart';
import '../../../../core/utils/money_parser.dart';
import '../../data/insights_repository.dart';
import '../../domain/models/insights_models.dart';
import 'insights_state_widgets.dart';

class ProfitabilityAnalysisView extends StatefulWidget {
  final VoidCallback? onNavigateToAutomations;
  final VoidCallback? onNavigateToInventory;
  final ProfitabilityAnalysisModel? initialModel;

  const ProfitabilityAnalysisView({
    super.key,
    this.onNavigateToAutomations,
    this.onNavigateToInventory,
    this.initialModel,
  });

  @override
  State<ProfitabilityAnalysisView> createState() =>
      _ProfitabilityAnalysisViewState();
}

class _ProfitabilityAnalysisViewState extends State<ProfitabilityAnalysisView> {
  String _selectedPeriod = 'Past 30 Days: Oct 1 - Oct 31';
  ProfitabilityAnalysisModel? _model;
  bool _isLoading = true;
  String? _errorMessage;
  InsightsErrorKind? _errorKind;

  int _requestGeneration = 0;
  String? _inFlightRequestKey;
  String? _lastObservedBusinessId;
  String? _lastObservedLocationId;

  @override
  void initState() {
    super.initState();
    CurrentBusinessService.instance.addListener(_onScopeChanged);
    _lastObservedBusinessId = CurrentBusinessService.instance.currentBusinessId;
    _lastObservedLocationId = CurrentBusinessService.instance.currentLocationId;

    if (widget.initialModel != null) {
      _model = widget.initialModel;
      _isLoading = false;
    } else {
      _loadProfitabilityData();
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_onScopeChanged);
    super.dispose();
  }

  void _onScopeChanged() {
    final currentBiz = CurrentBusinessService.instance.currentBusinessId;
    final currentLoc = CurrentBusinessService.instance.currentLocationId;
    if (currentBiz != _lastObservedBusinessId || currentLoc != _lastObservedLocationId) {
      _lastObservedBusinessId = currentBiz;
      _lastObservedLocationId = currentLoc;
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
        _loadProfitabilityData();
      }
    }
  }

  Future<void> _loadProfitabilityData() async {
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    final locationId = CurrentBusinessService.instance.currentLocationId;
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

    final requestKey = '$businessId::$locationId::$period';
    if (_inFlightRequestKey == requestKey) {
      return;
    }

    final int currentGen = ++_requestGeneration;
    final String capturedBiz = businessId;
    final String? capturedLoc = locationId;
    _inFlightRequestKey = requestKey;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _errorKind = null;
    });

    try {
      final model = await InsightsRepository.instance.getProfitabilityAnalysis(
        businessId: businessId,
        locationId: locationId,
        period: period,
      );

      if (!mounted ||
          currentGen != _requestGeneration ||
          CurrentBusinessService.instance.currentBusinessId != capturedBiz ||
          CurrentBusinessService.instance.currentLocationId != capturedLoc) {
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
          CurrentBusinessService.instance.currentBusinessId != capturedBiz ||
          CurrentBusinessService.instance.currentLocationId != capturedLoc) {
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
          CurrentBusinessService.instance.currentBusinessId == capturedBiz &&
          CurrentBusinessService.instance.currentLocationId == capturedLoc) {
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
    if (_isLoading) {
      return Center(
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
                'Analyzing Profitability and COGS Ledger...',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF8C8377),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (_errorKind == InsightsErrorKind.missingBusiness) {
      return const Padding(
        padding: EdgeInsets.all(24.0),
        child: InsightsMissingBusinessCard(featureName: 'Profitability Analysis'),
      );
    }

    if (_errorKind == InsightsErrorKind.authRequired) {
      return const Padding(
        padding: EdgeInsets.all(24.0),
        child: InsightsAuthRequiredCard(),
      );
    }

    if (_errorKind == InsightsErrorKind.permissionDenied) {
      return const Padding(
        padding: EdgeInsets.all(24.0),
        child: InsightsPermissionDeniedCard(featureName: 'Profitability Analysis'),
      );
    }

    if (_errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.all(24.0),
        child: InsightsTransientErrorCard(
          title: 'Failed to load Profitability Analysis',
          errorMessage: _errorMessage!,
          onRetry: _loadProfitabilityData,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Page Header (Title + Subtitle on Left, Quote + Date Picker on Right)
        _buildHeader(),
        if (_model?.cachedAt != null) ...[
          const SizedBox(height: 14),
          InsightsCacheSnapshotBanner(
            cachedAt: _model!.cachedAt!,
            scopeLabel: _model!.cacheScope ?? 'Scoped Snapshot',
            isCoverageQualified: _model!.isCoverageQualified,
          ),
        ],
        const SizedBox(height: 18),

        // 2. Cost Recording / Audit Highlight Banner
        _buildCostAuditBanner(),
        const SizedBox(height: 20),

        // 3. 4 KPI Metric Summary Cards (Revenue, COGS, Gross Profit, Margin %)
        _buildKpiMetricsRow(),
        const SizedBox(height: 20),

        // 4. Product Profitability Table
        _buildProductProfitabilityTableCard(),
        const SizedBox(height: 24),
      ],
    );
  }

  // ===========================================================================
  // 1. HEADER ROW
  // ===========================================================================
  Widget _buildHeader() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 800;

        final leftContent = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Profitability Analysis',
              style: GoogleFonts.inter(
                fontSize: 34,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181512),
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Track exact gross profit, cost of goods sold, and margin realization without synthetic estimations.',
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
            _loadProfitabilityData();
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
              border: Border.all(color: const Color(0xFFEADBCA)),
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
  // 2. COST AUDIT HIGHLIGHT BANNER
  // ===========================================================================
  Widget _buildCostAuditBanner() {
    final model = _model!;
    final hasMissing = model.hasMissingCostData;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: hasMissing ? const Color(0xFFFFFBF0) : const Color(0xFFF6FBF7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasMissing ? const Color(0xFFF2DCBE) : const Color(0xFFC6E7CE),
          width: 1.0,
        ),
      ),
      child: Row(
        children: [
          Icon(
            hasMissing ? Icons.info_outline_rounded : Icons.verified_outlined,
            size: 20,
            color: hasMissing ? const Color(0xFF9B6E39) : const Color(0xFF16A34A),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: RichText(
              text: TextSpan(
                style: GoogleFonts.inter(
                  fontSize: 13,
                  color: const Color(0xFF2A2621),
                ),
                children: hasMissing
                    ? [
                        TextSpan(
                          text: 'Historical Cost Limitation: ',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF7C4E1F),
                          ),
                        ),
                        TextSpan(
                          text: model.unrecordedCostItemsCount > 0
                              ? '${model.unrecordedCostItemsCount} sold catalog units lack an immutable cost snapshot at sale (sale_items.unit_cost_minor = 0). Gross margins are restricted to lines with verified historical costs to prevent misleading estimates.'
                              : 'Catalog variants require cost price configurations at time of sale to verify Cost of Goods Sold (COGS) and realized margins accurately.',
                        ),
                      ]
                    : [
                        TextSpan(
                          text: 'Audited Historical Costs: ',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF16A34A),
                          ),
                        ),
                        const TextSpan(
                          text: 'All sold lines use immutable cost-at-sale records (sale_items.unit_cost_minor). Margins reflect tax-exclusive revenue, line discounts, and processed returns.',
                        ),
                      ],
              ),
            ),
          ),
          if (widget.onNavigateToInventory != null && hasMissing) ...[
            const SizedBox(width: 14),
            InkWell(
              onTap: widget.onNavigateToInventory,
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFDECBB8)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Manage Catalog',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF7C4E1F),
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: Color(0xFF7C4E1F),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ===========================================================================
  // 3. 4 KPI METRICS ROW
  // ===========================================================================
  Widget _buildKpiMetricsRow() {
    final model = _model!;
    final revenueText = '₹${MoneyParser.formatMinorToRupees(model.netRevenueMinor)}';
    final cogsText = model.cogsMinor != null
        ? '₹${MoneyParser.formatMinorToRupees(model.cogsMinor!)}'
        : 'Cost data required';
    final profitText = model.grossProfitMinor != null
        ? '₹${MoneyParser.formatMinorToRupees(model.grossProfitMinor!)}'
        : 'Requires costs';
    final marginText = model.marginPercentage != null
        ? '${model.marginPercentage!.toStringAsFixed(1)}%'
        : 'Requires costs';

    return LayoutBuilder(
      builder: (context, constraints) {
        final cardSpacing = 12.0;
        final cardWidth = (constraints.maxWidth - (cardSpacing * 3)) / 4;

        return Row(
          children: [
            _buildKpiCard(
              width: cardWidth,
              label: 'Net Revenue',
              value: revenueText,
              badgeText: model.netRevenueMinor > 0 ? 'Verified' : 'Zero',
              isPositive: model.netRevenueMinor > 0,
              icon: Icons.bar_chart_rounded,
            ),
            SizedBox(width: cardSpacing),
            _buildKpiCard(
              width: cardWidth,
              label: 'Cost of Goods (COGS)',
              value: cogsText,
              badgeText: model.cogsMinor != null ? 'Audited' : 'Unset',
              isPositive: model.cogsMinor != null,
              icon: Icons.inventory_2_outlined,
            ),
            SizedBox(width: cardSpacing),
            _buildKpiCard(
              width: cardWidth,
              label: 'Gross Profit',
              value: profitText,
              badgeText: model.grossProfitMinor != null ? 'Realized' : 'Pending',
              isPositive: model.grossProfitMinor != null && model.grossProfitMinor! >= 0,
              icon: Icons.toll_outlined,
            ),
            SizedBox(width: cardSpacing),
            _buildKpiCard(
              width: cardWidth,
              label: 'Gross Margin %',
              value: marginText,
              badgeText: model.marginPercentage != null ? 'Calculated' : 'Pending',
              isPositive: model.marginPercentage != null,
              icon: Icons.pie_chart_outline_rounded,
            ),
          ],
        );
      },
    );
  }

  Widget _buildKpiCard({
    required double width,
    required String label,
    required String value,
    required String badgeText,
    required bool isPositive,
    required IconData icon,
  }) {
    return Container(
      width: width,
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF6B6358),
                ),
              ),
              Icon(icon, size: 16, color: const Color(0xFF8B6B46)),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: isPositive ? const Color(0xFFEAF5EB) : const Color(0xFFFFF6EB),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(
                color: isPositive ? const Color(0xFFC7E7CB) : const Color(0xFFF2DCBE),
              ),
            ),
            child: Text(
              badgeText,
              style: GoogleFonts.inter(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: isPositive ? const Color(0xFF1E7E34) : const Color(0xFFA86718),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 4. PRODUCT PROFITABILITY TABLE
  // ===========================================================================
  Widget _buildProductProfitabilityTableCard() {
    final breakdown = _model!.productBreakdown;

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
            'Product Profitability Breakdown',
            style: GoogleFonts.inter(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Calculated from settled sales lines and recorded variant unit cost prices.',
            style: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF6B6358)),
          ),
          const SizedBox(height: 16),

          if (breakdown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'No products sold in this period.',
                  style: GoogleFonts.inter(fontSize: 13, color: const Color(0xFF8C8377)),
                ),
              ),
            )
          else
            Table(
              columnWidths: const {
                0: FlexColumnWidth(4),
                1: FlexColumnWidth(2),
                2: FlexColumnWidth(2),
                3: FlexColumnWidth(2),
                4: FlexColumnWidth(2),
                5: FlexColumnWidth(2),
              },
              children: [
                TableRow(
                  decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: Color(0xFFEADBCA))),
                  ),
                  children: [
                    _th('Product Name'),
                    _th('Category'),
                    _th('Units Sold'),
                    _th('Net Revenue'),
                    _th('COGS'),
                    _th('Margin %'),
                  ],
                ),
                ...breakdown.map((item) {
                  final revenueText = item.isAvailable
                      ? '₹${MoneyParser.formatMinorToRupees(item.revenueMinor)}'
                      : 'Unavailable';
                  final costText = !item.isAvailable
                      ? 'Unavailable'
                      : (item.costMinor != null
                          ? '₹${MoneyParser.formatMinorToRupees(item.costMinor!)}'
                          : 'Unset');
                  final marginText = !item.isAvailable
                      ? 'Unavailable'
                      : (item.marginPercentage != null
                          ? '${item.marginPercentage!.toStringAsFixed(1)}%'
                          : 'N/A');

                  return TableRow(
                    decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: Color(0xFFF7EFE6))),
                    ),
                    children: [
                      _td(item.name, isBold: true),
                      _td(item.category),
                      _td('${item.unitsSold} pcs'),
                      _td(revenueText),
                      _td(costText),
                      _td(marginText, isBold: item.isAvailable && item.marginPercentage != null),
                    ],
                  );
                }),
              ],
            ),
        ],
      ),
    );
  }

  Widget _th(String text) {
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

  Widget _td(String text, {bool isBold = false}) {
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
}
