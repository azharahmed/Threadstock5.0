// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/business/current_business_service.dart';
import '../../../insights/presentation/widgets/insights_state_widgets.dart';
import '../../data/demand_forecast_repository.dart';

class DemandForecastProductRow {
  const DemandForecastProductRow({
    required this.name,
    required this.sku,
    required this.currentStock,
    required this.forecastDemand,
    required this.incoming,
    required this.coverage,
    required this.riskLevel,
    required this.riskBg,
    required this.riskColor,
    required this.suggestedAction,
    this.imageAsset,
  });

  final String name;
  final String sku;
  final String currentStock;
  final String forecastDemand;
  final String incoming;
  final String coverage;
  final String riskLevel;
  final Color riskBg;
  final Color riskColor;
  final String suggestedAction;
  final String? imageAsset;

  Map<String, dynamic> toJson() => {
    'name': name,
    'sku': sku,
    'currentStock': currentStock,
    'forecastDemand': forecastDemand,
    'incoming': incoming,
    'coverage': coverage,
    'riskLevel': riskLevel,
    'suggestedAction': suggestedAction,
    if (imageAsset != null) 'imageAsset': imageAsset,
  };

  factory DemandForecastProductRow.fromJson(Map<String, dynamic> json) {
    final risk = json['riskLevel'] as String? ?? 'Adequate';
    Color bg;
    Color fg;
    switch (risk) {
      case 'Critical':
        bg = const Color(0xFFFEE2E2);
        fg = const Color(0xFFDC2626);
        break;
      case 'Moderate':
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFFD97706);
        break;
      case 'Adequate':
        bg = const Color(0xFFECFDF5);
        fg = const Color(0xFF059669);
        break;
      default:
        bg = const Color(0xFFF1F5F9);
        fg = const Color(0xFF64748B);
    }

    return DemandForecastProductRow(
      name: json['name'] as String? ?? '',
      sku: json['sku'] as String? ?? '',
      currentStock: json['currentStock'] as String? ?? '',
      forecastDemand: json['forecastDemand'] as String? ?? '',
      incoming: json['incoming'] as String? ?? '—',
      coverage: json['coverage'] as String? ?? '',
      riskLevel: risk,
      riskBg: bg,
      riskColor: fg,
      suggestedAction: json['suggestedAction'] as String? ?? '',
      imageAsset: json['imageAsset'] as String?,
    );
  }
}

class DemandForecastView extends StatefulWidget {
  const DemandForecastView({
    super.key,
    this.locationId,
    this.onPreparePo,
    this.onViewFullForecast,
    this.onCreatePoForRow,
    this.onViewAllProducts,
    this.initialSummary,
  });

  final String? locationId;
  final ValueChanged<String>? onPreparePo;
  final VoidCallback? onViewFullForecast;
  final ValueChanged<DemandForecastProductRow>? onCreatePoForRow;
  final VoidCallback? onViewAllProducts;
  final DemandForecastSummary? initialSummary;

  @override
  State<DemandForecastView> createState() => _DemandForecastViewState();
}

class _DemandForecastViewState extends State<DemandForecastView> {
  int _selectedDateFilterIndex =
      1; // 0: 7 Days, 1: 30 Days, 2: 60 Days, 3: 90 Days
  bool _isLoading = true;
  String? _errorMessage;
  InsightsErrorKind? _errorKind;
  DemandForecastSummary? _summary;
  final DemandForecastRepository _repository = DemandForecastRepository();

  int _requestGeneration = 0;
  String? _inFlightRequestKey;
  String? _lastObservedBusinessId;
  String? _lastObservedLocationId;

  @override
  void initState() {
    super.initState();
    CurrentBusinessService.instance.addListener(_onScopeChanged);
    _lastObservedBusinessId = CurrentBusinessService.instance.currentBusinessId;
    _lastObservedLocationId = widget.locationId ?? CurrentBusinessService.instance.currentLocationId;

    if (widget.initialSummary != null) {
      _summary = widget.initialSummary;
      _isLoading = false;
    } else {
      _loadForecastData();
    }
  }

  @override
  void dispose() {
    CurrentBusinessService.instance.removeListener(_onScopeChanged);
    super.dispose();
  }

  void _onScopeChanged() {
    final currentBiz = CurrentBusinessService.instance.currentBusinessId;
    final currentLoc = widget.locationId ?? CurrentBusinessService.instance.currentLocationId;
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
        _loadForecastData();
      }
    }
  }

  @override
  void didUpdateWidget(covariant DemandForecastView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.locationId != widget.locationId) {
      _lastObservedLocationId = widget.locationId;
      _requestGeneration++;
      _inFlightRequestKey = null;

      final currentBiz = CurrentBusinessService.instance.currentBusinessId;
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
        _loadForecastData();
      }
    }
  }

  Future<void> _loadForecastData() async {
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    final effectiveLoc = widget.locationId ?? CurrentBusinessService.instance.currentLocationId;
    final dateFilter = _selectedDateFilterIndex;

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

    final requestKey = '$businessId::$effectiveLoc::$dateFilter';
    if (_inFlightRequestKey == requestKey) {
      return;
    }

    final int currentGen = ++_requestGeneration;
    final String capturedBiz = businessId;
    final String? capturedLoc = effectiveLoc;
    _inFlightRequestKey = requestKey;

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _errorKind = null;
    });

    try {
      final summary = await _repository.loadDemandForecast(
        locationId: effectiveLoc,
        businessId: businessId,
      );

      if (!mounted ||
          currentGen != _requestGeneration ||
          CurrentBusinessService.instance.currentBusinessId != capturedBiz ||
          (widget.locationId ?? CurrentBusinessService.instance.currentLocationId) != capturedLoc) {
        return;
      }

      if (summary.state == ForecastUiState.error) {
        final err = summary.errorMessage ?? 'Failed to compute demand forecast.';
        final errorKind = classifyInsightsError(err);
        setState(() {
          _summary = summary;
          _isLoading = false;
          _errorMessage = err;
          _errorKind = errorKind;
        });
      } else {
        setState(() {
          _summary = summary;
          _isLoading = false;
          _errorMessage = null;
          _errorKind = null;
        });
      }
    } catch (e) {
      if (!mounted ||
          currentGen != _requestGeneration ||
          CurrentBusinessService.instance.currentBusinessId != capturedBiz ||
          (widget.locationId ?? CurrentBusinessService.instance.currentLocationId) != capturedLoc) {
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
          (widget.locationId ?? CurrentBusinessService.instance.currentLocationId) == capturedLoc) {
        if (_isLoading) {
          setState(() {
            _isLoading = false;
          });
        }
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(48),
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFBA8A55)),
          ),
        ),
      );
    }

    if (_errorKind == InsightsErrorKind.missingBusiness) {
      return const Padding(
        padding: EdgeInsets.all(24.0),
        child: InsightsMissingBusinessCard(featureName: 'Demand Forecast'),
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
        child: InsightsPermissionDeniedCard(featureName: 'Demand Forecast'),
      );
    }

    if (_errorMessage != null) {
      return Padding(
        padding: const EdgeInsets.all(24.0),
        child: InsightsTransientErrorCard(
          title: 'Unable to Load Demand Forecast',
          errorMessage: _errorMessage!,
          onRetry: _loadForecastData,
        ),
      );
    }

    final isReady = _summary?.isReady ?? false;

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 1060;

          if (isWide) {
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Left Column: Header, Readiness Banner, KPIs, Velocity Chart, Attention Table
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildHeader(),
                      if (_summary?.cachedAt != null) ...[
                        const SizedBox(height: 14),
                        InsightsCacheSnapshotBanner(
                          cachedAt: _summary!.cachedAt!,
                          scopeLabel: _summary!.cacheScope ?? 'Scoped Forecast',
                          isCoverageQualified: _summary!.isCoverageQualified,
                        ),
                      ],
                      if (!isReady) ...[
                        const SizedBox(height: 18),
                        _buildReadinessBanner(),
                      ],
                      const SizedBox(height: 18),
                      _buildKpiCards(isReady),
                      const SizedBox(height: 18),
                      _buildVelocityChartCard(isReady),
                      const SizedBox(height: 22),
                      _buildProductsTableCard(isReady),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
                const SizedBox(width: 24),

                // Right Column: Forecast Inspector Panel
                SizedBox(width: 350, child: _buildForecastInspector(isReady)),
              ],
            );
          }

          // Stacked Layout for compact screens
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              if (_summary?.cachedAt != null) ...[
                const SizedBox(height: 14),
                InsightsCacheSnapshotBanner(
                  cachedAt: _summary!.cachedAt!,
                  scopeLabel: _summary!.cacheScope ?? 'Scoped Forecast',
                  isCoverageQualified: _summary!.isCoverageQualified,
                ),
              ],
              if (!isReady) ...[
                const SizedBox(height: 18),
                _buildReadinessBanner(),
              ],
              const SizedBox(height: 18),
              _buildKpiCards(isReady),
              const SizedBox(height: 18),
              _buildVelocityChartCard(isReady),
              const SizedBox(height: 22),
              _buildProductsTableCard(isReady),
              const SizedBox(height: 24),
              _buildForecastInspector(isReady),
              const SizedBox(height: 32),
            ],
          );
        },
      ),
    );
  }

  // ===========================================================================
  // 1. Header with Title & Date Range Pills
  // ===========================================================================
  Widget _buildHeader() {
    final dateFilters = [
      ('7 Days', false),
      ('30 Days', true),
      ('60 Days', false),
      ('90 Days', false),
    ];

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Demand Forecast',
                style: GoogleFonts.inter(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Understand future stock requirements and seasonal velocity trends.',
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w400,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 16),
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(dateFilters.length, (idx) {
              final item = dateFilters[idx];
              final label = item.$1;
              final isSupported = item.$2;
              final isSelected = isSupported && _selectedDateFilterIndex == idx;

              return Tooltip(
                message: isSupported
                    ? 'Active 30-Day Run-Rate Forecast'
                    : '$label horizon is unsupported in deterministic run-rate mode (30-day projection contract supported)',
                child: InkWell(
                  onTap: isSupported
                      ? () {
                          setState(() {
                            _selectedDateFilterIndex = idx;
                          });
                          _loadForecastData();
                        }
                      : null,
                  borderRadius: BorderRadius.circular(16),
                  mouseCursor: isSupported
                      ? SystemMouseCursors.click
                      : SystemMouseCursors.basic,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF181513)
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(
                      label,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isSelected
                            ? Colors.white
                            : (isSupported
                                ? const Color(0xFF64748B)
                                : const Color(0xFF94A3B8)),
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // 1b. Readiness & Insufficient Data State Banner
  // ===========================================================================
  Widget _buildReadinessBanner() {
    final conditions = _summary?.readinessConditions ?? [];

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFDFBF7),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEADBCE)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.01),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.hourglass_empty_rounded,
                  size: 18,
                  color: Color(0xFFB45309),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Not enough data yet',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181513),
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'ThreadStock AI will build demand forecasts once there is enough sales and inventory history to identify reliable trends.',
                      style: GoogleFonts.inter(
                        fontSize: 13,
                        fontWeight: FontWeight.w400,
                        color: const Color(0xFF64748B),
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (conditions.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(color: Color(0xFFF1ECE4), height: 1),
            const SizedBox(height: 14),
            Text(
              'FORECAST READINESS CHECKLIST',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
                color: const Color(0xFF8C827A),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 10,
              children: conditions.map((c) => _buildConditionPill(c)).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConditionPill(ForecastReadinessCondition condition) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              condition.isMet
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              size: 16,
              color: condition.isMet
                  ? const Color(0xFF16A34A)
                  : const Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              children: [
                Text(
                  condition.title,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: condition.isMet
                        ? FontWeight.w600
                        : FontWeight.w500,
                    color: condition.isMet
                        ? const Color(0xFF1E293B)
                        : const Color(0xFF64748B),
                  ),
                ),
                if (condition.details.isNotEmpty)
                  Text(
                    '(${condition.details})',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w400,
                      color: condition.isMet
                          ? const Color(0xFF64748B)
                          : const Color(0xFF94A3B8),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 2. 3 Summary Metric KPI Cards
  // ===========================================================================
  Widget _buildKpiCards(bool isReady) {
    final forecastedSales = isReady ? (_summary?.forecastedSales ?? '—') : '—';
    final recommendedOrders = isReady
        ? (_summary?.recommendedOrders ?? '—')
        : '—';
    final highRiskSkus = isReady ? (_summary?.highRiskSkus ?? '—') : '—';

    final subtitle = isReady
        ? 'Based on real velocity'
        : 'Awaiting sufficient history';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isSmall = constraints.maxWidth < 640;
        if (isSmall) {
          return Column(
            children: [
              _buildKpiCard(
                icon: Icons.bar_chart_rounded,
                iconColor: const Color(0xFF94A3B8),
                iconBg: const Color(0xFFF1F5F9),
                label: 'FORECASTED SALES',
                value: forecastedSales,
                subtitle: subtitle,
              ),
              const SizedBox(height: 12),
              _buildKpiCard(
                icon: Icons.inventory_2_outlined,
                iconColor: const Color(0xFF94A3B8),
                iconBg: const Color(0xFFF1F5F9),
                label: 'RECOMMENDED ORDERS',
                value: recommendedOrders,
                subtitle: subtitle,
              ),
              const SizedBox(height: 12),
              _buildKpiCard(
                icon: Icons.warning_amber_rounded,
                iconColor: const Color(0xFF94A3B8),
                iconBg: const Color(0xFFF1F5F9),
                label: 'HIGH RISK SKUS',
                value: highRiskSkus,
                subtitle: subtitle,
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(
              child: _buildKpiCard(
                icon: Icons.bar_chart_rounded,
                iconColor: isReady
                    ? const Color(0xFFD97706)
                    : const Color(0xFF94A3B8),
                iconBg: isReady
                    ? const Color(0xFFFEF3C7)
                    : const Color(0xFFF1F5F9),
                label: 'FORECASTED SALES',
                value: forecastedSales,
                subtitle: subtitle,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildKpiCard(
                icon: Icons.inventory_2_outlined,
                iconColor: isReady
                    ? const Color(0xFFD97706)
                    : const Color(0xFF94A3B8),
                iconBg: isReady
                    ? const Color(0xFFFEF3C7)
                    : const Color(0xFFF1F5F9),
                label: 'RECOMMENDED ORDERS',
                value: recommendedOrders,
                subtitle: subtitle,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: _buildKpiCard(
                icon: Icons.warning_amber_rounded,
                iconColor: isReady
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF94A3B8),
                iconBg: isReady
                    ? const Color(0xFFFEE2E2)
                    : const Color(0xFFF1F5F9),
                label: 'HIGH RISK SKUS',
                value: highRiskSkus,
                subtitle: subtitle,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildKpiCard({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String label,
    required String value,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 20, color: iconColor),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.5,
                        color: const Color(0xFF64748B),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 18.5,
                        fontWeight: FontWeight.w700,
                        color: value == '—'
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF181513),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w400,
              color: const Color(0xFF64748B),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 3. Velocity Tracking Chart Card
  // ===========================================================================
  Widget _buildVelocityChartCard(bool isReady) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Velocity Tracking — Actual vs Forecast',
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
              Wrap(
                spacing: 14,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _buildLegendItem(
                    shape: BoxShape.circle,
                    color: isReady
                        ? const Color(0xFF181513)
                        : const Color(0xFFCBD5E1),
                    label: 'Actual Sales',
                  ),
                  _buildLegendItem(
                    shape: BoxShape.circle,
                    color: isReady
                        ? const Color(0xFFD97706)
                        : const Color(0xFFE2E8F0),
                    label: 'AI Forecast Model',
                  ),
                  _buildLegendItem(
                    shape: BoxShape.rectangle,
                    color: isReady
                        ? const Color(0xFFFEF3C7)
                        : const Color(0xFFF1F5F9),
                    label: 'Confidence Range',
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Real empty state if not ready / insufficient history
          Container(
            height: 190,
            width: double.infinity,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFFAFAFA),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFF1F5F9)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.auto_graph_outlined,
                  size: 32,
                  color: Color(0xFFCBD5E1),
                ),
                const SizedBox(height: 10),
                Text(
                  'No forecast available yet',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF475569),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Historical sales over at least 14 days are required to generate velocity predictions.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendItem({
    required BoxShape shape,
    required Color color,
    required String label,
  }) {
    return Row(
      children: [
        Container(
          width: shape == BoxShape.circle ? 8 : 12,
          height: shape == BoxShape.circle ? 8 : 10,
          decoration: BoxDecoration(
            color: color,
            shape: shape,
            borderRadius: shape == BoxShape.rectangle
                ? BorderRadius.circular(2)
                : null,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w400,
            color: const Color(0xFF64748B),
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // 4. Products Requiring Attention Table
  // ===========================================================================
  Widget _buildProductsTableCard(bool isReady) {
    final products = _summary?.productsRequiringAttention ?? [];
    final trackedCount = _summary?.productsCount ?? 0;

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Row
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Products Requiring Attention',
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181513),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1F5F9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        '$trackedCount tracked',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ),
                  ],
                ),
                InkWell(
                  onTap: widget.onViewAllProducts,
                  borderRadius: BorderRadius.circular(4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View All',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: Color(0xFFB45309),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(color: Color(0xFFF1F5F9), height: 1),

          // Empty state when no real AI recommendations exist
          if (products.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 36, horizontal: 20),
              alignment: Alignment.center,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.inventory_2_outlined,
                    size: 32,
                    color: Color(0xFFCBD5E1),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'No AI recommendations yet',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF475569),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Products will be flagged here for reorder or overstock risk once sufficient sales velocity has been established.',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF94A3B8),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: 680,
                child: Column(
                  children: [
                    // Column Headers
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                      color: const Color(0xFFF8FAFC),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              'Product',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 90,
                            child: Text(
                              'Current Stock',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 95,
                            child: Text(
                              'Forecast Demand',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 70,
                            child: Text(
                              'Incoming',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 80,
                            child: Text(
                              'Coverage',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 120,
                            child: Text(
                              'Risk Level',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: 95,
                            child: Text(
                              'Suggested Action',
                              style: GoogleFonts.inter(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF64748B),
                              ),
                            ),
                          ),
                          const SizedBox(width: 24),
                        ],
                      ),
                    ),
                    // Real products rows
                    ...List.generate(products.length, (index) {
                      final item = products[index];
                      final isLast = index == products.length - 1;

                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          border: isLast
                              ? null
                              : const Border(
                                  bottom: BorderSide(color: Color(0xFFF1F5F9)),
                                ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF181513),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    item.sku,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: GoogleFonts.inter(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w400,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(
                              width: 90,
                              child: Text(
                                item.currentStock,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 95,
                              child: Text(
                                item.forecastDemand,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 70,
                              child: Text(
                                item.incoming,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: const Color(0xFF94A3B8),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 80,
                              child: Text(
                                item.coverage,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: const Color(0xFF181513),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 120,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: item.riskBg,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  item.riskLevel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: item.riskColor,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: 95,
                              child: InkWell(
                                onTap: () {
                                  if (widget.onCreatePoForRow != null) {
                                    widget.onCreatePoForRow!(item);
                                  } else if (widget.onPreparePo != null) {
                                    widget.onPreparePo!(item.sku);
                                  }
                                },
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: const Color(0xFFCBD5E1)),
                                  ),
                                  child: Text(
                                    item.suggestedAction,
                                    style: GoogleFonts.inter(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: const Color(0xFF181513),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 24),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 5. Right Column: Forecast Inspector Panel
  // ===========================================================================
  Widget _buildForecastInspector(bool isReady) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.015),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Inspector Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Forecast Inspector',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
              const Icon(
                Icons.tune_rounded,
                size: 18,
                color: Color(0xFF94A3B8),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Clean empty state when no forecast is selected or exists
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFF1F5F9)),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.analytics_outlined,
                    size: 22,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Select a forecast to inspect',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Forecast details will appear here once enough data is available.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF64748B),
                    height: 1.4,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // AI Insight Callout Card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFDF9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A), width: 1.2),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.auto_awesome_rounded,
                  size: 16,
                  color: Color(0xFFB45309),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'AI Insight',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFB45309),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'No AI insight available yet.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w400,
                          color: const Color(0xFF64748B),
                          height: 1.35,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Prepare PO CTA (disabled when no recommendation exists)
          Container(
            width: double.infinity,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.shopping_cart_outlined,
                  size: 16,
                  color: Color(0xFF94A3B8),
                ),
                const SizedBox(width: 8),
                Text(
                  'Prepare PO',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              'Requires active replenishment recommendation',
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF94A3B8),
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Secondary Action: View Full Forecast
          InkWell(
            onTap: widget.onViewFullForecast,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              width: double.infinity,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              alignment: Alignment.center,
              child: Text(
                'View Full Forecast',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF181513),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
