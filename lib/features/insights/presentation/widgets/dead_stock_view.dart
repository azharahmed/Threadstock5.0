import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/business/current_business_service.dart';
import '../../../../core/responsive/responsive_values.dart';
import '../../data/insights_repository.dart';
import '../../domain/models/insights_models.dart';
import 'insights_state_widgets.dart';

class DeadStockView extends StatefulWidget {
  final VoidCallback? onReviewGuidelines;
  final VoidCallback? onBulkActions;
  final VoidCallback? onExecuteOptimization;
  final DeadStockAnalysisModel? initialData;

  const DeadStockView({
    super.key,
    this.onReviewGuidelines,
    this.onBulkActions,
    this.onExecuteOptimization,
    this.initialData,
  });

  @override
  State<DeadStockView> createState() => _DeadStockViewState();
}

class _DeadStockViewState extends State<DeadStockView> {
  int _selectedThresholdDays = 90;
  String _selectedCategory = 'All Categories';

  bool _isLoading = true;
  String? _errorMessage;
  InsightsErrorKind? _errorKind;
  DeadStockAnalysisModel? _data;

  int _requestGeneration = 0;
  String? _inFlightRequestKey;
  String? _lastObservedBusinessId;
  String? _lastObservedLocationId;

  final Map<int, String> _thresholdOptions = const {
    60: 'Past 60 Days (Aging Stock)',
    90: 'Past 90 Days (Stagnant Stock)',
    120: 'Past 120 Days (Critical Inactive)',
    180: 'Past 180+ Days (Severe Dead Stock)',
  };

  @override
  void initState() {
    super.initState();
    CurrentBusinessService.instance.addListener(_onScopeChanged);
    _lastObservedBusinessId = CurrentBusinessService.instance.currentBusinessId;
    _lastObservedLocationId = CurrentBusinessService.instance.currentLocationId;

    if (widget.initialData != null) {
      _data = widget.initialData;
      _isLoading = false;
    } else {
      _loadData();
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
      // Invalidate pending work and clear request key on every scope transition
      _requestGeneration++;
      _inFlightRequestKey = null;

      // Immediately clear prior-scope data
      setState(() {
        _data = null;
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
        _loadData();
      }
    }
  }

  Future<void> _loadData() async {
    final businessId = CurrentBusinessService.instance.currentBusinessId;
    final locationId = CurrentBusinessService.instance.currentLocationId;
    final threshold = _selectedThresholdDays;
    final category = _selectedCategory;

    if (businessId == null || businessId.isEmpty) {
      _requestGeneration++;
      _inFlightRequestKey = null;
      setState(() {
        _data = null;
        _isLoading = false;
        _errorMessage = null;
        _errorKind = InsightsErrorKind.missingBusiness;
      });
      return;
    }

    final requestKey = '$businessId::$locationId::$threshold::$category';
    if (_inFlightRequestKey == requestKey) {
      // Suppress identical pending request only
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
      final result = await InsightsRepository.instance.getDeadStockAnalysis(
        businessId: businessId,
        locationId: locationId,
        thresholdDays: threshold,
        categoryFilter: category,
      );

      if (!mounted ||
          currentGen != _requestGeneration ||
          CurrentBusinessService.instance.currentBusinessId != capturedBiz ||
          CurrentBusinessService.instance.currentLocationId != capturedLoc) {
        // Discard stale or superseded response
        return;
      }

      setState(() {
        _data = result;
        _isLoading = false;
        _errorMessage = null;
        _errorKind = null;
      });
    } catch (e) {
      if (!mounted ||
          currentGen != _requestGeneration ||
          CurrentBusinessService.instance.currentBusinessId != capturedBiz ||
          CurrentBusinessService.instance.currentLocationId != capturedLoc) {
        // Discard stale error so an older request does not overwrite newer state
        return;
      }

      final errorKind = classifyInsightsError(e);
      setState(() {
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

  void _showGuidelinesDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.rule_folder_outlined,
              size: 20,
              color: Color(0xFF8C5E33),
            ),
            const SizedBox(width: 10),
            Text(
              'Dead Stock Policy Guidelines',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181512),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 500,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Retail Standard Operating Thresholds for Inactive Inventory:',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF181512),
                ),
              ),
              const SizedBox(height: 12),
              _buildGuidelineItem(
                '1. 60–90 Days Inactive (Aging)',
                'Flag for visual merchandising relocation or inter-store balance before markdown.',
              ),
              _buildGuidelineItem(
                '2. 90–120 Days Inactive (Stagnant)',
                'Trigger tiered promotional discount (10%–20%) or bundle with high-velocity styles.',
              ),
              _buildGuidelineItem(
                '3. 120+ Days Inactive (Dead Stock)',
                'Clearance markdown, outlet channel transfer, or supplier return/liquidation.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Close',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF8C5E33),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuidelineItem(String title, String desc) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            desc,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF6B6358),
              height: 1.3,
            ),
          ),
        ],
      ),
    );
  }

  void _showMarkdownActionDialog(DeadStockProductItem item) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(Icons.percent_rounded, size: 20, color: Color(0xFF8C5E33)),
            const SizedBox(width: 8),
            Text(
              'Markdown Recommendation',
              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                item.name,
                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
              ),
              Text(
                'SKU: ${item.sku} · Category: ${item.category}',
                style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF6B6358)),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFBF8F5),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFEADBCA)),
                ),
                child: Column(
                  children: [
                    _buildDialogRow(
                      'Days Inactive',
                      item.hasKnownAge ? '${item.ageDays} days' : 'Age unrecorded',
                    ),
                    const SizedBox(height: 6),
                    _buildDialogRow('Units on Hand', '${item.onHandQty} units'),
                    const SizedBox(height: 6),
                    _buildDialogRow(
                      'Tied-up Valuation',
                      item.hasKnownCost && item.valuationMinor != null
                          ? _formatAmount(item.valuationMinor! / 100.0)
                          : 'Unrecorded',
                    ),
                    const SizedBox(height: 6),
                    _buildDialogRow(
                      'Location',
                      item.locationName,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Human Authorization: Modifying live prices requires formal price revision or promotion campaign setup.',
                style: GoogleFonts.inter(fontSize: 11.5, color: const Color(0xFF6B6358)),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Close',
              style: GoogleFonts.inter(
                fontWeight: FontWeight.w600,
                color: const Color(0xFF6B6358),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDialogRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF6B6358)),
        ),
        Text(
          value,
          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }

  String _formatAmount(double amount) {
    if (amount >= 100000) {
      return '₹${(amount / 100000).toStringAsFixed(2)}L';
    } else if (amount >= 1000) {
      return '₹${(amount / 1000).toStringAsFixed(1)}K';
    }
    return '₹${amount.toStringAsFixed(2)}';
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: context.responsiveHorizontalMargin,
        vertical: 20,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. Filter and Action Bar
          _buildFilterBar(),
          const SizedBox(height: 16),

          if (_isLoading)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: CircularProgressIndicator(),
              ),
            )
          else if (_errorKind == InsightsErrorKind.missingBusiness)
            const InsightsMissingBusinessCard(featureName: 'Dead Stock Analysis')
          else if (_errorKind == InsightsErrorKind.authRequired)
            const InsightsAuthRequiredCard()
          else if (_errorKind == InsightsErrorKind.permissionDenied)
            const InsightsPermissionDeniedCard(featureName: 'Dead Stock Analysis')
          else if (_errorMessage != null)
            InsightsTransientErrorCard(
              title: 'Unable to Load Dead Stock Analysis',
              errorMessage: _errorMessage!,
              onRetry: _loadData,
            )
          else if (_data != null)
            _buildContent(_data!),
        ],
      ),
    );
  }

  Widget _buildContent(DeadStockAnalysisModel data) {
    if (data.isUnavailable) {
      return _buildUnavailableDeadStockState();
    }

    final markdownCandidates = data.stagnantItems
        .where((i) => i.ageDays >= 120)
        .toList();
    final reviewCandidates = data.stagnantItems
        .where((i) => i.ageDays < 120)
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (data.cachedAt != null) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F5F0),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Row(
              children: [
                const Icon(Icons.history_rounded, size: 16, color: Color(0xFF8C5E33)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Offline Cache Snapshot · Cached ${DateFormat.yMMMd().add_jm().format(data.cachedAt!)} · Scope: ${data.cacheScope ?? 'Scoped'} · Coverage: Qualified',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF6B6358),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],

        // KPI Summary Cards
        _buildKpiSummary(data),
        const SizedBox(height: 16),

        if (data.stagnantItems.isEmpty)
          _buildEmptyDeadStockState()
        else ...[
          // Category Breakdown
          _buildCategoryDistributionCard(data),
          const SizedBox(height: 16),

          // Recommendations split
          _buildRecommendationsSection(markdownCandidates, reviewCandidates),
          const SizedBox(height: 16),

          // Bottom Action Summary
          _buildStockHealthBanner(data),
        ],
      ],
    );
  }

  Widget _buildKpiSummary(DeadStockAnalysisModel data) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 650) {
          return Column(
            children: [
              _buildMetricCard(
                title: 'STAGNANT VOLUME',
                value: '${data.totalStagnantUnits} Units',
                subtitle: 'Stock inactive ≥${data.thresholdDays} days',
                icon: Icons.inventory_2_outlined,
                color: const Color(0xFF8C5E33),
              ),
              const SizedBox(height: 12),
              _buildMetricCard(
                title: 'TIED-UP VALUATION',
                value: data.hasUnrecordedCosts
                    ? '${_formatAmount(data.totalStagnantValue)}*'
                    : _formatAmount(data.totalStagnantValue),
                subtitle: data.hasUnrecordedCosts
                    ? 'Known basis (${data.itemsMissingCostCount} unrecorded)'
                    : 'At standard cost valuation',
                icon: Icons.account_balance_wallet_outlined,
                color: const Color(0xFFD97706),
              ),
              const SizedBox(height: 12),
              _buildMetricCard(
                title: 'AT-RISK SKUS',
                value: '${data.stagnantItems.length}',
                subtitle: 'Unique styles with zero movement',
                icon: Icons.warning_amber_rounded,
                color: const Color(0xFFDC2626),
              ),
            ],
          );
        }

        return Row(
          children: [
            Expanded(
              child: _buildMetricCard(
                title: 'STAGNANT VOLUME',
                value: '${data.totalStagnantUnits} Units',
                subtitle: 'Stock inactive ≥${data.thresholdDays} days',
                icon: Icons.inventory_2_outlined,
                color: const Color(0xFF8C5E33),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'TIED-UP VALUATION',
                value: data.hasUnrecordedCosts
                    ? '${_formatAmount(data.totalStagnantValue)}*'
                    : _formatAmount(data.totalStagnantValue),
                subtitle: data.hasUnrecordedCosts
                    ? 'Known basis (${data.itemsMissingCostCount} unrecorded)'
                    : 'At standard cost valuation',
                icon: Icons.account_balance_wallet_outlined,
                color: const Color(0xFFD97706),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _buildMetricCard(
                title: 'AT-RISK SKUS',
                value: '${data.stagnantItems.length}',
                subtitle: 'Unique styles with zero movement',
                icon: Icons.warning_amber_rounded,
                color: const Color(0xFFDC2626),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildMetricCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF8C827A),
                  letterSpacing: 0.5,
                ),
              ),
              Icon(icon, size: 16, color: color),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF6B6358)),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyDeadStockState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFECFDF5),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.check_circle_outline_rounded,
              size: 44,
              color: Color(0xFF059669),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'No Dead Stock Detected',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'All active styles with stock on hand have recorded movement within the past $_selectedThresholdDays days.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6B6358),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Inventory turn rates are healthy across the active catalog.',
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF059669),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUnavailableDeadStockState() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFFF3F4F6),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.cloud_off_rounded,
              size: 44,
              color: Color(0xFF6B7280),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Dead Stock Analysis Unavailable Offline',
            style: GoogleFonts.inter(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181512),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Inventory ageing data is not cached for the selected scope. Connect to the network or synchronize inventory to evaluate dead stock.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6B6358),
              height: 1.4,
            ),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            key: const Key('dead_stock_unavailable_retry_button'),
            onPressed: _loadData,
            icon: const Icon(Icons.refresh_rounded, size: 16),
            label: Text(
              'Retry',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF8C5E33),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // 1. Filter & Action Bar
  Widget _buildFilterBar() {
    final availableCategories = ['All Categories'];
    if (_data != null) {
      availableCategories.addAll(_data!.categoryStagnantUnits.keys);
    }

    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        // Period / Threshold Dropdown
        PopupMenuButton<int>(
          tooltip: 'Select Inactivity Threshold',
          offset: const Offset(0, 40),
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFE5DACD)),
          ),
          onSelected: (val) {
            setState(() => _selectedThresholdDays = val);
            _loadData();
          },
          itemBuilder: (context) => _thresholdOptions.entries.map((entry) {
            return PopupMenuItem<int>(
              value: entry.key,
              height: 36,
              child: Text(
                entry.value,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: entry.key == _selectedThresholdDays
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: entry.key == _selectedThresholdDays
                      ? const Color(0xFF8C5E33)
                      : const Color(0xFF181512),
                ),
              ),
            );
          }).toList(),
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5DACD)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.calendar_today_outlined,
                  size: 14,
                  color: Color(0xFF6B6358),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _thresholdOptions[_selectedThresholdDays] ?? 'Past $_selectedThresholdDays Days',
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF181512),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: Color(0xFF6B6358),
                ),
              ],
            ),
          ),
        ),

        // Category Dropdown
        PopupMenuButton<String>(
          tooltip: 'Select Category',
          offset: const Offset(0, 40),
          color: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFE5DACD)),
          ),
          onSelected: (val) {
            setState(() => _selectedCategory = val);
            _loadData();
          },
          itemBuilder: (context) => availableCategories.toSet().map((cat) {
            return PopupMenuItem<String>(
              value: cat,
              height: 36,
              child: Text(
                cat,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: cat == _selectedCategory
                      ? FontWeight.w600
                      : FontWeight.w400,
                  color: cat == _selectedCategory
                      ? const Color(0xFF8C5E33)
                      : const Color(0xFF181512),
                ),
              ),
            );
          }).toList(),
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5DACD)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.category_outlined,
                  size: 14,
                  color: Color(0xFF6B6358),
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    _selectedCategory,
                    overflow: TextOverflow.ellipsis,
                    maxLines: 1,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF181512),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: Color(0xFF6B6358),
                ),
              ],
            ),
          ),
        ),

        // Guidelines Button
        InkWell(
          onTap: widget.onReviewGuidelines ?? _showGuidelinesDialog,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE5DACD)),
            ),
            child: Text(
              'Operating Guidelines',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181512),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildCategoryDistributionCard(DeadStockAnalysisModel data) {
    final categories = data.categoryStagnantUnits.entries.toList();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              Text(
                'Stagnant Inventory by Category',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181512),
                ),
              ),
              Text(
                '${data.totalStagnantUnits} total units stagnant',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF6B6358),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (categories.isEmpty)
            Text(
              'No category distribution data available.',
              style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF8C827A)),
            )
          else
            ...categories.map((entry) {
              final pct = data.totalStagnantUnits > 0
                  ? (entry.value / data.totalStagnantUnits)
                  : 0.0;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          entry.key,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF181512),
                          ),
                        ),
                        Text(
                          '${entry.value} units (${(pct * 100).toStringAsFixed(0)}%)',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF6B6358),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: pct,
                        backgroundColor: const Color(0xFFF3ECE1),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF8C5E33),
                        ),
                        minHeight: 8,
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

  Widget _buildRecommendationsSection(
    List<DeadStockProductItem> markdownCandidates,
    List<DeadStockProductItem> reviewCandidates,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 650;

        final leftCard = Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFEADBCA)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.percent_rounded,
                    size: 18,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Severe Inactivity (≥120 Days)',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181512),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Recommended for promotional clearance or liquidation.',
                style: GoogleFonts.inter(fontSize: 11.5, color: const Color(0xFF6B6358)),
              ),
              const SizedBox(height: 14),
              if (markdownCandidates.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'No styles currently exceed 120 days inactivity.',
                      style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF8C827A)),
                    ),
                  ),
                )
              else
                ...markdownCandidates.map((item) => _buildItemCard(
                      item: item,
                      actionLabel: 'Review Markdown',
                      actionColor: const Color(0xFF181512),
                      onAction: () => _showMarkdownActionDialog(item),
                    )),
            ],
          ),
        );

        final rightCard = Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFEADBCA)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.swap_horiz_rounded,
                    size: 18,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Aging Stock (60–120 Days)',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFF181512),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'Candidates for store balancing, bundling, or display rotation.',
                style: GoogleFonts.inter(fontSize: 11.5, color: const Color(0xFF6B6358)),
              ),
              const SizedBox(height: 14),
              if (reviewCandidates.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(
                      'No styles currently in the 60-120 days aging window.',
                      style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF8C827A)),
                    ),
                  ),
                )
              else
                ...reviewCandidates.map((item) => _buildItemCard(
                      item: item,
                      actionLabel: 'Inspect Style',
                      actionColor: const Color(0xFF8C5E33),
                      onAction: () => _showMarkdownActionDialog(item),
                    )),
            ],
          ),
        );

        if (isCompact) {
          return Column(
            children: [
              leftCard,
              const SizedBox(height: 16),
              rightCard,
            ],
          );
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: leftCard),
            const SizedBox(width: 16),
            Expanded(child: rightCard),
          ],
        );
      },
    );
  }

  Widget _buildItemCard({
    required DeadStockProductItem item,
    required String actionLabel,
    required Color actionColor,
    required VoidCallback onAction,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isNarrow = constraints.maxWidth < 360;

        if (isNarrow) {
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFAF9F6),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFEADBCA)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF3ECE1),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.inventory_2_outlined,
                        size: 18,
                        color: Color(0xFF8C5E33),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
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
                              color: const Color(0xFF181512),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            () {
                              final String ageLabel;
                              if (item.hasKnownInactivity) {
                                final est = item.receiptAgeDays ??
                                    (item.isAgeEstimated ? item.ageDays : null);
                                if (item.isAgeEstimated && est != null) {
                                  ageLabel =
                                      '${item.ageDays}d inactive (Receipt ~${est}d est.)';
                                } else {
                                  ageLabel = '${item.ageDays}d inactive';
                                }
                              } else if (item.isAgeEstimated) {
                                final est = item.receiptAgeDays ?? item.ageDays;
                                ageLabel = '~${est}d estimated age';
                              } else {
                                ageLabel = 'Static (History unknown)';
                              }
                              final String costLabel =
                                  item.hasKnownCost && item.valuationMinor != null
                                      ? _formatAmount(item.valuationMinor! / 100.0)
                                      : 'Cost Unrecorded';
                              return '$ageLabel · Qty: ${item.onHandQty} · $costLabel';
                            }(),
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              color: const Color(0xFF6B6358),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton(
                    onPressed: onAction,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      side: BorderSide(color: actionColor),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    child: Text(
                      actionLabel,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: actionColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        }

        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFFFAF9F6),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFEADBCA)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: const Color(0xFFF3ECE1),
                  borderRadius: BorderRadius.circular(6),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.inventory_2_outlined,
                  size: 20,
                  color: Color(0xFF8C5E33),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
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
                        color: const Color(0xFF181512),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      () {
                        final String ageLabel;
                        if (item.hasKnownInactivity) {
                          final est = item.receiptAgeDays ??
                              (item.isAgeEstimated ? item.ageDays : null);
                          if (item.isAgeEstimated && est != null) {
                            ageLabel =
                                '${item.ageDays}d inactive (Receipt ~${est}d est.)';
                          } else {
                            ageLabel = '${item.ageDays}d inactive';
                          }
                        } else if (item.isAgeEstimated) {
                          final est = item.receiptAgeDays ?? item.ageDays;
                          ageLabel = '~${est}d estimated age';
                        } else {
                          ageLabel = 'Static (History unknown)';
                        }
                        final String costLabel =
                            item.hasKnownCost && item.valuationMinor != null
                                ? _formatAmount(item.valuationMinor! / 100.0)
                                : 'Cost Unrecorded';
                        return '$ageLabel · Qty: ${item.onHandQty} · $costLabel';
                      }(),
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        color: const Color(0xFF6B6358),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: onAction,
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  side: BorderSide(color: actionColor),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                child: Text(
                  actionLabel,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: actionColor,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStockHealthBanner(DeadStockAnalysisModel data) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFCF9F5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF3E8DB)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 22,
            color: Color(0xFF8C5E33),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'DEAD STOCK AUDIT NOTE',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF946A36),
                    letterSpacing: 0.5,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  'Identified ${data.stagnantItems.length} styles with ${data.totalStagnantUnits} units without sale in the last ${data.thresholdDays} days. Tied-up capital: ${_formatAmount(data.totalStagnantValue)}. Stock actions require human authorization before balance adjustment.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF4B5563),
                    height: 1.35,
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
