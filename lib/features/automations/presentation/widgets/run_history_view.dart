import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/responsive/responsive_values.dart';
import '../../data/automation_repository.dart';
import '../../domain/models/automation_run.dart';

class RunHistoryView extends StatefulWidget {
  const RunHistoryView({
    super.key,
    this.repository,
    this.businessIdOverride,
    this.userIdOverride,
    this.onSelectRun,
    this.onExportLogs,
    this.onViewInsights,
  });

  final AutomationRepository? repository;
  final String? businessIdOverride;
  final String? userIdOverride;
  final void Function(String runId)? onSelectRun;
  final VoidCallback? onExportLogs;
  final VoidCallback? onViewInsights;

  @override
  State<RunHistoryView> createState() => _RunHistoryViewState();
}

enum _RunStatusFilter { all, success, failed, skipped }

class _RunLogRecord {
  const _RunLogRecord({
    required this.rawRunId,
    required this.displayRunId,
    required this.automationName,
    required this.triggerTime,
    required this.duration,
    required this.runStatus,
    required this.triggerInput,
    required this.action,
    required this.rawRun,
  });

  final String rawRunId;
  final String displayRunId;
  final String automationName;
  final String triggerTime;
  final String duration;
  final AutomationRunStatus runStatus;
  final String triggerInput;
  final String action;
  final AutomationRun rawRun;
}

class _RunHistoryViewState extends State<RunHistoryView> {
  _RunStatusFilter _selectedStatus = _RunStatusFilter.all;
  String _selectedAutomation = 'All Automations';
  String _selectedDateRange = 'Last 30 Days';
  int _currentPage = 1;
  static const int _pageSize = 10;

  bool _isLoading = true;
  AutomationRepositoryException? _loadError;
  bool _missingAuthOrBusinessContext = false;
  List<AutomationRun> _runs = [];
  int _loadGeneration = 0;
  String? _lastObservedBusinessId;
  String? _lastObservedUserId;

  AutomationRepository get _repo =>
      widget.repository ?? AutomationRepository.instance;

  String? get _effectiveBusinessId =>
      widget.businessIdOverride ??
      CurrentBusinessService.instance.currentBusinessId;

  String? get _effectiveUserId =>
      widget.userIdOverride ?? AuthService.instance.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _lastObservedBusinessId = _effectiveBusinessId;
    _lastObservedUserId = _effectiveUserId;
    CurrentBusinessService.instance.addListener(_handleTenantOrAuthChanged);
    AuthService.instance.addListener(_handleTenantOrAuthChanged);
    _loadRuns();
  }

  @override
  void didUpdateWidget(covariant RunHistoryView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessIdOverride != widget.businessIdOverride ||
        oldWidget.userIdOverride != widget.userIdOverride ||
        oldWidget.repository != widget.repository) {
      _lastObservedBusinessId = _effectiveBusinessId;
      _lastObservedUserId = _effectiveUserId;
      _clearAndReload();
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    CurrentBusinessService.instance.removeListener(_handleTenantOrAuthChanged);
    AuthService.instance.removeListener(_handleTenantOrAuthChanged);
    super.dispose();
  }

  void _handleTenantOrAuthChanged() {
    final nextBiz = _effectiveBusinessId;
    final nextUser = _effectiveUserId;
    if (nextBiz == _lastObservedBusinessId && nextUser == _lastObservedUserId) {
      return;
    }
    _lastObservedBusinessId = nextBiz;
    _lastObservedUserId = nextUser;
    _clearAndReload();
  }

  void _clearAndReload() {
    _loadGeneration++;
    if (!mounted) return;
    setState(() {
      _runs = [];
      _loadError = null;
      _currentPage = 1;
      _selectedAutomation = 'All Automations';
    });
    _loadRuns();
  }

  Future<void> _loadRuns() async {
    final generation = ++_loadGeneration;
    final businessId = _effectiveBusinessId;
    final userId = _effectiveUserId;

    if (businessId == null ||
        !CurrentBusinessService.isValidUuid(businessId) ||
        userId == null ||
        !CurrentBusinessService.isValidUuid(userId)) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _runs = [];
        _isLoading = false;
        _loadError = null;
        _missingAuthOrBusinessContext = true;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _loadError = null;
      _missingAuthOrBusinessContext = false;
    });

    try {
      final runs = await _repo.listRunsForBusiness(businessId, limit: 100);

      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != businessId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() {
        _runs = runs.where((r) => r.businessId == businessId).toList();
        _isLoading = false;
        _missingAuthOrBusinessContext = false;
      });
    } catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != businessId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() {
        _runs = [];
        _isLoading = false;
        _missingAuthOrBusinessContext = false;
        _loadError = e is AutomationRepositoryException
            ? e
            : AutomationRepositoryException(
                kind: AutomationErrorKind.unknown,
                message: 'Failed to load automation run history: $e',
              );
      });
    }
  }

  _RunLogRecord _mapRunToRecord(AutomationRun run) {
    final displayId = run.id.length > 8
        ? 'RUN-${run.id.substring(0, 8).toUpperCase()}'
        : 'RUN-${run.id.toUpperCase()}';

    final name = run.ruleName != null && run.ruleName!.trim().isNotEmpty
        ? run.ruleName!
        : (run.automationRuleId.length > 8
              ? 'Rule-${run.automationRuleId.substring(0, 8)}'
              : run.automationRuleId);

    final timeStr = DateFormat(
      'MMM d, hh:mm a',
    ).format(run.startedAt.toLocal());

    final String durStr;
    if (run.duration != null) {
      durStr = '${(run.duration!.inMilliseconds / 1000).toStringAsFixed(1)}s';
    } else if (run.status == AutomationRunStatus.running) {
      durStr = 'Running';
    } else if (run.status == AutomationRunStatus.queued) {
      durStr = 'Queued';
    } else {
      durStr = '—';
    }

    final String triggerInput;
    if (run.triggerContext['available_qty'] case final num quantity) {
      triggerInput = 'Available: $quantity units';
    } else if (run.triggerContext['items_count'] case final int count) {
      triggerInput = '$count SKUs';
    } else if (run.triggerContext['sku'] case final String sku) {
      triggerInput = sku;
    } else {
      triggerInput = '—';
    }

    final String actionSummary;
    if (run.status == AutomationRunStatus.queued) {
      actionSummary = 'Queued (Awaiting Execution)';
    } else if (run.status == AutomationRunStatus.running) {
      actionSummary = 'Execution In Progress';
    } else if (run.status == AutomationRunStatus.failed) {
      actionSummary = run.errorMessage != null && run.errorMessage!.isNotEmpty
          ? run.errorMessage!
          : 'Execution Failed';
    } else if (run.status == AutomationRunStatus.skipped) {
      actionSummary = run.errorMessage != null && run.errorMessage!.isNotEmpty
          ? run.errorMessage!
          : 'Conditions Not Met';
    } else {
      actionSummary = 'Run Succeeded';
    }

    return _RunLogRecord(
      rawRunId: run.id,
      displayRunId: displayId,
      automationName: name,
      triggerTime: timeStr,
      duration: durStr,
      runStatus: run.status,
      triggerInput: triggerInput,
      action: actionSummary,
      rawRun: run,
    );
  }

  List<String> get _automationFilterOptions {
    final names = <String>{'All Automations'};
    for (final run in _runs) {
      final n =
          run.ruleName ??
          (run.automationRuleId.length > 8
              ? 'Rule-${run.automationRuleId.substring(0, 8)}'
              : run.automationRuleId);
      if (n.isNotEmpty) names.add(n);
    }
    return names.toList();
  }

  List<_RunLogRecord> get _filteredRuns {
    final records = _runs.map(_mapRunToRecord).toList();
    final now = DateTime.now();

    return records.where((record) {
      if (_selectedStatus == _RunStatusFilter.success &&
          record.runStatus != AutomationRunStatus.succeeded) {
        return false;
      }
      if (_selectedStatus == _RunStatusFilter.failed &&
          record.runStatus != AutomationRunStatus.failed) {
        return false;
      }
      if (_selectedStatus == _RunStatusFilter.skipped &&
          record.runStatus != AutomationRunStatus.skipped) {
        return false;
      }
      if (_selectedAutomation != 'All Automations' &&
          record.automationName != _selectedAutomation) {
        return false;
      }

      final started = record.rawRun.startedAt;
      if (_selectedDateRange == 'Last 7 Days' &&
          started.isBefore(now.subtract(const Duration(days: 7)))) {
        return false;
      }
      if (_selectedDateRange == 'Last 30 Days' &&
          started.isBefore(now.subtract(const Duration(days: 30)))) {
        return false;
      }
      if (_selectedDateRange == 'Last 90 Days' &&
          started.isBefore(now.subtract(const Duration(days: 90)))) {
        return false;
      }

      return true;
    }).toList();
  }

  bool get _hasLoadedHistory =>
      !_isLoading && !_missingAuthOrBusinessContext && _loadError == null;

  @override
  Widget build(BuildContext context) {
    final statusCounts = <AutomationRunStatus, int>{};
    for (final run in _runs) {
      statusCounts.update(run.status, (count) => count + 1, ifAbsent: () => 1);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 1. Top Controls Bar (Segmented Status Pills + Dropdowns)
        _buildTopFilterBar(statusCounts),
        const SizedBox(height: ThreadStockLayout.sectionGap),

        if (_hasLoadedHistory) ...[
          _buildKpiCardsRow(statusCounts),
          const SizedBox(height: ThreadStockLayout.sectionGap),
        ],

        // 3. Main Run History Data Table Card
        _buildRunHistoryTableCard(),
        if (_hasLoadedHistory) ...[
          const SizedBox(height: ThreadStockLayout.sectionGap),
          _buildLoadedHistorySummary(statusCounts),
        ],
      ],
    );
  }

  // ========================================================
  // 1. TOP FILTER BAR
  // ========================================================
  Widget _buildTopFilterBar(Map<AutomationRunStatus, int> statusCounts) {
    final total = _runs.length;
    final success = statusCounts[AutomationRunStatus.succeeded] ?? 0;
    final failed = statusCounts[AutomationRunStatus.failed] ?? 0;
    final skipped = statusCounts[AutomationRunStatus.skipped] ?? 0;

    final ruleOptions = _automationFilterOptions;
    final currentRuleSelection = ruleOptions.contains(_selectedAutomation)
        ? _selectedAutomation
        : 'All Automations';

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: ThreadStockLayout.sectionGap,
      runSpacing: ThreadStockLayout.controlGap,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Wrap(
          spacing: ThreadStockLayout.controlGap,
          runSpacing: ThreadStockLayout.controlGap,
          children: [
            _buildStatusTab(
              label: 'All',
              count: '$total',
              status: _RunStatusFilter.all,
            ),
            _buildStatusTab(
              label: 'Success',
              count: '$success',
              status: _RunStatusFilter.success,
            ),
            _buildStatusTab(
              label: 'Failed',
              count: '$failed',
              status: _RunStatusFilter.failed,
            ),
            _buildStatusTab(
              label: 'Skipped',
              count: '$skipped',
              status: _RunStatusFilter.skipped,
            ),
          ],
        ),
        Wrap(
          spacing: ThreadStockLayout.controlGap,
          runSpacing: ThreadStockLayout.controlGap,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 220,
              child: _buildDropdown(
                value: currentRuleSelection,
                items: ruleOptions,
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      _selectedAutomation = val;
                      _currentPage = 1;
                    });
                  }
                },
              ),
            ),
            SizedBox(
              width: 164,
              child: _buildDropdown(
                icon: Icons.calendar_today_outlined,
                value: _selectedDateRange,
                items: const [
                  'Last 7 Days',
                  'Last 30 Days',
                  'Last 90 Days',
                  'All Time',
                ],
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      _selectedDateRange = val;
                      _currentPage = 1;
                    });
                  }
                },
              ),
            ),
            IconButton(
              tooltip: 'Refresh History',
              icon: const Icon(
                Icons.refresh_rounded,
                size: 18,
                color: Color(0xFF6E675F),
              ),
              onPressed: _loadRuns,
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildStatusTab({
    required String label,
    required String count,
    required _RunStatusFilter status,
  }) {
    final isSelected = _selectedStatus == status;

    return InkWell(
      onTap: () {
        setState(() {
          _selectedStatus = status;
          _currentPage = 1;
        });
      },
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6.5),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF181513) : Colors.white,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF181513)
                : const Color(0xFFDFD7CB),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: isSelected ? Colors.white : const Color(0xFF181513),
              ),
            ),
            if (_hasLoadedHistory) ...[
              const SizedBox(width: 7),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFF2C2825)
                      : const Color(0xFFF3EFE9),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  count,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: isSelected ? Colors.white : const Color(0xFF6E675F),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDropdown({
    IconData? icon,
    required String value,
    required List<String> items,
    required ValueChanged<String?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      constraints: const BoxConstraints(
        minHeight: ThreadStockLayout.buttonHeight,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFFDFD7CB)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: items.contains(value) ? value : items.first,
          isDense: true,
          isExpanded: true,
          icon: const Padding(
            padding: EdgeInsets.only(left: 6),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 16,
              color: Color(0xFF6E675F),
            ),
          ),
          items: items.map((item) {
            return DropdownMenuItem<String>(
              value: item,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 14, color: const Color(0xFF6E675F)),
                    const SizedBox(width: 6),
                  ],
                  Expanded(
                    child: Tooltip(
                      message: item,
                      child: Text(
                        item,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  // ========================================================
  // 2. 4 KPI METRICS CARDS ROW
  // ========================================================
  Widget _buildKpiCardsRow(Map<AutomationRunStatus, int> statusCounts) {
    final total = _runs.length;
    final success = statusCounts[AutomationRunStatus.succeeded] ?? 0;
    final failed = statusCounts[AutomationRunStatus.failed] ?? 0;
    final skipped = statusCounts[AutomationRunStatus.skipped] ?? 0;

    String? loadedShare(int count) =>
        total == 0 ? null : '${(count / total * 100).toStringAsFixed(1)}%';

    final cards = [
      _buildKpiCard(
        iconWidget: const Icon(
          Icons.play_arrow_outlined,
          size: 20,
          color: Color(0xFFBA8A55),
        ),
        iconBg: const Color(0xFFFAF4EC),
        iconBorder: const Color(0xFFF0E5D8),
        label: 'Loaded Runs',
        value: '$total',
        badgeText: null,
        badgeBg: null,
        badgeTextColor: null,
      ),
      _buildKpiCard(
        iconWidget: const Icon(
          Icons.check_circle_outline_rounded,
          size: 19,
          color: Color(0xFF1E7E45),
        ),
        iconBg: const Color(0xFFEAF7EE),
        iconBorder: const Color(0xFFCEEBD6),
        label: 'Success',
        value: '$success',
        badgeText: loadedShare(success),
        badgeBg: const Color(0xFFEAF7EE),
        badgeTextColor: const Color(0xFF1E7E45),
      ),
      _buildKpiCard(
        iconWidget: const Icon(
          Icons.close_rounded,
          size: 19,
          color: Color(0xFFDC2626),
        ),
        iconBg: const Color(0xFFFDE8E8),
        iconBorder: const Color(0xFFFBCACA),
        label: 'Failed',
        value: '$failed',
        badgeText: loadedShare(failed),
        badgeBg: const Color(0xFFFDE8E8),
        badgeTextColor: const Color(0xFFDC2626),
      ),
      _buildKpiCard(
        iconWidget: const Icon(
          Icons.remove_circle_outline_rounded,
          size: 19,
          color: Color(0xFF64748B),
        ),
        iconBg: const Color(0xFFF1F5F9),
        iconBorder: const Color(0xFFE2E8F0),
        label: 'Skipped',
        value: '$skipped',
        badgeText: loadedShare(skipped),
        badgeBg: const Color(0xFFF1F5F9),
        badgeTextColor: const Color(0xFF64748B),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = ThreadStockLayout.sectionGap;
        final columns = switch (constraints.maxWidth) {
          >= 720 => 4,
          >= 340 => 2,
          _ => 1,
        };
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final card in cards) SizedBox(width: width, child: card),
          ],
        );
      },
    );
  }

  Widget _buildKpiCard({
    required Widget iconWidget,
    required Color iconBg,
    required Color iconBorder,
    required String label,
    required String value,
    String? badgeText,
    Color? badgeBg,
    Color? badgeTextColor,
  }) {
    final textStyles = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(ThreadStockLayout.cardRadius),
        border: Border.all(color: const Color(0xFFEBE4DA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(
                    ThreadStockLayout.controlRadius,
                  ),
                  border: Border.all(color: iconBorder),
                ),
                child: Center(child: iconWidget),
              ),
              const SizedBox(width: ThreadStockLayout.controlGap),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: textStyles.bodySmall?.copyWith(
                    color: const Color(0xFF6E675F),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: ThreadStockLayout.controlGap),
          Text(
            value,
            style: textStyles.headlineMedium?.copyWith(
              fontSize: 26,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 4),
          // Keep the secondary text line aligned even for the unqualified total.
          Visibility(
            visible: badgeText != null,
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: badgeBg,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  badgeText ?? '',
                  maxLines: 1,
                  style: textStyles.labelSmall?.copyWith(color: badgeTextColor),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ========================================================
  // 3. MAIN RUN HISTORY TABLE CARD
  // ========================================================
  Widget _buildRunHistoryTableCard() {
    final filtered = _filteredRuns;
    final totalPages = filtered.isEmpty
        ? 1
        : ((filtered.length - 1) ~/ _pageSize) + 1;
    if (_currentPage > totalPages) {
      _currentPage = totalPages;
    }
    final pageRuns = filtered
        .skip((_currentPage - 1) * _pageSize)
        .take(_pageSize)
        .toList();

    return Container(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(ThreadStockLayout.cardRadius),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final title = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Run History',
                    style: GoogleFonts.inter(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Truthful execution logs and action outcomes from the backend database.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF6E675F),
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              );
              final action = InkWell(
                onTap: widget.onExportLogs,
                borderRadius: BorderRadius.circular(6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7.5,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFDFD7CB)),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.file_download_outlined,
                        size: 15,
                        color: Color(0xFF181513),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        widget.onExportLogs == null
                            ? 'Export Unavailable'
                            : 'Export Logs',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ],
                  ),
                ),
              );
              if (constraints.maxWidth < 500) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    title,
                    const SizedBox(height: ThreadStockLayout.controlGap),
                    action,
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: title),
                  const SizedBox(width: ThreadStockLayout.sectionGap),
                  action,
                ],
              );
            },
          ),
          const SizedBox(height: 16),

          if (_isLoading)
            _buildLoadingState()
          else if (_missingAuthOrBusinessContext)
            Container(
              key: const Key('run_history_auth_context_required_state'),
              width: double.infinity,
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 26,
                    color: Color(0xFFD97706),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Sign-In & Business Context Required',
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF181513),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Sign in with a valid account and select an active business to view automation run history.',
                    textAlign: TextAlign.center,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      color: const Color(0xFF6E675F),
                    ),
                  ),
                ],
              ),
            )
          else if (_loadError case final error?)
            _buildErrorState(error)
          else if (filtered.isEmpty)
            _buildEmptyState()
          else ...[
            _buildRunsTable(pageRuns),
            const SizedBox(height: 16),

            // Pagination Bar
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: ThreadStockLayout.sectionGap,
              runSpacing: ThreadStockLayout.controlGap,
              children: [
                Text(
                  'Showing ${(_currentPage - 1) * _pageSize + 1}-${math.min(_currentPage * _pageSize, filtered.length)} of ${filtered.length} runs',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF6E675F),
                    fontWeight: FontWeight.w400,
                  ),
                ),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _buildPageNavButton(
                      icon: Icons.chevron_left_rounded,
                      onTap: () {
                        if (_currentPage > 1) {
                          setState(() => _currentPage--);
                        }
                      },
                    ),
                    const SizedBox(width: 4),
                    for (int p = 1; p <= math.min(5, totalPages); p++)
                      _buildPageNumberButton(p),
                    if (totalPages > 5) ...[
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 5),
                        child: Text(
                          '...',
                          style: TextStyle(color: Color(0xFF8C8276)),
                        ),
                      ),
                      _buildPageNumberButton(totalPages),
                    ],
                    const SizedBox(width: 4),
                    _buildPageNavButton(
                      icon: Icons.chevron_right_rounded,
                      onTap: () {
                        if (_currentPage < totalPages) {
                          setState(() => _currentPage++);
                        }
                      },
                    ),
                  ],
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRunsTable(List<_RunLogRecord> runs) {
    const headings = [
      'Run ID',
      'Automation Name',
      'Trigger Time',
      'Duration',
      'Status',
      'Trigger Input',
      'Action',
      '',
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(constraints.maxWidth, 680),
            child: Table(
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              columnWidths: const {
                0: FixedColumnWidth(112),
                1: FlexColumnWidth(20),
                2: FixedColumnWidth(106),
                3: FixedColumnWidth(70),
                4: FixedColumnWidth(82),
                5: FlexColumnWidth(14),
                6: FlexColumnWidth(19),
                7: FixedColumnWidth(40),
              },
              border: const TableBorder(
                horizontalInside: BorderSide(color: Color(0xFFF2ECE4)),
              ),
              children: [
                TableRow(
                  decoration: BoxDecoration(
                    color: const Color(0xFFFBF9F6),
                    borderRadius: BorderRadius.circular(
                      ThreadStockLayout.controlRadius,
                    ),
                  ),
                  children: [
                    for (final (index, heading) in headings.indexed)
                      _tableCell(
                        heading,
                        isHeader: true,
                        isNumeric: index == 3,
                      ),
                  ],
                ),
                for (final run in runs) _runRow(run),
              ],
            ),
          ),
        );
      },
    );
  }

  TableRow _runRow(_RunLogRecord run) {
    final onSelect = widget.onSelectRun;
    void openRun() => onSelect?.call(run.rawRunId);
    return TableRow(
      children: [
        InkWell(
          onTap: onSelect == null ? null : openRun,
          child: _tableCell(run.displayRunId),
        ),
        _tableCell(run.automationName, showFullText: true),
        _tableCell(run.triggerTime),
        _tableCell(run.duration, isNumeric: true),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: ThreadStockLayout.controlGap,
          ),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: _buildStatusBadge(run.runStatus),
          ),
        ),
        _tableCell(run.triggerInput, showFullText: true),
        _tableCell(run.action, showFullText: true),
        if (onSelect == null)
          const SizedBox.shrink()
        else
          IconButton(
            tooltip: 'Open run details',
            onPressed: openRun,
            icon: const Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: Color(0xFF9E958A),
            ),
          ),
      ],
    );
  }

  Widget _tableCell(
    String text, {
    bool isHeader = false,
    bool isNumeric = false,
    bool showFullText = false,
  }) {
    final content = Text(
      text,
      textAlign: isNumeric ? TextAlign.end : TextAlign.start,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.inter(
        fontSize: isHeader ? 12 : 13,
        fontWeight: isHeader ? FontWeight.w600 : FontWeight.w400,
        color: isHeader ? const Color(0xFF6E675F) : const Color(0xFF181513),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: ThreadStockLayout.controlGap,
        vertical: 11,
      ),
      child: showFullText ? Tooltip(message: text, child: content) : content,
    );
  }

  Widget _buildLoadingState() {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: Color(0xFFBA8A55),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Loading automation execution history from database...',
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6E675F),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(AutomationRepositoryException error) {
    final (title, message) = switch (error.kind) {
      AutomationErrorKind.authentication => (
        'Sign In Again',
        'Sign in again to view automation run history.',
      ),
      AutomationErrorKind.authorization => (
        'Access Denied',
        'You don’t have permission to view automation run history.',
      ),
      AutomationErrorKind.configuration => (
        'Automation Backend Not Configured',
        error.message,
      ),
      AutomationErrorKind.transport => (
        'Connection Interrupted',
        'Check your connection, then refresh the run history.',
      ),
      _ => ('Failed to load execution runs', error.message),
    };

    return Container(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF5F5),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: Color(0xFFDC2626),
            size: 22,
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
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF991B1B),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  message,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFFDC2626),
                  ),
                ),
              ],
            ),
          ),
          if (!error.isAuthenticationError) ...[
            const SizedBox(width: 12),
            ElevatedButton(
              onPressed: _loadRuns,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFDC2626),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(
                'Retry',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final hasActiveFilter =
        _runs.isNotEmpty ||
        _selectedStatus != _RunStatusFilter.all ||
        _selectedAutomation != 'All Automations' ||
        _selectedDateRange != 'Last 30 Days';

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: const BoxDecoration(
              color: Color(0xFFFAF4EC),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.history_toggle_off_rounded,
              color: Color(0xFFBA8A55),
              size: 24,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            hasActiveFilter
                ? 'No Matching Automation Runs'
                : 'No Automation Runs Recorded Yet',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hasActiveFilter
                ? 'Try adjusting your status or automation filter to view other execution logs.'
                : 'Recorded runs appear here after a confirmed execution.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6E675F),
            ),
          ),
          if (hasActiveFilter) ...[
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: () {
                setState(() {
                  _selectedStatus = _RunStatusFilter.all;
                  _selectedAutomation = 'All Automations';
                  _selectedDateRange = 'Last 30 Days';
                  _currentPage = 1;
                });
              },
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFBA8A55),
                side: const BorderSide(color: Color(0xFFBA8A55)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              child: Text(
                'Reset Filters',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStatusBadge(AutomationRunStatus status) {
    Color bg;
    Color text;
    String label;

    switch (status) {
      case AutomationRunStatus.succeeded:
        bg = const Color(0xFFEAF7EE);
        text = const Color(0xFF1E7E45);
        label = 'Success';
        break;
      case AutomationRunStatus.failed:
        bg = const Color(0xFFFDE8E8);
        text = const Color(0xFFDC2626);
        label = 'Failed';
        break;
      case AutomationRunStatus.skipped:
        bg = const Color(0xFFF1F5F9);
        text = const Color(0xFF64748B);
        label = 'Skipped';
        break;
      case AutomationRunStatus.running:
        bg = const Color(0xFFEFF6FF);
        text = const Color(0xFF1D4ED8);
        label = 'Running';
        break;
      case AutomationRunStatus.queued:
        bg = const Color(0xFFFEF3C7);
        text = const Color(0xFFB45309);
        label = 'Queued';
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: text,
        ),
      ),
    );
  }

  Widget _buildPageNumberButton(int page) {
    final isSelected = _currentPage == page;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: InkWell(
        onTap: () => setState(() => _currentPage = page),
        borderRadius: BorderRadius.circular(5),
        child: Container(
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: isSelected ? const Color(0xFFA86E38) : Colors.white,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFFA86E38)
                  : const Color(0xFFDFD7CB),
            ),
          ),
          child: Center(
            child: Text(
              '$page',
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? Colors.white : const Color(0xFF181513),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPageNavButton({
    required IconData icon,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(5),
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: const Color(0xFFDFD7CB)),
        ),
        child: Center(
          child: Icon(icon, size: 16, color: const Color(0xFF6E675F)),
        ),
      ),
    );
  }

  // ========================================================
  // 4. LOADED HISTORY SUMMARY
  // ========================================================
  Widget _buildLoadedHistorySummary(
    Map<AutomationRunStatus, int> statusCounts,
  ) {
    final total = _runs.length;
    final inProgress =
        (statusCounts[AutomationRunStatus.queued] ?? 0) +
        (statusCounts[AutomationRunStatus.running] ?? 0);
    final loadedSummary =
        '$total loaded runs · ${total - inProgress} finished · $inProgress queued or running';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(ThreadStockLayout.cardRadius),
        border: Border.all(color: const Color(0xFFF2DCBE)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.lightbulb_outline_rounded,
            size: 26,
            color: Color(0xFFB45309),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Loaded Run Summary',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  loadedSummary,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: const Color(0xFF6E675F),
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          InkWell(
            onTap: widget.onViewInsights,
            borderRadius: BorderRadius.circular(8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFC8A275)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.onViewInsights == null
                        ? 'Insights Unavailable'
                        : 'View Insights',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF8C5A2B),
                    ),
                  ),
                  const SizedBox(width: 6),
                  const Icon(
                    Icons.arrow_forward_rounded,
                    size: 14,
                    color: Color(0xFF8C5A2B),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
