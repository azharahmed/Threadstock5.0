// ignore_for_file: deprecated_member_use
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/responsive/responsive_values.dart';
import '../../../../core/widgets/threadstock_page_header.dart';
import '../../../../core/auth/auth_service.dart';
import '../../../../core/auth/authorization_service.dart';
import '../../../../core/business/current_business_service.dart';
import '../../data/automation_context_loader.dart';
import '../../data/automation_repository.dart';
import '../../data/automation_template_registry.dart';
import '../../domain/models/automation_action.dart';
import '../../domain/models/automation_condition.dart';
import '../../domain/models/automation_rule.dart';
import '../../domain/models/rule_draft.dart';
import '../../domain/services/automation_ai_parser.dart';

export '../../data/automation_context_loader.dart'
    show AutomationParserContextLoader;

class CreateAutomationView extends StatefulWidget {
  const CreateAutomationView({
    super.key,
    this.businessId,
    this.userId,
    this.userPermissions,
    this.isOwner,
    this.initialRule,
    this.repository,
    this.parserContextLoader,
    this.onSaveAndActivate,
    this.onSaveDraft,
    this.onTestRun,
    this.onBackToAutomations,
  });

  final String? businessId;
  final String? userId;
  final List<String>? userPermissions;
  final bool? isOwner;
  final AutomationRule? initialRule;
  final AutomationRepository? repository;
  final AutomationParserContextLoader? parserContextLoader;
  final VoidCallback? onSaveAndActivate;
  final VoidCallback? onSaveDraft;
  final VoidCallback? onTestRun;
  final VoidCallback? onBackToAutomations;

  @override
  State<CreateAutomationView> createState() => _CreateAutomationViewState();
}

class _CreateAutomationViewState extends State<CreateAutomationView> {
  final TextEditingController _promptController = TextEditingController();
  final TextEditingController _ruleNameController = TextEditingController();

  late String _stableDraftId;
  late RuleDraft _draft;
  AiParseResult? _lastAiResult;
  AutomationTemplate? _selectedTemplate;
  AutomationParserContext? _parserContext;
  bool _isLoadingContext = false;
  String? _contextError;
  int _contextLoadGeneration = 0;
  int _tenantSessionGeneration = 0;
  int _activeSaveGeneration = 0;
  int _activePreviewGeneration = 0;
  bool _initialRuleTenantMismatch = false;

  bool _isAdvancedOptionsOpen = true;
  bool _isSavingDraft = false;
  bool _isActivating = false;
  bool _isPreviewing = false;

  bool get _isSaving => _isSavingDraft || _isActivating;

  String? _lastObservedBusinessId;
  String? _lastObservedUserId;

  AutomationRepository get _repo =>
      widget.repository ?? AutomationRepository.instance;

  String? get _effectiveBusinessId =>
      widget.businessId ?? CurrentBusinessService.instance.currentBusinessId;

  String? get _effectiveUserId =>
      widget.userId ?? AuthService.instance.currentUser?.id;

  bool get _hasValidBusinessContext =>
      _effectiveBusinessId != null &&
      CurrentBusinessService.isValidUuid(_effectiveBusinessId!);

  bool get _hasAuthenticatedUser =>
      _effectiveUserId != null &&
      CurrentBusinessService.isValidUuid(_effectiveUserId!);

  bool get _hasCompleteCreationContext =>
      _hasValidBusinessContext && _hasAuthenticatedUser;

  bool get _usesExplicitAuthOverride =>
      widget.userPermissions != null || widget.isOwner != null;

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
      return widget.userPermissions?.toSet() ?? const <String>{};
    }
    return _isAuthorizationResolved
        ? AuthorizationService.instance.permissions
        : const <String>{};
  }

  bool get _effectiveIsOwner {
    if (_usesExplicitAuthOverride) {
      return widget.isOwner ?? false;
    }
    return _isAuthorizationResolved && AuthorizationService.instance.isOwner;
  }

  /// Approved management permission/owner policy (`settings.manage` or verified
  /// owner). Client-side UX gate only — does not replace server-side RLS.
  bool get _canManageAutomations {
    if (!_hasCompleteCreationContext) return false;
    if (_usesExplicitAuthOverride) {
      return _effectiveIsOwner ||
          _effectivePermissions.contains('settings.manage');
    }
    return _isAuthorizationResolved &&
        AuthorizationService.instance.can('settings.manage');
  }

  bool get _canSaveDraft =>
      _hasCompleteCreationContext &&
      _canManageAutomations &&
      !_initialRuleTenantMismatch;

  bool get _canRunPreview =>
      _hasCompleteCreationContext && !_initialRuleTenantMismatch;

  @override
  void initState() {
    super.initState();
    _lastObservedBusinessId = _effectiveBusinessId;
    _lastObservedUserId = _effectiveUserId;

    _initDraftFromWidget();
    _ruleNameController.text = _draft.ruleName;
    _ruleNameController.addListener(_onRuleNameChanged);

    CurrentBusinessService.instance.addListener(_handleTenantOrAuthChanged);
    AuthService.instance.addListener(_handleTenantOrAuthChanged);
    AuthorizationService.instance.addListener(_handleAuthorizationChanged);

    _loadParserContext();
  }

  void _initDraftFromWidget() {
    final incoming = widget.initialRule;
    if (incoming != null) {
      if (!_hasValidBusinessContext ||
          incoming.businessId != _effectiveBusinessId) {
        _initialRuleTenantMismatch = true;
        _stableDraftId = AutomationRule.generateRuleId();
        _draft = RuleDraft(
          id: _stableDraftId,
          ruleName: '',
          description: '',
          triggerType: AutomationTriggerType.inventoryBelowThreshold,
        );
      } else {
        _initialRuleTenantMismatch = false;
        _stableDraftId = incoming.id;
        _draft = RuleDraft.fromRule(incoming);
      }
    } else {
      _initialRuleTenantMismatch = false;
      _stableDraftId = AutomationRule.generateRuleId();
      _draft = RuleDraft(
        id: _stableDraftId,
        ruleName: '',
        description: '',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
      );
    }
  }

  @override
  void didUpdateWidget(covariant CreateAutomationView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tenantOrAuthChanged =
        oldWidget.businessId != widget.businessId ||
        oldWidget.userId != widget.userId;
    final loaderChanged =
        oldWidget.parserContextLoader != widget.parserContextLoader;
    final repoChanged = oldWidget.repository != widget.repository;
    final initialRuleChanged =
        oldWidget.initialRule?.id != widget.initialRule?.id ||
        oldWidget.initialRule?.businessId != widget.initialRule?.businessId;

    if (tenantOrAuthChanged) {
      _resetSessionForTenantOrAuthChange(force: true);
      return;
    }

    if (repoChanged) {
      _tenantSessionGeneration++;
      _activeSaveGeneration++;
      _activePreviewGeneration++;
      if (mounted && (_isSaving || _isPreviewing)) {
        setState(() {
          _isSavingDraft = false;
          _isActivating = false;
          _isPreviewing = false;
        });
      }
    }

    if (loaderChanged) {
      _contextLoadGeneration++;
      if (mounted) {
        setState(() {
          _parserContext = null;
          _contextError = null;
          _isLoadingContext = false;
        });
      }
      _loadParserContext();
    }

    if (initialRuleChanged) {
      _tenantSessionGeneration++;
      _activeSaveGeneration++;
      _activePreviewGeneration++;
      setState(() {
        _isSavingDraft = false;
        _isActivating = false;
        _isPreviewing = false;
        _initDraftFromWidget();
        _selectedTemplate = null;
        _lastAiResult = null;
        _ruleNameController.text = _draft.ruleName;
      });
    }
  }

  @override
  void dispose() {
    _ruleNameController.removeListener(_onRuleNameChanged);
    _promptController.dispose();
    _ruleNameController.dispose();
    CurrentBusinessService.instance.removeListener(_handleTenantOrAuthChanged);
    AuthService.instance.removeListener(_handleTenantOrAuthChanged);
    AuthorizationService.instance.removeListener(_handleAuthorizationChanged);
    super.dispose();
  }

  void _onRuleNameChanged() {
    _draft.ruleName = _ruleNameController.text;
  }

  void _handleAuthorizationChanged() {
    if (mounted) setState(() {});
  }

  void _handleTenantOrAuthChanged() {
    _resetSessionForTenantOrAuthChange(force: false);
  }

  void _resetSessionForTenantOrAuthChange({required bool force}) {
    final nextBiz = _effectiveBusinessId;
    final nextUser = _effectiveUserId;
    if (!force &&
        nextBiz == _lastObservedBusinessId &&
        nextUser == _lastObservedUserId) {
      return;
    }

    _lastObservedBusinessId = nextBiz;
    _lastObservedUserId = nextUser;
    _tenantSessionGeneration++;
    _contextLoadGeneration++;
    _activeSaveGeneration++;
    _activePreviewGeneration++;

    if (!mounted) return;
    setState(() {
      _isSavingDraft = false;
      _isActivating = false;
      _isPreviewing = false;
      _parserContext = null;
      _contextError = null;
      _isLoadingContext = false;
      _lastAiResult = null;
      _selectedTemplate = null;
      _promptController.clear();
      _initDraftFromWidget();
      _ruleNameController.text = _draft.ruleName;
    });
    _loadParserContext();
  }

  Future<void> _loadParserContext() async {
    final generation = ++_contextLoadGeneration;
    final bizId = _effectiveBusinessId;

    if (bizId == null || !CurrentBusinessService.isValidUuid(bizId)) {
      if (!mounted || generation != _contextLoadGeneration) return;
      setState(() {
        _parserContext = null;
        _isLoadingContext = false;
        _contextError =
            'Tenant context unavailable: select a valid business to resolve locations, suppliers, and variants.';
      });
      return;
    }

    if (mounted) {
      setState(() {
        _isLoadingContext = true;
        _contextError = null;
      });
    }

    try {
      final loader = widget.parserContextLoader ?? loadAutomationParserContext;
      final loaded = await loader(bizId);
      if (!mounted ||
          generation != _contextLoadGeneration ||
          _effectiveBusinessId != bizId) {
        return;
      }
      if (!loaded.hasValidBusinessId || loaded.businessId != bizId) {
        setState(() {
          _parserContext = null;
          _isLoadingContext = false;
          _contextError =
              'Rejected parser context: loaded tenant does not match active business.';
        });
        return;
      }
      setState(() {
        _parserContext = loaded;
        _isLoadingContext = false;
        _contextError = null;
      });
    } catch (e) {
      if (!mounted ||
          generation != _contextLoadGeneration ||
          _effectiveBusinessId != bizId) {
        return;
      }
      setState(() {
        _parserContext = null;
        _isLoadingContext = false;
        _contextError =
            'Unable to load tenant catalog context for AI parsing: $e';
      });
    }
  }

  void _showNotification(String message, {bool isSuccess = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Row(
            children: [
              Icon(
                isSuccess
                    ? Icons.check_circle_outline_rounded
                    : Icons.info_outline_rounded,
                color: isSuccess
                    ? const Color(0xFF16A34A)
                    : const Color(0xFFD97706),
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
          backgroundColor: const Color(0xFF181513),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  // ===========================================================================
  // AI PARSER INVOCATION & CLARIFICATION
  // ===========================================================================
  void _runAiAssist() {
    final input = _promptController.text.trim();
    if (input.isEmpty) {
      _showNotification(
        'Please enter an automation instruction before tapping AI Assist.',
        isSuccess: false,
      );
      return;
    }

    final result = AutomationAiParser.instance.parse(
      input,
      context: _parserContext,
    );
    setState(() {
      _lastAiResult = result;
      _selectedTemplate = null;
      if (result.ruleDraft != null) {
        _draft = result.ruleDraft!.copy()..id = _stableDraftId;
        _ruleNameController.text = _draft.ruleName;
      }
    });

    if (result.status == AiParseStatus.ready) {
      _showNotification(
        'Parsed into draft workflow (save as draft; activation pending server readiness).',
        isSuccess: true,
      );
    } else if (result.status == AiParseStatus.needsClarification) {
      _showNotification(
        'Clarification required before this draft is complete.',
        isSuccess: false,
      );
    } else if (result.status == AiParseStatus.unsupported) {
      _showNotification(result.message, isSuccess: false);
    }
  }

  void _applyClarificationOption(String option) {
    final result = _lastAiResult;
    if (result == null) return;

    final missing = List<String>.from(result.missingFields);
    final isTriggerQuestion =
        missing.contains('trigger_schedule') ||
        missing.contains('trigger') ||
        (missing.isEmpty &&
            result.clarificationQuestion ==
                'What should trigger this automation?');

    // 1. Trigger / schedule clarification: strictly match exact parser trigger
    // options only when a trigger/schedule field is actually missing. Arbitrary
    // entity names (e.g. supplier "Daily Looms") must NEVER alter the trigger.
    if (isTriggerQuestion) {
      bool appliedTrigger = true;
      switch (option) {
        case 'Run manually':
          _draft.triggerType = AutomationTriggerType.manualTest;
          if (_draft.ruleName.isEmpty) {
            _draft.ruleName = 'Manual Action Draft';
          }
          break;
        case 'Daily at 09:00 AM':
        case 'Run on a daily schedule':
          _draft.triggerType = AutomationTriggerType.scheduled;
          _draft.scheduleFrequency = 'daily';
          _draft.scheduleTime = '09:00';
          break;
        case 'Weekly on Monday at 09:00 AM':
          _draft.triggerType = AutomationTriggerType.scheduled;
          _draft.scheduleFrequency = 'weekly';
          _draft.scheduleDayOfWeek = 1;
          _draft.scheduleTime = '09:00';
          break;
        case 'When an event occurs':
        case 'Stock drops below a threshold':
          _draft.triggerType = AutomationTriggerType.inventoryBelowThreshold;
          break;
        case 'When a purchase order is received':
          _draft.triggerType = AutomationTriggerType.poReceived;
          break;
        case 'When a customer sale is completed':
          _draft.triggerType = AutomationTriggerType.saleCompleted;
          break;
        default:
          appliedTrigger = false;
      }

      if (appliedTrigger) {
        final remaining = missing
            .where((f) => f != 'trigger_schedule' && f != 'trigger')
            .toList(growable: false);
        _finalizeClarificationUpdate(
          appliedLabel: 'trigger "$option"',
          remainingMissing: remaining,
        );
        return;
      }
    }

    // 2. Tenant-validated entity clarification: only apply when a single
    // unresolved entity field uniquely matches a validated entity in the active
    // tenant's AutomationParserContext.
    final ctx = _parserContext;
    if (ctx != null &&
        ctx.hasValidBusinessId &&
        ctx.businessId == _effectiveBusinessId) {
      final matches = <(String, AutomationTenantEntity)>[];

      void checkRole(String fieldKey, List<AutomationTenantEntity> pool) {
        if (!missing.contains(fieldKey)) return;
        for (final entity in pool) {
          if (entity.name == option) {
            matches.add((fieldKey, entity));
          }
        }
      }

      checkRole('supplier', ctx.scopedSuppliers);
      checkRole('variant', ctx.scopedVariants);
      checkRole('location', ctx.scopedLocations);
      checkRole('source_location', ctx.scopedLocations);
      checkRole('destination_location', ctx.scopedLocations);

      if (matches.length == 1) {
        final (role, entity) = matches.single;
        void updateActions(
          bool Function(AutomationActionType) predicate,
          AutomationAction Function(AutomationAction) transform,
        ) {
          for (var i = 0; i < _draft.actions.length; i++) {
            final act = _draft.actions[i];
            if (!predicate(act.type)) continue;
            _draft.actions[i] = transform(act);
          }
        }

        AutomationAction copyAction(
          AutomationAction act, {
          String? supplierId,
          String? supplierName,
          String? sourceLocationId,
          String? sourceLocationName,
          String? destinationLocationId,
          String? destinationLocationName,
          String? variantId,
          String? variantName,
          Map<String, dynamic>? extraPayload,
        }) {
          return AutomationAction(
            type: act.type,
            message: act.message,
            recipientRole: act.recipientRole,
            supplierId: supplierId ?? act.supplierId,
            supplierName: supplierName ?? act.supplierName,
            quantityFormula: act.quantityFormula,
            quantityUnits: act.quantityUnits,
            sourceLocationId: sourceLocationId ?? act.sourceLocationId,
            sourceLocationName: sourceLocationName ?? act.sourceLocationName,
            destinationLocationId:
                destinationLocationId ?? act.destinationLocationId,
            destinationLocationName:
                destinationLocationName ?? act.destinationLocationName,
            variantId: variantId ?? act.variantId,
            variantName: variantName ?? act.variantName,
            extraPayload: extraPayload ?? act.extraPayload,
          );
        }

        String appliedRoleLabel = role;

        switch (role) {
          case 'supplier':
            updateActions(
              (t) => t == AutomationActionType.createDraftPurchaseOrder,
              (act) => copyAction(
                act,
                supplierId: entity.id,
                supplierName: entity.name,
              ),
            );
            break;
          case 'variant':
            final isInventoryTrigger =
                _draft.triggerType ==
                    AutomationTriggerType.inventoryBelowThreshold ||
                _draft.triggerType == AutomationTriggerType.inventoryLowStock ||
                _draft.triggerType == AutomationTriggerType.inventoryOutOfStock;
            final triggerVariantId = _draft.triggerConfig['variant_id']
                ?.toString();
            final hasResolvedTriggerVariant =
                triggerVariantId != null &&
                CurrentBusinessService.isValidUuid(triggerVariantId);

            final variantActionIndices = <int>[];
            final unresolvedActionIndices = <int>[];
            for (var i = 0; i < _draft.actions.length; i++) {
              final act = _draft.actions[i];
              if (act.type == AutomationActionType.createDraftPurchaseOrder ||
                  act.type == AutomationActionType.createDraftTransfer) {
                variantActionIndices.add(i);
                final actVarId = act.variantId;
                if (actVarId == null ||
                    !CurrentBusinessService.isValidUuid(actVarId)) {
                  unresolvedActionIndices.add(i);
                }
              }
            }

            final triggerCanNeedVariant =
                isInventoryTrigger && !hasResolvedTriggerVariant;
            final actionNeedsVariant = unresolvedActionIndices.length == 1;

            if (hasResolvedTriggerVariant && actionNeedsVariant) {
              // Known trigger SKU + single unresolved action SKU -> update ONLY that action.
              final idx = unresolvedActionIndices.single;
              _draft.actions[idx] = copyAction(
                _draft.actions[idx],
                variantId: entity.id,
                variantName: entity.name,
              );
              appliedRoleLabel = 'action variant';
            } else if (!isInventoryTrigger && actionNeedsVariant) {
              // Non-inventory trigger (e.g. manual transfer) + single unresolved action SKU.
              final idx = unresolvedActionIndices.single;
              _draft.actions[idx] = copyAction(
                _draft.actions[idx],
                variantId: entity.id,
                variantName: entity.name,
              );
              appliedRoleLabel = 'action variant';
            } else if (triggerCanNeedVariant &&
                unresolvedActionIndices.isEmpty) {
              // Unresolved trigger SKU + all action SKUs already known (or audit-only rule)
              // -> update ONLY triggerConfig, preserving action SKUs.
              _draft.triggerConfig['variant_id'] = entity.id;
              _draft.triggerConfig['product_name'] = entity.name;
              appliedRoleLabel = 'trigger variant';
            } else {
              // Both trigger and action roles are unresolved (or multiple actions unresolved):
              // NEVER implicitly apply one choice to both roles.
              _showNotification(
                'Cannot determine whether "${entity.name}" belongs to the trigger or action product role. Refine your prompt to specify each product role explicitly.',
                isSuccess: false,
              );
              return;
            }
            break;
          case 'location':
            _draft.triggerConfig['location_id'] = entity.id;
            _draft.triggerConfig['location_name'] = entity.name;
            _draft.locationScope = AutomationLocationScope(
              isAllLocations: false,
              locationIds: [entity.id],
              locationNames: [entity.name],
            );
            updateActions(
              (t) => t == AutomationActionType.createDraftPurchaseOrder,
              (act) => copyAction(
                act,
                destinationLocationId: entity.id,
                destinationLocationName: entity.name,
              ),
            );
            break;
          case 'source_location':
            updateActions(
              (t) => t == AutomationActionType.createDraftTransfer,
              (act) => copyAction(
                act,
                sourceLocationId: entity.id,
                sourceLocationName: entity.name,
              ),
            );
            break;
          case 'destination_location':
            updateActions(
              (t) => t == AutomationActionType.createDraftTransfer,
              (act) => copyAction(
                act,
                destinationLocationId: entity.id,
                destinationLocationName: entity.name,
              ),
            );
            break;
        }
        final remaining = missing
            .where((f) => f != role)
            .toList(growable: false);
        _finalizeClarificationUpdate(
          appliedLabel: '$appliedRoleLabel "${entity.name}"',
          remainingMissing: remaining,
        );
        return;
      }
    }

    // 3. No-op / ambiguous / unvalidated option: NEVER clear unresolved
    // warnings and NEVER report success. Require explicit prompt refinement.
    _showNotification(
      'Unable to apply "$option" automatically. Refine your prompt to specify this value explicitly.',
      isSuccess: false,
    );
  }

  void _finalizeClarificationUpdate({
    required String appliedLabel,
    required List<String> remainingMissing,
  }) {
    // Recompute validation issues against the updated draft rather than merely
    // subtracting the selected missing-field key.
    final recomputedMissing = <String>{...remainingMissing};
    final validationMessages = <String>[];

    // Preserve unsupported-channel disclosure whenever any draft action is unsupported.
    if (_draft.actions.any((a) => !a.type.isSupportedInEnvironment)) {
      recomputedMissing.add('unsupported_notification_channel');
    }

    // Revalidate transfer and PO action invariants on the updated draft.
    for (final act in _draft.actions) {
      if (act.type == AutomationActionType.createDraftTransfer) {
        final srcId = act.sourceLocationId;
        final dstId = act.destinationLocationId;
        if (srcId == null || !CurrentBusinessService.isValidUuid(srcId)) {
          recomputedMissing.add('source_location');
        }
        if (dstId == null || !CurrentBusinessService.isValidUuid(dstId)) {
          recomputedMissing.add('destination_location');
        }
        if (srcId != null &&
            dstId != null &&
            srcId.isNotEmpty &&
            srcId == dstId) {
          recomputedMissing.add('distinct_transfer_locations');
          validationMessages.add(
            'Source and destination locations must be distinct for a stock transfer.',
          );
        }
        if (act.variantId == null ||
            !CurrentBusinessService.isValidUuid(act.variantId!)) {
          recomputedMissing.add('variant');
        }
        if (act.quantityUnits == null || act.quantityUnits! <= 0) {
          recomputedMissing.add('quantity');
        }
      } else if (act.type == AutomationActionType.createDraftPurchaseOrder) {
        if (act.supplierId == null ||
            !CurrentBusinessService.isValidUuid(act.supplierId!)) {
          recomputedMissing.add('supplier');
        }
        if (act.quantityUnits == null || act.quantityUnits! <= 0) {
          recomputedMissing.add('quantity');
        }
      }
    }

    final finalMissing = recomputedMissing.toList(growable: false);
    final hasUnsupported = finalMissing.contains(
      'unsupported_notification_channel',
    );
    final unresolvedOther = finalMissing
        .where((f) => f != 'unsupported_notification_channel')
        .toList(growable: false);

    setState(() {
      _ruleNameController.text = _draft.ruleName;
      if (unresolvedOther.isNotEmpty) {
        final extraDetail = validationMessages.isNotEmpty
            ? ' ${validationMessages.join(' ')}'
            : '';
        _lastAiResult = AiParseResult(
          status: AiParseStatus.needsClarification,
          message:
              'Updated $appliedLabel.$extraDetail Additional details are still required (${finalMissing.join(', ')}).',
          ruleDraft: _draft.copy(),
          clarificationQuestion: validationMessages.isNotEmpty
              ? validationMessages.first
              : 'Please refine your prompt to provide: ${unresolvedOther.join(', ')}.',
          clarificationOptions: _optionsForNextMissingField(unresolvedOther),
          missingFields: finalMissing,
        );
      } else if (hasUnsupported) {
        _lastAiResult = AiParseResult(
          status: AiParseStatus.unsupported,
          message:
              'Updated $appliedLabel. Notification/email delivery remains unsupported in this environment.',
          ruleDraft: _draft.copy(),
          missingFields: finalMissing,
        );
      } else {
        _lastAiResult = null;
      }
    });

    if (unresolvedOther.isNotEmpty) {
      final errSummary = validationMessages.isNotEmpty
          ? validationMessages.first
          : 'Still missing: ${unresolvedOther.join(', ')}.';
      _showNotification('Updated $appliedLabel. $errSummary', isSuccess: false);
    } else if (hasUnsupported) {
      _showNotification(
        'Updated $appliedLabel, but unsupported notification/email channels remain.',
        isSuccess: false,
      );
    } else {
      _showNotification('Updated $appliedLabel.', isSuccess: true);
    }
  }

  List<String>? _optionsForNextMissingField(List<String> unresolvedFields) {
    final ctx = _parserContext;
    if (ctx == null ||
        !ctx.hasValidBusinessId ||
        ctx.businessId != _effectiveBusinessId ||
        unresolvedFields.isEmpty) {
      return null;
    }
    switch (unresolvedFields.first) {
      case 'supplier':
        return ctx.scopedSuppliers.isNotEmpty
            ? ctx.scopedSuppliers.map((e) => e.name).toList(growable: false)
            : null;
      case 'variant':
        return ctx.scopedVariants.isNotEmpty
            ? ctx.scopedVariants.map((e) => e.name).toList(growable: false)
            : null;
      case 'location':
        return ctx.scopedLocations.isNotEmpty
            ? ctx.scopedLocations.map((e) => e.name).toList(growable: false)
            : null;
      default:
        return null;
    }
  }

  // ===========================================================================
  // AUTHORITATIVE SERVER DRY-RUN PREVIEW (test_run_automation_rule RPC)
  // ===========================================================================
  Future<void> _showTestRunDialog() async {
    if (_isPreviewing) return;

    if (!_canRunPreview) {
      _showNotification(
        _initialRuleTenantMismatch
            ? 'Dry Run preview is unavailable: selected rule belongs to a different business.'
            : 'Dry Run preview is unavailable: sign in and select a valid business first.',
        isSuccess: false,
      );
      return;
    }

    final previewBusinessId = _effectiveBusinessId!;
    final previewUserId = _effectiveUserId!;
    final sessionGen = _tenantSessionGeneration;

    final initialLocationId =
        _draft.triggerConfig['location_id']?.toString().trim() ??
        (!_draft.locationScope.isAllLocations &&
                _draft.locationScope.locationIds.length == 1
            ? _draft.locationScope.locationIds.first
            : '');

    final userInputs = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => _PreviewContextDialog(
        ruleName: _draft.ruleName.trim().isEmpty
            ? 'Untitled Rule'
            : _draft.ruleName.trim(),
        initialLocationId: initialLocationId,
        availableLocations:
            _parserContext?.locations ?? const <AutomationTenantEntity>[],
      ),
    );

    if (userInputs == null ||
        !mounted ||
        sessionGen != _tenantSessionGeneration ||
        _effectiveBusinessId != previewBusinessId ||
        _effectiveUserId != previewUserId ||
        _isPreviewing) {
      return;
    }

    final previewGen = ++_activePreviewGeneration;

    final rule = _draft.toAutomationRule(
      id: _stableDraftId,
      businessId: previewBusinessId,
      userId: previewUserId,
      status: AutomationRuleStatus.draft,
    );

    final simulatedContext = <String, dynamic>{
      'simulated_preview': true,
      if (_draft.triggerConfig['threshold'] != null)
        'threshold': _draft.triggerConfig['threshold'],
      if (_draft.triggerConfig['location_id'] != null)
        'location_id': _draft.triggerConfig['location_id'],
      if (_draft.triggerConfig['location_name'] != null)
        'location_name': _draft.triggerConfig['location_name'],
      if (_draft.triggerConfig['variant_id'] != null)
        'variant_id': _draft.triggerConfig['variant_id'],
      if (_draft.triggerConfig['product_name'] != null)
        'product_name': _draft.triggerConfig['product_name'],
      ...userInputs,
      'event_type': rule.triggerType.toDbString(),
      'timestamp': DateTime.now().toUtc().toIso8601String(),
    };

    setState(() => _isPreviewing = true);
    try {
      final response = await _repo.testRunRuleOnServer(
        businessId: previewBusinessId,
        rule: rule,
        context: simulatedContext,
      );

      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          previewGen != _activePreviewGeneration ||
          _effectiveBusinessId != previewBusinessId ||
          _effectiveUserId != previewUserId) {
        return;
      }

      widget.onTestRun?.call();
      _showServerPreviewResultDialog(
        rule: rule,
        simulatedContext: simulatedContext,
        response: response,
      );
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          previewGen != _activePreviewGeneration ||
          _effectiveBusinessId != previewBusinessId ||
          _effectiveUserId != previewUserId) {
        return;
      }
      _showNotification(
        'Server preview failed: ${e.message}',
        isSuccess: false,
      );
    } catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          previewGen != _activePreviewGeneration ||
          _effectiveBusinessId != previewBusinessId ||
          _effectiveUserId != previewUserId) {
        return;
      }
      _showNotification('Server preview failed: $e', isSuccess: false);
    } finally {
      if (mounted &&
          sessionGen == _tenantSessionGeneration &&
          previewGen == _activePreviewGeneration) {
        setState(() => _isPreviewing = false);
      }
    }
  }

  void _showServerPreviewResultDialog({
    required AutomationRule rule,
    required Map<String, dynamic> simulatedContext,
    required Map<String, dynamic> response,
  }) {
    final wouldExecute = response['would_execute'] == true;
    final status = response['status']?.toString() ?? 'unknown';
    final conditionsPassed = response['conditions_passed'] == true;
    final locationAllowed = response['location_allowed'] == true;
    final triggerMatched = response['trigger_matched'] == true;
    final triggerReason = response['trigger_reason']?.toString();
    final proposedActions = response['proposed_actions'] is List
        ? (response['proposed_actions'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];
    final blockedActions = response['blocked_actions'] is List
        ? (response['blocked_actions'] as List)
              .whereType<Map>()
              .map((m) => Map<String, dynamic>.from(m))
              .toList(growable: false)
        : const <Map<String, dynamic>>[];

    final allBlockedReasons = <String>{};
    if (response['blocked_reasons'] is List) {
      for (final r in response['blocked_reasons'] as List) {
        final s = r.toString().trim();
        if (s.isNotEmpty) allBlockedReasons.add(s);
      }
    }
    for (final ba in blockedActions) {
      if (ba['blocked_reasons'] is List) {
        for (final r in ba['blocked_reasons'] as List) {
          final s = r.toString().trim();
          if (s.isNotEmpty) allBlockedReasons.add(s);
        }
      }
    }
    for (final pa in proposedActions) {
      if (pa['blocked_reasons'] is List) {
        for (final r in pa['blocked_reasons'] as List) {
          final s = r.toString().trim();
          if (s.isNotEmpty) allBlockedReasons.add(s);
        }
      }
    }

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.science_outlined,
                color: Color(0xFF2563EB),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'Authoritative Server Preview (Dry Run)',
                style: GoogleFonts.inter(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: const Color(0xFF181513),
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.verified_user_outlined,
                        size: 16,
                        color: Color(0xFF15803D),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Server Dry Run (dry_run=true, persisted=false): Evaluated via test_run_automation_rule using simulated preview inputs from your draft configuration. No inventory, POs, or runs were persisted.',
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            color: const Color(0xFF166534),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Simulated Preview Inputs: ${simulatedContext.entries.where((e) => e.key != 'timestamp').map((e) => '${e.key}=${e.value}').join(', ')}',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    color: const Color(0xFF6B6358),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Previewing rule: "${rule.name}"',
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    children: [
                      _buildSimStep(
                        'would_execute: $wouldExecute',
                        'status=$status • trigger_matched=$triggerMatched • conditions_passed=$conditionsPassed • location_allowed=$locationAllowed${triggerReason != null && triggerReason.isNotEmpty ? ' • trigger_reason=$triggerReason' : ''}',
                        wouldExecute,
                      ),
                      const SizedBox(height: 8),
                      if (proposedActions.isEmpty)
                        _buildSimStep(
                          'proposed_actions (0)',
                          'No proposed actions returned by server.',
                          false,
                        )
                      else
                        ...proposedActions.map((act) {
                          final type = act['type']?.toString() ?? 'unknown';
                          final isExecutable = act['is_executable'] == true;
                          final isSupported = act['is_supported'] == true;
                          final isComplete = act['is_complete'] == true;
                          final reasons = act['blocked_reasons'] is List
                              ? (act['blocked_reasons'] as List).join(', ')
                              : '';
                          final missing =
                              act['missing_or_invalid_fields'] is List
                              ? (act['missing_or_invalid_fields'] as List).join(
                                  ', ',
                                )
                              : '';
                          final detailParts = <String>[
                            'supported=$isSupported, complete=$isComplete, executable=$isExecutable',
                            if (reasons.isNotEmpty) 'blocked_reasons: $reasons',
                            if (missing.isNotEmpty)
                              'missing_or_invalid: $missing',
                          ];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _buildSimStep(
                              'proposed_actions: $type',
                              detailParts.join(' • '),
                              isExecutable,
                            ),
                          );
                        }),
                      if (blockedActions.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        _buildSimStep(
                          'blocked_actions (${blockedActions.length})',
                          blockedActions
                              .map((ba) {
                                final t = ba['type']?.toString() ?? 'unknown';
                                final br = ba['blocked_reasons'] is List
                                    ? (ba['blocked_reasons'] as List).join(', ')
                                    : '';
                                return br.isEmpty ? t : '$t ($br)';
                              })
                              .join('; '),
                          false,
                        ),
                      ],
                    ],
                  ),
                ),
                if (allBlockedReasons.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFEF2F2),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFFECACA)),
                    ),
                    child: Text(
                      'blocked_reasons: ${allBlockedReasons.join(', ')}',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _showNotification(
                'Server preview completed (would_execute=$wouldExecute, no changes persisted).',
              );
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF181513),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Text(
              'Done',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSimStep(String title, String desc, bool passed) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          passed ? Icons.check_circle_rounded : Icons.cancel_rounded,
          color: passed ? const Color(0xFF16A34A) : const Color(0xFFDC2626),
          size: 16,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF181513),
                ),
              ),
              Text(
                desc,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ===========================================================================
  // SAVE DRAFT (CONFIRMED PERSISTENCE ONLY) & ACTIVATION UNAVAILABLE BOUNDARY
  // ===========================================================================
  Future<void> _handleSaveDraft() async {
    if (_isSaving) return;

    if (!_hasCompleteCreationContext) {
      _showNotification(
        'Cannot save draft: a valid business context and authenticated user are required.',
        isSuccess: false,
      );
      return;
    }

    if (_initialRuleTenantMismatch ||
        (widget.initialRule != null &&
            widget.initialRule!.businessId != _effectiveBusinessId)) {
      _showNotification(
        'Cannot save draft: selected rule does not belong to the active business.',
        isSuccess: false,
      );
      return;
    }

    if (!_canManageAutomations) {
      _showNotification(
        'Cannot save draft: missing settings.manage permission or verified owner authorization.',
        isSuccess: false,
      );
      return;
    }

    final bizId = _effectiveBusinessId!;
    final userId = _effectiveUserId!;
    final sessionGen = _tenantSessionGeneration;
    final saveGen = ++_activeSaveGeneration;

    final rule = _draft.toAutomationRule(
      id: _stableDraftId,
      businessId: bizId,
      userId: userId,
      status: AutomationRuleStatus.draft,
    );

    final draftErrors = rule.validateForDraft();
    if (draftErrors.isNotEmpty) {
      _showValidationErrorsDialog(draftErrors);
      return;
    }

    setState(() => _isSavingDraft = true);
    try {
      final persisted = await _repo.saveRule(rule);
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          saveGen != _activeSaveGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      _stableDraftId = persisted.id;
      _draft.id = persisted.id;
      _showNotification('Automation draft saved (${persisted.name}).');
      widget.onSaveDraft?.call();
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          saveGen != _activeSaveGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      _showNotification('Failed to save draft: ${e.message}', isSuccess: false);
    } catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          saveGen != _activeSaveGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      _showNotification('Failed to save draft: $e', isSuccess: false);
    } finally {
      if (mounted &&
          sessionGen == _tenantSessionGeneration &&
          saveGen == _activeSaveGeneration) {
        setState(() => _isSavingDraft = false);
      }
    }
  }

  Future<void> _handleSaveAndActivate() async {
    if (_isSaving) return;

    if (!_hasCompleteCreationContext) {
      _showNotification(
        'Cannot activate automation: a valid business context and authenticated user are required.',
        isSuccess: false,
      );
      return;
    }

    if (_initialRuleTenantMismatch ||
        (widget.initialRule != null &&
            widget.initialRule!.businessId != _effectiveBusinessId)) {
      _showNotification(
        'Cannot activate automation: selected rule does not belong to the active business.',
        isSuccess: false,
      );
      return;
    }

    if (!_canManageAutomations) {
      _showNotification(
        'Cannot activate automation: missing settings.manage permission or verified owner authorization.',
        isSuccess: false,
      );
      return;
    }

    final bizId = _effectiveBusinessId!;
    final userId = _effectiveUserId!;
    final sessionGen = _tenantSessionGeneration;
    final saveGen = ++_activeSaveGeneration;

    final rule = _draft.toAutomationRule(
      id: _stableDraftId,
      businessId: bizId,
      userId: userId,
      status: AutomationRuleStatus.active,
    );

    final activationErrors = rule.validateForActivation();
    if (activationErrors.isNotEmpty) {
      _showValidationErrorsDialog(activationErrors);
      return;
    }

    setState(() => _isActivating = true);
    try {
      final persisted = await _repo.saveRule(rule);
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          saveGen != _activeSaveGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      _stableDraftId = persisted.id;
      _draft.id = persisted.id;
      _showNotification('Automation saved and activated (${persisted.name}).');
      widget.onSaveAndActivate?.call();
    } on AutomationRepositoryException catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          saveGen != _activeSaveGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      _showNotification(
        'Failed to save and activate: ${e.message}',
        isSuccess: false,
      );
    } catch (e) {
      if (!mounted ||
          sessionGen != _tenantSessionGeneration ||
          saveGen != _activeSaveGeneration ||
          _effectiveBusinessId != bizId ||
          _effectiveUserId != userId) {
        return;
      }
      _showNotification('Failed to save and activate: $e', isSuccess: false);
    } finally {
      if (mounted &&
          sessionGen == _tenantSessionGeneration &&
          saveGen == _activeSaveGeneration) {
        setState(() => _isActivating = false);
      }
    }
  }

  void _showValidationErrorsDialog(List<String> errors) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFDC2626),
              size: 22,
            ),
            const SizedBox(width: 8),
            Text(
              'Validation Errors',
              style: GoogleFonts.inter(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: const Color(0xFF181513),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Please resolve the following before activating this automation:',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 12),
            ...errors.map(
              (err) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '• ',
                      style: TextStyle(
                        color: Color(0xFFDC2626),
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        err,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(
              'Understood',
              style: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: const Color(0xFF181513),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // BUILD MAIN UI
  // ===========================================================================
  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.symmetric(
        horizontal: context.responsiveHorizontalMargin,
        vertical: ThreadStockLayout.pageGutter,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ThreadStockPageHeader(
            title: 'Create Automation',
            titleColor: const Color(0xFF181513),
            subtitle:
                'Define a rule, configure conditions, and automate boutique inventory operations.',
            subtitleColor: const Color(0xFF64748B),
            actions: [
              if (widget.onBackToAutomations != null)
                OutlinedButton.icon(
                  onPressed: widget.onBackToAutomations,
                  icon: const Icon(Icons.arrow_back_rounded, size: 16),
                  label: const Text('Back to Rules Workspace'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF64748B),
                  ),
                ),
            ],
          ),
          const SizedBox(height: ThreadStockLayout.sectionGap),

          if (_initialRuleTenantMismatch) ...[
            Container(
              key: const Key('tenant_mismatch_banner'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.block_rounded,
                    size: 16,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Tenant mismatch: the selected rule belongs to another business and cannot be edited or previewed here.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (!_hasCompleteCreationContext) ...[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFFBEB),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFDE68A)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 16,
                    color: Color(0xFFB45309),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Creation context incomplete: sign in and select a valid business to resolve tenant entities, preview, and save drafts.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF92400E),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (!_canManageAutomations) ...[
            Container(
              key: const Key('authorization_denied_banner'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.lock_outline_rounded,
                    size: 16,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Draft saving is unavailable: requires verified settings.manage permission or owner authorization for this business.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (_hasCompleteCreationContext && _contextError != null) ...[
            Container(
              key: const Key('parser_context_error_banner'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFFECACA)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: Color(0xFFDC2626),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _contextError!,
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        color: const Color(0xFF991B1B),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ] else if (_hasCompleteCreationContext && _isLoadingContext) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Loading tenant locations, suppliers, and variants for AI parser...',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: const Color(0xFF64748B),
                ),
              ),
            ),
          ],

          // Main 2-Column Responsive Layout
          LayoutBuilder(
            builder: (context, constraints) {
              final isStacked = constraints.maxWidth < 850;

              if (isStacked) {
                return Column(
                  children: [
                    _buildLeftColumn(),
                    const SizedBox(height: ThreadStockLayout.sectionGap),
                    _buildRightColumn(),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Left Column (~65% width)
                  Expanded(flex: 65, child: _buildLeftColumn()),
                  const SizedBox(width: ThreadStockLayout.sectionGap),

                  // Right Column (~35% width, Configure Rule)
                  SizedBox(width: 375, child: _buildRightColumn()),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  // ===========================================================================
  // 1. LEFT COLUMN: NATURAL LANGUAGE BUILDER & DYNAMIC PARSED FLOW
  // ===========================================================================
  Widget _buildLeftColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Card 1: Describe What You Want to Automate
        Container(
          padding: const EdgeInsets.all(ThreadStockLayout.cardPadding),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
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
              // Header & Templates Menu
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.auto_awesome_rounded,
                        size: 18,
                        color: Color(0xFFB45309),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Describe what you want to automate...',
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF181513),
                        ),
                      ),
                    ],
                  ),
                  PopupMenuButton<AutomationTemplate>(
                    offset: const Offset(0, 36),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: const BorderSide(color: Color(0xFFE2E8F0)),
                    ),
                    color: Colors.white,
                    onSelected: (template) {
                      setState(() {
                        _selectedTemplate = template;
                        _draft = template.ruleDraft.copy()..id = _stableDraftId;
                        _promptController.text = template.description;
                        _ruleNameController.text = _draft.ruleName;
                        _lastAiResult = null;
                      });
                      _showNotification(
                        'Applied template: ${template.title} — ${template.capabilitySummary}',
                        isSuccess: template.isReadyToActivate,
                      );
                    },
                    itemBuilder: (context) => AutomationTemplateRegistry
                        .templates
                        .map(
                          (tmpl) => PopupMenuItem<AutomationTemplate>(
                            value: tmpl,
                            height: 52,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  tmpl.title,
                                  style: GoogleFonts.inter(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  tmpl.capabilitySummary,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.inter(
                                    fontSize: 11,
                                    color: tmpl.isReadyToActivate
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFFB45309),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Use a template',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: Color(0xFF1E293B),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Text Area / Prompt Box
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: TextField(
                  controller: _promptController,
                  maxLines: 4,
                  style: GoogleFonts.inter(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF181513),
                    height: 1.5,
                  ),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                    hintText:
                        'e.g. When stock drops below 10 at all locations, log to audit trail...',
                    hintStyle: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // AI Assist Row
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        const Icon(
                          Icons.lightbulb_outline_rounded,
                          size: 15,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            'Tip: Be specific about products, locations, thresholds, and actions.',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w400,
                              color: const Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: _runAiAssist,
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.auto_awesome_rounded,
                            size: 14,
                            color: Color(0xFF2563EB),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            'AI Assist',
                            style: GoogleFonts.inter(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: const Color(0xFF2563EB),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),

              // Selected Template Capability Notice (when incomplete or unsupported)
              if (_selectedTemplate != null &&
                  !_selectedTemplate!.isReadyToActivate) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Text(
                    _selectedTemplate!.capabilitySummary,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: const Color(0xFF92400E),
                    ),
                  ),
                ),
              ],

              // Unsupported Channel / Request Banner
              if (_lastAiResult != null &&
                  _lastAiResult!.status == AiParseStatus.unsupported) ...[
                const SizedBox(height: 14),
                Container(
                  key: const Key('unsupported_channel_banner'),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFECACA)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.block_rounded,
                        size: 16,
                        color: Color(0xFFDC2626),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _lastAiResult!.message,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            color: const Color(0xFF991B1B),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Clarification Prompt Box (Rendered when AI needs more information!)
              if (_lastAiResult != null &&
                  _lastAiResult!.status ==
                      AiParseStatus.needsClarification) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.help_outline_rounded,
                            size: 16,
                            color: Color(0xFFB45309),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _lastAiResult!.message,
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: const Color(0xFFB45309),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (_lastAiResult!.clarificationQuestion != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          _lastAiResult!.clarificationQuestion!,
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            color: const Color(0xFF78350F),
                          ),
                        ),
                      ],
                      if (_lastAiResult!.clarificationOptions != null) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: _lastAiResult!.clarificationOptions!.map((
                            opt,
                          ) {
                            return InkWell(
                              onTap: () => _applyClarificationOption(opt),
                              borderRadius: BorderRadius.circular(6),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: const Color(0xFFFCD34D),
                                  ),
                                ),
                                child: Text(
                                  opt,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: const Color(0xFF92400E),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Section 2: Dynamically Rendered Automation Flow Steps
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Automation Workflow Steps',
                  style: GoogleFonts.inter(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: const Color(0xFF181513),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${_draft.flowSteps.length} step${_draft.flowSteps.length == 1 ? '' : 's'} configured in active rule contract.',
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w400,
                    color: const Color(0xFF64748B),
                  ),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: _lastAiResult?.status == AiParseStatus.ready
                    ? const Color(0xFFFBF4EB)
                    : const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(
                  color: _lastAiResult?.status == AiParseStatus.ready
                      ? const Color(0xFFDECDB9)
                      : const Color(0xFFCBD5E1),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    _lastAiResult?.status == AiParseStatus.ready
                        ? Icons.auto_awesome
                        : Icons.settings_rounded,
                    size: 13,
                    color: _lastAiResult?.status == AiParseStatus.ready
                        ? const Color(0xFF9E7744)
                        : const Color(0xFF475569),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    _lastAiResult?.status == AiParseStatus.ready
                        ? 'AI Synthesized'
                        : 'Configured',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: _lastAiResult?.status == AiParseStatus.ready
                          ? const Color(0xFF9E7744)
                          : const Color(0xFF475569),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),

        // Render dynamic flow steps from _draft.flowSteps
        if (_draft.flowSteps.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            alignment: Alignment.center,
            child: Text(
              'No steps configured. Add a trigger and actions on the right.',
              style: GoogleFonts.inter(
                fontSize: 13,
                color: const Color(0xFF94A3B8),
              ),
            ),
          )
        else
          ..._draft.flowSteps.asMap().entries.map((entry) {
            final idx = entry.key;
            final step = entry.value;
            final hasNext = idx < _draft.flowSteps.length - 1;

            return _buildFlowStep(
              stepNumber: step.stepNumber,
              badgeLabel: step.badgeLabel,
              badgeBg: step.badgeBg,
              badgeColor: step.badgeColor,
              icon: step.icon,
              conditionType: step.conditionType,
              title: step.title,
              description: step.description,
              hasNext: hasNext,
            );
          }),
      ],
    );
  }

  Widget _buildFlowStep({
    required int stepNumber,
    required String badgeLabel,
    required Color badgeBg,
    required Color badgeColor,
    required IconData icon,
    required String conditionType,
    required String title,
    required String description,
    required bool hasNext,
  }) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Step Node with Dashed Connector Line
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFDF9),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFFF59E0B),
                      width: 1.5,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      '$stepNumber',
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: const Color(0xFFB45309),
                      ),
                    ),
                  ),
                ),
                if (hasNext)
                  Expanded(
                    child: CustomPaint(
                      painter: _DashedLinePainter(
                        color: const Color(0xFFF59E0B),
                        dashHeight: 4,
                        dashSpace: 3,
                      ),
                      size: const Size(1.5, double.infinity),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 14),

          // Flow Step Content Card
          Expanded(
            child: Container(
              margin: EdgeInsets.only(bottom: hasNext ? 14 : 0),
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
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0xFFF1F5F9)),
                    ),
                    child: Center(
                      child: Icon(
                        icon,
                        size: 19,
                        color: const Color(0xFF181513),
                      ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          conditionType,
                          style: GoogleFonts.inter(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: const Color(0xFF64748B),
                            letterSpacing: 0.5,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          title,
                          style: GoogleFonts.inter(
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF181513),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          description,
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
                  const SizedBox(width: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      badgeLabel,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: badgeColor,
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

  // ===========================================================================
  // 2. RIGHT COLUMN: CONFIGURE RULE (RULE SETTINGS & CONTROLS)
  // ===========================================================================
  Widget _buildRightColumn() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Section Header
        Text(
          'CONFIGURE RULE',
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: const Color(0xFFB45309),
            letterSpacing: 0.5,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Rule Settings & Controls',
          style: GoogleFonts.inter(
            fontSize: 18,
            fontWeight: FontWeight.w700,
            color: const Color(0xFF181513),
          ),
        ),
        const SizedBox(height: 18),

        // Field 1: Rule Name
        Text(
          'Rule Name',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 6),
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          alignment: Alignment.centerLeft,
          child: TextField(
            controller: _ruleNameController,
            onChanged: (val) {
              setState(() {
                _draft.ruleName = val;
              });
            },
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: const Color(0xFF181513),
            ),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              contentPadding: EdgeInsets.zero,
              hintText: 'Enter automation rule name',
              hintStyle: GoogleFonts.inter(
                fontSize: 13,
                fontWeight: FontWeight.w400,
                color: const Color(0xFF94A3B8),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Field 2: Trigger Type (Synchronized with Domain Model!)
        Text(
          'Trigger Type',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 6),
        PopupMenuButton<AutomationTriggerType>(
          offset: const Offset(0, 42),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: const BorderSide(color: Color(0xFFE2E8F0)),
          ),
          color: Colors.white,
          onSelected: (val) {
            setState(() {
              _draft.triggerType = val;
            });
          },
          itemBuilder: (context) => AutomationTriggerType.values
              .map(
                (opt) => PopupMenuItem(
                  value: opt,
                  height: 36,
                  child: Text(
                    opt.toDisplayName(),
                    style: GoogleFonts.inter(fontSize: 13),
                  ),
                ),
              )
              .toList(),
          child: Container(
            height: 40,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    _draft.triggerType.toDisplayName(),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
                const Icon(
                  Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: Color(0xFF64748B),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        // Field 3: Conditions (Dynamic list synchronized with _draft.conditions)
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Conditions',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: const Color(0xFF64748B),
              ),
            ),
            PopupMenuButton<String>(
              offset: const Offset(0, 30),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Color(0xFFE2E8F0)),
              ),
              color: Colors.white,
              onSelected: (type) {
                setState(() {
                  if (type == 'stock_coverage') {
                    _draft.conditions.add(
                      const AutomationCondition(
                        field: 'projected_stock_coverage_days',
                        operator: ConditionOperator.lessThan,
                        value: 14,
                        lookbackDays: 30,
                        label: 'Projected Stock Coverage < 14 days',
                      ),
                    );
                  } else if (type == 'regional_surplus') {
                    _draft.conditions.add(
                      const AutomationCondition(
                        field: 'regional_surplus',
                        operator: ConditionOperator.greaterThan,
                        value: 100,
                        reserveBuffer: 20,
                        label: 'Regional Warehouse Surplus > 100 units',
                      ),
                    );
                  }
                });
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'stock_coverage',
                  height: 36,
                  child: Text(
                    '+ Add Projected Stock Coverage',
                    style: GoogleFonts.inter(fontSize: 12.5),
                  ),
                ),
                PopupMenuItem(
                  value: 'regional_surplus',
                  height: 36,
                  child: Text(
                    '+ Add Regional Surplus Buffer',
                    style: GoogleFonts.inter(fontSize: 12.5),
                  ),
                ),
              ],
              child: Row(
                children: [
                  const Icon(
                    Icons.add_circle_outline_rounded,
                    size: 14,
                    color: Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Add Condition',
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF2563EB),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: const Color(0xFFF8FAFC),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: _draft.conditions.isEmpty
              ? Text(
                  'No extra conditions (Executes directly when trigger fires).',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    color: const Color(0xFF94A3B8),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _draft.conditions.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final cond = entry.value;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              '• ${cond.label ?? "${cond.field} ${cond.operator.toDisplayString()} ${cond.value}"}',
                              style: GoogleFonts.inter(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF181513),
                              ),
                            ),
                          ),
                          InkWell(
                            onTap: () {
                              setState(() {
                                _draft.conditions.removeAt(idx);
                              });
                            },
                            child: const Icon(
                              Icons.close_rounded,
                              size: 14,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
        const SizedBox(height: 16),

        Text(
          'Unattended execution unavailable',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF64748B),
          ),
        ),
        if (_draft.triggerType == AutomationTriggerType.scheduled) ...[
          const SizedBox(height: 4),
          Text(
            'Configured schedule: ${_draft.scheduleFrequency.toUpperCase()} at ${_draft.scheduleTime}',
            style: GoogleFonts.inter(fontSize: 12.5),
          ),
        ],
        const SizedBox(height: 12),
        Text(
          'Notifications unavailable',
          style: GoogleFonts.inter(
            fontSize: 12.5,
            color: const Color(0xFF64748B),
          ),
        ),
        const SizedBox(height: 16),

        // Field 6: Advanced Options Collapsible
        InkWell(
          onTap: () =>
              setState(() => _isAdvancedOptionsOpen = !_isAdvancedOptionsOpen),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Advanced Options',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF64748B),
                ),
              ),
              Icon(
                _isAdvancedOptionsOpen
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: const Color(0xFF64748B),
              ),
            ],
          ),
        ),
        if (_isAdvancedOptionsOpen) ...[
          const SizedBox(height: 8),
          _buildCheckboxOption(
            value: _draft.autoCreateDraftPo,
            onChanged: (val) {
              setState(() {
                _draft.autoCreateDraftPo = val ?? false;
              });
            },
            label: 'Create draft PO on run',
            showInfo: true,
          ),
          _buildCheckboxOption(
            value: _draft.sendEmailNotification,
            onChanged: null,
            label: 'Email delivery unavailable',
          ),
          _buildCheckboxOption(
            value: _draft.logToAuditTrail,
            onChanged: (val) {
              setState(() {
                _draft.logToAuditTrail = val ?? false;
              });
            },
            label: 'Log to audit trail',
          ),
          _buildCheckboxOption(
            value: _draft.pauseRuleOnFailures,
            onChanged: null,
            label: 'Automatic failure pausing unavailable',
          ),
        ],
        const SizedBox(height: 18),

        // Action 1: Authorized Save & Activate (confirmed persistence only)
        InkWell(
          key: const Key('save_and_activate_button'),
          onTap: (_isSaving || !_canSaveDraft) ? null : _handleSaveAndActivate,
          borderRadius: BorderRadius.circular(ThreadStockLayout.controlRadius),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: ThreadStockLayout.buttonHeight,
            ),
            width: double.infinity,
            decoration: BoxDecoration(
              color: (_isSaving || !_canSaveDraft)
                  ? const Color(0xFFF1F5F9)
                  : const Color(0xFFBA8A55),
              borderRadius: BorderRadius.circular(
                ThreadStockLayout.controlRadius,
              ),
              border: Border.all(
                color: (_isSaving || !_canSaveDraft)
                    ? const Color(0xFFE2E8F0)
                    : const Color(0xFFBA8A55),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_isActivating)
                  const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Color(0xFF64748B),
                    ),
                  )
                else
                  Icon(
                    Icons.bolt_rounded,
                    size: 17,
                    color: _canSaveDraft
                        ? Colors.white
                        : const Color(0xFF94A3B8),
                  ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Save & Activate',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: (_isSaving || !_canSaveDraft)
                          ? const Color(0xFF94A3B8)
                          : Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Bottom 2 Buttons: Save Draft & Test Run (Preview Only)
        Row(
          children: [
            Expanded(
              child: InkWell(
                key: const Key('save_draft_button'),
                onTap: (_isSaving || !_canSaveDraft) ? null : _handleSaveDraft,
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: ThreadStockLayout.buttonHeight,
                  ),
                  decoration: BoxDecoration(
                    color: (_isSaving || !_canSaveDraft)
                        ? const Color(0xFFF1F5F9)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(
                      ThreadStockLayout.controlRadius,
                    ),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isSavingDraft)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF64748B),
                          ),
                        )
                      else
                        Icon(
                          Icons.description_outlined,
                          size: 16,
                          color: _canSaveDraft
                              ? const Color(0xFF181513)
                              : const Color(0xFF94A3B8),
                        ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          'Save Draft',
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: (_isSaving || !_canSaveDraft)
                                ? const Color(0xFF94A3B8)
                                : const Color(0xFF181513),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: InkWell(
                key: const Key('preview_run_button'),
                onTap: (_canRunPreview && !_isPreviewing)
                    ? _showTestRunDialog
                    : null,
                borderRadius: BorderRadius.circular(
                  ThreadStockLayout.controlRadius,
                ),
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: ThreadStockLayout.buttonHeight,
                  ),
                  decoration: BoxDecoration(
                    color: (_canRunPreview && !_isPreviewing)
                        ? Colors.white
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(
                      ThreadStockLayout.controlRadius,
                    ),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (_isPreviewing)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Color(0xFF64748B),
                          ),
                        )
                      else
                        Icon(
                          Icons.science_outlined,
                          size: 16,
                          color: _canRunPreview
                              ? const Color(0xFF181513)
                              : const Color(0xFF94A3B8),
                        ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _isPreviewing
                              ? 'Previewing...'
                              : (_canRunPreview
                                    ? 'Test Run'
                                    : 'Preview Unavailable'),
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: (_canRunPreview && !_isPreviewing)
                                ? const Color(0xFF181513)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCheckboxOption({
    required bool value,
    required ValueChanged<bool?>? onChanged,
    required String label,
    bool showInfo = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 20,
            height: 20,
            child: Checkbox(
              value: value,
              onChanged: onChanged,
              activeColor: const Color(0xFF2563EB),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(4),
              ),
              side: const BorderSide(color: Color(0xFFCBD5E1), width: 1.2),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w400,
                      color: const Color(0xFF181513),
                    ),
                  ),
                ),
                if (showInfo) ...[
                  const SizedBox(width: 4),
                  const Icon(
                    Icons.info_outline_rounded,
                    size: 13,
                    color: Color(0xFF94A3B8),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DashedLinePainter extends CustomPainter {
  const _DashedLinePainter({
    required this.color,
    this.dashHeight = 4,
    this.dashSpace = 3,
  });

  final Color color;
  final double dashHeight;
  final double dashSpace;

  @override
  void paint(Canvas canvas, Size size) {
    double startY = 0;
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width
      ..style = PaintingStyle.stroke;

    final x = size.width / 2;
    while (startY < size.height) {
      canvas.drawLine(Offset(x, startY), Offset(x, startY + dashHeight), paint);
      startY += dashHeight + dashSpace;
    }
  }

  @override
  bool shouldRepaint(covariant _DashedLinePainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.dashHeight != dashHeight ||
        oldDelegate.dashSpace != dashSpace;
  }
}

class _PreviewContextDialog extends StatefulWidget {
  const _PreviewContextDialog({
    required this.ruleName,
    required this.initialLocationId,
    required this.availableLocations,
  });

  final String ruleName;
  final String initialLocationId;
  final List<AutomationTenantEntity> availableLocations;

  @override
  State<_PreviewContextDialog> createState() => _PreviewContextDialogState();
}

class _PreviewContextDialogState extends State<_PreviewContextDialog> {
  late final TextEditingController _availableQtyController;
  late final TextEditingController _locationIdController;
  late final TextEditingController _extraJsonController;
  String? _validationError;

  @override
  void initState() {
    super.initState();
    _availableQtyController = TextEditingController();
    _locationIdController = TextEditingController(
      text: widget.initialLocationId,
    );
    _extraJsonController = TextEditingController(text: '{}');
  }

  @override
  void dispose() {
    _availableQtyController.dispose();
    _locationIdController.dispose();
    _extraJsonController.dispose();
    super.dispose();
  }

  void _submit() {
    final result = <String, dynamic>{};

    final qtyRaw = _availableQtyController.text.trim();
    if (qtyRaw.isNotEmpty) {
      final parsedInt = int.tryParse(qtyRaw);
      final parsedNum = parsedInt ?? num.tryParse(qtyRaw);
      if (parsedNum == null) {
        setState(() {
          _validationError =
              'Simulated available_qty must be a valid number (or leave blank).';
        });
        return;
      }
      result['available_qty'] = parsedNum;
    }

    final locRaw = _locationIdController.text.trim();
    if (locRaw.isNotEmpty) {
      if (!CurrentBusinessService.isValidUuid(locRaw)) {
        setState(() {
          _validationError =
              'Simulated location_id must be a valid UUID (or leave blank).';
        });
        return;
      }
      result['location_id'] = locRaw;
    }

    final extraRaw = _extraJsonController.text.trim();
    if (extraRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(extraRaw);
        if (decoded is! Map) {
          setState(() {
            _validationError = 'Extra simulated context must be a JSON object.';
          });
          return;
        }
        result.addAll(Map<String, dynamic>.from(decoded));
      } catch (_) {
        setState(() {
          _validationError = 'Invalid JSON in extra simulated context.';
        });
        return;
      }
    }

    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      title: Text(
        'Simulated Preview Inputs (Dry Run)',
        style: GoogleFonts.inter(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: const Color(0xFF181513),
        ),
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Supply explicit simulated values for "${widget.ruleName}". Live inventory and forecast values are never invented automatically.',
                style: GoogleFonts.inter(
                  fontSize: 12.5,
                  color: const Color(0xFF5A5248),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('preview_available_qty_input'),
                controller: _availableQtyController,
                keyboardType: TextInputType.number,
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: InputDecoration(
                  labelText: 'Simulated available_qty (optional)',
                  hintText: 'e.g. 2',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('preview_location_id_input'),
                controller: _locationIdController,
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: InputDecoration(
                  labelText: 'Simulated location_id UUID (optional)',
                  hintText: 'Leave blank or enter scoped location UUID',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
              if (widget.availableLocations.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: widget.availableLocations
                      .map(
                        (loc) => ActionChip(
                          label: Text(
                            loc.name,
                            style: GoogleFonts.inter(fontSize: 11.5),
                          ),
                          onPressed: () {
                            setState(() {
                              _locationIdController.text = loc.id;
                              _validationError = null;
                            });
                          },
                        ),
                      )
                      .toList(growable: false),
                ),
              ],
              const SizedBox(height: 10),
              TextField(
                key: const Key('preview_extra_context_input'),
                controller: _extraJsonController,
                maxLines: 3,
                style: GoogleFonts.inter(fontSize: 12.5),
                decoration: InputDecoration(
                  labelText: 'Additional Simulated Context (JSON object)',
                  hintText: '{}',
                  errorText: _validationError,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          key: const Key('preview_confirm_button'),
          onPressed: _submit,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF181513),
            foregroundColor: Colors.white,
          ),
          child: const Text('Run Preview'),
        ),
      ],
    );
  }
}
