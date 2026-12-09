// ignore_for_file: deprecated_member_use
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../../../core/responsive/desktop_layout.dart';
import '../../../../core/responsive/responsive_values.dart';
import '../../../../core/widgets/threadstock_page_header.dart';
import '../../../inventory/data/inventory_repository.dart';
import '../../data/automation_context_loader.dart';
import '../../data/automation_repository.dart';
import '../../domain/models/automation_rule.dart';
import '../widgets/create_automation_view.dart';
import '../widgets/low_stock_auto_reorder_view.dart';
import '../widgets/run_automation_dialog.dart';
import '../widgets/run_detail_view.dart';
import '../widgets/run_history_view.dart';

enum AutomationsViewMode {
  runDetail,
  runHistory,
  lowStockAutoReorder,
  rulesWorkspace,
  createAutomation,
}

class AutomationsPage extends StatefulWidget {
  const AutomationsPage({
    super.key,
    this.initialMode = AutomationsViewMode.runDetail,
    this.onTitleChanged,
    this.repository,
    this.businessIdOverride,
    this.userIdOverride,
    this.userPermissionsOverride,
    this.isOwnerOverride,
    this.parserContextLoader,
    this.availableQuantityLoader,
  });

  final AutomationsViewMode initialMode;
  final ValueChanged<String>? onTitleChanged;

  /// Optional injected repository for offline/unit tests. Defaults to
  /// [AutomationRepository.instance].
  final AutomationRepository? repository;

  /// Optional explicit context overrides for offline/unit tests. When null,
  /// values are read live from [CurrentBusinessService], [AuthService], and
  /// [AuthorizationService].
  final String? businessIdOverride;
  final String? userIdOverride;
  final Set<String>? userPermissionsOverride;
  final bool? isOwnerOverride;
  final AutomationParserContextLoader? parserContextLoader;
  final AutomationQuantityLoader? availableQuantityLoader;

  @override
  State<AutomationsPage> createState() => _AutomationsPageState();
}

class _AutomationsPageState extends State<AutomationsPage> {
  late AutomationsViewMode _mode;
  int _selectedTab = 0; // 0: All, 1: Active, 2: Draft, 3: Paused, 4: Archived
  String? _selectedRuleId;
  String? _selectedRunId;
  AutomationRule? _editingRule;
  final _searchController = TextEditingController();

  List<AutomationRule> _rules = const [];
  bool _isLoading = false;
  bool _isMutatingRuleStatus = false;
  bool _isExecutingRule = false;
  DialogRoute<Map<String, dynamic>>? _runDialog;
  AutomationRepositoryException? _loadError;
  int _loadGeneration = 0;
  int _tenantSessionGeneration = 0;
  int _statusMutationGeneration = 0;
  int _executionGeneration = 0;
  final _unconfirmedRuns =
      <String, ({String key, Map<String, dynamic> context})>{};

  String? _lastObservedBusinessId;
  String? _lastObservedUserId;

  AutomationRepository get _repo =>
      widget.repository ?? AutomationRepository.instance;

  String? get _effectiveBusinessId =>
      widget.businessIdOverride ??
      CurrentBusinessService.instance.currentBusinessId;

  String? get _effectiveUserId =>
      widget.userIdOverride ?? AuthService.instance.currentUser?.id;

  bool get _hasValidBusinessContext =>
      _effectiveBusinessId != null &&
      CurrentBusinessService.isValidUuid(_effectiveBusinessId!);

  bool get _hasValidAuthenticatedUser =>
      _effectiveUserId != null &&
      CurrentBusinessService.isValidUuid(_effectiveUserId!);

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

  Set<String> get _effectivePermissions {
    if (_usesExplicitAuthOverride) {
      return widget.userPermissionsOverride ?? const <String>{};
    }
    return _isAuthorizationResolved
        ? AuthorizationService.instance.permissions
        : const <String>{};
  }

  bool get _effectiveIsOwner {
    if (_usesExplicitAuthOverride) {
      return widget.isOwnerOverride ?? false;
    }
    return _isAuthorizationResolved && AuthorizationService.instance.isOwner;
  }

  /// Approved management permission/owner policy for Module 10 Automations
  /// (`settings.manage` or verified owner, matching AppRouter).
  /// Client-side UX gate only — does not replace server-side RLS.
  bool get _canManageAutomations {
    if (!_hasValidBusinessContext || !_hasValidAuthenticatedUser) {
      return false;
    }
    if (_usesExplicitAuthOverride) {
      return _effectiveIsOwner ||
          _effectivePermissions.contains('settings.manage');
    }
    return _isAuthorizationResolved &&
        AuthorizationService.instance.can('settings.manage');
  }

  @override
  void initState() {
    super.initState();
    _mode = widget.initialMode;
    _lastObservedBusinessId = _effectiveBusinessId;
    _lastObservedUserId = _effectiveUserId;

    _searchController.addListener(_onSearchChanged);
    CurrentBusinessService.instance.addListener(_handleTenantOrAuthChanged);
    AuthService.instance.addListener(_handleTenantOrAuthChanged);
    AuthorizationService.instance.addListener(_handleAuthorizationChanged);

    if (widget.onTitleChanged != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _notifyTitleChanged();
      });
    }
    _loadRules();
  }

  @override
  void didUpdateWidget(covariant AutomationsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tenantOrAuthChanged =
        oldWidget.businessIdOverride != widget.businessIdOverride ||
        oldWidget.userIdOverride != widget.userIdOverride;
    final repoChanged = oldWidget.repository != widget.repository;

    if (tenantOrAuthChanged) {
      _handleTenantOrAuthChanged();
    } else if (repoChanged) {
      _reloadForDependencyChange();
    }
  }

  void _reloadForDependencyChange() {
    _dismissRunDialog();
    _loadGeneration++;
    _tenantSessionGeneration++;
    _statusMutationGeneration++;
    _executionGeneration++;
    _unconfirmedRuns.clear();
    if (!mounted) return;
    setState(() {
      _rules = const [];
      _selectedRuleId = null;
      _selectedRunId = null;
      _editingRule = null;
      _loadError = null;
      _isLoading = false;
      _isMutatingRuleStatus = false;
      _isExecutingRule = false;
    });
    _loadRules();
  }

  @override
  void dispose() {
    _dismissRunDialog();
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    CurrentBusinessService.instance.removeListener(_handleTenantOrAuthChanged);
    AuthService.instance.removeListener(_handleTenantOrAuthChanged);
    AuthorizationService.instance.removeListener(_handleAuthorizationChanged);
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  void _handleAuthorizationChanged() {
    _dismissRunDialog();
    if (mounted) setState(() {});
  }

  void _handleTenantOrAuthChanged() {
    final nextBiz = _effectiveBusinessId;
    final nextUser = _effectiveUserId;
    if (nextBiz == _lastObservedBusinessId && nextUser == _lastObservedUserId) {
      return;
    }

    _lastObservedBusinessId = nextBiz;
    _lastObservedUserId = nextUser;
    _dismissRunDialog();
    _loadGeneration++;
    _tenantSessionGeneration++;
    _statusMutationGeneration++;
    _executionGeneration++;
    _unconfirmedRuns.clear();

    if (!mounted) return;
    setState(() {
      _rules = const [];
      _selectedRuleId = null;
      _selectedRunId = null;
      _editingRule = null;
      _loadError = null;
      _isLoading = false;
      _isMutatingRuleStatus = false;
      _isExecutingRule = false;
    });
    _loadRules();
  }

  Future<void> _loadRules() async {
    final generation = ++_loadGeneration;
    final bizId = _effectiveBusinessId;

    if (bizId == null || !CurrentBusinessService.isValidUuid(bizId)) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _isLoading = false;
        _rules = const [];
        _selectedRuleId = null;
        _loadError = const AutomationRepositoryException(
          kind: AutomationErrorKind.configuration,
          code: 'MISSING_BUSINESS_CONTEXT',
          message:
              'Select an active business and sign in to view automation rules.',
        );
      });
      return;
    }

    if (mounted) {
      setState(() {
        _isLoading = true;
        _loadError = null;
      });
    }

    try {
      final fetched = await _repo.listRules(bizId);
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId) {
        return;
      }

      setState(() {
        _rules = List<AutomationRule>.unmodifiable(fetched);
        _isLoading = false;
        _loadError = null;
        if (_selectedRuleId == null ||
            !_rules.any((r) => r.id == _selectedRuleId)) {
          _selectedRuleId = _rules.isNotEmpty ? _rules.first.id : null;
        }
      });
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId) {
        return;
      }
      setState(() {
        _rules = const [];
        _selectedRuleId = null;
        _isLoading = false;
        _loadError = e;
      });
    } catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          _effectiveBusinessId != bizId) {
        return;
      }
      setState(() {
        _rules = const [];
        _selectedRuleId = null;
        _isLoading = false;
        _loadError = AutomationRepositoryException(
          kind: AutomationErrorKind.unknown,
          message: 'Unable to load automation rules: $e',
        );
      });
    }
  }

  AutomationRule? get _selectedRule {
    final id = _selectedRuleId;
    if (id == null) return null;
    for (final r in _rules) {
      if (r.id == id) return r;
    }
    return null;
  }

  List<AutomationRule> get _filteredRules {
    final query = _searchController.text.trim().toLowerCase();

    return _rules.where((rule) {
      if (_selectedTab == 1 && rule.status != AutomationRuleStatus.active) {
        return false;
      }
      if (_selectedTab == 2 && rule.status != AutomationRuleStatus.draft) {
        return false;
      }
      if (_selectedTab == 3 && rule.status != AutomationRuleStatus.paused) {
        return false;
      }
      if (_selectedTab == 4 && rule.status != AutomationRuleStatus.archived) {
        return false;
      }

      if (query.isNotEmpty) {
        final matches =
            rule.name.toLowerCase().contains(query) ||
            (rule.description ?? '').toLowerCase().contains(query) ||
            rule.triggerType.toDisplayName().toLowerCase().contains(query);
        if (!matches) return false;
      }
      return true;
    }).toList();
  }

  int _countByStatus(AutomationRuleStatus status) =>
      _rules.where((r) => r.status == status).length;

  void _showFeedback(String message, {bool isWarning = false}) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(
              isWarning
                  ? Icons.info_outline_rounded
                  : Icons.check_circle_rounded,
              color: isWarning
                  ? const Color(0xFFD97706)
                  : const Color(0xFFBA8A55),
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

  void _notifyTitleChanged() {
    widget.onTitleChanged?.call(switch (_mode) {
      AutomationsViewMode.runDetail => 'Run Details',
      AutomationsViewMode.runHistory => 'Run History',
      AutomationsViewMode.lowStockAutoReorder => 'Low-Stock Automation',
      AutomationsViewMode.rulesWorkspace => 'Rules Workspace',
      AutomationsViewMode.createAutomation =>
        _editingRule == null ? 'Create Automation' : 'Edit Automation Draft',
    });
  }

  void _openRunHistory() {
    setState(() {
      _mode = AutomationsViewMode.runHistory;
      _notifyTitleChanged();
    });
  }

  void _openCreateAutomation() {
    if (!_canManageAutomations) {
      _showFeedback(
        'Cannot create automation: requires settings.manage permission or verified owner access.',
        isWarning: true,
      );
      return;
    }
    setState(() {
      _editingRule = null;
      _mode = AutomationsViewMode.createAutomation;
      _notifyTitleChanged();
    });
  }

  void _openEditAutomation(AutomationRule rule) {
    if (!_canManageAutomations) {
      _showFeedback(
        'Cannot edit automation: requires settings.manage permission or verified owner access.',
        isWarning: true,
      );
      return;
    }
    if (rule.businessId != _effectiveBusinessId) {
      _showFeedback(
        'Cannot edit automation: rule does not belong to the active business.',
        isWarning: true,
      );
      return;
    }
    setState(() {
      _editingRule = rule;
      _mode = AutomationsViewMode.createAutomation;
      _notifyTitleChanged();
    });
  }

  dynamic _canonicalizeJsonValue(dynamic value) {
    if (value is Map) {
      final sortedKeys = value.keys.map((k) => k.toString()).toList()..sort();
      final out = <String, dynamic>{};
      for (final key in sortedKeys) {
        out[key] = _canonicalizeJsonValue(value[key]);
      }
      return out;
    }
    if (value is List) {
      return value.map(_canonicalizeJsonValue).toList(growable: false);
    }
    return value;
  }

  String _generateManualIdempotencyKey(String ruleId) {
    final rng = Random.secure();
    final hex = List<String>.generate(
      16,
      (_) => rng.nextInt(16).toRadixString(16),
    ).join();
    return 'manual_${ruleId}_${DateTime.now().toUtc().millisecondsSinceEpoch}_$hex';
  }

  Future<void> _handleToggleRuleStatus(AutomationRule rule) async {
    if (_isMutatingRuleStatus || _isExecutingRule || !_canManageAutomations) {
      return;
    }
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
        _showFeedback(
          'Cannot activate rule: ${errors.join(' ')}',
          isWarning: true,
        );
        return;
      }
    }

    final sessionGen = _tenantSessionGeneration;
    final mutGen = ++_statusMutationGeneration;
    setState(() => _isMutatingRuleStatus = true);
    try {
      final updated = await _repo.updateStatus(bizId, rule.id, targetStatus);
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          mutGen != _statusMutationGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() {
        _rules = List<AutomationRule>.unmodifiable(
          _rules.map((r) => r.id == updated.id ? updated : r),
        );
        _isMutatingRuleStatus = false;
      });
      _showFeedback(
        updated.isActive
            ? 'Automation activated (${updated.name}).'
            : 'Automation paused (${updated.name}).',
      );
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          mutGen != _statusMutationGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() => _isMutatingRuleStatus = false);
      _showFeedback(
        'Failed to update rule status: ${e.message}',
        isWarning: true,
      );
    } catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          mutGen != _statusMutationGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() => _isMutatingRuleStatus = false);
      _showFeedback('Failed to update rule status: $e', isWarning: true);
    }
  }

  Future<void> _showRunNowDialog(AutomationRule rule) async {
    if (_runDialog != null || _isExecutingRule || _isMutatingRuleStatus) return;
    final businessId = _effectiveBusinessId;
    final userId = _effectiveUserId;
    if (businessId == null ||
        rule.businessId != businessId ||
        userId == null ||
        !_canManageAutomations ||
        !rule.isActive) {
      return;
    }

    final sessionGeneration = _tenantSessionGeneration;
    bool isCurrent() =>
        mounted &&
        sessionGeneration == _tenantSessionGeneration &&
        businessId == _effectiveBusinessId &&
        userId == _effectiveUserId &&
        _canManageAutomations &&
        _rules.any(
          (current) =>
              current.id == rule.id &&
              current.isActive &&
              current.version == rule.version,
        );

    bool hasLocationAccess(String id) =>
        isCurrent() &&
        (widget.isOwnerOverride == true ||
            AuthorizationService.instance.hasLocationAccess(
              id,
              businessId: businessId,
            ));

    final navigator = Navigator.of(context, rootNavigator: true);
    final ruleKey = '$businessId|${rule.id}|';
    final previousContext = _unconfirmedRuns.entries
        .where((entry) => entry.key.startsWith(ruleKey))
        .lastOrNull
        ?.value
        .context;
    final route = DialogRoute<Map<String, dynamic>>(
      context: context,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (_) => RunAutomationDialog(
        rule: rule,
        previousContext: previousContext,
        isCurrent: isCurrent,
        hasLocationAccess: hasLocationAccess,
        loadChoices: () =>
            widget.parserContextLoader?.call(businessId) ??
            loadAutomationParserContext(businessId, forExecution: true),
        loadAvailableQuantity: (variantId, locationId) =>
            widget.availableQuantityLoader?.call(variantId, locationId) ??
            InventoryRepository().getRecordedAvailableQuantity(
              businessId: businessId,
              variantId: variantId,
              locationId: locationId,
            ),
      ),
    );

    _runDialog = route;
    final triggerContext = await navigator.push(route);
    if (identical(_runDialog, route)) _runDialog = null;
    if (triggerContext == null || !isCurrent()) return;
    final locationId = triggerContext['location_id'] as String?;
    if (locationId != null && !hasLocationAccess(locationId)) return;
    if (rule.actions.any(
      (action) =>
          (action.destinationLocationId != null &&
              !hasLocationAccess(action.destinationLocationId!)) ||
          (action.sourceLocationId != null &&
              !hasLocationAccess(action.sourceLocationId!)),
    )) {
      return;
    }
    await _executeRuleNow(rule, triggerContext);
  }

  void _dismissRunDialog() {
    final route = _runDialog;
    if (route == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (route.isActive) route.navigator?.removeRoute(route);
    });
  }

  Future<void> _executeRuleNow(
    AutomationRule rule,
    Map<String, dynamic> triggerContext,
  ) async {
    if (_isExecutingRule) return;
    final bizId = _effectiveBusinessId;
    final userId = _effectiveUserId;
    if (bizId == null ||
        userId == null ||
        !_canManageAutomations ||
        rule.businessId != bizId ||
        !rule.isActive) {
      return;
    }

    final canonicalContext = jsonEncode(_canonicalizeJsonValue(triggerContext));
    final retentionKey = '$bizId|${rule.id}|$canonicalContext';
    final idempotencyKey =
        _unconfirmedRuns.remove(retentionKey)?.key ??
        _generateManualIdempotencyKey(rule.id);
    _unconfirmedRuns[retentionKey] = (
      key: idempotencyKey,
      context: Map<String, dynamic>.unmodifiable(triggerContext),
    );

    final sessionGen = _tenantSessionGeneration;
    final execGen = ++_executionGeneration;
    setState(() => _isExecutingRule = true);

    try {
      final result = await _repo.executeRuleOnServer(
        businessId: bizId,
        ruleId: rule.id,
        context: triggerContext,
        idempotencyKey: idempotencyKey,
        isDryRun: false,
        triggerType: rule.triggerType.toDbString(),
      );

      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          execGen != _executionGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      if (!_canManageAutomations) {
        setState(() => _isExecutingRule = false);
        return;
      }

      final status = result['status'] as String;
      if (status == 'rejected_inactive') {
        _unconfirmedRuns.remove(retentionKey);
        setState(() => _isExecutingRule = false);
        _showFeedback(
          'This automation is inactive. Activate it before running again.',
          isWarning: true,
        );
        return;
      }

      final returnedRunId = result['run_id'] as String;
      final duplicateDelivery = result['duplicate_delivery'] as bool;
      final rolledBack = result['rolled_back'] == true;
      _unconfirmedRuns.remove(retentionKey);

      setState(() {
        _isExecutingRule = false;
        _selectedRunId = returnedRunId;
        _mode = AutomationsViewMode.runDetail;
        _notifyTitleChanged();
      });
      unawaited(_loadRules());

      if (duplicateDelivery) {
        _showFeedback(
          'This run was already recorded. Showing the existing run.',
        );
      } else if (status == 'failed') {
        _showFeedback(
          rolledBack
              ? 'The run failed. Any changes from this run were rolled back.'
              : 'The run failed. See the run details.',
          isWarning: true,
        );
      } else {
        _showFeedback(
          status == 'skipped'
              ? 'The rule didn’t match. No draft documents were created.'
              : 'Automation run completed.',
        );
      }
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          execGen != _executionGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      final isDefinitiveRejection =
          (e.isValidationError && e.code != '23505') ||
          e.isAuthorizationError ||
          e.isAuthenticationError ||
          e.isNotFound;
      if (isDefinitiveRejection) {
        _unconfirmedRuns.remove(retentionKey);
      }
      setState(() => _isExecutingRule = false);
      final message = switch (e.kind) {
        AutomationErrorKind.authentication =>
          'Sign in again before running this automation.',
        AutomationErrorKind.authorization =>
          'You don’t have permission to run this automation.',
        AutomationErrorKind.configuration =>
          'Automation is unavailable. Contact your administrator to check the setup.',
        _ when isDefinitiveRejection =>
          'The run was rejected. Check the rule and your access before trying again.',
        _ =>
          'We couldn’t confirm the run. Try again with the same details to check its outcome.',
      };
      _showFeedback(message, isWarning: true);
    } catch (_) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          execGen != _executionGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      setState(() => _isExecutingRule = false);
      _showFeedback(
        'We couldn’t confirm the run. Try again with the same details to check its outcome.',
        isWarning: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_mode == AutomationsViewMode.createAutomation) {
      return CreateAutomationView(
        businessId: _effectiveBusinessId,
        userId: _effectiveUserId,
        userPermissions: _usesExplicitAuthOverride
            ? _effectivePermissions.toList(growable: false)
            : null,
        isOwner: _usesExplicitAuthOverride ? _effectiveIsOwner : null,
        initialRule: _editingRule,
        repository: _repo,
        parserContextLoader: widget.parserContextLoader,
        onSaveAndActivate: () {
          setState(() {
            _editingRule = null;
            _mode = AutomationsViewMode.rulesWorkspace;
            _notifyTitleChanged();
          });
          _loadRules();
        },
        onSaveDraft: () {
          setState(() {
            _editingRule = null;
            _mode = AutomationsViewMode.rulesWorkspace;
            _notifyTitleChanged();
          });
          _loadRules();
        },
        onBackToAutomations: () {
          setState(() {
            _editingRule = null;
            _mode = AutomationsViewMode.rulesWorkspace;
            _notifyTitleChanged();
          });
        },
      );
    }

    if (_mode == AutomationsViewMode.runDetail) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RunDetailView(
                  runId: _selectedRunId,
                  repository: _repo,
                  businessIdOverride: _effectiveBusinessId,
                  userIdOverride: _effectiveUserId,
                  userPermissionsOverride: _usesExplicitAuthOverride
                      ? _effectivePermissions
                      : null,
                  isOwnerOverride: _usesExplicitAuthOverride
                      ? _effectiveIsOwner
                      : null,
                  onRetryRun: _loadRules,
                  onSkipAndContinue: _openRunHistory,
                  onEditAutomationRule: () {
                    setState(() {
                      _mode = AutomationsViewMode.rulesWorkspace;
                      _notifyTitleChanged();
                    });
                  },
                  onSelectRelatedRun: (runId) {
                    setState(() {
                      _selectedRunId = runId;
                      _mode = AutomationsViewMode.runDetail;
                      _notifyTitleChanged();
                    });
                  },
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      );
    }

    if (_mode == AutomationsViewMode.runHistory) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RunHistoryView(
                  repository: _repo,
                  businessIdOverride: _effectiveBusinessId,
                  userIdOverride: _effectiveUserId,
                  onSelectRun: (runId) {
                    setState(() {
                      _selectedRunId = runId;
                      _mode = AutomationsViewMode.runDetail;
                      _notifyTitleChanged();
                    });
                  },
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      );
    }

    if (_mode == AutomationsViewMode.lowStockAutoReorder) {
      return Scaffold(
        backgroundColor: Colors.transparent,
        body: DesktopContentConstraint(
          verticalPadding: 24,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LowStockAutoReorderView(
                  repository: _repo,
                  businessIdOverride: _effectiveBusinessId,
                  userIdOverride: _effectiveUserId,
                  userPermissionsOverride: _usesExplicitAuthOverride
                      ? _effectivePermissions
                      : null,
                  isOwnerOverride: _usesExplicitAuthOverride
                      ? _effectiveIsOwner
                      : null,
                  onPauseAutomation: _loadRules,
                  onEditConfiguration: () {
                    setState(() {
                      _mode = AutomationsViewMode.rulesWorkspace;
                      _notifyTitleChanged();
                    });
                  },
                  onEditAutomation: () {
                    setState(() {
                      _mode = AutomationsViewMode.rulesWorkspace;
                      _notifyTitleChanged();
                    });
                  },
                  onViewRunLogs: _openRunHistory,
                  onViewAllActivity: _openRunHistory,
                  onSelectRun: (runId) {
                    setState(() {
                      _selectedRunId = runId;
                      _mode = AutomationsViewMode.runDetail;
                      _notifyTitleChanged();
                    });
                  },
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      );
    }

    final selectedRule = _selectedRule;

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: DesktopContentConstraint(
        verticalPadding: 24,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildHeader(),
              const SizedBox(height: ThreadStockLayout.sectionGap),
              LayoutBuilder(
                builder: (context, constraints) {
                  final ruleList = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTabsRow(),
                      const SizedBox(height: ThreadStockLayout.controlGap),
                      _buildFilterToolbar(),
                      const SizedBox(height: ThreadStockLayout.sectionGap),
                      _buildRulesContent(),
                      const SizedBox(height: ThreadStockLayout.sectionGap),
                      _buildFooterSummary(),
                    ],
                  );
                  final inspector = selectedRule == null
                      ? _buildNoSelectionCard()
                      : _buildSelectedRuleInspector(selectedRule);
                  if (constraints.maxWidth >= 980) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: ruleList),
                        const SizedBox(width: ThreadStockLayout.sectionGap),
                        SizedBox(width: 340, child: inspector),
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ruleList,
                      const SizedBox(height: ThreadStockLayout.sectionGap),
                      inspector,
                    ],
                  );
                },
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final activeCount = _countByStatus(AutomationRuleStatus.active);

    return ThreadStockPageHeader(
      title: 'Rules Workspace',
      titleColor: const Color(0xFF181513),
      titleBadge: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFEBF2FA),
          borderRadius: BorderRadius.circular(ThreadStockLayout.controlRadius),
        ),
        child: Text(
          '$activeCount active',
          style: GoogleFonts.inter(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF2B5FA3),
          ),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: _canManageAutomations ? _openRunHistory : null,
          icon: const Icon(Icons.history_rounded, size: 16),
          label: const Text('Run History'),
        ),
        OutlinedButton.icon(
          onPressed: _isLoading ? null : _loadRules,
          icon: const Icon(Icons.refresh_rounded, size: 16),
          label: Text(
            'Refresh',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        OutlinedButton.icon(
          onPressed: () {
            _showFeedback(
              'Export unavailable: CSV export is not configured in this release.',
              isWarning: true,
            );
          },
          icon: const Icon(Icons.download_outlined, size: 16),
          label: Text(
            'Export Unavailable',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        ElevatedButton.icon(
          onPressed: _canManageAutomations ? _openCreateAutomation : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF1E1C1A),
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(8),
            ),
          ),
          icon: const Icon(Icons.add_rounded, size: 17),
          label: Text(
            'Create Automation',
            style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _buildTabsRow() {
    final tabs = [
      {'label': 'All', 'count': '${_rules.length}'},
      {
        'label': 'Active',
        'count': '${_countByStatus(AutomationRuleStatus.active)}',
      },
      {
        'label': 'Draft',
        'count': '${_countByStatus(AutomationRuleStatus.draft)}',
      },
      {
        'label': 'Paused',
        'count': '${_countByStatus(AutomationRuleStatus.paused)}',
      },
      {
        'label': 'Archived',
        'count': '${_countByStatus(AutomationRuleStatus.archived)}',
      },
    ];

    return Container(
      decoration: const BoxDecoration(
        border: Border(
          bottom: BorderSide(color: Color(0xFFE8DFD3), width: 1.0),
        ),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: List.generate(tabs.length, (index) {
            final tab = tabs[index];
            final isSelected = _selectedTab == index;

            return InkWell(
              onTap: () => setState(() => _selectedTab = index),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isSelected
                          ? const Color(0xFFBA8A55)
                          : Colors.transparent,
                      width: 2.0,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tab['label']!,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: isSelected
                            ? const Color(0xFF1E1C1A)
                            : const Color(0xFF7E766B),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: isSelected
                            ? const Color(0xFFFAF3E6)
                            : const Color(0xFFF3ECE1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        tab['count']!,
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: isSelected
                              ? const Color(0xFF9E6516)
                              : const Color(0xFF7E766B),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildFilterToolbar() {
    return Container(
      constraints: const BoxConstraints(
        minHeight: ThreadStockLayout.buttonHeight,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFDFD4C5)),
      ),
      child: Row(
        children: [
          const Icon(Icons.search_rounded, size: 17, color: Color(0xFF8A8275)),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _searchController,
              style: GoogleFonts.inter(fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Search automation rules...',
                hintStyle: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF9E958A),
                ),
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRulesContent() {
    if (_isLoading) {
      return _buildStateCard(
        icon: Icons.hourglass_top_rounded,
        iconColor: const Color(0xFF9E6516),
        title: 'Loading automation rules...',
        subtitle: 'Fetching tenant-scoped rules from backend.',
        trailing: const SizedBox(
          width: 22,
          height: 22,
          child: CircularProgressIndicator(strokeWidth: 2.2),
        ),
      );
    }

    if (_loadError != null) {
      final err = _loadError!;
      if (err.isAuthorizationError) {
        return _buildStateCard(
          icon: Icons.lock_outline_rounded,
          iconColor: const Color(0xFFDC2626),
          title: 'Access Denied',
          subtitle: err.message,
          actionLabel: 'Retry',
          onAction: _loadRules,
        );
      }
      if (err.isAuthenticationError) {
        return _buildStateCard(
          icon: Icons.lock_outline_rounded,
          iconColor: const Color(0xFFD97706),
          title: 'Sign In Again',
          subtitle: 'Sign in again to view automation rules.',
        );
      }
      if (err.isConfigurationError) {
        return _buildStateCard(
          icon: Icons.settings_suggest_outlined,
          iconColor: const Color(0xFFD97706),
          title: 'Automation Backend Not Configured',
          subtitle: err.message,
          actionLabel: 'Retry',
          onAction: _loadRules,
        );
      }
      return _buildStateCard(
        icon: Icons.error_outline_rounded,
        iconColor: const Color(0xFFDC2626),
        title: err.isTransportError
            ? 'Connection Interrupted'
            : 'Unable to Load Automation Rules',
        subtitle: err.isTransportError
            ? 'Check your connection, then refresh the rules.'
            : err.message,
        actionLabel: 'Retry',
        onAction: _loadRules,
      );
    }

    if (_rules.isEmpty) {
      return _buildStateCard(
        icon: Icons.rule_folder_outlined,
        iconColor: const Color(0xFF8A8275),
        title: 'No Automation Rules Yet',
        subtitle: _canManageAutomations
            ? 'No rules are saved for this business. Create a draft rule to configure conditions and actions.'
            : 'No rules are saved for this business. Draft creation requires settings.manage permission or owner access.',
        actionLabel: _canManageAutomations ? 'Create Automation' : null,
        onAction: _canManageAutomations ? _openCreateAutomation : null,
      );
    }

    final filtered = _filteredRules;
    if (filtered.isEmpty) {
      return _buildStateCard(
        icon: Icons.filter_list_off_rounded,
        iconColor: const Color(0xFF8A8275),
        title: 'No Matching Rules',
        subtitle:
            'No automation rules match the active status tab or search query.',
      );
    }

    return Column(
      children: filtered.map((rule) {
        final isSelected = _selectedRuleId == rule.id;
        final statusColors = _statusColors(rule.status);
        final hasUnsupported = rule.actions.any(
          (a) => !a.type.isSupportedInEnvironment,
        );

        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: InkWell(
            onTap: () => setState(() => _selectedRuleId = rule.id),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: isSelected
                    ? const Color(0xFFFDFBF7)
                    : Colors.white.withOpacity(0.95),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: isSelected
                      ? const Color(0xFFBA8A55)
                      : const Color(0xFFE8DFD3),
                  width: isSelected ? 1.3 : 1.0,
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFFFAF4EA),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFEADBCA)),
                    ),
                    child: Icon(
                      _triggerIcon(rule.triggerType),
                      size: 19,
                      color: const Color(0xFF946A36),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                rule.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: const Color(0xFF1E1C1A),
                                ),
                              ),
                            ),
                            if (hasUnsupported) ...[
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF3C7),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                                child: Text(
                                  'Unsupported Channel',
                                  style: GoogleFonts.inter(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFFB45309),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          (rule.description != null &&
                                  rule.description!.trim().isNotEmpty)
                              ? rule.description!
                              : rule.triggerType.toDisplayName(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF6B6358),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColors.$1,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      rule.status.toDisplayName(),
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: statusColors.$2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildStateCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    String? actionLabel,
    VoidCallback? onAction,
    Widget? trailing,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.95),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE8DFD3)),
      ),
      child: Column(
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
              color: const Color(0xFF6B6358),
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

  Widget _buildFooterSummary() {
    final shown = _filteredRules.length;
    final total = _rules.length;
    return Text(
      'Showing $shown of $total rules',
      style: GoogleFonts.inter(fontSize: 12.5, color: const Color(0xFF7E766B)),
    );
  }

  Widget _buildNoSelectionCard() {
    return Container(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(ThreadStockLayout.cardRadius),
        border: Border.all(color: const Color(0xFFE8DFD3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'RULE INSPECTOR',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: const Color(0xFF946A36),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Select a persisted automation rule to inspect its trigger, scope, and actions.',
            style: GoogleFonts.inter(
              fontSize: 12.5,
              color: const Color(0xFF6B6358),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedRuleInspector(AutomationRule rule) {
    final locationLabel = rule.locationScope.isAllLocations
        ? 'All locations'
        : (rule.locationScope.locationNames.isNotEmpty
              ? rule.locationScope.locationNames.join(', ')
              : (rule.locationScope.locationIds.isNotEmpty
                    ? '${rule.locationScope.locationIds.length} location(s)'
                    : 'Not configured'));

    return Container(
      padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.96),
        borderRadius: BorderRadius.circular(ThreadStockLayout.cardRadius),
        border: Border.all(color: const Color(0xFFE8DFD3), width: 1.1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'RULE DETAILS',
            style: GoogleFonts.inter(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
              color: const Color(0xFF946A36),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            rule.name,
            style: GoogleFonts.inter(
              fontSize: 20,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF181513),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Status: ${rule.status.toDisplayName()} • Version ${rule.version}',
            style: GoogleFonts.inter(
              fontSize: 12,
              color: const Color(0xFF6B6358),
            ),
          ),
          const SizedBox(height: 14),
          _buildInspectorField('Trigger', rule.triggerType.toDisplayName()),
          const SizedBox(height: 10),
          _buildInspectorField('Location Scope', locationLabel),
          const SizedBox(height: 10),
          _buildInspectorField(
            'Last Run',
            _isLoading
                ? 'Updating…'
                : rule.lastRunAt?.toIso8601String() ?? 'Never run',
          ),
          const SizedBox(height: 10),
          _buildInspectorField(
            'Actions (${rule.actions.length})',
            rule.actions.isEmpty
                ? 'No actions configured'
                : rule.actions
                      .map((a) => '• ${a.type.toDisplayName()}')
                      .join('\n'),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: const Color(0xFFFFFBEB),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFFDE68A)),
            ),
            child: Text(
              'Draft purchase orders and stock transfers require approval.',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                color: const Color(0xFF92400E),
              ),
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              key: const Key('inspector_run_now_button'),
              onPressed:
                  (_canManageAutomations &&
                      rule.businessId == _effectiveBusinessId &&
                      rule.isActive &&
                      !_isExecutingRule &&
                      !_isMutatingRuleStatus)
                  ? () => _showRunNowDialog(rule)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFBA8A55),
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: _isExecutingRule
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.play_arrow_rounded, size: 17),
              label: Text(_isExecutingRule ? 'Executing...' : 'Run Now'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const Key('inspector_toggle_status_button'),
              onPressed:
                  (_canManageAutomations &&
                      rule.businessId == _effectiveBusinessId &&
                      rule.status != AutomationRuleStatus.archived &&
                      !_isMutatingRuleStatus &&
                      !_isExecutingRule)
                  ? () => _handleToggleRuleStatus(rule)
                  : null,
              icon: _isMutatingRuleStatus
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(
                      rule.isActive
                          ? Icons.pause_circle_outline_rounded
                          : Icons.bolt_rounded,
                      size: 16,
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
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed:
                  (_canManageAutomations &&
                      rule.businessId == _effectiveBusinessId)
                  ? () => _openEditAutomation(rule)
                  : null,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: const Color(0xFF1E1C1A),
                elevation: 0,
                side: const BorderSide(color: Color(0xFFDFD4C5)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              icon: const Icon(Icons.edit_outlined, size: 16),
              label: const Text('Edit Draft'),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () {
                _showFeedback(
                  'Rule deletion is unavailable pending an explicit retention decision.',
                  isWarning: true,
                );
              },
              icon: const Icon(Icons.delete_outline_rounded, size: 16),
              label: const Text('Delete Unavailable'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInspectorField(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: const Color(0xFF7E766B),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF1E1C1A),
            height: 1.4,
          ),
        ),
      ],
    );
  }

  (Color, Color) _statusColors(AutomationRuleStatus status) {
    switch (status) {
      case AutomationRuleStatus.active:
        return (const Color(0xFFE9F6EE), const Color(0xFF1F7A46));
      case AutomationRuleStatus.draft:
        return (const Color(0xFFF0ECE5), const Color(0xFF6B6358));
      case AutomationRuleStatus.paused:
        return (const Color(0xFFFEF3C7), const Color(0xFFB45309));
      case AutomationRuleStatus.disabled:
      case AutomationRuleStatus.archived:
        return (const Color(0xFFF3F4F6), const Color(0xFF4B5563));
    }
  }

  IconData _triggerIcon(AutomationTriggerType type) {
    switch (type) {
      case AutomationTriggerType.scheduled:
        return Icons.schedule_rounded;
      case AutomationTriggerType.inventoryBelowThreshold:
      case AutomationTriggerType.inventoryLowStock:
        return Icons.inventory_2_outlined;
      case AutomationTriggerType.inventoryOutOfStock:
        return Icons.warning_amber_rounded;
      case AutomationTriggerType.poCreated:
      case AutomationTriggerType.poOrdered:
      case AutomationTriggerType.poPartiallyReceived:
      case AutomationTriggerType.poReceived:
        return Icons.receipt_long_outlined;
      case AutomationTriggerType.transferCreated:
      case AutomationTriggerType.transferShipped:
      case AutomationTriggerType.transferReceived:
        return Icons.local_shipping_outlined;
      case AutomationTriggerType.saleCompleted:
      case AutomationTriggerType.returnCompleted:
        return Icons.point_of_sale_rounded;
      case AutomationTriggerType.manualTest:
        return Icons.science_outlined;
    }
  }
}
