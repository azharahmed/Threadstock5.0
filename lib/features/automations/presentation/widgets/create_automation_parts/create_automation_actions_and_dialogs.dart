// ignore_for_file: deprecated_member_use, use_build_context_synchronously
part of '../create_automation_view.dart';

extension _CreateAutomationActionsAndDialogs on _CreateAutomationViewState {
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

    _updateState(() {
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

    _updateState(() => _isPreviewing = true);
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
        _updateState(() => _isPreviewing = false);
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

    _updateState(() => _isSavingDraft = true);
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
        _updateState(() => _isSavingDraft = false);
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

    _updateState(() => _isActivating = true);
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
        _updateState(() => _isActivating = false);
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
}
