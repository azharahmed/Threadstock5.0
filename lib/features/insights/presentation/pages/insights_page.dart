// ignore_for_file: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../../core/responsive/desktop_layout.dart';
import '../widgets/anomaly_center_view.dart';
import '../widgets/dead_stock_view.dart';
import '../widgets/forecast_accuracy_view.dart';
import '../widgets/location_comparison_view.dart';
import '../widgets/profitability_analysis_view.dart';
import '../widgets/report_studio_view.dart';
import '../widgets/restock_recommendation_view.dart';
import '../widgets/schedule_automated_report_dialog.dart';
import '../widgets/shrinkage_investigation_view.dart';
import '../widgets/supplier_performance_view.dart';
import '../widgets/weekly_sales_summary_view.dart';

enum InsightsViewMode {
  forecastAccuracy,
  supplierPerformance,
  locationComparison,
  profitabilityAnalysis,
  weeklySalesSummary,
  reportStudio,
  executiveOverview,
  deadStock,
  anomalyCenter,
  shrinkageInvestigation,
  restockRecommendation,
}

class InsightsPage extends StatefulWidget {
  final InsightsViewMode initialMode;
  final bool showScheduleDialogOnInit;
  final ValueChanged<String>? onTitleChanged;
  final VoidCallback? onNavigateToAutomations;
  final VoidCallback? onNavigateToInventory;
  final VoidCallback? onNavigateToPurchasing;
  final VoidCallback? onNavigateToSuppliers;

  const InsightsPage({
    super.key,
    this.initialMode = InsightsViewMode.forecastAccuracy,
    this.showScheduleDialogOnInit = false,
    this.onTitleChanged,
    this.onNavigateToAutomations,
    this.onNavigateToInventory,
    this.onNavigateToPurchasing,
    this.onNavigateToSuppliers,
  });

  @override
  State<InsightsPage> createState() => _InsightsPageState();
}

class _InsightsPageState extends State<InsightsPage> {
  late InsightsViewMode _currentMode;

  static String titleForMode(InsightsViewMode mode) {
    switch (mode) {
      case InsightsViewMode.forecastAccuracy:
        return 'Forecast Accuracy';
      case InsightsViewMode.supplierPerformance:
        return 'Supplier Performance';
      case InsightsViewMode.locationComparison:
        return 'Location Comparison';
      case InsightsViewMode.profitabilityAnalysis:
        return 'Profitability Analysis';
      case InsightsViewMode.weeklySalesSummary:
        return 'Weekly Sales Summary';
      case InsightsViewMode.reportStudio:
        return 'Report Studio';
      case InsightsViewMode.deadStock:
        return 'Dead Stock Analysis';
      case InsightsViewMode.anomalyCenter:
        return 'Anomaly Center';
      case InsightsViewMode.shrinkageInvestigation:
        return 'Shrinkage Investigation';
      case InsightsViewMode.restockRecommendation:
        return 'Restock Recommendation';
      case InsightsViewMode.executiveOverview:
        return 'Insights & Analytics';
    }
  }

  @override
  void initState() {
    super.initState();
    _currentMode = widget.initialMode;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onTitleChanged?.call(titleForMode(_currentMode));

      if (widget.showScheduleDialogOnInit &&
          _currentMode == InsightsViewMode.reportStudio) {
        ScheduleAutomatedReportDialog.show(context);
      }
    });
  }

  @override
  void didUpdateWidget(covariant InsightsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialMode != oldWidget.initialMode &&
        widget.initialMode != _currentMode) {
      setState(() {
        _currentMode = widget.initialMode;
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onTitleChanged?.call(titleForMode(_currentMode));

        if (widget.showScheduleDialogOnInit &&
            _currentMode == InsightsViewMode.reportStudio) {
          ScheduleAutomatedReportDialog.show(context);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_currentMode == InsightsViewMode.anomalyCenter) {
      return AnomalyCenterView(
        onNavigateToInventory: widget.onNavigateToInventory,
        onNavigateToAutomations: widget.onNavigateToAutomations,
        onLaunchDeepInvestigation: () {
          setState(() {
            _currentMode = InsightsViewMode.shrinkageInvestigation;
            widget.onTitleChanged?.call('Shrinkage Investigation');
          });
        },
      );
    }

    if (_currentMode == InsightsViewMode.shrinkageInvestigation) {
      return ShrinkageInvestigationView(
        onBackToAnomalies: () {
          setState(() {
            _currentMode = InsightsViewMode.anomalyCenter;
            widget.onTitleChanged?.call('Anomaly Center');
          });
        },
        onNavigateToInventory: widget.onNavigateToInventory,
        onNavigateToAutomations: widget.onNavigateToAutomations,
      );
    }

    if (_currentMode == InsightsViewMode.deadStock) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(child: DeadStockView()),
        ),
      );
    }

    if (_currentMode == InsightsViewMode.forecastAccuracy) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: ForecastAccuracyView(
              onNavigateToAutomations: widget.onNavigateToAutomations,
              onNavigateToInventory: widget.onNavigateToInventory,
            ),
          ),
        ),
      );
    }

    if (_currentMode == InsightsViewMode.restockRecommendation) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 16,
          child: RestockRecommendationView(
            onCreatePo: widget.onNavigateToPurchasing,
            onViewAllWarnings: () {
              setState(() {
                _currentMode = InsightsViewMode.anomalyCenter;
                widget.onTitleChanged?.call('Anomaly Center');
              });
            },
          ),
        ),
      );
    }

    if (_currentMode == InsightsViewMode.supplierPerformance) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: SupplierPerformanceView(
              onNavigateToPurchasing: widget.onNavigateToPurchasing,
              onNavigateToSuppliers: widget.onNavigateToSuppliers,
            ),
          ),
        ),
      );
    }

    if (_currentMode == InsightsViewMode.locationComparison) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: LocationComparisonView(
              onNavigateToTransfers: () => Navigator.of(context).maybePop(),
              onNavigateToInventory: widget.onNavigateToInventory,
            ),
          ),
        ),
      );
    }

    if (_currentMode == InsightsViewMode.profitabilityAnalysis) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: ProfitabilityAnalysisView(
              onNavigateToAutomations: widget.onNavigateToAutomations,
              onNavigateToInventory: widget.onNavigateToInventory,
            ),
          ),
        ),
      );
    }

    if (_currentMode == InsightsViewMode.weeklySalesSummary) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: WeeklySalesSummaryView(
              onBackToReports: () {
                setState(() {
                  _currentMode = InsightsViewMode.reportStudio;
                  widget.onTitleChanged?.call('Report Studio');
                });
              },
              onNavigateToInventory: widget.onNavigateToInventory,
            ),
          ),
        ),
      );
    }

    if (_currentMode == InsightsViewMode.reportStudio) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: ReportStudioView(
              onManageAutomations: widget.onNavigateToAutomations,
              onSelectReport: (reportName) {
                if (reportName == 'Weekly Sales Summary') {
                  setState(() {
                    _currentMode = InsightsViewMode.weeklySalesSummary;
                    widget.onTitleChanged?.call('Weekly Sales Summary');
                  });
                }
              },
              onViewAllReports: () {
                setState(() {
                  _currentMode = InsightsViewMode.weeklySalesSummary;
                  widget.onTitleChanged?.call('Weekly Sales Summary');
                });
              },
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: SingleChildScrollView(
          child: WeeklySalesSummaryView(
            onBackToReports: () {
              setState(() {
                _currentMode = InsightsViewMode.reportStudio;
                widget.onTitleChanged?.call('Report Studio');
              });
            },
            onNavigateToInventory: widget.onNavigateToInventory,
          ),
        ),
      ),
    );
  }
}
