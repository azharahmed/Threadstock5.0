import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../data/automation_repository.dart';
import '../../domain/models/automation_rule.dart';
import '../../domain/models/automation_run.dart';

class LowStockAutoReorderView extends StatefulWidget {
  const LowStockAutoReorderView({
    super.key,
    this.ruleId,
    this.selectedRule,
    this.repository,
    this.businessIdOverride,
    this.userIdOverride,
    this.userPermissionsOverride,
    this.isOwnerOverride,
    this.onEditConfiguration,
    this.onEditAutomation,
    this.onPauseAutomation,
    this.onViewRunLogs,
    this.onDeleteAutomation,
    this.onViewRecommendations,
    this.onViewAllActivity,
    this.onViewProductSkus,
    this.onSelectRun,
  });

  final String? ruleId;
  final AutomationRule? selectedRule;
  final AutomationRepository? repository;
  final String? businessIdOverride;
  final String? userIdOverride;
  final Set<String>? userPermissionsOverride;
  final bool? isOwnerOverride;
  final VoidCallback? onEditConfiguration;
  final VoidCallback? onEditAutomation;
  final VoidCallback? onPauseAutomation;
  final VoidCallback? onViewRunLogs;
  final VoidCallback? onDeleteAutomation;
  final VoidCallback? onViewRecommendations;
  final VoidCallback? onViewAllActivity;
  final void Function(String skuGroup)? onViewProductSkus;
  final void Function(String runId)? onSelectRun;

  @override
  State<LowStockAutoReorderView> createState() =>
      _LowStockAutoReorderViewState();
}

class _LowStockAutoReorderViewState extends State<LowStockAutoReorderView> {
  AutomationRule? _rule;
  List<AutomationRun> _runs = const [];
  bool _isLoading = false;
  bool _isUpdatingStatus = false;
  AutomationRepositoryException? _loadError;
  bool _tenantMismatch = false;
  int _loadGeneration = 0;
  int _sessionGeneration = 0;
  int _statusMutationGeneration = 0;

  String? _lastObservedBusinessId;
  String? _lastObservedUserId;

  AutomationRepository get _repo =>
      widget.repository ?? AutomationRepository.instance;

  String? get _effectiveBusinessId =>
      widget.businessIdOverride ??
      CurrentBusinessService.instance.currentBusinessId;

  String? get _effectiveUserId =>
      widget.userIdOverride ?? AuthService.instance.currentUser?.id;

  bool get _usesExplicitAuthOverride =>
      widget.userPermissionsOverride != null || widget.isOwnerOverride != null;

  bool get _isAuthorizationResolved {
    if (_usesExplicitAuthOverride) return true;
    final auth = AuthorizationService.instance;
    return auth.isLoaded &&
        !auth.isLoading &&
        !auth.hasLoadError &&
        auth.lastRefreshedBusinessId == _effectiveBusinessId &&
        auth.lastRefreshedUserId == _effectiveUserId;
  }

  bool get _canManageAutomations {
    final bizId = _effectiveBusinessId;
    final userId = _effectiveUserId;
    if (bizId == null ||
        !CurrentBusinessService.isValidUuid(bizId) ||
        userId == null ||
        !CurrentBusinessService.isValidUuid(userId)) {
      return false;
    }
    if (_usesExplicitAuthOverride) {
      return (widget.isOwnerOverride ?? false) ||
          (widget.userPermissionsOverride?.contains('settings.manage') ??
              false);
    }
    return _isAuthorizationResolved &&
        AuthorizationService.instance.can('settings.manage');
  }

  void _showStatusFeedback(String message, {bool isWarning = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
        ),
        backgroundColor: isWarning
            ? const Color(0xFF991B1B)
            : const Color(0xFF1E1C1A),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _handleToggleRuleStatus(AutomationRule rule) async {
    if (_isUpdatingStatus || !_canManageAutomations) return;
    final bizId = _effectiveBusinessId;
    final userId = _effectiveUserId;
    if (bizId == null ||
        userId == null ||
        rule.businessId != bizId ||
        rule.status == AutomationRuleStatus.archived) {
      return;
    }

    final targetStatus = rule.isActive
        ? AutomationRuleStatus.paused
        : AutomationRuleStatus.active;
    if (targetStatus == AutomationRuleStatus.active) {
      final errors = rule.validateForActivation();
      if (errors.isNotEmpty) {
        _showStatusFeedback(
          'Cannot activate rule: ${errors.join(' ')}',
          isWarning: true,
        );
        return;
      }
    }

    final sessionGen = _sessionGeneration;
    final mutGen = ++_statusMutationGeneration;
    setState(() => _isUpdatingStatus = true);
    try {
      final updated = await _repo.updateStatus(bizId, rule.id, targetStatus);
      if (!mounted ||
          sessionGen != _sessionGeneration ||
          mutGen != _statusMutationGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() {
        _rule = updated;
        _isUpdatingStatus = false;
      });
      _showStatusFeedback(
        updated.isActive
            ? 'Automation activated (${updated.name}).'
            : 'Automation paused (${updated.name}).',
      );
      widget.onPauseAutomation?.call();
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          sessionGen != _sessionGeneration ||
          mutGen != _statusMutationGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() => _isUpdatingStatus = false);
      _showStatusFeedback(
        'Failed to update rule status: ${e.message}',
        isWarning: true,
      );
    } catch (e) {
      if (!mounted ||
          sessionGen != _sessionGeneration ||
          mutGen != _statusMutationGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() => _isUpdatingStatus = false);
      _showStatusFeedback('Failed to update rule status: $e', isWarning: true);
    }
  }

  @override
  void initState() {
    super.initState();
    _lastObservedBusinessId = _effectiveBusinessId;
    _lastObservedUserId = _effectiveUserId;

    CurrentBusinessService.instance.addListener(_handleTenantOrAuthChanged);
    AuthService.instance.addListener(_handleTenantOrAuthChanged);

    _loadRuleAndRuns();
  }

  @override
  void didUpdateWidget(covariant LowStockAutoReorderView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tenantOrAuthChanged =
        oldWidget.businessIdOverride != widget.businessIdOverride ||
        oldWidget.userIdOverride != widget.userIdOverride;
    final selectionChanged =
        oldWidget.ruleId != widget.ruleId ||
        oldWidget.selectedRule?.id != widget.selectedRule?.id ||
        oldWidget.selectedRule?.businessId != widget.selectedRule?.businessId;
    final repoChanged = oldWidget.repository != widget.repository;

    if (tenantOrAuthChanged || selectionChanged || repoChanged) {
      _lastObservedBusinessId = _effectiveBusinessId;
      _lastObservedUserId = _effectiveUserId;
      _clearStateAndReload();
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
    _clearStateAndReload();
  }

  void _clearStateAndReload() {
    _loadGeneration++;
    _sessionGeneration++;
    _statusMutationGeneration++;
    if (!mounted) return;
    setState(() {
      _rule = null;
      _runs = const [];
      _loadError = null;
      _tenantMismatch = false;
      _isLoading = false;
      _isUpdatingStatus = false;
    });
    _loadRuleAndRuns();
  }

  bool _isLowStockTrigger(AutomationTriggerType type) =>
      type == AutomationTriggerType.inventoryBelowThreshold ||
      type == AutomationTriggerType.inventoryLowStock ||
      type == AutomationTriggerType.inventoryOutOfStock;

  Future<void> _loadRuleAndRuns() async {
    final generation = ++_loadGeneration;
    final bizId = _effectiveBusinessId;
    final userId = _effectiveUserId;

    if (bizId == null ||
        !CurrentBusinessService.isValidUuid(bizId) ||
        userId == null ||
        !CurrentBusinessService.isValidUuid(userId)) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _rule = null;
        _runs = const [];
        _isLoading = false;
        _tenantMismatch = false;
        _loadError = const AutomationRepositoryException(
          kind: AutomationErrorKind.authentication,
          code: 'MISSING_AUTH_OR_BUSINESS_CONTEXT',
          message:
              'Sign in with a valid account and select an active business to view low-stock automation details.',
        );
      });
      return;
    }

    if (widget.selectedRule != null &&
        widget.selectedRule!.businessId != bizId) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _rule = null;
        _runs = const [];
        _isLoading = false;
        _loadError = null;
        _tenantMismatch = true;
      });
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
        _tenantMismatch = false;
      });
    }

    try {
      AutomationRule? targetRule;

      if (widget.selectedRule != null &&
          widget.selectedRule!.businessId == bizId) {
        targetRule = widget.selectedRule;
      } else if (widget.ruleId != null &&
          CurrentBusinessService.isValidUuid(widget.ruleId!)) {
        targetRule = await _repo.getRule(bizId, widget.ruleId!);
      } else {
        final rules = await _repo.listRules(bizId);
        if (!mounted ||
            generation != _loadGeneration ||
            _effectiveBusinessId != bizId ||
            _effectiveUserId != userId) {
          return;
        }
        for (final r in rules) {
          if (r.businessId == bizId && _isLowStockTrigger(r.triggerType)) {
            targetRule = r;
            break;
          }
        }
      }

      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }

      if (targetRule == null) {
        setState(() {
          _rule = null;
          _runs = const [];
          _isLoading = false;
          _loadError = null;
        });
        return;
      }

      final fetchedRuns = await _repo.listRuns(bizId, targetRule.id);
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }

      final scopedRuns = fetchedRuns
          .where((r) => r.businessId == bizId)
          .toList(growable: false);

      setState(() {
        _rule = targetRule;
        _runs = List<AutomationRun>.unmodifiable(scopedRuns);
        _isLoading = false;
        _loadError = null;
      });
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() {
        _rule = null;
        _runs = const [];
        _isLoading = false;
        _loadError = e;
      });
    } catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() {
        _rule = null;
        _runs = const [];
        _isLoading = false;
        _loadError = AutomationRepositoryException(
          kind: AutomationErrorKind.unknown,
          message: 'Unable to load low-stock automation details: $e',
        );
      });
    }
  }

  String _formatDate(DateTime dt) =>
      DateFormat('MMM d, yyyy').format(dt.toLocal());

  String _formatDateTime(DateTime dt) =>
      DateFormat('MMM d, HH:mm').format(dt.toLocal());

  String _formatDuration(Duration? duration) {
    if (duration == null) return '—';
    final ms = duration.inMilliseconds;
    if (ms < 100) return '< 0.1s';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return _buildStateCard(
        key: const Key('low_stock_loading_state'),
        icon: Icons.hourglass_top_rounded,
        iconColor: const Color(0xFF9E6516),
        title: 'Loading low-stock automation...',
        subtitle: 'Fetching tenant-scoped rule configuration and run records.',
        trailing: const SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }

    if (_tenantMismatch) {
      return _buildStateCard(
        key: const Key('low_stock_tenant_mismatch_state'),
        icon: Icons.block_rounded,
        iconColor: const Color(0xFFDC2626),
        title: 'Tenant Mismatch',
        subtitle:
            'The selected rule belongs to another business and cannot be displayed here.',
        actionLabel: widget.onEditConfiguration != null
            ? 'Open Rules Workspace'
            : null,
        onAction: widget.onEditConfiguration,
      );
    }

    if (_loadError != null) {
      final err = _loadError!;
      final title = err.isAuthorizationError
          ? 'Access Denied'
          : err.isAuthenticationError
          ? 'Sign-In & Business Context Required'
          : err.isConfigurationError
          ? 'Automation Backend Not Configured'
          : 'Unable to Load Low-Stock Automation';
      return _buildStateCard(
        key: const Key('low_stock_error_state'),
        icon: err.isAuthorizationError || err.isAuthenticationError
            ? Icons.lock_outline_rounded
            : Icons.error_outline_rounded,
        iconColor: err.isAuthenticationError
            ? const Color(0xFFD97706)
            : const Color(0xFFDC2626),
        title: title,
        subtitle: err.message,
        actionLabel: err.isAuthenticationError ? null : 'Retry',
        onAction: err.isAuthenticationError ? null : _loadRuleAndRuns,
      );
    }

    if (_rule == null) {
      return _buildStateCard(
        key: const Key('low_stock_empty_state'),
        icon: Icons.inventory_2_outlined,
        iconColor: const Color(0xFF8A8275),
        title: 'No Low-Stock Automation Configured',
        subtitle:
            'No persisted low-stock reorder rule was found for this business. Create a draft rule in Rules Workspace to configure thresholds and actions.',
        actionLabel: widget.onEditConfiguration != null
            ? 'Open Rules Workspace'
            : null,
        onAction: widget.onEditConfiguration,
      );
    }

    final rule = _rule!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 980;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildPageHeader(rule),
            const SizedBox(height: 20),
            if (isWide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 73,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildKpiCardsRow(),
                        const SizedBox(height: 18),
                        _buildConfigurationSummaryCard(rule),
                        const SizedBox(height: 18),
                        _buildRecentActivityLogCard(),
                      ],
                    ),
                  ),
                  const SizedBox(width: 20),
                  SizedBox(
                    width: 280,
                    child: _buildAutomationActionsCard(rule),
                  ),
                ],
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildKpiCardsRow(),
                  const SizedBox(height: 18),
                  _buildConfigurationSummaryCard(rule),
                  const SizedBox(height: 18),
                  _buildRecentActivityLogCard(),
                  const SizedBox(height: 18),
                  _buildAutomationActionsCard(rule),
                ],
              ),
            const SizedBox(height: 18),
            _buildInsightsUnavailableBanner(),
          ],
        );
      },
    );
  }

  Widget _buildStateCard({
    Key? key,
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    Widget? trailing,
  }) {
    return Container(
      key: key,
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFEADBCA)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          trailing ?? Icon(icon, size: 28, color: iconColor),
          const SizedBox(height: 10),
          Text(
            title,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              color: const Color(0xFF6E675F),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(onPressed: onAction, child: Text(actionLabel)),
          ],
        ],
      ),
    );
  }

  Widget _buildPageHeader(AutomationRule rule) {
    final isActive = rule.status == AutomationRuleStatus.active;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                rule.name,
                style: GoogleFonts.inter(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
              decoration: BoxDecoration(
                color: isActive
                    ? const Color(0xFFEAF7EE)
                    : const Color(0xFFF3ECE1),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                rule.status.toDisplayName().toUpperCase(),
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: isActive
                      ? const Color(0xFF1E7E45)
                      : const Color(0xFF8C5A2B),
                  letterSpacing: 0.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(
          (rule.description != null && rule.description!.trim().isNotEmpty)
              ? rule.description!
              : 'Trigger: ${rule.triggerType.toDisplayName()}',
          style: GoogleFonts.inter(
            fontSize: 13.5,
            color: const Color(0xFF6E675F),
          ),
        ),
      ],
    );
  }

  Widget _buildKpiCardsRow() {
    final total = _runs.length;
    final succeeded = _runs
        .where((r) => r.status == AutomationRunStatus.succeeded)
        .length;
    final failed = _runs
        .where((r) => r.status == AutomationRunStatus.failed)
        .length;
    final successRateText = total > 0
        ? '${(succeeded / total * 100).round()}%'
        : '—';

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 680;
        final cards = [
          _buildMetricCard(
            iconWidget: const Icon(
              Icons.play_arrow_outlined,
              size: 20,
              color: Color(0xFFBA8A55),
            ),
            label: 'Recorded Runs',
            value: '$total Run${total == 1 ? '' : 's'}',
            footer: Text(
              '$succeeded succeeded',
              style: GoogleFonts.inter(
                fontSize: 11,
                color: const Color(0xFF8C8276),
              ),
            ),
          ),
          _buildMetricCard(
            iconWidget: const Icon(
              Icons.description_outlined,
              size: 19,
              color: Color(0xFFBA8A55),
            ),
            label: 'POs Created',
            value: 'Unavailable',
            footer: Text(
              'PO linkage unavailable in run schema',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11,
                color: const Color(0xFF8C8276),
              ),
            ),
          ),
          _buildMetricCard(
            iconWidget: const Icon(
              Icons.account_balance_wallet_outlined,
              size: 18,
              color: Color(0xFFBA8A55),
            ),
            label: 'Auto-Ordered Value',
            value: 'Unavailable',
            footer: Text(
              'Financial totals unavailable',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11,
                color: const Color(0xFF8C8276),
              ),
            ),
          ),
          _buildMetricCard(
            iconWidget: const Icon(
              Icons.track_changes_rounded,
              size: 19,
              color: Color(0xFFBA8A55),
            ),
            label: 'Success Rate',
            value: successRateText,
            footer: Text(
              total > 0 ? '$failed failed of $total' : 'No runs recorded',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 11,
                color: failed > 0
                    ? const Color(0xFFDC2626)
                    : const Color(0xFF8C8276),
              ),
            ),
          ),
        ];

        if (isCompact) {
          return Column(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(height: 10),
                cards[i],
              ],
            ],
          );
        }

        final cardWidth = (constraints.maxWidth - (3 * 14)) / 4;
        return Row(
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              if (i > 0) const SizedBox(width: 14),
              SizedBox(width: cardWidth, child: cards[i]),
            ],
          ],
        );
      },
    );
  }

  Widget _buildMetricCard({
    required Widget iconWidget,
    required String label,
    required String value,
    required Widget footer,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFEBE4DA)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: const Color(0xFFFBF6EF),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFF0E5D8)),
            ),
            child: Center(child: iconWidget),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF6E675F),
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 6),
                footer,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfigurationSummaryCard(AutomationRule rule) {
    final conditionSummary = rule.conditions.isEmpty
        ? 'No additional conditions configured.'
        : rule.conditions
              .map(
                (c) =>
                    '${c.label ?? c.field} ${c.operator.toDisplayString()} ${c.value}',
              )
              .join(' AND ');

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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.settings_outlined,
                    size: 20,
                    color: Color(0xFFA86E38),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Configuration Summary',
                    style: GoogleFonts.inter(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF8C5A2B),
                    ),
                  ),
                ],
              ),
              if (widget.onEditConfiguration != null)
                OutlinedButton.icon(
                  onPressed: widget.onEditConfiguration,
                  icon: const Icon(Icons.edit_outlined, size: 14),
                  label: const Text('Open Rules Workspace'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          _buildConfigRow(
            label: 'Trigger',
            child: Text(
              rule.triggerType.toDisplayName(),
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF181513),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _buildConfigRow(
            label: 'Conditions',
            child: Text(
              conditionSummary,
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF181513),
              ),
            ),
          ),
          const SizedBox(height: 12),
          _buildConfigRow(
            label: 'Actions',
            child: rule.actions.isEmpty
                ? Text(
                    'No actions configured.',
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      color: const Color(0xFF6E675F),
                    ),
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: rule.actions
                        .map(
                          (a) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFBF9F6),
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: const Color(0xFFDFD4C5),
                              ),
                            ),
                            child: Text(
                              a.type.toDisplayName(),
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ),
                        )
                        .toList(growable: false),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfigRow({required String label, required Widget child}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 90,
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 13,
              color: const Color(0xFF6E675F),
            ),
          ),
        ),
        Expanded(child: child),
      ],
    );
  }

  Widget _buildRecentActivityLogCard() {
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Recent Activity Log',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
              if (widget.onViewAllActivity != null)
                InkWell(
                  onTap: widget.onViewAllActivity,
                  borderRadius: BorderRadius.circular(4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'View All',
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF8C5A2B),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.arrow_forward_rounded,
                        size: 14,
                        color: Color(0xFF8C5A2B),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (_runs.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFFBF9F6),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'No execution runs recorded for this rule yet.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF6E675F),
                ),
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: const Color(0xFFFBF9F6),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Row(
                children: [
                  _buildTableHeaderCell('Date & Time', flex: 14),
                  _buildTableHeaderCell('Trigger', flex: 18),
                  _buildTableHeaderCell('Outcome', flex: 20),
                  _buildTableHeaderCell('Status', flex: 12),
                  _buildTableHeaderCell('Duration', flex: 10),
                ],
              ),
            ),
            const SizedBox(height: 4),
            for (var i = 0; i < _runs.take(10).length; i++) ...[
              if (i > 0)
                const Divider(
                  color: Color(0xFFF2ECE4),
                  height: 1,
                  thickness: 1,
                ),
              _buildRunRow(_runs[i]),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildRunRow(AutomationRun run) {
    final isSuccess = run.status == AutomationRunStatus.succeeded;
    final isFailed = run.status == AutomationRunStatus.failed;
    final outcome = isFailed
        ? (run.errorMessage ?? 'Execution failed')
        : run.status.toDisplayName();

    return InkWell(
      onTap: widget.onSelectRun != null
          ? () => widget.onSelectRun!(run.id)
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        child: Row(
          children: [
            Expanded(
              flex: 14,
              child: Text(
                _formatDateTime(run.startedAt),
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF181513),
                ),
              ),
            ),
            Expanded(
              flex: 18,
              child: Text(
                run.triggerType,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF181513),
                ),
              ),
            ),
            Expanded(
              flex: 20,
              child: Text(
                outcome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: isFailed
                      ? const Color(0xFFDC2626)
                      : const Color(0xFF181513),
                ),
              ),
            ),
            Expanded(
              flex: 12,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2.5,
                  ),
                  decoration: BoxDecoration(
                    color: isSuccess
                        ? const Color(0xFFEAF7EE)
                        : isFailed
                        ? const Color(0xFFFDE8E8)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    run.status.toDisplayName(),
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: isSuccess
                          ? const Color(0xFF1E7E45)
                          : isFailed
                          ? const Color(0xFFDC2626)
                          : const Color(0xFF475569),
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              flex: 10,
              child: Text(
                _formatDuration(run.duration),
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF6E675F),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTableHeaderCell(String text, {required int flex}) {
    return Expanded(
      flex: flex,
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: const Color(0xFF6E675F),
        ),
      ),
    );
  }

  Widget _buildAutomationActionsCard(AutomationRule rule) {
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
          Text(
            'Automation Actions',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: widget.onEditAutomation,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF181513),
                foregroundColor: Colors.white,
              ),
              icon: const Icon(Icons.rule_folder_outlined, size: 17),
              label: const Text('Open Rules Workspace'),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('low_stock_toggle_status_button'),
              onPressed:
                  (_canManageAutomations &&
                      !_isUpdatingStatus &&
                      rule.businessId == _effectiveBusinessId &&
                      rule.status != AutomationRuleStatus.archived)
                  ? () => _handleToggleRuleStatus(rule)
                  : null,
              icon: _isUpdatingStatus
                  ? const SizedBox(
                      width: 15,
                      height: 15,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      rule.isActive
                          ? Icons.pause_circle_outline_rounded
                          : Icons.play_circle_outline_rounded,
                      size: 17,
                    ),
              label: Text(
                rule.isActive
                    ? 'Pause Rule'
                    : (rule.status == AutomationRuleStatus.draft
                          ? 'Activate Rule'
                          : 'Resume Rule'),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: widget.onViewRunLogs,
              icon: const Icon(Icons.history_rounded, size: 17),
              label: const Text('View Run Logs'),
            ),
          ),
          const SizedBox(height: 10),
          const SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              key: Key('low_stock_delete_unavailable_button'),
              onPressed: null,
              child: Text('Delete Unavailable'),
            ),
          ),
          const SizedBox(height: 20),
          _buildMetaRow('Version', 'v${rule.version}'),
          const SizedBox(height: 10),
          _buildMetaRow('Created on', _formatDate(rule.createdAt)),
          const SizedBox(height: 10),
          _buildMetaRow('Last modified', _formatDate(rule.updatedAt)),
        ],
      ),
    );
  }

  Widget _buildMetaRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF6E675F),
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF181513),
          ),
        ),
      ],
    );
  }

  Widget _buildInsightsUnavailableBanner() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFDF8),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF2DCBE)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const Icon(
            Icons.info_outline_rounded,
            size: 24,
            color: Color(0xFFB45309),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Automation Insights Unavailable',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Automated safety-stock optimization recommendations are not configured in this release.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    color: const Color(0xFF6E675F),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const OutlinedButton(
            onPressed: null,
            child: Text('Recommendations Unavailable'),
          ),
        ],
      ),
    );
  }
}
