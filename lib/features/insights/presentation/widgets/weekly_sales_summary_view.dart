import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/utils/money_parser.dart';
import '../../data/insights_repository.dart';
import '../../domain/models/insights_models.dart';
import 'insights_state_widgets.dart';

class WeeklySalesSummaryView extends StatefulWidget {
  final VoidCallback? onBackToReports;
  final VoidCallback? onNavigateToInventory;

  final WeeklySalesSummaryModel? initialSummary;
  final InsightsRepository? repository;

  const WeeklySalesSummaryView({
    super.key,
    this.onBackToReports,
    this.onNavigateToInventory,
    this.initialSummary,
    this.repository,
  });

  @override
  State<WeeklySalesSummaryView> createState() => _WeeklySalesSummaryViewState();
}

class _WeeklySalesSummaryViewState extends State<WeeklySalesSummaryView> {
  int _activeOutlineIndex = 0;
  WeeklySalesSummaryModel? _summary;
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

    if (widget.initialSummary != null) {
      _summary = widget.initialSummary;
      _isLoading = false;
    } else {
      _loadWeeklySummary();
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
        _summary = null;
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
        _loadWeeklySummary();
      }
    }
  }

  Future<void> _loadWeeklySummary() async {
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    final locationId = CurrentBusinessService.instance.currentLocationId;

    if (businessId == null || businessId.isEmpty) {
      _requestGeneration++;
      _inFlightRequestKey = null;
      setState(() {
        _summary = null;
        _isLoading = false;
        _errorMessage = null;
        _errorKind = InsightsErrorKind.missingBusiness;
      });
      return;
    }

    final requestKey = '$businessId::$locationId';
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
      final summary = await (widget.repository ?? InsightsRepository.instance).getWeeklySalesSummary(
        businessId: businessId,
        locationId: locationId,
      );

      if (!mounted ||
          currentGen != _requestGeneration ||
          CurrentBusinessService.instance.currentBusinessId != capturedBiz ||
          CurrentBusinessService.instance.currentLocationId != capturedLoc) {
        return;
      }

      setState(() {
        _summary = summary;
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
          _summary = null;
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

  void _showNotification(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isError ? Icons.error_outline_rounded : Icons.info_outline_rounded,
              color: isError ? const Color(0xFFDC2626) : const Color(0xFFBA8A55),
              size: 18,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                message,
                style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
              ),
            ),
          ],
        ),
        backgroundColor: const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        duration: const Duration(seconds: 3),
      ),
    );
  }

  void _handleExportCsv() {
    if (!AuthorizationService.instance.can('insights.export')) {
      _showNotification(
        'Permission denied: "insights.export" required.',
        isError: true,
      );
      return;
    }
    if (_isLoading) {
      _showNotification(
        'Export blocked: Weekly sales report is still loading.',
        isError: true,
      );
      return;
    }
    if (_errorMessage != null || _summary == null) {
      _showNotification(
        'Export blocked: Weekly sales data is unavailable or in an error state.',
        isError: true,
      );
      return;
    }
    if (!_summary!.isCoverageQualified) {
      _showNotification(
        'Export blocked: Incomplete or unqualified report cannot be exported.',
        isError: true,
      );
      return;
    }
    _showNotification(
      'Export unavailable: Weekly sales summary CSV export is not yet supported.',
      isError: true,
    );
  }

  void _handleExportDocument() {
    if (!AuthorizationService.instance.can('insights.export')) {
      _showNotification(
        'Permission denied: "insights.export" required.',
        isError: true,
      );
      return;
    }
    if (_isLoading) {
      _showNotification(
        'Export blocked: Weekly sales report is still loading.',
        isError: true,
      );
      return;
    }
    if (_errorMessage != null || _summary == null) {
      _showNotification(
        'Export blocked: Weekly sales data is unavailable or in an error state.',
        isError: true,
      );
      return;
    }
    if (!_summary!.isCoverageQualified) {
      _showNotification(
        'Export blocked: Incomplete or unqualified report cannot be exported.',
        isError: true,
      );
      return;
    }
    _showNotification(
      'Export unavailable: Weekly sales summary document export is not yet supported.',
      isError: true,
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
                'Compiling Authoritative Weekly Sales Summary...',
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

    Widget wrapWithBackButton(Widget child) {
      if (widget.onBackToReports == null) return child;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 16.0, top: 12.0),
            child: IconButton(
              icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF181513)),
              tooltip: 'Back to Reports',
              onPressed: widget.onBackToReports,
            ),
          ),
          child,
        ],
      );
    }

    if (_errorKind == InsightsErrorKind.missingBusiness) {
      return wrapWithBackButton(
        const Padding(
          padding: EdgeInsets.all(24.0),
          child: InsightsMissingBusinessCard(featureName: 'Weekly Sales Summary'),
        ),
      );
    }

    if (_errorKind == InsightsErrorKind.authRequired) {
      return wrapWithBackButton(
        const Padding(
          padding: EdgeInsets.all(24.0),
          child: InsightsAuthRequiredCard(),
        ),
      );
    }

    if (_errorKind == InsightsErrorKind.permissionDenied) {
      return wrapWithBackButton(
        const Padding(
          padding: EdgeInsets.all(24.0),
          child: InsightsPermissionDeniedCard(featureName: 'Weekly Sales Summary'),
        ),
      );
    }

    if (_errorMessage != null) {
      return wrapWithBackButton(
        Padding(
          padding: const EdgeInsets.all(24.0),
          child: InsightsTransientErrorCard(
            title: 'Failed to load Weekly Sales Summary',
            errorMessage: _errorMessage!,
            onRetry: _loadWeeklySummary,
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 1050;

        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: isWide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Left Document Canvas (73% flex)
                    Expanded(flex: 73, child: _buildDocumentCanvas()),
                    const SizedBox(width: 24),

                    // Right Sidebar Controls & Outline (27% flex)
                    Expanded(flex: 27, child: _buildSidebarPanel()),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildDocumentCanvas(),
                    const SizedBox(height: 24),
                    _buildSidebarPanel(),
                    const SizedBox(height: 24),
                  ],
                ),
        );
      },
    );
  }

  // ========================================================
  // 1. MAIN DOCUMENT CANVAS
  // ========================================================
  Widget _buildDocumentCanvas() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
        boxShadow: const [
          BoxShadow(
            color: Color(0x06000000),
            blurRadius: 16,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_summary?.cachedAt != null) ...[
            InsightsCacheSnapshotBanner(
              cachedAt: _summary!.cachedAt!,
              scopeLabel: _summary!.cacheScope ?? 'Scoped Snapshot',
              isCoverageQualified: _summary!.isCoverageQualified,
            ),
            const SizedBox(height: 16),
          ],
          if (_summary != null && !_summary!.isCoverageQualified) ...[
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
                      'Partial / Unverified Report: Input records for this weekly period are incomplete or unverified. Displayed figures reflect verified inputs only; export is disabled.',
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
          // Document Header
          _buildDocHeader(),
          const SizedBox(height: 24),

          // 1. EXECUTIVE SUMMARY
          _buildExecutiveSummarySection(),
          const SizedBox(height: 26),

          // 2. REVENUE & VELOCITY OVERVIEW
          _buildRevenueVelocitySection(),
          const SizedBox(height: 26),

          // 3. TOP PERFORMING STYLES
          _buildTopPerformingStylesSection(),
          const SizedBox(height: 26),

          // 4. AI INSIGHTS & FLAGGED ITEMS
          _buildAiInsightsSection(),
          const SizedBox(height: 28),

          // Document Footer
          _buildDocFooter(),
        ],
      ),
    );
  }

  // ==========================================
  // DOCUMENT HEADER
  // ==========================================
  Widget _buildDocHeader() {
    final summary = _summary!;
    final tz = summary.timezoneOffset;
    final effectiveStart = (summary.startDate.hour != 0 || summary.startDate.minute != 0)
        ? summary.startDate.toUtc().add(tz)
        : summary.startDate;
    final effectiveEnd = (summary.endDate.hour != 0 || summary.endDate.minute != 0)
        ? summary.endDate.toUtc().add(tz)
        : summary.endDate;
    final periodStart = DateFormat('MMM d').format(DateTime.utc(effectiveStart.year, effectiveStart.month, effectiveStart.day));
    final periodEnd = DateFormat('MMM d, yyyy').format(DateTime.utc(effectiveEnd.year, effectiveEnd.month, effectiveEnd.day));
    final effectiveGen = summary.generatedAt.toUtc().add(tz);
    final generatedTimestamp = DateFormat('MMM d, yyyy, hh:mm a').format(DateTime.utc(
      effectiveGen.year,
      effectiveGen.month,
      effectiveGen.day,
      effectiveGen.hour,
      effectiveGen.minute,
    ));

    final titleDetails = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Pill Badge
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 9,
            vertical: 3.5,
          ),
          decoration: BoxDecoration(
            color: const Color(0xFFFDF4E7),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: const Color(0xFFF2DCBE),
              width: 1.0,
            ),
          ),
          child: Text(
            'THREADSTOCK VERIFIED INTELLIGENCE',
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: const Color(0xFFA86718),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Title
        Text(
          'Weekly Sales Summary',
          style: GoogleFonts.inter(
            fontSize: 32,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF181513),
            height: 1.15,
          ),
        ),
        const SizedBox(height: 4),

        // Period & Location Subtitle
        Text(
          'Rolling 7-Day Window: $periodStart - $periodEnd • ${summary.locationName}',
          style: GoogleFonts.inter(
            fontSize: 13,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF6B6357),
          ),
        ),
      ],
    );

    final timestampBox = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: const Color(0xFFFAF4EC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFF0E5D4), width: 1.0),
          ),
          child: const Center(
            child: Icon(
              Icons.calendar_today_outlined,
              size: 18,
              color: Color(0xFF8D6433),
            ),
          ),
        ),
        const SizedBox(width: 10),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Generated on',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF8C8377),
              ),
            ),
            Text(
              generatedTimestamp,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
          ],
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 650;
        if (isCompact) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.onBackToReports != null) ...[
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF181513)),
                  tooltip: 'Back to Reports',
                  onPressed: widget.onBackToReports,
                ),
                const SizedBox(height: 8),
              ],
              titleDetails,
              const SizedBox(height: 14),
              timestampBox,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            if (widget.onBackToReports != null) ...[
              Padding(
                padding: const EdgeInsets.only(right: 12.0, top: 4.0),
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_rounded, color: Color(0xFF181513)),
                  tooltip: 'Back to Reports',
                  onPressed: widget.onBackToReports,
                ),
              ),
            ],
            Expanded(child: titleDetails),
            const SizedBox(width: 16),
            timestampBox,
          ],
        );
      },
    );
  }

  // ==========================================
  // 1. EXECUTIVE SUMMARY SECTION
  // ==========================================
  Widget _buildExecutiveSummarySection() {
    final summary = _summary!;
    final isNegative = summary.netRevenueMinor < 0;
    final absRevenue = summary.netRevenueMinor.abs();
    final revenueText = '${isNegative ? "-₹" : "₹"}${MoneyParser.formatMinorToRupees(absRevenue)}';
    final aovText = '₹${MoneyParser.formatMinorToRupees(summary.averageOrderValueMinor)}';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Text(
          '1. EXECUTIVE SUMMARY',
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: const Color(0xFFA86718),
          ),
        ),
        const SizedBox(height: 10),

        // Text Narrative
        RichText(
          text: TextSpan(
            style: GoogleFonts.inter(
              fontSize: 13.5,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF2B231D),
              height: 1.5,
            ),
            children: summary.hasData
                ? [
                    TextSpan(
                      text: summary.ordersCount > 0
                          ? 'Net verified sales during this cycle reached '
                          : 'Net verified sales reflect refund activity totaling ',
                    ),
                    TextSpan(
                      text: revenueText,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: summary.ordersCount > 0
                          ? ' across ${summary.ordersCount} completed orders. Active inventory on-hand is tracked authoritatively at '
                          : ' with no new completed orders in this window. Active inventory on-hand is tracked authoritatively at ',
                    ),
                    TextSpan(
                      text: '${summary.onHandUnits} units',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const TextSpan(
                      text:
                          ' across the selected scope. All figures account for processed refunds and localized date boundaries.',
                    ),
                  ]
                : [
                    const TextSpan(
                      text:
                          'No completed sales were recorded during this 7-day reporting cycle. Current inventory on-hand stands at ',
                    ),
                    TextSpan(
                      text: '${summary.onHandUnits} units',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    const TextSpan(
                      text:
                          '. Ring up sales at the POS counter to generate live revenue velocity and demand metrics.',
                    ),
                  ],
          ),
        ),
        const SizedBox(height: 16),

        // 4 KPI Metric Mini-Cards
        LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 650;
            if (isCompact) {
              final cardWidth = (constraints.maxWidth - 12) / 2;
              return Column(
                children: [
                  Row(
                    children: [
                      _buildKpiCard(
                        width: cardWidth,
                        icon: Icons.bar_chart_rounded,
                        label: 'Net Revenue',
                        value: revenueText,
                        trendText: summary.hasData
                            ? (summary.ordersCount == 0 && summary.netRevenueMinor < 0
                                ? 'Refunds'
                                : 'Verified')
                            : 'No Sales',
                        trendSub: 'net of refunds',
                        isPositive: summary.netRevenueMinor >= 0,
                      ),
                      const SizedBox(width: 12),
                      _buildKpiCard(
                        width: cardWidth,
                        icon: Icons.shopping_bag_outlined,
                        label: 'Units Sold',
                        value: '${summary.unitsSold}',
                        trendText: summary.hasData ? '${summary.ordersCount} orders' : '0 orders',
                        trendSub: 'in 7 days',
                        isPositive: summary.hasData,
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _buildKpiCard(
                        width: cardWidth,
                        icon: Icons.layers_outlined,
                        label: 'Avg. Order Value',
                        value: aovText,
                        trendText: summary.hasData ? 'Per Ticket' : 'N/A',
                        trendSub: 'net revenue / order',
                        isPositive: summary.hasData,
                      ),
                      const SizedBox(width: 12),
                      _buildKpiCard(
                        width: cardWidth,
                        icon: Icons.favorite_border_rounded,
                        label: 'Stock On-Hand',
                        value: '${summary.onHandUnits}',
                        badgeText: summary.onHandUnits > 0 ? 'In Stock' : 'Zero Stock',
                        isPositive: summary.onHandUnits > 0,
                      ),
                    ],
                  ),
                ],
              );
            }
            final cardWidth = (constraints.maxWidth - 36) / 4;
            return Row(
              children: [
                _buildKpiCard(
                  width: cardWidth,
                  icon: Icons.bar_chart_rounded,
                  label: 'Net Revenue',
                  value: revenueText,
                  trendText: summary.hasData
                      ? (summary.ordersCount == 0 && summary.netRevenueMinor < 0
                          ? 'Refunds'
                          : 'Verified')
                      : 'No Sales',
                  trendSub: 'net of refunds',
                  isPositive: summary.netRevenueMinor >= 0,
                ),
                const SizedBox(width: 12),
                _buildKpiCard(
                  width: cardWidth,
                  icon: Icons.shopping_bag_outlined,
                  label: 'Units Sold',
                  value: '${summary.unitsSold}',
                  trendText: summary.hasData ? '${summary.ordersCount} orders' : '0 orders',
                  trendSub: 'in 7 days',
                  isPositive: summary.hasData,
                ),
                const SizedBox(width: 12),
                _buildKpiCard(
                  width: cardWidth,
                  icon: Icons.layers_outlined,
                  label: 'Avg. Order Value',
                  value: aovText,
                  trendText: summary.hasData ? 'Per Ticket' : 'N/A',
                  trendSub: 'net revenue / order',
                  isPositive: summary.hasData,
                ),
                const SizedBox(width: 12),
                _buildKpiCard(
                  width: cardWidth,
                  icon: Icons.favorite_border_rounded,
                  label: 'Stock On-Hand',
                  value: '${summary.onHandUnits}',
                  badgeText: summary.onHandUnits > 0 ? 'In Stock' : 'Zero Stock',
                  isPositive: summary.onHandUnits > 0,
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildKpiCard({
    required double width,
    required IconData icon,
    required String label,
    required String value,
    String? trendText,
    String? trendSub,
    String? badgeText,
    required bool isPositive,
  }) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Icon
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: const Color(0xFFFAF4EC),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFF0E5D4), width: 1.0),
            ),
            child: Icon(icon, size: 16, color: const Color(0xFF8D6433)),
          ),
          const SizedBox(width: 10),

          // Metric Details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF6B6357),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 3),
                if (badgeText != null)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: isPositive ? const Color(0xFFE6F5EA) : const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: isPositive ? const Color(0xFFC6E7CE) : const Color(0xFFFECACA),
                        width: 1.0,
                      ),
                    ),
                    child: Text(
                      badgeText,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isPositive ? const Color(0xFF257B39) : const Color(0xFFDC2626),
                      ),
                    ),
                  )
                else
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        trendText ?? '',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: isPositive
                              ? const Color(0xFF16A34A)
                              : const Color(0xFF8C8377),
                        ),
                      ),
                      if (trendSub != null && trendSub.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Text(
                          trendSub,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w400,
                            color: const Color(0xFF8C8377),
                          ),
                        ),
                      ],
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 2. REVENUE & VELOCITY OVERVIEW
  // ==========================================
  Widget _buildRevenueVelocitySection() {
    final summary = _summary!;
    final bars = summary.dailyBars;

    final chartCard = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFFEADBCA),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 110,
            child: bars.isEmpty
                ? Center(
                    child: Text(
                      'No continuous daily points recorded.',
                      style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF8C8377)),
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      // 7 Days Bars
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: bars.map((b) {
                            return _buildBar(
                              day: b.day,
                              fraction: b.fraction,
                              isHighlighted: b.isPeak,
                              amountMinor: b.netSalesMinor,
                            );
                          }).toList(),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );

    final peakCard = Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF8F5),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: const Color(0xFFEADBCA),
          width: 1.0,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 26,
                height: 26,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF4EC),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFF0E5D4)),
                ),
                child: const Icon(
                  Icons.trending_up_rounded,
                  size: 15,
                  color: Color(0xFF8D6433),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  summary.hasData
                      ? (summary.peakDayName != 'None'
                          ? '${summary.peakDayName} Peak Activity'
                          : 'Refund Reconciliation')
                      : 'Awaiting Weekly Sales',
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            summary.hasData
                ? (summary.peakDayName != 'None'
                    ? "The highest revenue cycle in this 7-day period occurred on ${summary.peakDayName}, representing ${summary.peakDayPercentage}% of total weekly sales. Metrics are derived from settled order events."
                    : "Processed refund transactions and return reconciliations are reflected in the signed 7-day revenue aggregates.")
                : "No transaction peaks recorded in this 7-day cycle. As sales are processed, velocity spikes and highest-performing days will automatically populate here.",
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF6B6357),
              height: 1.45,
            ),
          ),
        ],
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 650;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Section Header
            Text(
              '2. REVENUE & VELOCITY OVERVIEW',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
                color: const Color(0xFFA86718),
              ),
            ),
            const SizedBox(height: 12),
            if (isCompact) ...[
              chartCard,
              const SizedBox(height: 14),
              peakCard,
            ] else ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 62, child: chartCard),
                  const SizedBox(width: 14),
                  Expanded(flex: 38, child: peakCard),
                ],
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildBar({
    required String day,
    required double fraction,
    required bool isHighlighted,
    required int amountMinor,
  }) {
    final isNegative = amountMinor < 0;
    final absRupees = MoneyParser.formatMinorToRupees(amountMinor.abs());
    final amountFormatted = isNegative ? '-₹$absRupees' : '₹$absRupees';

    return Tooltip(
      message: '$day: $amountFormatted',
      child: Column(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          Container(
            width: 28,
            height: (80 * fraction).clamp(8.0, 80.0),
            decoration: BoxDecoration(
              color: isNegative
                  ? const Color(0xFFDC2626)
                  : isHighlighted
                      ? const Color(0xFFBA8A55)
                      : const Color(0xFFEADBCA),
              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            day,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: isHighlighted ? FontWeight.w700 : FontWeight.w500,
              color: isNegative
                  ? const Color(0xFFDC2626)
                  : isHighlighted
                      ? const Color(0xFF181513)
                      : const Color(0xFF8C8377),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 3. TOP PERFORMING STYLES SECTION
  // ==========================================
  Widget _buildTopPerformingStylesSection() {
    final summary = _summary!;
    final styles = summary.topStyles;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Text(
          '3. TOP PERFORMING STYLES',
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: const Color(0xFFA86718),
          ),
        ),
        const SizedBox(height: 12),

        // Table Container
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFFAF8F5),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
          ),
          child: Column(
            children: [
              // Header Row
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                decoration: const BoxDecoration(
                  border: Border(
                    bottom: BorderSide(color: Color(0xFFEADBCA), width: 1.0),
                  ),
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 24,
                      child: Text(
                        '#',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8C8377),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 6,
                      child: Text(
                        'Style Description',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8C8377),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'Units Sold',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8C8377),
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 4,
                      child: Text(
                        'Net Revenue',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8C8377),
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        'Trend',
                        textAlign: TextAlign.end,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8C8377),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              if (styles.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
                  child: Center(
                    child: Text(
                      'No products sold during this 7-day period.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        color: const Color(0xFF8C8377),
                      ),
                    ),
                  ),
                )
              else
                ...styles.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final s = entry.value;
                  final isLast = idx == styles.length - 1;
                  return _buildStyleRow(
                    rank: '${s.rank}',
                    name: s.name,
                    units: '${s.unitsSold} pcs',
                    revenue: '₹${MoneyParser.formatMinorToRupees(s.revenueMinor)}',
                    trend: s.trend,
                    isLast: isLast,
                  );
                }),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStyleRow({
    required String rank,
    required String name,
    required String units,
    required String revenue,
    required StyleTrend trend,
    required bool isLast,
  }) {
    IconData trendIcon;
    Color trendColor;
    String trendTooltip;

    switch (trend) {
      case StyleTrend.up:
        trendIcon = Icons.trending_up_rounded;
        trendColor = const Color(0xFF16A34A);
        trendTooltip = 'Demand trending up compared to previous period';
        break;
      case StyleTrend.down:
        trendIcon = Icons.trending_down_rounded;
        trendColor = const Color(0xFFDC2626);
        trendTooltip = 'Demand trending down compared to previous period';
        break;
      case StyleTrend.unchanged:
        trendIcon = Icons.trending_flat_rounded;
        trendColor = const Color(0xFFA86718);
        trendTooltip = 'Demand unchanged from previous period';
        break;
      case StyleTrend.unavailable:
        trendIcon = Icons.remove_rounded;
        trendColor = const Color(0xFF94A3B8);
        trendTooltip = 'No prior period comparison baseline available';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        border: isLast
            ? null
            : const Border(
                bottom: BorderSide(color: Color(0xFFF0E5D4), width: 1.0),
              ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: Text(
              rank,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF5E574E),
              ),
            ),
          ),
          Expanded(
            flex: 6,
            child: Text(
              name,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              units,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF181513),
              ),
            ),
          ),
          Expanded(
            flex: 4,
            child: Text(
              revenue,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Align(
              alignment: Alignment.centerRight,
              child: Tooltip(
                message: trendTooltip,
                child: Icon(
                  trendIcon,
                  size: 16,
                  color: trendColor,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // 4. AI INSIGHTS & FLAGGED ITEMS
  // ==========================================
  Widget _buildAiInsightsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Text(
          '4. OPERATIONAL MONITOR & AUDIT',
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.8,
            color: const Color(0xFFA86718),
          ),
        ),
        const SizedBox(height: 12),

        // Warning Alert Banner Container
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF9F2),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFF7E1C5), width: 1.0),
          ),
          child: Row(
            children: [
              // Warning Icon
              const Icon(
                Icons.inventory_2_outlined,
                size: 20,
                color: Color(0xFFBA8A55),
              ),
              const SizedBox(width: 12),

              // Alert Text
              Expanded(
                child: RichText(
                  text: TextSpan(
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF543210),
                    ),
                    children: const [
                      TextSpan(
                        text: 'Stock Reconciliation: ',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      TextSpan(
                        text:
                            'Inventory balances are tracked against settled sale tickets and verified return events.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 14),

              // Action Link
              InkWell(
                onTap:
                    widget.onNavigateToInventory ??
                    () => _showNotification('Opening inventory view...'),
                borderRadius: BorderRadius.circular(4),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View in Inventory',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFA86718),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: Color(0xFFA86718),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ==========================================
  // DOCUMENT FOOTER
  // ==========================================
  Widget _buildDocFooter() {
    final summary = _summary!;
    return Column(
      children: [
        Container(
          width: double.infinity,
          height: 1,
          color: const Color(0xFFEADBCA),
        ),
        const SizedBox(height: 12),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text(
              'Report Reference: ${summary.reportReference}',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF8C8377),
              ),
            ),
            Text(
              'Generated via ThreadStock Canonical Reporting Engine',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF8C8377),
              ),
            ),
          ],
        ),
      ],
    );
  }

  // ========================================================
  // 2. RIGHT SIDEBAR PANEL (ACTIONS, OUTLINE, SCHEDULE)
  // ========================================================
  Widget _buildSidebarPanel() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Card 1: Actions
        _buildActionsCard(),
        const SizedBox(height: 24),

        // Card 2: Document Outline
        _buildDocumentOutlineCard(),
        const SizedBox(height: 24),

        // Card 3: Automated Schedule
        _buildAutomatedScheduleCard(),
        const SizedBox(height: 32),

        // Bottom Brand Quote Banner
        _buildRightBrandQuote(),
      ],
    );
  }

  Widget _buildActionsCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Actions',
          style: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        const SizedBox(height: 12),

        // Export CSV Button
        InkWell(
          onTap: _handleExportCsv,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              color: const Color(0xFFBA8A55),
              borderRadius: BorderRadius.circular(8),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x18000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.file_download_outlined,
                  size: 16,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Text(
                  'Export CSV',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Download Summary Button
        InkWell(
          onTap: _handleExportDocument,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF4EC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFECDCC8), width: 1.0),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.download_rounded,
                  size: 16,
                  color: Color(0xFFA86718),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Download Document Summary',
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFA86718),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Regenerate with Live Data Button
        InkWell(
          onTap: () {
            _loadWeeklySummary();
            _showNotification('Refreshed Weekly Sales Summary with live database metrics.');
          },
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF4EC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFECDCC8), width: 1.0),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.refresh_rounded,
                  size: 15,
                  color: Color(0xFFA86718),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Refresh with Live Data',
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFFA86718),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDocumentOutlineCard() {
    final outlineItems = [
      '1. Executive Summary',
      '2. Revenue & Velocity Overview',
      '3. Top Performing Styles',
      '4. Operational Monitor',
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Document Outline',
          style: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        const SizedBox(height: 12),

        ...outlineItems.asMap().entries.map((entry) {
          final index = entry.key;
          final title = entry.value;
          final isSelected = index == _activeOutlineIndex;

          return InkWell(
            onTap: () => setState(() => _activeOutlineIndex = index),
            borderRadius: BorderRadius.circular(6),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w400,
                  color: isSelected
                      ? const Color(0xFFA86718)
                      : const Color(0xFF5E574E),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildAutomatedScheduleCard() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Automated Intelligence',
          style: GoogleFonts.inter(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF7F2),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFFEADBCA), width: 1.0),
          ),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: const Color(0xFFFAF4EC),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFFF0E5D4)),
                ),
                child: const Icon(
                  Icons.auto_graph_rounded,
                  size: 16,
                  color: Color(0xFF8D6433),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Realtime Aggregation',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Updated dynamically on POS settlement',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF6B6357),
                      ),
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

  Widget _buildRightBrandQuote() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(width: 2.5, height: 36, color: const Color(0xFFBA8A55)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Truthful analytics.\nAccurate retail\noperations.',
                style: GoogleFonts.inter(
                  fontSize: 17.5,
                  fontStyle: FontStyle.italic,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF7E5B37),
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '— THREADSTOCK',
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF7E766B),
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
