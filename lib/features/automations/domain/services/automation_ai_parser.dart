import '../../../../core/business/current_business_service.dart';
import '../models/automation_action.dart';
import '../models/automation_rule.dart';
import '../models/rule_draft.dart';

enum AiParseStatus { ready, needsClarification, unsupported }

/// Explicit tenant-scoped entity reference passed to [AutomationAiParser].
///
/// Entities whose [businessId] does not match the active [AutomationParserContext]
/// or whose IDs are not valid UUIDs are ignored to enforce tenant isolation.
class AutomationTenantEntity {
  const AutomationTenantEntity({
    required this.id,
    required this.businessId,
    required this.name,
    this.aliases = const [],
    this.productId,
    this.sku,
  });

  final String id;
  final String businessId;
  final String name;
  final List<String> aliases;
  final String? productId;
  final String? sku;
}

/// Explicit tenant-scoped lookup context for [AutomationAiParser].
///
/// The parser resolves locations, suppliers, and product variants strictly from
/// this context and never falls back to hardcoded demo entities or invented UUIDs.
class AutomationParserContext {
  const AutomationParserContext({
    required this.businessId,
    this.locations = const [],
    this.suppliers = const [],
    this.variants = const [],
  });

  final String businessId;
  final List<AutomationTenantEntity> locations;
  final List<AutomationTenantEntity> suppliers;
  final List<AutomationTenantEntity> variants;

  bool get hasValidBusinessId => CurrentBusinessService.isValidUuid(businessId);

  List<AutomationTenantEntity> get scopedLocations =>
      _filterForTenant(locations);

  List<AutomationTenantEntity> get scopedSuppliers =>
      _filterForTenant(suppliers);

  List<AutomationTenantEntity> get scopedVariants => _filterForTenant(variants);

  List<AutomationTenantEntity> get foreignLocations =>
      _filterForeign(locations);

  List<AutomationTenantEntity> get foreignSuppliers =>
      _filterForeign(suppliers);

  List<AutomationTenantEntity> get foreignVariants => _filterForeign(variants);

  List<AutomationTenantEntity> _filterForTenant(
    List<AutomationTenantEntity> entities,
  ) {
    if (!hasValidBusinessId) return const [];
    return entities
        .where(
          (e) =>
              e.businessId == businessId &&
              CurrentBusinessService.isValidUuid(e.id) &&
              e.name.trim().isNotEmpty,
        )
        .toList(growable: false);
  }

  List<AutomationTenantEntity> _filterForeign(
    List<AutomationTenantEntity> entities,
  ) {
    return entities
        .where(
          (e) =>
              (!hasValidBusinessId || e.businessId != businessId) &&
              e.name.trim().isNotEmpty,
        )
        .toList(growable: false);
  }
}

class _EntityResolution {
  const _EntityResolution.none()
    : resolved = null,
      ambiguousCandidates = const [];

  const _EntityResolution.resolved(AutomationTenantEntity entity)
    : resolved = entity,
      ambiguousCandidates = const [];

  const _EntityResolution.ambiguous(List<AutomationTenantEntity> candidates)
    : resolved = null,
      ambiguousCandidates = candidates;

  final AutomationTenantEntity? resolved;
  final List<AutomationTenantEntity> ambiguousCandidates;

  bool get isResolved => resolved != null;
  bool get isAmbiguous => ambiguousCandidates.isNotEmpty;
}

class _NumericParseResult {
  const _NumericParseResult.missing() : value = null, invalidRaw = null;
  const _NumericParseResult.valid(this.value) : invalidRaw = null;
  const _NumericParseResult.invalid(this.invalidRaw) : value = null;

  final int? value;
  final String? invalidRaw;

  bool get isValid => value != null && value! > 0;
  bool get isInvalid => invalidRaw != null;
}

class AiParseResult {
  const AiParseResult({
    required this.status,
    required this.message,
    this.ruleDraft,
    this.clarificationQuestion,
    this.clarificationOptions,
    this.missingFields = const [],
  });

  final AiParseStatus status;
  final String message;
  final RuleDraft? ruleDraft;
  final String? clarificationQuestion;
  final List<String>? clarificationOptions;
  final List<String> missingFields;

  bool get isReady => status == AiParseStatus.ready;
  bool get needsClarification => status == AiParseStatus.needsClarification;
  bool get isUnsupported => status == AiParseStatus.unsupported;
}

/// Truthful AI Natural Language Parser for ThreadStock Automations.
///
/// Translates supported natural-language instruction forms into structured
/// [RuleDraft] contracts using ONLY explicitly supplied tenant-scoped entities.
/// Resolves extracted entity references against complete normalized names or
/// explicit aliases within their grammatical roles, validates complete numeric
/// expressions (rejecting grouped numbers, scientific notation, fractions, and
/// decimals rather than truncating prefixes), and never silently drops or
/// replaces unsupported notification/email actions.
class AutomationAiParser {
  const AutomationAiParser();

  static const AutomationAiParser instance = AutomationAiParser();

  static const Set<String> _genericProductSubjects = {
    'stock',
    'inventory',
    'item',
    'items',
    'product',
    'products',
    'sku',
    'skus',
    'any stock',
    'any inventory',
    'any item',
    'any items',
    'any product',
    'any products',
    'any sku',
    'any skus',
    'all stock',
    'all items',
    'all products',
    'all skus',
    'on hand stock',
    'available stock',
  };

  static const Set<String> _genericLocationPhrases = {
    'all locations',
    'every location',
    'any location',
    'all stores',
    'any store',
    'all warehouses',
    'any warehouse',
  };

  /// Parses user prompt into structured rule components using optional
  /// tenant-scoped [context].
  AiParseResult parse(String input, {AutomationParserContext? context}) {
    final text = input.trim();
    if (text.isEmpty) {
      return const AiParseResult(
        status: AiParseStatus.needsClarification,
        message: 'Please describe what you want to automate.',
        clarificationQuestion:
            'What business event or schedule should trigger this automation?',
        clarificationOptions: [
          'When stock falls below a threshold',
          'On a daily or weekly schedule',
          'When a sale is completed',
          'When a purchase order is received',
        ],
      );
    }

    final lower = text.toLowerCase();

    // Check 1: Explicitly unsupported external integrations / auto-execution requests
    if (lower.contains('uber') ||
        lower.contains('ola') ||
        lower.contains('swiggy') ||
        lower.contains('zomato') ||
        lower.contains('fedex truck') ||
        lower.contains('order a truck')) {
      return const AiParseResult(
        status: AiParseStatus.unsupported,
        message:
            'ThreadStock does not support Uber or external on-demand trucking carrier integrations in V1. Automations must use ThreadStock inventory, purchasing, or transfer operations.',
      );
    }

    if (lower.contains('auto-approve') ||
        lower.contains('auto approve') ||
        lower.contains('automatically pay') ||
        lower.contains('payout')) {
      return const AiParseResult(
        status: AiParseStatus.unsupported,
        message:
            'Consequential purchasing, inventory, and payout actions require explicit human approval and cannot be auto-approved or auto-executed.',
      );
    }

    // Check 2: Greeting / Message to owner (e.g. "say hi to owner", "greet owner")
    if (lower.contains('say hi') ||
        lower.contains('greet owner') ||
        lower.contains('message to owner') ||
        lower.contains('send hi') ||
        lower.contains('hello to owner')) {
      final draft = RuleDraft(
        ruleName: 'Owner Greeting',
        description:
            'Draft owner greeting message (owner notification channel is not supported for activation in this environment).',
        triggerType: AutomationTriggerType.scheduled,
        actions: const [
          AutomationAction(
            type: AutomationActionType.notifyOwner,
            message: 'Hi',
          ),
        ],
        autoCreateDraftPo: false,
        sendEmailNotification: false,
        logToAuditTrail: false,
      );

      return AiParseResult(
        status: AiParseStatus.needsClarification,
        message:
            'Drafted owner greeting ("Hi"). Note: owner notification delivery is unsupported in this environment. When should this happen?',
        ruleDraft: draft,
        clarificationQuestion: 'When should this message be sent?',
        clarificationOptions: const [
          'Run manually',
          'Daily at 09:00 AM',
          'Weekly on Monday at 09:00 AM',
          'When an event occurs',
        ],
        missingFields: const [
          'trigger_schedule',
          'unsupported_notification_channel',
        ],
      );
    }

    final hasValidContext = context != null && context.hasValidBusinessId;
    final scopedLocations = context?.scopedLocations ?? const [];
    final scopedSuppliers = context?.scopedSuppliers ?? const [];
    final scopedVariants = context?.scopedVariants ?? const [];
    final foreignLocations = context?.foreignLocations ?? const [];
    final foreignSuppliers = context?.foreignSuppliers ?? const [];
    final foreignVariants = context?.foreignVariants ?? const [];

    final isPoRequest =
        lower.contains('draft po') ||
        lower.contains('create a po') ||
        lower.contains('create po') ||
        lower.contains('purchase order') ||
        lower.contains('reorder') ||
        lower.contains('replenish');

    final isTransferRequest =
        lower.contains('transfer') || lower.contains('dispatch');

    final isAuditLogRequest =
        lower.contains('audit') ||
        lower.contains('log event') ||
        lower.contains('log to audit') ||
        lower.contains('record audit');

    final requestedUnsupported = _extractRequestedUnsupportedActions(
      lower: lower,
      originalText: text,
    );

    final isInventoryTrigger =
        lower.contains('stock') ||
        lower.contains('drops below') ||
        lower.contains('falls below') ||
        lower.contains('below') ||
        lower.contains('units');

    if (isTransferRequest) {
      return _parseTransferRequest(
        text: text,
        lower: lower,
        hasValidContext: hasValidContext,
        isAuditLogRequest: isAuditLogRequest,
        requestedUnsupported: requestedUnsupported,
        scopedLocations: scopedLocations,
        scopedVariants: scopedVariants,
        foreignLocations: foreignLocations,
        foreignVariants: foreignVariants,
      );
    }

    if (isInventoryTrigger) {
      return _parseInventoryThresholdRequest(
        text: text,
        lower: lower,
        hasValidContext: hasValidContext,
        isPoRequest: isPoRequest,
        isAuditLogRequest: isAuditLogRequest,
        requestedUnsupported: requestedUnsupported,
        scopedLocations: scopedLocations,
        scopedSuppliers: scopedSuppliers,
        scopedVariants: scopedVariants,
        foreignLocations: foreignLocations,
        foreignSuppliers: foreignSuppliers,
        foreignVariants: foreignVariants,
      );
    }

    if (requestedUnsupported.isNotEmpty) {
      final actions = <AutomationAction>[
        if (isAuditLogRequest)
          const AutomationAction(type: AutomationActionType.logAuditEvent),
        ...requestedUnsupported,
      ];
      final names = requestedUnsupported
          .map((a) => a.type.toDisplayName())
          .join(', ');
      final draft = RuleDraft(
        ruleName: text,
        description:
            'Draft preserving requested unsupported channel(s): $names.',
        triggerType: AutomationTriggerType.manualTest,
        actions: actions,
      );
      return AiParseResult(
        status: AiParseStatus.unsupported,
        message:
            'Requested action(s) are not supported in this environment: $names.',
        ruleDraft: draft,
        missingFields: const ['unsupported_notification_channel'],
      );
    }

    // Default: Generic request needing trigger clarification (safe empty defaults)
    return AiParseResult(
      status: AiParseStatus.needsClarification,
      message:
          'Could not resolve unambiguous trigger event from your description.',
      clarificationQuestion: 'What should trigger this automation?',
      clarificationOptions: const [
        'Stock drops below a threshold',
        'Run on a daily schedule',
        'When a purchase order is received',
        'When a customer sale is completed',
      ],
      ruleDraft: RuleDraft(ruleName: text),
    );
  }

  AiParseResult _parseInventoryThresholdRequest({
    required String text,
    required String lower,
    required bool hasValidContext,
    required bool isPoRequest,
    required bool isAuditLogRequest,
    required List<AutomationAction> requestedUnsupported,
    required List<AutomationTenantEntity> scopedLocations,
    required List<AutomationTenantEntity> scopedSuppliers,
    required List<AutomationTenantEntity> scopedVariants,
    required List<AutomationTenantEntity> foreignLocations,
    required List<AutomationTenantEntity> foreignSuppliers,
    required List<AutomationTenantEntity> foreignVariants,
  }) {
    final thresholdRes = _extractThreshold(text);
    final quantityRes = _extractPoQuantity(text);

    // Extract each grammatical role phrase explicitly and resolve ONLY exact
    // normalized name/alias matches within that role.
    final triggerProductPhrase = _extractTriggerProductPhrase(text);
    final actionProductPhrase = isPoRequest
        ? _extractPoActionProductPhrase(text)
        : null;
    final locationPhrase = _extractLocationPhrase(text);
    final supplierPhrase = _extractSupplierPhrase(text);

    final triggerVariantRes = _resolveExactEntity(
      triggerProductPhrase,
      scopedVariants,
    );
    final actionVariantRes = _resolveExactEntity(
      actionProductPhrase,
      scopedVariants,
    );
    final locationRes = _resolveExactEntity(locationPhrase, scopedLocations);
    final supplierRes = _resolveExactEntity(supplierPhrase, scopedSuppliers);

    final foreignTriggerVariantHit = _matchesExactEntity(
      triggerProductPhrase,
      foreignVariants,
    );
    final foreignActionVariantHit = _matchesExactEntity(
      actionProductPhrase,
      foreignVariants,
    );
    final foreignLocationHit = _matchesExactEntity(
      locationPhrase,
      foreignLocations,
    );
    final foreignSupplierHit = _matchesExactEntity(
      supplierPhrase,
      foreignSuppliers,
    );

    // Gate trigger product scope positively: must be either resolved in tenant
    // context OR positively recognized as explicit generic product scope.
    final hasExplicitGenericTriggerProduct =
        !foreignTriggerVariantHit &&
        triggerProductPhrase != null &&
        _genericProductSubjects.contains(_normalize(triggerProductPhrase));
    final unresolvedTriggerVariant =
        triggerVariantRes.isAmbiguous ||
        (!triggerVariantRes.isResolved && !hasExplicitGenericTriggerProduct);

    // Gate explicitly named action product independently: never silently ignore
    // or substitute the trigger variant for an unresolved action product.
    final hasExplicitGenericActionProduct =
        !foreignActionVariantHit &&
        actionProductPhrase != null &&
        _genericProductSubjects.contains(_normalize(actionProductPhrase));
    final unresolvedActionVariant =
        actionProductPhrase != null &&
        (actionVariantRes.isAmbiguous ||
            (!actionVariantRes.isResolved && !hasExplicitGenericActionProduct));

    final effectiveActionVariant = actionProductPhrase != null
        ? actionVariantRes.resolved
        : triggerVariantRes.resolved;
    final displayVariant = effectiveActionVariant ?? triggerVariantRes.resolved;

    // Gate location scope positively: must be either resolved in tenant context
    // OR positively recognized as explicit generic location scope.
    final hasExplicitGenericLocation =
        !foreignLocationHit &&
        locationPhrase != null &&
        _genericLocationPhrases.contains(_normalize(locationPhrase));
    final unresolvedLocation =
        locationRes.isAmbiguous ||
        (!locationRes.isResolved && !hasExplicitGenericLocation);

    final triggerConfig = <String, dynamic>{
      if (thresholdRes.isValid) 'threshold': thresholdRes.value!,
      if (locationRes.isResolved) ...{
        'location_id': locationRes.resolved!.id,
        'location_name': locationRes.resolved!.name,
      },
      if (triggerVariantRes.isResolved) ...{
        'variant_id': triggerVariantRes.resolved!.id,
        'product_name': triggerVariantRes.resolved!.name,
      },
    };

    final locationScope = locationRes.isResolved
        ? AutomationLocationScope(
            isAllLocations: false,
            locationIds: [locationRes.resolved!.id],
            locationNames: [locationRes.resolved!.name],
          )
        : AutomationLocationScope(isAllLocations: hasExplicitGenericLocation);

    if (isPoRequest) {
      final missingFields = <String>[];
      final clarificationOptions = <String>[];
      String? question;

      if (!hasValidContext) {
        missingFields.add('business_context');
      }
      if (!thresholdRes.isValid) {
        missingFields.add('threshold');
        if (thresholdRes.isInvalid) {
          question ??=
              'Threshold "${thresholdRes.invalidRaw}" must be a positive plain whole number.';
        }
      }
      if (triggerVariantRes.isAmbiguous) {
        missingFields.add('variant');
        question ??= 'Multiple products matched. Which variant should be used?';
        clarificationOptions.addAll(
          triggerVariantRes.ambiguousCandidates.map((e) => e.name),
        );
      } else if (actionVariantRes.isAmbiguous) {
        missingFields.add('variant');
        question ??=
            'Multiple action products matched. Which variant should the draft PO order?';
        clarificationOptions.addAll(
          actionVariantRes.ambiguousCandidates.map((e) => e.name),
        );
      } else if (unresolvedActionVariant) {
        missingFields.add('variant');
        question ??=
            'Could not resolve PO product "$actionProductPhrase" in the current tenant. Which product variant should be ordered?';
        if (scopedVariants.isNotEmpty) {
          clarificationOptions.addAll(scopedVariants.map((e) => e.name));
        }
      } else if (unresolvedTriggerVariant) {
        missingFields.add('variant');
        question ??=
            'Could not resolve product "${triggerProductPhrase ?? 'referenced product'}" in the current tenant. Which product variant should be monitored?';
        if (scopedVariants.isNotEmpty) {
          clarificationOptions.addAll(scopedVariants.map((e) => e.name));
        }
      }

      if (locationRes.isAmbiguous) {
        missingFields.add('location');
        question ??=
            'Multiple locations matched. Which location should be monitored?';
        clarificationOptions.addAll(
          locationRes.ambiguousCandidates.map((e) => e.name),
        );
      } else if (unresolvedLocation) {
        missingFields.add('location');
        question ??=
            'Could not resolve location "${locationPhrase ?? 'specified location'}" in the current tenant. Which location should be monitored?';
        if (clarificationOptions.isEmpty && scopedLocations.isNotEmpty) {
          clarificationOptions.addAll(scopedLocations.map((e) => e.name));
        }
      }

      if (supplierRes.isAmbiguous) {
        missingFields.add('supplier');
        question ??=
            'Multiple suppliers matched. Which supplier should the draft PO target?';
        clarificationOptions.addAll(
          supplierRes.ambiguousCandidates.map((e) => e.name),
        );
      } else if (!supplierRes.isResolved ||
          (foreignSupplierHit && !supplierRes.isResolved)) {
        missingFields.add('supplier');
        question ??=
            'Which tenant supplier should the draft PO be created for?';
        if (clarificationOptions.isEmpty && scopedSuppliers.isNotEmpty) {
          clarificationOptions.addAll(scopedSuppliers.map((e) => e.name));
        }
      }

      if (!quantityRes.isValid) {
        missingFields.add('quantity');
        if (quantityRes.isInvalid) {
          question ??=
              'Quantity "${quantityRes.invalidRaw}" must be a positive plain whole number.';
        } else {
          question ??=
              'What replenishment quantity should be used for the draft PO?';
        }
      }

      final poAction = AutomationAction(
        type: AutomationActionType.createDraftPurchaseOrder,
        supplierId: supplierRes.resolved?.id,
        supplierName: supplierRes.resolved?.name,
        quantityUnits: quantityRes.isValid ? quantityRes.value : null,
        variantId: effectiveActionVariant?.id,
        variantName: effectiveActionVariant?.name,
        destinationLocationId: locationRes.resolved?.id,
        destinationLocationName: locationRes.resolved?.name,
      );

      final actions = <AutomationAction>[
        poAction,
        if (isAuditLogRequest)
          const AutomationAction(type: AutomationActionType.logAuditEvent),
        ...requestedUnsupported,
      ];

      final draft = RuleDraft(
        ruleName:
            'Draft PO Replenishment${displayVariant != null ? ': ${displayVariant.name}' : ''}',
        description: thresholdRes.isValid
            ? 'Drafts a Purchase Order for manager approval when stock drops below ${thresholdRes.value} units.'
            : 'Drafts a Purchase Order for manager approval on low stock.',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        triggerConfig: triggerConfig,
        locationScope: locationScope,
        actions: actions,
      );

      if (requestedUnsupported.isNotEmpty) {
        final unsupportedNames = requestedUnsupported
            .map((a) => a.type.toDisplayName())
            .join(', ');
        return AiParseResult(
          status: AiParseStatus.unsupported,
          message:
              'Preserved draft PO and requested unsupported channel(s) ($unsupportedNames). Combined rule cannot be marked ready in this environment.',
          ruleDraft: draft,
          clarificationQuestion: question,
          clarificationOptions: clarificationOptions.isNotEmpty
              ? clarificationOptions
              : null,
          missingFields: [...missingFields, 'unsupported_notification_channel'],
        );
      }

      if (missingFields.isNotEmpty) {
        return AiParseResult(
          status: AiParseStatus.needsClarification,
          message:
              'Additional tenant details are required before this draft PO rule is ready (${missingFields.join(', ')}).',
          ruleDraft: draft,
          clarificationQuestion:
              question ??
              'Please specify the missing details (${missingFields.join(', ')}).',
          clarificationOptions: clarificationOptions.isNotEmpty
              ? clarificationOptions
              : null,
          missingFields: missingFields,
        );
      }

      return AiParseResult(
        status: AiParseStatus.ready,
        message:
            'Configured draft PO replenishment rule for supplier ${supplierRes.resolved!.name} (${quantityRes.value} units; requires human approval).',
        ruleDraft: draft,
      );
    }

    // Audit-log request (either standalone or combined with unsupported notification/email)
    if (isAuditLogRequest) {
      final missingFields = <String>[];
      final clarificationOptions = <String>[];
      String? question;

      if (!hasValidContext) {
        missingFields.add('business_context');
      }
      if (!thresholdRes.isValid) {
        missingFields.add('threshold');
        question ??= thresholdRes.isInvalid
            ? 'Threshold "${thresholdRes.invalidRaw}" must be a positive plain whole number.'
            : 'What stock threshold should trigger the audit log?';
      }
      if (triggerVariantRes.isAmbiguous) {
        missingFields.add('variant');
        question ??=
            'Multiple products matched. Which variant should be monitored?';
        clarificationOptions.addAll(
          triggerVariantRes.ambiguousCandidates.map((e) => e.name),
        );
      } else if (unresolvedTriggerVariant) {
        missingFields.add('variant');
        question ??=
            'Could not resolve product "${triggerProductPhrase ?? 'referenced product'}" in the current tenant.';
        if (scopedVariants.isNotEmpty) {
          clarificationOptions.addAll(scopedVariants.map((e) => e.name));
        }
      }
      if (locationRes.isAmbiguous) {
        missingFields.add('location');
        question ??=
            'Multiple locations matched. Which location should be monitored?';
        clarificationOptions.addAll(
          locationRes.ambiguousCandidates.map((e) => e.name),
        );
      } else if (unresolvedLocation) {
        missingFields.add('location');
        question ??=
            'Could not resolve location "${locationPhrase ?? 'specified location'}" in the current tenant.';
        if (clarificationOptions.isEmpty && scopedLocations.isNotEmpty) {
          clarificationOptions.addAll(scopedLocations.map((e) => e.name));
        }
      }

      final actions = <AutomationAction>[
        const AutomationAction(type: AutomationActionType.logAuditEvent),
        ...requestedUnsupported,
      ];

      final draft = RuleDraft(
        ruleName:
            'Low Stock Audit Log${triggerVariantRes.isResolved ? ': ${triggerVariantRes.resolved!.name}' : ''}',
        description: thresholdRes.isValid
            ? 'Records an immutable audit entry when stock drops below ${thresholdRes.value} units.'
            : 'Records an immutable audit entry on low stock.',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        triggerConfig: triggerConfig,
        locationScope: locationScope,
        actions: actions,
      );

      if (requestedUnsupported.isNotEmpty) {
        final unsupportedNames = requestedUnsupported
            .map((a) => a.type.toDisplayName())
            .join(', ');
        return AiParseResult(
          status: AiParseStatus.unsupported,
          message:
              'Preserved audit logging and requested unsupported channel(s) ($unsupportedNames). Combined rule cannot be marked ready in this environment.',
          ruleDraft: draft,
          clarificationQuestion: question,
          clarificationOptions: clarificationOptions.isNotEmpty
              ? clarificationOptions
              : null,
          missingFields: [...missingFields, 'unsupported_notification_channel'],
        );
      }

      if (missingFields.isNotEmpty) {
        return AiParseResult(
          status: AiParseStatus.needsClarification,
          message:
              'Clarification required before activating audit-log rule (${missingFields.join(', ')}).',
          ruleDraft: draft,
          clarificationQuestion:
              question ??
              'Please specify the missing details (${missingFields.join(', ')}).',
          clarificationOptions: clarificationOptions.isNotEmpty
              ? clarificationOptions
              : null,
          missingFields: missingFields,
        );
      }

      return AiParseResult(
        status: AiParseStatus.ready,
        message: 'Configured low-stock audit logging rule.',
        ruleDraft: draft,
      );
    }

    // Notification / email-only low-stock alert — explicitly unsupported
    if (requestedUnsupported.isNotEmpty) {
      final actions = requestedUnsupported
          .map(
            (a) => AutomationAction(
              type: a.type,
              message: thresholdRes.isValid
                  ? 'Stock has fallen below ${thresholdRes.value} units.'
                  : 'Stock threshold reached.',
            ),
          )
          .toList(growable: false);

      final draft = RuleDraft(
        ruleName:
            'Low Stock Alert${triggerVariantRes.isResolved ? ': ${triggerVariantRes.resolved!.name}' : ''}',
        description:
            'Draft containing unsupported ${actions.map((a) => a.type.toDbString()).join(', ')} action.',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        triggerConfig: triggerConfig,
        locationScope: locationScope,
        actions: actions,
      );

      return AiParseResult(
        status: AiParseStatus.unsupported,
        message:
            'Action "${actions.first.type.toDisplayName()}" is not supported in this environment. The requested action was preserved in the draft without replacing it with an audit log.',
        ruleDraft: draft,
        missingFields: [
          if (!thresholdRes.isValid) 'threshold',
          if (unresolvedTriggerVariant) 'variant',
          if (unresolvedLocation) 'location',
          'unsupported_notification_channel',
        ],
      );
    }

    // Inventory threshold mentioned without an explicit action
    final missingFields = <String>[
      if (!hasValidContext) 'business_context',
      if (!thresholdRes.isValid) 'threshold',
      if (unresolvedTriggerVariant) 'variant',
      if (unresolvedLocation) 'location',
      'action',
    ];
    return AiParseResult(
      status: AiParseStatus.needsClarification,
      message:
          'Identified a low-stock trigger, but no supported action was specified.',
      clarificationQuestion:
          'Which supported action should run when triggered?',
      clarificationOptions: const [
        'Log to compliance audit trail',
        'Create a draft Purchase Order (requires approval)',
        'Create a draft stock transfer (requires review)',
      ],
      missingFields: missingFields,
      ruleDraft: RuleDraft(
        ruleName: 'Low Stock Automation Draft',
        triggerType: AutomationTriggerType.inventoryBelowThreshold,
        triggerConfig: triggerConfig,
        locationScope: locationScope,
      ),
    );
  }

  AiParseResult _parseTransferRequest({
    required String text,
    required String lower,
    required bool hasValidContext,
    required bool isAuditLogRequest,
    required List<AutomationAction> requestedUnsupported,
    required List<AutomationTenantEntity> scopedLocations,
    required List<AutomationTenantEntity> scopedVariants,
    required List<AutomationTenantEntity> foreignLocations,
    required List<AutomationTenantEntity> foreignVariants,
  }) {
    final thresholdRes = _extractThreshold(text);
    final quantityRes = _extractTransferQuantity(text);

    // Determine whether the user explicitly specified a supported trigger.
    final hasThresholdTrigger =
        thresholdRes.isValid ||
        thresholdRes.isInvalid ||
        lower.contains('drops below') ||
        lower.contains('falls below') ||
        lower.contains('below');
    final hasOutOfStockTrigger =
        lower.contains('out of stock') || lower.contains('reaches 0');
    final hasManualTrigger =
        lower.contains('manual') || lower.contains('manually');

    final bool hasExplicitTrigger;
    final AutomationTriggerType triggerType;
    if (hasThresholdTrigger) {
      hasExplicitTrigger = true;
      triggerType = AutomationTriggerType.inventoryBelowThreshold;
    } else if (hasOutOfStockTrigger) {
      hasExplicitTrigger = true;
      triggerType = AutomationTriggerType.inventoryOutOfStock;
    } else if (hasManualTrigger) {
      hasExplicitTrigger = true;
      triggerType = AutomationTriggerType.manualTest;
    } else {
      // Do NOT invent inventoryBelowThreshold when no trigger was specified.
      hasExplicitTrigger = false;
      triggerType = AutomationTriggerType.manualTest;
    }

    final fromToMatch = RegExp(
      r'\bfrom\s+(.+?)\s+to\s+(.+?)(?=\s*(?:,|\.|;|and\s+(?:notify\b|email\b|alert\b|log\b)|$))',
      caseSensitive: false,
    ).firstMatch(text);

    final sourcePhrase = fromToMatch?.group(1)?.trim();
    final destPhrase = fromToMatch?.group(2)?.trim();

    final sourceRes = _resolveExactEntity(sourcePhrase, scopedLocations);
    final destRes = _resolveExactEntity(destPhrase, scopedLocations);

    // Resolve trigger location scope separately from transfer source/destination.
    final isInventoryTriggerType =
        triggerType == AutomationTriggerType.inventoryBelowThreshold ||
        triggerType == AutomationTriggerType.inventoryOutOfStock;
    final triggerLocationPhrase = _extractLocationPhrase(text);
    final triggerLocationRes = _resolveExactEntity(
      triggerLocationPhrase,
      scopedLocations,
    );
    final foreignTriggerLocHit = _matchesExactEntity(
      triggerLocationPhrase,
      foreignLocations,
    );
    final hasExplicitGenericTriggerLoc =
        !foreignTriggerLocHit &&
        triggerLocationPhrase != null &&
        _genericLocationPhrases.contains(_normalize(triggerLocationPhrase));
    final unresolvedTriggerLocation =
        triggerLocationRes.isAmbiguous ||
        (triggerLocationPhrase != null &&
            !triggerLocationRes.isResolved &&
            !hasExplicitGenericTriggerLoc) ||
        (isInventoryTriggerType &&
            !triggerLocationRes.isResolved &&
            !hasExplicitGenericTriggerLoc);

    // Extract trigger product and action product independently so an unresolved
    // trigger or transfer product is never ignored or substituted by the other.
    final triggerProductPhrase = _extractTriggerProductPhrase(text);
    final actionProductPhrase = _extractTransferActionProductPhrase(text);

    final triggerVariantRes = _resolveExactEntity(
      triggerProductPhrase,
      scopedVariants,
    );
    final actionVariantRes = _resolveExactEntity(
      actionProductPhrase,
      scopedVariants,
    );

    final foreignTriggerVariantHit = _matchesExactEntity(
      triggerProductPhrase,
      foreignVariants,
    );
    final foreignActionVariantHit = _matchesExactEntity(
      actionProductPhrase,
      foreignVariants,
    );

    final hasExplicitGenericTriggerProduct =
        !foreignTriggerVariantHit &&
        triggerProductPhrase != null &&
        _genericProductSubjects.contains(_normalize(triggerProductPhrase));
    final hasExplicitGenericActionProduct =
        !foreignActionVariantHit &&
        actionProductPhrase != null &&
        _genericProductSubjects.contains(_normalize(actionProductPhrase));

    // Centralized readiness guard: inventory triggers MUST positively validate
    // trigger product scope (never falling back to the action variant).
    final unresolvedTriggerVariant = isInventoryTriggerType
        ? (triggerVariantRes.isAmbiguous ||
              (!triggerVariantRes.isResolved &&
                  !hasExplicitGenericTriggerProduct))
        : (triggerProductPhrase != null &&
              (triggerVariantRes.isAmbiguous ||
                  (!triggerVariantRes.isResolved &&
                      !hasExplicitGenericTriggerProduct)));
    final unresolvedActionVariant =
        actionProductPhrase != null &&
        (actionVariantRes.isAmbiguous ||
            (!actionVariantRes.isResolved && !hasExplicitGenericActionProduct));
    final noRecognizedProductScope =
        triggerProductPhrase == null && actionProductPhrase == null;

    final effectiveActionVariant = actionProductPhrase != null
        ? actionVariantRes.resolved
        : triggerVariantRes.resolved;
    final effectiveTriggerVariant = isInventoryTriggerType
        ? triggerVariantRes.resolved
        : (triggerProductPhrase != null
              ? triggerVariantRes.resolved
              : actionVariantRes.resolved);
    final displayVariant = effectiveActionVariant ?? effectiveTriggerVariant;

    final missingFields = <String>[];
    final clarificationOptions = <String>[];
    String? question;

    if (!hasValidContext) {
      missingFields.add('business_context');
    }
    if (!hasExplicitTrigger) {
      missingFields.add('trigger');
      question ??=
          'What business event or threshold should trigger this stock transfer?';
    } else if (triggerType == AutomationTriggerType.inventoryBelowThreshold &&
        !thresholdRes.isValid) {
      missingFields.add('threshold');
      question ??= thresholdRes.isInvalid
          ? 'Threshold "${thresholdRes.invalidRaw}" must be a positive plain whole number.'
          : 'What stock threshold should trigger this stock transfer?';
    }

    if (actionVariantRes.isAmbiguous) {
      missingFields.add('variant');
      question ??=
          'Multiple transfer products matched. Which variant should be transferred?';
      clarificationOptions.addAll(
        actionVariantRes.ambiguousCandidates.map((e) => e.name),
      );
    } else if (triggerVariantRes.isAmbiguous) {
      missingFields.add('variant');
      question ??=
          'Multiple trigger products matched. Which variant should be monitored?';
      clarificationOptions.addAll(
        triggerVariantRes.ambiguousCandidates.map((e) => e.name),
      );
    } else if (unresolvedActionVariant) {
      missingFields.add('variant');
      question ??=
          'Could not resolve transfer product "$actionProductPhrase" in the current tenant.';
      if (clarificationOptions.isEmpty && scopedVariants.isNotEmpty) {
        clarificationOptions.addAll(scopedVariants.map((e) => e.name));
      }
    } else if (unresolvedTriggerVariant || noRecognizedProductScope) {
      missingFields.add('variant');
      question ??=
          'Could not resolve product "${triggerProductPhrase ?? 'referenced product'}" in the current tenant.';
      if (clarificationOptions.isEmpty && scopedVariants.isNotEmpty) {
        clarificationOptions.addAll(scopedVariants.map((e) => e.name));
      }
    }

    if (unresolvedTriggerLocation) {
      missingFields.add('location');
      question ??=
          'Could not resolve monitored location "$triggerLocationPhrase" in the current tenant.';
    }

    if (sourceRes.isAmbiguous) {
      missingFields.add('source_location');
      question ??=
          'Multiple source locations matched. Which one should be used?';
      clarificationOptions.addAll(
        sourceRes.ambiguousCandidates.map((e) => e.name),
      );
    } else if (!sourceRes.isResolved) {
      missingFields.add('source_location');
      question ??=
          'Which tenant source location should the draft transfer pull from?';
      if (clarificationOptions.isEmpty && scopedLocations.isNotEmpty) {
        clarificationOptions.addAll(scopedLocations.map((e) => e.name));
      }
    }

    if (destRes.isAmbiguous) {
      missingFields.add('destination_location');
      question ??=
          'Multiple destination locations matched. Which one should be used?';
      clarificationOptions.addAll(
        destRes.ambiguousCandidates.map((e) => e.name),
      );
    } else if (!destRes.isResolved) {
      missingFields.add('destination_location');
      question ??=
          'Which tenant destination location should receive the draft transfer?';
      if (clarificationOptions.isEmpty && scopedLocations.isNotEmpty) {
        clarificationOptions.addAll(scopedLocations.map((e) => e.name));
      }
    }

    if (sourceRes.isResolved &&
        destRes.isResolved &&
        sourceRes.resolved!.id == destRes.resolved!.id) {
      missingFields.add('destination_location');
      question =
          'Source and destination locations must be different. Please select distinct tenant locations.';
    }

    if (!quantityRes.isValid) {
      missingFields.add('quantity');
      question ??= quantityRes.isInvalid
          ? 'Quantity "${quantityRes.invalidRaw}" must be a positive plain whole number.'
          : 'How many units should be included in the draft transfer?';
    }

    // Keep trigger scope strictly separate from transfer source/destination:
    // never replace explicit "all locations" with destination location.
    final triggerConfig = <String, dynamic>{
      if (thresholdRes.isValid) 'threshold': thresholdRes.value!,
      if (triggerLocationRes.isResolved) ...{
        'location_id': triggerLocationRes.resolved!.id,
        'location_name': triggerLocationRes.resolved!.name,
      },
      if (effectiveTriggerVariant != null) ...{
        'variant_id': effectiveTriggerVariant.id,
        'product_name': effectiveTriggerVariant.name,
      },
    };

    final locationScope = triggerLocationRes.isResolved
        ? AutomationLocationScope(
            isAllLocations: false,
            locationIds: [triggerLocationRes.resolved!.id],
            locationNames: [triggerLocationRes.resolved!.name],
          )
        : AutomationLocationScope(isAllLocations: hasExplicitGenericTriggerLoc);

    final transferAction = AutomationAction(
      type: AutomationActionType.createDraftTransfer,
      sourceLocationId: sourceRes.resolved?.id,
      sourceLocationName: sourceRes.resolved?.name,
      destinationLocationId: destRes.resolved?.id,
      destinationLocationName: destRes.resolved?.name,
      variantId: effectiveActionVariant?.id,
      variantName: effectiveActionVariant?.name,
      quantityUnits: quantityRes.isValid ? quantityRes.value : null,
    );

    final actions = <AutomationAction>[
      transferAction,
      if (isAuditLogRequest)
        const AutomationAction(type: AutomationActionType.logAuditEvent),
      ...requestedUnsupported,
    ];

    final draft = RuleDraft(
      ruleName:
          'Inter-Location Stock Rebalance${displayVariant != null ? ': ${displayVariant.name}' : ''}',
      description: 'Drafts a stock transfer for review to rebalance inventory.',
      triggerType: triggerType,
      triggerConfig: triggerConfig,
      locationScope: locationScope,
      actions: actions,
    );

    if (requestedUnsupported.isNotEmpty) {
      final unsupportedNames = requestedUnsupported
          .map((a) => a.type.toDisplayName())
          .join(', ');
      return AiParseResult(
        status: AiParseStatus.unsupported,
        message:
            'Preserved draft transfer and requested unsupported channel(s) ($unsupportedNames). Combined rule cannot be marked ready in this environment.',
        ruleDraft: draft,
        clarificationQuestion: question,
        clarificationOptions: clarificationOptions.isNotEmpty
            ? clarificationOptions
            : null,
        missingFields: [...missingFields, 'unsupported_notification_channel'],
      );
    }

    if (missingFields.isNotEmpty) {
      return AiParseResult(
        status: AiParseStatus.needsClarification,
        message:
            'Transfer rule is incomplete and requires clarification (${missingFields.join(', ')}).',
        ruleDraft: draft,
        clarificationQuestion: question,
        clarificationOptions: clarificationOptions.isNotEmpty
            ? clarificationOptions
            : null,
        missingFields: missingFields,
      );
    }

    return AiParseResult(
      status: AiParseStatus.ready,
      message:
          'Configured draft stock transfer for ${quantityRes.value} units from ${sourceRes.resolved!.name} to ${destRes.resolved!.name} (requires review).',
      ruleDraft: draft,
    );
  }

  List<AutomationAction> _extractRequestedUnsupportedActions({
    required String lower,
    required String originalText,
  }) {
    final actions = <AutomationAction>[];
    final targetsOwner = lower.contains('owner');

    if (lower.contains('email')) {
      actions.add(
        AutomationAction(
          type: targetsOwner
              ? AutomationActionType.emailOwner
              : AutomationActionType.emailUser,
          message: originalText,
        ),
      );
    }
    if (lower.contains('notify') ||
        lower.contains('alert') ||
        lower.contains('message')) {
      actions.add(
        AutomationAction(
          type: targetsOwner
              ? AutomationActionType.notifyOwner
              : AutomationActionType.notifyUser,
          message: originalText,
        ),
      );
    }
    return actions;
  }

  /// Validates a complete numeric token after stripping only ordinary trailing
  /// sentence punctuation (`,`, `.`, `;`, `:`, `!`, `?`, `)`, `]`).
  ///
  /// Strictly accepts positive plain integers (`^\d+$`, > 0). Grouped numbers
  /// (`1,000`), scientific notation (`1e3`), fractions (`1/2`), decimals
  /// (`8.5`), zero, and negatives are rejected as invalid so no numeric prefix
  /// is ever silently accepted.
  static _NumericParseResult _parseCompletePlainPositiveInteger(String raw) {
    final cleaned = raw.trim().replaceFirst(RegExp(r'[.,;:!?)\]]+$'), '');
    if (RegExp(r'^\d+$').hasMatch(cleaned)) {
      final parsed = int.tryParse(cleaned);
      if (parsed != null && parsed > 0) {
        return _NumericParseResult.valid(parsed);
      }
    }
    return _NumericParseResult.invalid(cleaned.isEmpty ? raw.trim() : cleaned);
  }

  static _NumericParseResult _extractThreshold(String text) {
    final match = RegExp(
      r'(?:drops?\s+below|falls?\s+below|below|<|under)\s+([+-]?\d[^\s]*)',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return const _NumericParseResult.missing();
    return _parseCompletePlainPositiveInteger(match.group(1)!);
  }

  static _NumericParseResult _extractPoQuantity(String text) {
    final match = RegExp(
      r'(?:for|quantity of|qty|order)\s+([+-]?\d[^\s]*)',
      caseSensitive: false,
    ).firstMatch(text);
    if (match == null) return const _NumericParseResult.missing();
    return _parseCompletePlainPositiveInteger(match.group(1)!);
  }

  static _NumericParseResult _extractTransferQuantity(String text) {
    final direct = RegExp(
      r'(?:transfer|dispatch|move)\s+([+-]?\d[^\s]*)',
      caseSensitive: false,
    ).firstMatch(text);
    if (direct != null) {
      return _parseCompletePlainPositiveInteger(direct.group(1)!);
    }
    final generic = RegExp(
      r'(?:for|quantity of|qty)\s+([+-]?\d[^\s]*)',
      caseSensitive: false,
    ).firstMatch(text);
    if (generic != null) {
      return _parseCompletePlainPositiveInteger(generic.group(1)!);
    }
    return const _NumericParseResult.missing();
  }

  /// Extracts the trigger product subject phrase from recognized threshold or
  /// out-of-stock trigger clauses.
  static String? _extractTriggerProductPhrase(String text) {
    final triggerSubject = RegExp(
      r'\b(?:when|if|whenever)\s+(.+?)\s+(?:drops?\s+below|falls?\s+below|is\s+below|reaches?\s+below|<|is\s+out\s+of\s+stock|goes?\s+out\s+of\s+stock|runs?\s+out\s+of\s+stock|reaches?\s+0|hits?\s+0)',
      caseSensitive: false,
    ).firstMatch(text);
    if (triggerSubject != null) {
      final raw = triggerSubject.group(1)!.trim();
      if (raw.isNotEmpty) return raw;
    }
    return null;
  }

  /// Extracts an explicitly named transfer action product phrase (e.g.
  /// `"transfer 12 units of <X> from ..."` or `"transfer <X> from ..."`).
  static String? _extractTransferActionProductPhrase(String text) {
    final unitsOfSubject = RegExp(
      r'\bunits?\s+of\s+(.+?)(?=\s+(?:from\b|to\b|at\b|in\b|when\b|if\b|and\s+(?:notify\b|email\b|alert\b|log\b))|[,.;]|$)',
      caseSensitive: false,
    ).firstMatch(text);
    if (unitsOfSubject != null) {
      final raw = unitsOfSubject.group(1)!.trim();
      if (raw.isNotEmpty) return raw;
    }

    final transferSubject = RegExp(
      r'\b(?:transfer|dispatch|move)\s+(?:[+-]?\d[^\s]*\s+units?\s+of\s+)?(.+?)\s+from\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (transferSubject != null) {
      final raw = transferSubject.group(1)!.trim();
      if (raw.isNotEmpty &&
          !RegExp(
            r'^[+-]?\d[^\s]*(?:\s+units?)?$',
            caseSensitive: false,
          ).hasMatch(raw)) {
        return raw;
      }
    }

    return null;
  }

  /// Extracts an explicitly named PO action product phrase (e.g.
  /// `"create a draft PO for 25 units of <X> from ..."` or
  /// `"create a draft PO for 25 <X> from ..."`).
  static String? _extractPoActionProductPhrase(String text) {
    final unitsOfSubject = RegExp(
      r'\bunits?\s+of\s+(.+?)(?=\s+(?:from\b|to\b|at\b|in\b|when\b|if\b|and\s+(?:notify\b|email\b|alert\b|log\b))|[,.;]|$)',
      caseSensitive: false,
    ).firstMatch(text);
    if (unitsOfSubject != null) {
      final raw = unitsOfSubject.group(1)!.trim();
      if (raw.isNotEmpty) return raw;
    }

    final poSubject = RegExp(
      r'\b(?:draft\s+po|purchase\s+order|create\s+(?:a\s+)?po|reorder|replenish|order)\s+(?:for\s+)?(?:[+-]?\d[^\s]*\s+(?:units?\s+(?:of\s+)?)?)?(.+?)\s+from\b',
      caseSensitive: false,
    ).firstMatch(text);
    if (poSubject != null) {
      final raw = poSubject.group(1)!.trim();
      if (raw.isNotEmpty &&
          !RegExp(
            r'^(?:[+-]?\d[^\s]*(?:\s+units?)?|units?)$',
            caseSensitive: false,
          ).hasMatch(raw)) {
        return raw;
      }
    }

    return null;
  }

  /// Extracts the complete location phrase from `"at <location>"` or `"in <location>"`.
  static String? _extractLocationPhrase(String text) {
    final matches = RegExp(
      r'\b(?:at|in)\s+([^,.;]+?)(?=\s*(?:,|\.|;|create\b|draft\b|log\b|record\b|notify\b|email\b|alert\b|transfer\b|dispatch\b|from\b|to\b|for\s+[+-]?\d|and\b|$))',
      caseSensitive: false,
    ).allMatches(text);

    for (final match in matches) {
      final raw = match.group(1)!.trim();
      final norm = _normalize(raw);
      if (norm.isEmpty) continue;
      if (RegExp(r'^\d{1,2}(?:\s*\d{2})?(?:\s*(?:am|pm))?$').hasMatch(norm)) {
        continue; // Clock time, not a location
      }
      if (norm == 'v1' || norm == 'this environment' || norm == 'audit trail') {
        continue;
      }
      return raw;
    }
    return null;
  }

  /// Extracts the complete supplier phrase from `"from <supplier>"` in PO requests.
  static String? _extractSupplierPhrase(String text) {
    final match = RegExp(
      r'\bfrom\s+([^,.;]+?)(?=\s*(?:,|\.|;|and\s+(?:notify\b|email\b|alert\b|log\b)|to\b|at\b|when\b|if\b|$))',
      caseSensitive: false,
    ).firstMatch(text);
    final raw = match?.group(1)?.trim();
    return (raw != null && raw.isNotEmpty) ? raw : null;
  }

  /// Resolves [phrase] strictly against complete normalized names or explicit
  /// aliases within [scopedEntities]. Never matches a shorter catalog name
  /// contained inside a longer unknown reference.
  _EntityResolution _resolveExactEntity(
    String? phrase,
    List<AutomationTenantEntity> scopedEntities,
  ) {
    if (phrase == null || scopedEntities.isEmpty) {
      return const _EntityResolution.none();
    }
    final normalizedPhrase = _normalize(phrase);
    if (normalizedPhrase.isEmpty) return const _EntityResolution.none();

    final matches = <AutomationTenantEntity>[];
    for (final entity in scopedEntities) {
      final candidates = <String>[entity.name, ...entity.aliases];
      final exactHit = candidates.any(
        (raw) => _normalize(raw) == normalizedPhrase,
      );
      if (exactHit) {
        matches.add(entity);
      }
    }

    if (matches.isEmpty) return const _EntityResolution.none();
    if (matches.length == 1) return _EntityResolution.resolved(matches.single);
    return _EntityResolution.ambiguous(matches);
  }

  bool _matchesExactEntity(
    String? phrase,
    List<AutomationTenantEntity> entities,
  ) {
    if (phrase == null || entities.isEmpty) return false;
    final normalizedPhrase = _normalize(phrase);
    if (normalizedPhrase.isEmpty) return false;
    for (final entity in entities) {
      final candidates = <String>[entity.name, ...entity.aliases];
      if (candidates.any((raw) => _normalize(raw) == normalizedPhrase)) {
        return true;
      }
    }
    return false;
  }

  static String _normalize(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }
}
