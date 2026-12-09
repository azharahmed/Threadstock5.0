// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_automation_view.dart';

extension _CreateAutomationRightColumn on _CreateAutomationViewState {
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

  void _onRuleNameChanged() {
    _draft.ruleName = _ruleNameController.text;
  }

  void _handleAuthorizationChanged() {
    if (mounted) _updateState(() {});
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
    _updateState(() {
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
      _updateState(() {
        _parserContext = null;
        _isLoadingContext = false;
        _contextError =
            'Tenant context unavailable: select a valid business to resolve locations, suppliers, and variants.';
      });
      return;
    }

    if (mounted) {
      _updateState(() {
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
        _updateState(() {
          _parserContext = null;
          _isLoadingContext = false;
          _contextError =
              'Rejected parser context: loaded tenant does not match active business.';
        });
        return;
      }
      _updateState(() {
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
      _updateState(() {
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
    _updateState(() {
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
              _updateState(() {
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
            _updateState(() {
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
                _updateState(() {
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
                              _updateState(() {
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
              _updateState(() => _isAdvancedOptionsOpen = !_isAdvancedOptionsOpen),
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
              _updateState(() {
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
              _updateState(() {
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
