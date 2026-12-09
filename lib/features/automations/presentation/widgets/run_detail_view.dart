import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../../../core/responsive/responsive_values.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../data/automation_repository.dart';
import '../../domain/models/automation_run.dart';
import '../../domain/models/automation_run_step.dart';

class RunDetailView extends StatefulWidget {
  const RunDetailView({
    super.key,
    this.runId,
    this.selectedRun,
    this.repository,
    this.businessIdOverride,
    this.userIdOverride,
    this.userPermissionsOverride,
    this.isOwnerOverride,
    this.onRetryRun,
    this.onSkipAndContinue,
    this.onEditAutomationRule,
    this.onViewAllAffectedItems,
    this.onSelectRelatedRun,
    this.onGetAiRecommendation,
  });

  final String? runId;
  final AutomationRun? selectedRun;
  final AutomationRepository? repository;
  final String? businessIdOverride;
  final String? userIdOverride;
  final Set<String>? userPermissionsOverride;
  final bool? isOwnerOverride;
  final VoidCallback? onRetryRun;
  final VoidCallback? onSkipAndContinue;
  final VoidCallback? onEditAutomationRule;
  final VoidCallback? onViewAllAffectedItems;
  final void Function(String runId)? onSelectRelatedRun;
  final VoidCallback? onGetAiRecommendation;

  @override
  State<RunDetailView> createState() => _RunDetailViewState();
}

class _RunDetailViewState extends State<RunDetailView> {
  AutomationRun? _run;
  List<AutomationRunStep> _steps = const [];
  List<AutomationRun> _relatedRuns = const [];
  String? _relatedRunsError;
  bool _isLoading = false;
  bool _isRetrying = false;
  AutomationRepositoryException? _loadError;
  bool _notFound = false;
  bool _tenantMismatch = false;
  int _loadGeneration = 0;
  int _retryGeneration = 0;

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

  String? _retryUnavailabilityReason(AutomationRun run) {
    if (run.status != AutomationRunStatus.failed) {
      return 'Retry is only available for failed automation runs.';
    }
    if (!_canManageAutomations) {
      return 'Retry requires settings.manage permission or verified owner authorization.';
    }
    final bizId = _effectiveBusinessId;
    if (bizId == null ||
        !CurrentBusinessService.isValidUuid(bizId) ||
        run.businessId != bizId) {
      return 'Retry unavailable: run business identity does not match the active business.';
    }
    if (!CurrentBusinessService.isValidUuid(run.automationRuleId)) {
      return 'Retry unavailable: original run is missing a valid automation rule ID.';
    }
    if (!CurrentBusinessService.isValidUuid(run.id)) {
      return 'Retry unavailable: original run is missing a valid parent run ID.';
    }
    if (run.idempotencyKey == null || run.idempotencyKey!.trim().isEmpty) {
      return 'Retry unavailable: original run is missing required idempotency key provenance.';
    }
    if (run.triggerType.trim().isEmpty) {
      return 'Retry unavailable: original run is missing required trigger type provenance.';
    }
    return null;
  }

  void _showRetryFeedback(String message, {bool isWarning = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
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

  Future<void> _handleRetryRun(AutomationRun run) async {
    if (_isRetrying) return;
    final blockedReason = _retryUnavailabilityReason(run);
    if (blockedReason != null) {
      _showRetryFeedback(blockedReason, isWarning: true);
      return;
    }

    final bizId = _effectiveBusinessId!;
    final userId = _effectiveUserId!;
    final targetRunId = run.id;
    final gen = _loadGeneration;
    final retryGen = ++_retryGeneration;

    setState(() => _isRetrying = true);
    try {
      final result = await _repo.executeRuleOnServer(
        businessId: bizId,
        ruleId: run.automationRuleId,
        context: Map<String, dynamic>.from(run.triggerContext),
        idempotencyKey: run.idempotencyKey!.trim(),
        isDryRun: false,
        triggerType: run.triggerType.trim(),
        isRetry: true,
        retryOfRunId: run.id,
      );

      if (!_isCurrentLoad(
            generation: gen,
            bizId: bizId,
            userId: userId,
            targetRunId: targetRunId,
          ) ||
          retryGen != _retryGeneration) {
        return;
      }

      setState(() => _isRetrying = false);
      if (!_canManageAutomations) return;

      final status = result['status'] as String;
      if (status == 'rejected_inactive') {
        _showRetryFeedback(
          'This automation is inactive. Activate it before retrying.',
          isWarning: true,
        );
        return;
      }

      final returnedRunId = result['run_id'] as String;
      final duplicateDelivery = result['duplicate_delivery'] as bool;
      final rolledBack = result['rolled_back'] == true;

      if (duplicateDelivery) {
        _showRetryFeedback(
          'This retry was already recorded. Showing the existing run.',
        );
      } else if (status == 'failed') {
        _showRetryFeedback(
          rolledBack
              ? 'The retry failed. Any changes from this run were rolled back.'
              : 'The retry failed. See the run details.',
          isWarning: true,
        );
      } else {
        _showRetryFeedback(
          status == 'skipped'
              ? 'The rule didn’t match. No draft documents were created.'
              : 'Automation retry completed.',
        );
      }

      widget.onRetryRun?.call();
      widget.onSelectRelatedRun?.call(returnedRunId);
    } on AutomationRepositoryException catch (e) {
      if (!_isCurrentLoad(
            generation: gen,
            bizId: bizId,
            userId: userId,
            targetRunId: targetRunId,
          ) ||
          retryGen != _retryGeneration) {
        return;
      }
      setState(() => _isRetrying = false);
      final isSingleRetryConflict =
          e.code == '23505' &&
          e.message.contains('"uq_automation_runs_single_retry_per_parent"');
      final message = switch (e.kind) {
        AutomationErrorKind.authentication =>
          'Sign in again before retrying this run.',
        AutomationErrorKind.authorization =>
          'You don’t have permission to retry this run.',
        AutomationErrorKind.configuration =>
          'Automation is unavailable. Contact your administrator to check the setup.',
        _ when isSingleRetryConflict =>
          'Retry unavailable: this failed run has already been retried once.',
        _ => 'We couldn’t confirm this retry. Try again to check its outcome.',
      };
      _showRetryFeedback(message, isWarning: true);
    } catch (_) {
      if (!_isCurrentLoad(
            generation: gen,
            bizId: bizId,
            userId: userId,
            targetRunId: targetRunId,
          ) ||
          retryGen != _retryGeneration) {
        return;
      }
      setState(() => _isRetrying = false);
      _showRetryFeedback(
        'We couldn’t confirm this retry. Try again to check its outcome.',
        isWarning: true,
      );
    }
  }

  String? get _effectiveRunId {
    final explicit = widget.runId?.trim();
    if (explicit != null && explicit.isNotEmpty) return explicit;
    final fromRun = widget.selectedRun?.id.trim();
    if (fromRun != null && fromRun.isNotEmpty) return fromRun;
    return null;
  }

  @override
  void initState() {
    super.initState();
    _lastObservedBusinessId = _effectiveBusinessId;
    _lastObservedUserId = _effectiveUserId;

    CurrentBusinessService.instance.addListener(_handleTenantOrAuthChanged);
    AuthService.instance.addListener(_handleTenantOrAuthChanged);

    _loadRunDetails();
  }

  @override
  void didUpdateWidget(covariant RunDetailView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tenantOrAuthChanged =
        oldWidget.businessIdOverride != widget.businessIdOverride ||
        oldWidget.userIdOverride != widget.userIdOverride;
    final selectionChanged =
        oldWidget.runId != widget.runId ||
        oldWidget.selectedRun?.id != widget.selectedRun?.id ||
        oldWidget.selectedRun?.businessId != widget.selectedRun?.businessId;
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
    _retryGeneration++;
    if (!mounted) return;
    setState(() {
      _run = null;
      _steps = const [];
      _relatedRuns = const [];
      _relatedRunsError = null;
      _loadError = null;
      _notFound = false;
      _tenantMismatch = false;
      _isLoading = false;
      _isRetrying = false;
    });
    _loadRunDetails();
  }

  bool _isCurrentLoad({
    required int generation,
    required String bizId,
    required String userId,
    required String targetRunId,
  }) {
    return mounted &&
        generation == _loadGeneration &&
        _effectiveBusinessId == bizId &&
        _effectiveUserId == userId &&
        _effectiveRunId == targetRunId;
  }

  Future<void> _loadRunDetails() async {
    final generation = ++_loadGeneration;
    final bizId = _effectiveBusinessId;
    final userId = _effectiveUserId;
    final targetRunId = _effectiveRunId;

    if (bizId == null ||
        !CurrentBusinessService.isValidUuid(bizId) ||
        userId == null ||
        !CurrentBusinessService.isValidUuid(userId)) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _run = null;
        _steps = const [];
        _relatedRuns = const [];
        _notFound = false;
        _tenantMismatch = false;
        _loadError = const AutomationRepositoryException(
          kind: AutomationErrorKind.authentication,
          code: 'MISSING_AUTH_OR_BUSINESS_CONTEXT',
          message:
              'Sign in with a valid account and select an active business to inspect automation run details.',
        );
      });
      return;
    }

    if (widget.selectedRun != null && widget.selectedRun!.businessId != bizId) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _run = null;
        _steps = const [];
        _relatedRuns = const [];
        _notFound = false;
        _tenantMismatch = true;
        _loadError = null;
      });
      return;
    }

    if (targetRunId == null ||
        !CurrentBusinessService.isValidUuid(targetRunId)) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _run = null;
        _steps = const [];
        _relatedRuns = const [];
        _notFound = false;
        _tenantMismatch = false;
        _loadError = null;
      });
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
        _notFound = false;
        _tenantMismatch = false;
      });
    }

    try {
      AutomationRun? resolvedRun;

      if (widget.selectedRun != null &&
          widget.selectedRun!.id == targetRunId &&
          widget.selectedRun!.businessId == bizId) {
        resolvedRun = widget.selectedRun;
      } else {
        resolvedRun = await _repo.getRun(bizId, targetRunId);
        if (!mounted ||
            generation != _loadGeneration ||
            _effectiveBusinessId != bizId ||
            _effectiveUserId != userId ||
            _effectiveRunId != targetRunId) {
          return;
        }
      }

      if (resolvedRun == null) {
        setState(() {
          _run = null;
          _steps = const [];
          _relatedRuns = const [];
          _isLoading = false;
          _notFound = true;
          _loadError = null;
        });
        return;
      }

      final fetchedSteps = await _repo.listRunSteps(bizId, targetRunId);
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId ||
          _effectiveRunId != targetRunId) {
        return;
      }

      List<AutomationRun> related = const [];
      String? relatedError;
      try {
        final businessRuns = await _repo.listRunsForBusiness(bizId, limit: 100);
        if (!_isCurrentLoad(
          generation: generation,
          bizId: bizId,
          userId: userId,
          targetRunId: targetRunId,
        )) {
          return;
        }
        related = businessRuns
            .where(
              (r) =>
                  r.businessId == bizId &&
                  r.automationRuleId == resolvedRun!.automationRuleId &&
                  r.id != resolvedRun.id,
            )
            .take(5)
            .toList(growable: false);
      } on AutomationRepositoryException catch (e) {
        if (!_isCurrentLoad(
          generation: generation,
          bizId: bizId,
          userId: userId,
          targetRunId: targetRunId,
        )) {
          return;
        }
        if (e.isAuthenticationError || e.isAuthorizationError) {
          rethrow;
        }
        relatedError = 'Related runs unavailable';
      } catch (_) {
        if (!_isCurrentLoad(
          generation: generation,
          bizId: bizId,
          userId: userId,
          targetRunId: targetRunId,
        )) {
          return;
        }
        relatedError = 'Related runs unavailable';
      }

      if (!_isCurrentLoad(
        generation: generation,
        bizId: bizId,
        userId: userId,
        targetRunId: targetRunId,
      )) {
        return;
      }

      final sortedSteps = List<AutomationRunStep>.from(fetchedSteps)
        ..sort((a, b) => a.stepIndex.compareTo(b.stepIndex));

      setState(() {
        _run = resolvedRun;
        _steps = List<AutomationRunStep>.unmodifiable(sortedSteps);
        _relatedRuns = List<AutomationRun>.unmodifiable(related);
        _relatedRunsError = relatedError;
        _isLoading = false;
        _notFound = false;
        _loadError = null;
      });
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId ||
          _effectiveRunId != targetRunId) {
        return;
      }
      setState(() {
        _run = null;
        _steps = const [];
        _relatedRuns = const [];
        _isLoading = false;
        _notFound = false;
        _loadError = e;
      });
    } catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId ||
          _effectiveRunId != targetRunId) {
        return;
      }
      setState(() {
        _run = null;
        _steps = const [];
        _relatedRuns = const [];
        _isLoading = false;
        _notFound = false;
        _loadError = AutomationRepositoryException(
          kind: AutomationErrorKind.unknown,
          message: 'Unable to load automation run details: $e',
        );
      });
    }
  }

  void _showToast(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: GoogleFonts.inter(fontSize: 13, color: Colors.white),
          ),
          backgroundColor: const Color(0xFF1E1C1A),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  String _formatTimestamp(DateTime dt) =>
      DateFormat('MMM d, yyyy, hh:mm:ss a').format(dt.toLocal());

  String _formatDuration(Duration? duration) {
    if (duration == null) return '—';
    final ms = duration.inMilliseconds;
    if (ms < 100) return '< 0.1s';
    return '${(ms / 1000).toStringAsFixed(1)}s';
  }

  String _shortId(String id) =>
      id.length > 8 ? 'RUN-${id.substring(0, 8).toUpperCase()}' : 'RUN-$id';

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return _buildStateCard(
        key: const Key('run_detail_loading_state'),
        icon: Icons.hourglass_top_rounded,
        iconColor: const Color(0xFF9E6516),
        title: 'Loading run details...',
        subtitle: 'Fetching tenant-scoped automation run and execution steps.',
        trailing: const SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }

    if (_tenantMismatch) {
      return _buildStateCard(
        key: const Key('run_detail_tenant_mismatch_state'),
        icon: Icons.block_rounded,
        iconColor: const Color(0xFFDC2626),
        title: 'Tenant Mismatch',
        subtitle:
            'The selected automation run belongs to another business and cannot be displayed here.',
        actionLabel: widget.onSkipAndContinue != null
            ? 'Back to Run History'
            : null,
        onAction: widget.onSkipAndContinue,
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
          : 'Unable to Load Run Details';
      return _buildStateCard(
        key: const Key('run_detail_error_state'),
        icon: err.isAuthorizationError || err.isAuthenticationError
            ? Icons.lock_outline_rounded
            : Icons.error_outline_rounded,
        iconColor: err.isAuthenticationError
            ? const Color(0xFFD97706)
            : const Color(0xFFDC2626),
        title: title,
        subtitle: err.message,
        actionLabel: err.isAuthenticationError ? null : 'Retry Load',
        onAction: err.isAuthenticationError ? null : _loadRunDetails,
      );
    }

    if (_effectiveRunId == null ||
        !CurrentBusinessService.isValidUuid(_effectiveRunId!)) {
      return _buildStateCard(
        key: const Key('run_detail_missing_selection_state'),
        icon: Icons.history_toggle_off_rounded,
        iconColor: const Color(0xFF8A8275),
        title: 'No Automation Run Selected',
        subtitle:
            'Select a persisted run from Run History to inspect its execution timeline, step outcomes, and error metadata.',
        actionLabel: widget.onSkipAndContinue != null
            ? 'Open Run History'
            : null,
        onAction: widget.onSkipAndContinue,
      );
    }

    if (_notFound || _run == null) {
      return _buildStateCard(
        key: const Key('run_detail_not_found_state'),
        icon: Icons.search_off_rounded,
        iconColor: const Color(0xFF8A8275),
        title: 'Automation Run Not Found',
        subtitle:
            'No persisted run matching this ID was found for the active business.',
        actionLabel: widget.onSkipAndContinue != null
            ? 'Back to Run History'
            : 'Refresh',
        onAction: widget.onSkipAndContinue ?? _loadRunDetails,
      );
    }

    final run = _run!;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 960;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _buildStatusBanner(run),
            const SizedBox(height: ThreadStockLayout.sectionGap),
            if (isWide)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 72,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildTimelineCard(run),
                        const SizedBox(height: ThreadStockLayout.sectionGap),
                        _buildTriggerContextCard(run),
                        const SizedBox(height: ThreadStockLayout.sectionGap),
                        _buildActionButtonsRow(),
                      ],
                    ),
                  ),
                  const SizedBox(width: ThreadStockLayout.sectionGap),
                  SizedBox(width: 300, child: _buildRunMetadataCard(run)),
                ],
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildTimelineCard(run),
                  const SizedBox(height: ThreadStockLayout.sectionGap),
                  _buildTriggerContextCard(run),
                  const SizedBox(height: ThreadStockLayout.sectionGap),
                  _buildRunMetadataCard(run),
                  const SizedBox(height: ThreadStockLayout.sectionGap),
                  _buildActionButtonsRow(),
                ],
              ),
            const SizedBox(height: ThreadStockLayout.sectionGap),
            _buildDiagnosticsUnavailableBanner(),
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
        borderRadius: BorderRadius.circular(ThreadStockLayout.cardRadius),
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

  Widget _buildStatusBanner(AutomationRun run) {
    final bool isFailed = run.status == AutomationRunStatus.failed;
    final bool isSucceeded = run.status == AutomationRunStatus.succeeded;

    final Color bg = isFailed
        ? const Color(0xFFFFF5F5)
        : isSucceeded
        ? const Color(0xFFF0FDF4)
        : const Color(0xFFFFFBEB);
    final Color border = isFailed
        ? const Color(0xFFFECACA)
        : isSucceeded
        ? const Color(0xFFBBF7D0)
        : const Color(0xFFFDE68A);
    final Color fg = isFailed
        ? const Color(0xFFDC2626)
        : isSucceeded
        ? const Color(0xFF15803D)
        : const Color(0xFFB45309);
    final IconData icon = isFailed
        ? Icons.error_outline_rounded
        : isSucceeded
        ? Icons.check_circle_outline_rounded
        : Icons.info_outline_rounded;

    final String message = isFailed
        ? (run.errorMessage != null && run.errorMessage!.trim().isNotEmpty
              ? 'Run failed: ${run.errorMessage}'
              : 'This automation run failed during execution.')
        : isSucceeded
        ? 'Automation run completed (${_shortId(run.id)}).'
        : 'Automation run status: ${run.status.toDisplayName()} (${_shortId(run.id)}).';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: fg),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            _formatTimestamp(run.completedAt ?? run.startedAt),
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF6E675F),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTimelineCard(AutomationRun run) {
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
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Automation Timeline & Execution Steps',
                style: GoogleFonts.inter(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
              Text(
                '${_steps.length} step${_steps.length == 1 ? '' : 's'}',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF6E675F),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_steps.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: const Color(0xFFFBF9F6),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'No execution step records were persisted for this run.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF6E675F),
                ),
              ),
            )
          else
            for (var i = 0; i < _steps.length; i++)
              _buildTimelineStep(
                step: _steps[i],
                hasNext: i < _steps.length - 1,
                isNextSuccess:
                    i + 1 < _steps.length &&
                    _steps[i + 1].status == AutomationStepStatus.succeeded,
              ),
        ],
      ),
    );
  }

  Widget _buildTimelineStep({
    required AutomationRunStep step,
    required bool hasNext,
    required bool isNextSuccess,
  }) {
    final isSuccess = step.status == AutomationStepStatus.succeeded;
    final isFailed = step.status == AutomationStepStatus.failed;
    final iconBg = isSuccess
        ? const Color(0xFFEAF7EE)
        : isFailed
        ? const Color(0xFFFDE8E8)
        : const Color(0xFFF1F5F9);
    final iconColor = isSuccess
        ? const Color(0xFF10B981)
        : isFailed
        ? const Color(0xFFDC2626)
        : const Color(0xFF64748B);
    final iconData = isSuccess
        ? Icons.check_circle_rounded
        : isFailed
        ? Icons.cancel_rounded
        : Icons.remove_circle_outline_rounded;

    final duration = step.completedAt?.difference(step.startedAt);
    final subtitle =
        'Type: ${step.stepType.name} • Status: ${step.status.name}';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: iconBg,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Icon(iconData, size: 19, color: iconColor),
                ),
              ),
              if (hasNext)
                Expanded(
                  child: Container(
                    width: 2,
                    color: isNextSuccess
                        ? const Color(0xFF10B981)
                        : const Color(0xFFCBD5E1),
                  ),
                ),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: hasNext ? 20 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          'Step ${step.stepIndex}: ${step.stepName}',
                          style: GoogleFonts.inter(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF181513),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _formatTimestamp(step.startedAt),
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: const Color(0xFF6E675F),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          _formatDuration(duration),
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF64748B),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      color: const Color(0xFF6E675F),
                    ),
                  ),
                  if (step.errorMessage != null &&
                      step.errorMessage!.trim().isNotEmpty)
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(top: 8),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF5F5),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFFECACA)),
                      ),
                      child: Text(
                        step.errorMessage!,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFDC2626),
                        ),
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

  Widget _buildTriggerContextCard(AutomationRun run) {
    final entries = run.triggerContext.entries.toList(growable: false);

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
          Text(
            'Recorded Trigger Inputs',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 12),
          if (entries.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
              decoration: BoxDecoration(
                color: const Color(0xFFFBF9F6),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                'No trigger inputs were recorded for this run.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF6E675F),
                ),
              ),
            )
          else
            Column(
              children: entries
                  .map(
                    (e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 160,
                            child: Text(
                              e.key,
                              style: GoogleFonts.inter(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFF6E675F),
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              '${e.value}',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(growable: false),
            ),
        ],
      ),
    );
  }

  Widget _buildActionButtonsRow() {
    final run = _run;
    final blockedReason = run != null ? _retryUnavailabilityReason(run) : null;
    final canRetry = run != null && blockedReason == null && !_isRetrying;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 10,
          children: [
            ElevatedButton.icon(
              key: const Key('run_detail_retry_button'),
              onPressed: canRetry ? () => _handleRetryRun(run) : null,
              icon: _isRetrying
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh_rounded, size: 16),
              label: Text(_isRetrying ? 'Retrying...' : 'Retry Run'),
            ),
            if (widget.onSkipAndContinue != null)
              OutlinedButton.icon(
                onPressed: widget.onSkipAndContinue,
                icon: const Icon(Icons.history_rounded, size: 16),
                label: const Text('Back to Run History'),
              ),
            if (widget.onEditAutomationRule != null)
              OutlinedButton.icon(
                onPressed: widget.onEditAutomationRule,
                icon: const Icon(Icons.rule_folder_outlined, size: 16),
                label: const Text('Open Rules Workspace'),
              ),
          ],
        ),
        if (run != null &&
            run.status == AutomationRunStatus.failed &&
            blockedReason != null) ...[
          const SizedBox(height: 8),
          Text(
            blockedReason,
            key: const Key('run_detail_retry_provenance_notice'),
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF92400E),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRunMetadataCard(AutomationRun run) {
    final hasErrorCode =
        run.errorCode != null && run.errorCode!.trim().isNotEmpty;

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
          Text(
            'Run & Error Metadata',
            style: GoogleFonts.inter(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 14),
          if (hasErrorCode) ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF5F5),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.code_rounded,
                    size: 18,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'ERROR CODE',
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF991B1B),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          run.errorCode!,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFFDC2626),
                          ),
                        ),
                      ],
                    ),
                  ),
                  InkWell(
                    onTap: () async {
                      try {
                        await Clipboard.setData(
                          ClipboardData(text: run.errorCode!),
                        );
                        if (mounted) {
                          _showToast('Copied ${run.errorCode!} to clipboard');
                        }
                      } catch (_) {
                        if (mounted)
                          _showToast('Couldn’t copy the error code.');
                      }
                    },
                    borderRadius: BorderRadius.circular(4),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(
                        Icons.content_copy_outlined,
                        size: 16,
                        color: Color(0xFF6E675F),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
          ],
          _buildMetaSection('RUN ID', _shortId(run.id)),
          const SizedBox(height: 12),
          _buildMetaSection(
            'RULE',
            (run.ruleName != null && run.ruleName!.trim().isNotEmpty)
                ? run.ruleName!
                : run.automationRuleId,
          ),
          const SizedBox(height: 12),
          _buildMetaSection('TRIGGER', run.triggerType),
          const SizedBox(height: 12),
          _buildMetaSection('STARTED', _formatTimestamp(run.startedAt)),
          const SizedBox(height: 12),
          _buildMetaSection('DURATION', _formatDuration(run.duration)),
          const SizedBox(height: ThreadStockLayout.sectionGap),
          Text(
            'RELATED RUNS',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF6E675F),
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          if (_relatedRunsError != null)
            Text(
              _relatedRunsError!,
              key: const Key('run_detail_related_runs_unavailable'),
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFFB45309),
              ),
            )
          else if (_relatedRuns.isEmpty)
            Text(
              'No related runs recorded for this rule.',
              style: GoogleFonts.inter(
                fontSize: 12,
                color: const Color(0xFF6E675F),
              ),
            )
          else
            for (final rel in _relatedRuns)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: InkWell(
                  onTap: widget.onSelectRelatedRun != null
                      ? () => widget.onSelectRelatedRun!(rel.id)
                      : null,
                  borderRadius: BorderRadius.circular(4),
                  child: Row(
                    children: [
                      const Text(
                        '• ',
                        style: TextStyle(
                          color: Color(0xFF2563EB),
                          fontSize: 13,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          '${_shortId(rel.id)} (${rel.status.toDisplayName()})',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: widget.onSelectRelatedRun != null
                                ? const Color(0xFF2563EB)
                                : const Color(0xFF181513),
                          ),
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

  Widget _buildMetaSection(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF6E675F),
            letterSpacing: 0.4,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF181513),
          ),
        ),
      ],
    );
  }

  Widget _buildDiagnosticsUnavailableBanner() {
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
                  'AI Run Diagnostics Unavailable',
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Automated diagnostics are unavailable. Review the recorded steps and error details above.',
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
            child: Text('Diagnostics Unavailable'),
          ),
        ],
      ),
    );
  }
}
