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

part 'create_automation_parts/create_automation_widgets.dart';
part 'create_automation_parts/create_automation_actions_and_dialogs.dart';
part 'create_automation_parts/create_automation_left_column.dart';
part 'create_automation_parts/create_automation_right_column.dart';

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
  void _updateState(VoidCallback fn) => setState(fn);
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


}


