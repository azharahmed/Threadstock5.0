import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/automations/data/automation_template_registry.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/models/rule_draft.dart';
import 'package:threadstock/features/automations/domain/services/automation_ai_parser.dart';

void main() {
  const bizA = '11111111-1111-4111-8111-111111111111';
  const bizB = '22222222-2222-4222-8222-222222222222';

  const locWarehouseA = 'aaaaaaaa-1111-4111-8111-111111111111';
  const locBoutiqueA1 = 'aaaaaaaa-2222-4111-8111-111111111111';
  const locBoutiqueA2 = 'aaaaaaaa-3333-4111-8111-111111111111';
  const locForeignB = 'aaaaaaaa-9999-4222-8222-222222222222';

  const supAlphaA = 'bbbbbbbb-1111-4111-8111-111111111111';
  const supAlphaDupA = 'bbbbbbbb-2222-4111-8111-111111111111';
  const supForeignB = 'bbbbbbbb-9999-4222-8222-222222222222';

  const varShirtRedA = 'cccccccc-1111-4111-8111-111111111111';
  const varShirtBlueA = 'cccccccc-2222-4111-8111-111111111111';
  const varForeignB = 'cccccccc-9999-4222-8222-222222222222';

  const parser = AutomationAiParser.instance;

  const tenantAContext = AutomationParserContext(
    businessId: bizA,
    locations: [
      AutomationTenantEntity(
        id: locWarehouseA,
        businessId: bizA,
        name: 'North Warehouse',
      ),
      AutomationTenantEntity(
        id: locBoutiqueA1,
        businessId: bizA,
        name: 'SoHo Boutique',
      ),
    ],
    suppliers: [
      AutomationTenantEntity(
        id: supAlphaA,
        businessId: bizA,
        name: 'Alpha Looms',
      ),
    ],
    variants: [
      AutomationTenantEntity(
        id: varShirtRedA,
        businessId: bizA,
        name: 'Silk Shirt Red / S',
      ),
    ],
  );

  group(
    'Module 10 Stage 1 Slice 2 — Template Registry Capability Truthfulness',
    () {
      test(
        'distinguishes supported, incomplete, and unsupported-channel templates honestly',
        () {
          final auditLogTemplate = AutomationTemplateRegistry.getById(
            'low_stock_audit_log',
          )!;
          expect(
            auditLogTemplate.readiness,
            AutomationTemplateReadiness.readyToActivate,
          );
          expect(auditLogTemplate.isReadyToActivate, isTrue);
          expect(auditLogTemplate.hasUnsupportedActions, isFalse);
          expect(auditLogTemplate.requiredEntityFields, isEmpty);
          expect(
            auditLogTemplate.ruleDraft
                .toAutomationRule(businessId: bizA)
                .validateForActivation(),
            isEmpty,
          );

          for (final id in [
            'low_stock_alert',
            'out_of_stock_alert',
            'daily_inventory_summary',
            'po_received_notification',
          ]) {
            final tmpl = AutomationTemplateRegistry.getById(id)!;
            expect(
              tmpl.hasUnsupportedActions,
              isTrue,
              reason: '$id should report unsupported actions',
            );
            expect(
              tmpl.readiness,
              AutomationTemplateReadiness.containsUnsupportedActions,
              reason: '$id readiness must be containsUnsupportedActions',
            );
            expect(
              tmpl.isReadyToActivate,
              isFalse,
              reason: '$id must not be readyToActivate',
            );
            expect(
              tmpl.ruleDraft
                  .toAutomationRule(businessId: bizA)
                  .validateForActivation(),
              isNotEmpty,
              reason: '$id must fail activation validation',
            );
          }

          final lowStockAlert = AutomationTemplateRegistry.getById(
            'low_stock_alert',
          )!;
          expect(lowStockAlert.ruleDraft.actions.length, equals(1));
          expect(
            lowStockAlert.ruleDraft.actions.single.type,
            AutomationActionType.notifyUser,
          );
          expect(lowStockAlert.ruleDraft.logToAuditTrail, isFalse);
        },
      );

      test(
        'PO and transfer templates leave tenant entities unresolved and fail activation until configured',
        () {
          final poTemplate = AutomationTemplateRegistry.getById(
            'draft_replenishment_po',
          )!;
          expect(
            poTemplate.readiness,
            AutomationTemplateReadiness.requiresConfiguration,
          );
          expect(poTemplate.isReadyToActivate, isFalse);
          expect(poTemplate.hasUnsupportedActions, isFalse);
          expect(
            poTemplate.requiredEntityFields,
            containsAll(['supplier', 'quantity']),
          );
          expect(poTemplate.ruleDraft.actions.length, equals(1));

          final poAction = poTemplate.ruleDraft.actions.single;
          expect(poAction.type, AutomationActionType.createDraftPurchaseOrder);
          expect(poAction.supplierId, isNull);
          expect(poAction.supplierName, isNull);
          expect(poAction.quantityUnits, isNull);
          expect(
            poTemplate.ruleDraft
                .toAutomationRule(businessId: bizA)
                .validateForActivation(),
            isNotEmpty,
          );

          final transferTemplate = AutomationTemplateRegistry.getById(
            'draft_inter_location_transfer',
          )!;
          expect(
            transferTemplate.readiness,
            AutomationTemplateReadiness.requiresConfiguration,
          );
          expect(transferTemplate.isReadyToActivate, isFalse);
          expect(transferTemplate.hasUnsupportedActions, isFalse);
          expect(
            transferTemplate.requiredEntityFields,
            containsAll([
              'source_location',
              'destination_location',
              'quantity',
            ]),
          );
          expect(transferTemplate.ruleDraft.actions.length, equals(1));

          final transferAction = transferTemplate.ruleDraft.actions.single;
          expect(transferAction.type, AutomationActionType.createDraftTransfer);
          expect(transferAction.sourceLocationId, isNull);
          expect(transferAction.sourceLocationName, isNull);
          expect(transferAction.destinationLocationId, isNull);
          expect(transferAction.destinationLocationName, isNull);
          expect(transferAction.quantityUnits, isNull);
          expect(
            transferTemplate.ruleDraft
                .toAutomationRule(businessId: bizA)
                .validateForActivation(),
            isNotEmpty,
          );
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 2 — Fail-Closed Entity Resolution & Context Validation',
    () {
      test(
        'fails closed with valid same-tenant supplier when named product and location are unknown',
        () {
          final result = parser.parse(
            'When Unknown Widget drops below 8 at Unknown Store, create a draft PO for 25 from Alpha Looms',
            context: tenantAContext,
          );

          expect(result.status, AiParseStatus.needsClarification);
          expect(result.isReady, isFalse);
          expect(result.missingFields, containsAll(['variant', 'location']));
          expect(result.ruleDraft!.locationScope.isAllLocations, isFalse);
          final poAction = result.ruleDraft!.actions.single;
          expect(poAction.supplierId, equals(supAlphaA));
          expect(poAction.variantId, isNull);
          expect(poAction.destinationLocationId, isNull);
        },
      );

      test(
        'audit log fails closed on unknown named product/location or missing/invalid context, but allows explicit generic scope with valid context',
        () {
          // Unknown product & location must NOT become all products / all locations
          final unresolvedAudit = parser.parse(
            'When Unknown Scarf drops below 5 at Phantom Store, log to audit trail',
            context: tenantAContext,
          );
          expect(unresolvedAudit.status, AiParseStatus.needsClarification);
          expect(
            unresolvedAudit.missingFields,
            containsAll(['variant', 'location']),
          );
          expect(
            unresolvedAudit.ruleDraft!.locationScope.isAllLocations,
            isFalse,
          );

          // Missing context must not report ready
          final noContextAudit = parser.parse(
            'When stock drops below 12 at all locations, log to audit trail',
          );
          expect(noContextAudit.status, AiParseStatus.needsClarification);
          expect(noContextAudit.missingFields, contains('business_context'));

          // Invalid businessId UUID must not report ready
          const invalidCtx = AutomationParserContext(businessId: 'biz-invalid');
          final invalidContextAudit = parser.parse(
            'When stock drops below 12 at all locations, log to audit trail',
            context: invalidCtx,
          );
          expect(invalidContextAudit.status, AiParseStatus.needsClarification);
          expect(
            invalidContextAudit.missingFields,
            contains('business_context'),
          );

          // Explicit generic scope with valid tenant context succeeds cleanly
          final genericAudit = parser.parse(
            'When stock drops below 12 at all locations, log to audit trail',
            context: tenantAContext,
          );
          expect(genericAudit.status, AiParseStatus.ready);
          expect(genericAudit.ruleDraft!.locationScope.isAllLocations, isTrue);
          expect(
            genericAudit.ruleDraft!.actions.single.type,
            AutomationActionType.logAuditEvent,
          );
        },
      );

      test(
        'fails closed on non-"When" unresolved product forms (PO and manual transfer) and unrecognized sentence forms',
        () {
          // 1. "If Unknown Widget falls below 8 at SoHo Boutique, create a draft PO for 25 from Alpha Looms."
          final ifPo = parser.parse(
            'If Unknown Widget falls below 8 at SoHo Boutique, create a draft PO for 25 from Alpha Looms.',
            context: tenantAContext,
          );
          expect(ifPo.status, AiParseStatus.needsClarification);
          expect(ifPo.isReady, isFalse);
          expect(ifPo.missingFields, contains('variant'));
          expect(ifPo.ruleDraft!.actions.single.variantId, isNull);
          expect(ifPo.ruleDraft!.actions.single.supplierId, equals(supAlphaA));
          expect(
            ifPo.ruleDraft!.locationScope.locationIds,
            equals([locBoutiqueA1]),
          );

          // 2. "Manually transfer 12 units of Unknown Widget from North Warehouse to SoHo Boutique."
          final manualTransfer = parser.parse(
            'Manually transfer 12 units of Unknown Widget from North Warehouse to SoHo Boutique.',
            context: tenantAContext,
          );
          expect(manualTransfer.status, AiParseStatus.needsClarification);
          expect(manualTransfer.isReady, isFalse);
          expect(manualTransfer.missingFields, contains('variant'));
          final trAction = manualTransfer.ruleDraft!.actions.single;
          expect(trAction.variantId, isNull);
          expect(trAction.quantityUnits, equals(12));
          expect(trAction.sourceLocationId, equals(locWarehouseA));
          expect(trAction.destinationLocationId, equals(locBoutiqueA1));

          // 3. Unrecognized sentence form without explicit generic scope must NOT imply generic scope
          final unrecognized = parser.parse(
            'Below 8 at SoHo Boutique, create a draft PO for 25 from Alpha Looms.',
            context: tenantAContext,
          );
          expect(unrecognized.status, AiParseStatus.needsClarification);
          expect(unrecognized.isReady, isFalse);
          expect(unrecognized.missingFields, contains('variant'));
        },
      );

      test(
        'prevents numeric prefix truncation on fractional thresholds and quantities (PO, transfer, audit)',
        () {
          // 1. Fractional threshold (8.5) on PO must NOT truncate to 8
          final fracPoThreshold = parser.parse(
            'When Silk Shirt Red / S drops below 8.5 at SoHo Boutique, create a draft PO for 25 from Alpha Looms.',
            context: tenantAContext,
          );
          expect(fracPoThreshold.status, AiParseStatus.needsClarification);
          expect(fracPoThreshold.isReady, isFalse);
          expect(fracPoThreshold.missingFields, contains('threshold'));
          expect(
            fracPoThreshold.ruleDraft!.triggerConfig.containsKey('threshold'),
            isFalse,
          );

          // 2. Fractional PO quantity (25.5) must NOT truncate to 25
          final fracPoQty = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, create a draft PO for 25.5 from Alpha Looms.',
            context: tenantAContext,
          );
          expect(fracPoQty.status, AiParseStatus.needsClarification);
          expect(fracPoQty.isReady, isFalse);
          expect(fracPoQty.missingFields, contains('quantity'));
          expect(fracPoQty.ruleDraft!.actions.single.quantityUnits, isNull);

          // 3. Fractional transfer quantity (12.5) and threshold (8.5) must NOT truncate to 12 or 8
          final fracTransfer = parser.parse(
            'When Silk Shirt Red / S drops below 8.5 at SoHo Boutique, transfer 12.5 units from North Warehouse to SoHo Boutique.',
            context: tenantAContext,
          );
          expect(fracTransfer.status, AiParseStatus.needsClarification);
          expect(fracTransfer.isReady, isFalse);
          expect(
            fracTransfer.missingFields,
            containsAll(['threshold', 'quantity']),
          );
          expect(
            fracTransfer.ruleDraft!.triggerConfig.containsKey('threshold'),
            isFalse,
          );
          expect(fracTransfer.ruleDraft!.actions.single.quantityUnits, isNull);

          // 4. Fractional audit threshold (8.5) must NOT truncate to 8
          final fracAudit = parser.parse(
            'When stock drops below 8.5 at all locations, log to audit trail.',
            context: tenantAContext,
          );
          expect(fracAudit.status, AiParseStatus.needsClarification);
          expect(fracAudit.isReady, isFalse);
          expect(fracAudit.missingFields, contains('threshold'));
          expect(
            fracAudit.ruleDraft!.triggerConfig.containsKey('threshold'),
            isFalse,
          );
        },
      );

      test(
        'validates complete numeric expressions (rejects grouped, scientific, fraction, decimal; accepts plain integers with punctuation)',
        () {
          final invalidTokens = <String>[
            '1,000',
            '1e3',
            '1E3',
            '1/2',
            '8.5',
            '12.5',
            '0',
            '-5',
          ];

          for (final bad in invalidTokens) {
            // Threshold on PO
            final badPoThresh = parser.parse(
              'When Silk Shirt Red / S drops below $bad at SoHo Boutique, create a draft PO for 25 from Alpha Looms.',
              context: tenantAContext,
            );
            expect(
              badPoThresh.status,
              AiParseStatus.needsClarification,
              reason: 'PO threshold "$bad" must require clarification',
            );
            expect(badPoThresh.missingFields, contains('threshold'));
            expect(
              badPoThresh.ruleDraft!.triggerConfig.containsKey('threshold'),
              isFalse,
              reason: 'PO threshold "$bad" must not truncate to an integer',
            );

            // PO quantity
            final badPoQty = parser.parse(
              'When Silk Shirt Red / S drops below 8 at SoHo Boutique, create a draft PO for $bad from Alpha Looms.',
              context: tenantAContext,
            );
            expect(
              badPoQty.status,
              AiParseStatus.needsClarification,
              reason: 'PO quantity "$bad" must require clarification',
            );
            expect(badPoQty.missingFields, contains('quantity'));
            expect(
              badPoQty.ruleDraft!.actions.single.quantityUnits,
              isNull,
              reason: 'PO quantity "$bad" must not truncate to an integer',
            );

            // Transfer quantity
            final badTrQty = parser.parse(
              'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer $bad units from North Warehouse to SoHo Boutique.',
              context: tenantAContext,
            );
            expect(
              badTrQty.status,
              AiParseStatus.needsClarification,
              reason: 'Transfer quantity "$bad" must require clarification',
            );
            expect(badTrQty.missingFields, contains('quantity'));
            expect(
              badTrQty.ruleDraft!.actions.single.quantityUnits,
              isNull,
              reason:
                  'Transfer quantity "$bad" must not truncate to an integer',
            );

            // Audit threshold
            final badAudit = parser.parse(
              'When stock drops below $bad at all locations, log to audit trail.',
              context: tenantAContext,
            );
            expect(
              badAudit.status,
              AiParseStatus.needsClarification,
              reason: 'Audit threshold "$bad" must require clarification',
            );
            expect(badAudit.missingFields, contains('threshold'));
            expect(
              badAudit.ruleDraft!.triggerConfig.containsKey('threshold'),
              isFalse,
            );
          }

          // Valid plain positive integers with ordinary sentence punctuation survive cleanly
          final validPunctuatedPo = parser.parse(
            'When Silk Shirt Red / S drops below 8, at SoHo Boutique, create a draft PO for 25 from Alpha Looms.',
            context: tenantAContext,
          );
          expect(validPunctuatedPo.status, AiParseStatus.ready);
          expect(validPunctuatedPo.ruleDraft!.triggerConfig['threshold'], 8);
          expect(validPunctuatedPo.ruleDraft!.actions.single.quantityUnits, 25);

          final validPunctuatedAudit = parser.parse(
            'When stock drops below 12 at all locations, log to audit trail.',
            context: tenantAContext,
          );
          expect(validPunctuatedAudit.status, AiParseStatus.ready);
          expect(
            validPunctuatedAudit.ruleDraft!.triggerConfig['threshold'],
            12,
          );
        },
      );

      test(
        'rejects longer unknown variant/location/supplier prefixes and cross-role entity leakage',
        () {
          // 1. Variant prefix regression: "Silk Shirt Red / S Limited Edition" must NOT match "Silk Shirt Red / S"
          final variantPrefix = parser.parse(
            'When Silk Shirt Red / S Limited Edition drops below 8 at SoHo Boutique, create a draft PO for 25 from Alpha Looms.',
            context: tenantAContext,
          );
          expect(variantPrefix.status, AiParseStatus.needsClarification);
          expect(variantPrefix.isReady, isFalse);
          expect(variantPrefix.missingFields, contains('variant'));
          expect(variantPrefix.ruleDraft!.actions.single.variantId, isNull);
          expect(
            variantPrefix.ruleDraft!.triggerConfig.containsKey('variant_id'),
            isFalse,
          );

          // 2. Location prefix regression: "SoHo Boutique Annex" must NOT match "SoHo Boutique"
          final locationPrefix = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique Annex, create a draft PO for 25 from Alpha Looms.',
            context: tenantAContext,
          );
          expect(locationPrefix.status, AiParseStatus.needsClarification);
          expect(locationPrefix.isReady, isFalse);
          expect(locationPrefix.missingFields, contains('location'));
          expect(
            locationPrefix.ruleDraft!.locationScope.isAllLocations,
            isFalse,
          );
          expect(
            locationPrefix.ruleDraft!.actions.single.destinationLocationId,
            isNull,
          );

          // 3. Supplier prefix regression: "Alpha Looms Global" must NOT match "Alpha Looms"
          final supplierPrefix = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, create a draft PO for 25 from Alpha Looms Global.',
            context: tenantAContext,
          );
          expect(supplierPrefix.status, AiParseStatus.needsClarification);
          expect(supplierPrefix.isReady, isFalse);
          expect(supplierPrefix.missingFields, contains('supplier'));
          expect(supplierPrefix.ruleDraft!.actions.single.supplierId, isNull);

          // 4. Transfer source-location prefix regression: "North Warehouse Annex" must NOT match "North Warehouse"
          final transferLocPrefix = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer 12 units from North Warehouse Annex to SoHo Boutique.',
            context: tenantAContext,
          );
          expect(transferLocPrefix.status, AiParseStatus.needsClarification);
          expect(transferLocPrefix.missingFields, contains('source_location'));
          expect(
            transferLocPrefix.ruleDraft!.actions.single.sourceLocationId,
            isNull,
          );

          // 5. Cross-role leakage regression: supplier name in product slot must NOT satisfy supplier slot,
          //    and location name in product slot must NOT satisfy location slot.
          final crossRoleSupplier = parser.parse(
            'When Alpha Looms drops below 8 at SoHo Boutique, create a draft PO for 25.',
            context: tenantAContext,
          );
          expect(crossRoleSupplier.status, AiParseStatus.needsClarification);
          expect(
            crossRoleSupplier.missingFields,
            containsAll(['variant', 'supplier']),
          );
          expect(
            crossRoleSupplier.ruleDraft!.actions.single.supplierId,
            isNull,
          );

          final crossRoleLocation = parser.parse(
            'When SoHo Boutique drops below 8 at Unknown Store, create a draft PO for 25 from Alpha Looms.',
            context: tenantAContext,
          );
          expect(crossRoleLocation.status, AiParseStatus.needsClarification);
          expect(
            crossRoleLocation.missingFields,
            containsAll(['variant', 'location']),
          );
          expect(
            crossRoleLocation.ruleDraft!.actions.single.destinationLocationId,
            isNull,
          );
          expect(
            crossRoleLocation.ruleDraft!.locationScope.isAllLocations,
            isFalse,
          );
        },
      );

      test(
        'extracts and validates trigger-product and action-product roles separately',
        () {
          // 1. Generic trigger ("stock") + unknown transfer action product ("Unknown Widget")
          final genericTriggerUnknownTransfer = parser.parse(
            'When stock drops below 8 at SoHo Boutique, transfer 12 units of Unknown Widget from North Warehouse to SoHo Boutique.',
            context: tenantAContext,
          );
          expect(
            genericTriggerUnknownTransfer.status,
            AiParseStatus.needsClarification,
          );
          expect(genericTriggerUnknownTransfer.isReady, isFalse);
          expect(
            genericTriggerUnknownTransfer.missingFields,
            contains('variant'),
          );
          expect(
            genericTriggerUnknownTransfer.ruleDraft!.actions.single.variantId,
            isNull,
          );

          // 2. Known trigger ("Silk Shirt Red / S") + unknown transfer action product ("Unknown Widget")
          //    Must NOT substitute Silk Shirt Red / S into the unresolved transfer action variant!
          final knownTriggerUnknownTransfer = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer 12 units of Unknown Widget from North Warehouse to SoHo Boutique.',
            context: tenantAContext,
          );
          expect(
            knownTriggerUnknownTransfer.status,
            AiParseStatus.needsClarification,
          );
          expect(knownTriggerUnknownTransfer.isReady, isFalse);
          expect(
            knownTriggerUnknownTransfer.missingFields,
            contains('variant'),
          );
          expect(
            knownTriggerUnknownTransfer.ruleDraft!.triggerConfig['variant_id'],
            equals(varShirtRedA),
          );
          expect(
            knownTriggerUnknownTransfer.ruleDraft!.actions.single.variantId,
            isNull,
          );

          // 3. Equivalent PO instruction explicitly naming an unknown action product
          final knownTriggerUnknownPo = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, create a draft PO for 25 units of Unknown Widget from Alpha Looms.',
            context: tenantAContext,
          );
          expect(
            knownTriggerUnknownPo.status,
            AiParseStatus.needsClarification,
          );
          expect(knownTriggerUnknownPo.isReady, isFalse);
          expect(knownTriggerUnknownPo.missingFields, contains('variant'));
          expect(
            knownTriggerUnknownPo.ruleDraft!.triggerConfig['variant_id'],
            equals(varShirtRedA),
          );
          expect(
            knownTriggerUnknownPo.ruleDraft!.actions.single.variantId,
            isNull,
          );

          // 4. Distinct known trigger product and known action product preserve both roles cleanly
          const twoVariantCtx = AutomationParserContext(
            businessId: bizA,
            locations: [
              AutomationTenantEntity(
                id: locWarehouseA,
                businessId: bizA,
                name: 'North Warehouse',
              ),
              AutomationTenantEntity(
                id: locBoutiqueA1,
                businessId: bizA,
                name: 'SoHo Boutique',
              ),
            ],
            suppliers: [
              AutomationTenantEntity(
                id: supAlphaA,
                businessId: bizA,
                name: 'Alpha Looms',
              ),
            ],
            variants: [
              AutomationTenantEntity(
                id: varShirtRedA,
                businessId: bizA,
                name: 'Silk Shirt Red / S',
              ),
              AutomationTenantEntity(
                id: varShirtBlueA,
                businessId: bizA,
                name: 'Oxford Shirt Blue',
              ),
            ],
          );

          final distinctKnownTransfer = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer 12 units of Oxford Shirt Blue from North Warehouse to SoHo Boutique.',
            context: twoVariantCtx,
          );
          expect(distinctKnownTransfer.status, AiParseStatus.ready);
          expect(
            distinctKnownTransfer.ruleDraft!.triggerConfig['variant_id'],
            equals(varShirtRedA),
          );
          expect(
            distinctKnownTransfer.ruleDraft!.triggerConfig['product_name'],
            equals('Silk Shirt Red / S'),
          );
          expect(
            distinctKnownTransfer.ruleDraft!.actions.single.variantId,
            equals(varShirtBlueA),
          );
          expect(
            distinctKnownTransfer.ruleDraft!.actions.single.variantName,
            equals('Oxford Shirt Blue'),
          );

          // 5. Same known product named in both roles succeeds cleanly
          final sameKnownTransfer = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer 12 units of Silk Shirt Red / S from North Warehouse to SoHo Boutique.',
            context: twoVariantCtx,
          );
          expect(sameKnownTransfer.status, AiParseStatus.ready);
          expect(
            sameKnownTransfer.ruleDraft!.triggerConfig['variant_id'],
            equals(varShirtRedA),
          );
          expect(
            sameKnownTransfer.ruleDraft!.actions.single.variantId,
            equals(varShirtRedA),
          );
          // 6. Out-of-stock trigger with unknown trigger product must NOT substitute action variant
          final outOfStockUnknownTrigger = parser.parse(
            'When Unknown Widget is out of stock at SoHo Boutique, transfer 12 units of Silk Shirt Red / S from North Warehouse to SoHo Boutique.',
            context: twoVariantCtx,
          );
          expect(
            outOfStockUnknownTrigger.status,
            AiParseStatus.needsClarification,
          );
          expect(outOfStockUnknownTrigger.isReady, isFalse);
          expect(outOfStockUnknownTrigger.missingFields, contains('variant'));
          expect(
            outOfStockUnknownTrigger.ruleDraft!.triggerType,
            AutomationTriggerType.inventoryOutOfStock,
          );
          expect(
            outOfStockUnknownTrigger.ruleDraft!.triggerConfig.containsKey(
              'variant_id',
            ),
            isFalse,
          );
          expect(
            outOfStockUnknownTrigger.ruleDraft!.actions.single.variantId,
            equals(varShirtRedA),
          );

          // 7. Out-of-stock trigger with distinct known trigger & action products preserves both roles
          final outOfStockDistinctKnown = parser.parse(
            'When Oxford Shirt Blue is out of stock at SoHo Boutique, transfer 12 units of Silk Shirt Red / S from North Warehouse to SoHo Boutique.',
            context: twoVariantCtx,
          );
          expect(outOfStockDistinctKnown.status, AiParseStatus.ready);
          expect(
            outOfStockDistinctKnown.ruleDraft!.triggerType,
            AutomationTriggerType.inventoryOutOfStock,
          );
          expect(
            outOfStockDistinctKnown.ruleDraft!.triggerConfig['variant_id'],
            equals(varShirtBlueA),
          );
          expect(
            outOfStockDistinctKnown.ruleDraft!.actions.single.variantId,
            equals(varShirtRedA),
          );

          // 8. Explicit all-location trigger scope on transfer must NOT be replaced by destination location
          final allLocationsTransfer = parser.parse(
            'When Silk Shirt Red / S drops below 8 at all locations, transfer 12 units from North Warehouse to SoHo Boutique.',
            context: twoVariantCtx,
          );
          expect(allLocationsTransfer.status, AiParseStatus.ready);
          expect(
            allLocationsTransfer.ruleDraft!.locationScope.isAllLocations,
            isTrue,
          );
          expect(
            allLocationsTransfer.ruleDraft!.locationScope.locationIds,
            isEmpty,
          );
          expect(
            allLocationsTransfer.ruleDraft!.triggerConfig.containsKey(
              'location_id',
            ),
            isFalse,
          );
          final allLocAction = allLocationsTransfer.ruleDraft!.actions.single;
          expect(allLocAction.sourceLocationId, equals(locWarehouseA));
          expect(allLocAction.destinationLocationId, equals(locBoutiqueA1));
          expect(allLocAction.quantityUnits, equals(12));
        },
      );

      test(
        'never substitutes legacy hardcoded demo strings when no tenant context is provided',
        () {
          final legacyPo = parser.parse(
            'When Product4 Black XS drops below 10 at Winst sai kalyan, create a draft PO for 50 from Supplier3',
          );
          expect(legacyPo.status, AiParseStatus.needsClarification);
          expect(
            legacyPo.missingFields,
            containsAll([
              'business_context',
              'variant',
              'location',
              'supplier',
            ]),
          );
          expect(
            legacyPo.ruleDraft!.triggerConfig.containsKey('location_name'),
            isFalse,
          );
          expect(
            legacyPo.ruleDraft!.triggerConfig.containsKey('product_name'),
            isFalse,
          );
          final poAction = legacyPo.ruleDraft!.actions.single;
          expect(poAction.supplierId, isNull);
          expect(poAction.supplierName, isNull);
          expect(poAction.variantId, isNull);
          expect(poAction.destinationLocationId, isNull);
        },
      );

      test(
        'requests clarification on ambiguous same-tenant supplier, location, or variant matches',
        () {
          const ambiguousCtx = AutomationParserContext(
            businessId: bizA,
            locations: [
              AutomationTenantEntity(
                id: locBoutiqueA1,
                businessId: bizA,
                name: 'Downtown Boutique',
                aliases: ['Boutique'],
              ),
              AutomationTenantEntity(
                id: locBoutiqueA2,
                businessId: bizA,
                name: 'Uptown Boutique',
                aliases: ['Boutique'],
              ),
            ],
            suppliers: [
              AutomationTenantEntity(
                id: supAlphaA,
                businessId: bizA,
                name: 'Alpha North',
                aliases: ['Alpha'],
              ),
              AutomationTenantEntity(
                id: supAlphaDupA,
                businessId: bizA,
                name: 'Alpha South',
                aliases: ['Alpha'],
              ),
            ],
            variants: [
              AutomationTenantEntity(
                id: varShirtRedA,
                businessId: bizA,
                name: 'Oxford Shirt Red',
                aliases: ['Oxford Shirt'],
              ),
              AutomationTenantEntity(
                id: varShirtBlueA,
                businessId: bizA,
                name: 'Oxford Shirt Blue',
                aliases: ['Oxford Shirt'],
              ),
            ],
          );

          final result = parser.parse(
            'When Oxford Shirt drops below 10 at Boutique, create a draft PO for 20 from Alpha',
            context: ambiguousCtx,
          );
          expect(result.status, AiParseStatus.needsClarification);
          expect(
            result.missingFields,
            containsAll(['variant', 'location', 'supplier']),
          );
          final poAction = result.ruleDraft!.actions.single;
          expect(poAction.supplierId, isNull);
          expect(poAction.variantId, isNull);
          expect(poAction.destinationLocationId, isNull);
          expect(result.clarificationOptions, isNotEmpty);
        },
      );

      test(
        'strictly rejects cross-tenant entities supplied in context without degrading to all locations',
        () {
          const mixedTenantCtx = AutomationParserContext(
            businessId: bizA,
            locations: [
              AutomationTenantEntity(
                id: locForeignB,
                businessId: bizB,
                name: 'Foreign Warehouse',
              ),
            ],
            suppliers: [
              AutomationTenantEntity(
                id: supAlphaA,
                businessId: bizA,
                name: 'Alpha Looms',
              ),
              AutomationTenantEntity(
                id: supForeignB,
                businessId: bizB,
                name: 'Foreign Supplier',
              ),
            ],
            variants: [
              AutomationTenantEntity(
                id: varForeignB,
                businessId: bizB,
                name: 'Foreign Jacket',
              ),
            ],
          );

          final result = parser.parse(
            'When Foreign Jacket drops below 5 at Foreign Warehouse, create a draft PO for 30 from Alpha Looms',
            context: mixedTenantCtx,
          );
          expect(result.status, AiParseStatus.needsClarification);
          expect(result.missingFields, containsAll(['variant', 'location']));
          expect(result.ruleDraft!.locationScope.isAllLocations, isFalse);
          final poAction = result.ruleDraft!.actions.single;
          expect(poAction.variantId, isNull);
          expect(poAction.destinationLocationId, isNull);
        },
      );
    },
  );

  group('Module 10 Stage 1 Slice 2 — Combined Action Requests & Refusals', () {
    test(
      'preserves PO + email, transfer + notification, and audit + notification without reporting ready',
      () {
        // 1. PO + email
        final poEmail = parser.parse(
          'When Silk Shirt Red / S drops below 8 at SoHo Boutique, create a draft PO for 25 from Alpha Looms and email owner',
          context: tenantAContext,
        );
        expect(poEmail.status, AiParseStatus.unsupported);
        expect(poEmail.isReady, isFalse);
        expect(
          poEmail.missingFields,
          contains('unsupported_notification_channel'),
        );
        expect(
          poEmail.ruleDraft!.actions.map((a) => a.type),
          containsAll([
            AutomationActionType.createDraftPurchaseOrder,
            AutomationActionType.emailOwner,
          ]),
        );
        expect(poEmail.ruleDraft!.sendEmailNotification, isTrue);

        // 2. Transfer + notification
        final transferNotify = parser.parse(
          'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer 12 units from North Warehouse to SoHo Boutique and notify me',
          context: tenantAContext,
        );
        expect(transferNotify.status, AiParseStatus.unsupported);
        expect(transferNotify.isReady, isFalse);
        expect(
          transferNotify.missingFields,
          contains('unsupported_notification_channel'),
        );
        expect(
          transferNotify.ruleDraft!.actions.map((a) => a.type),
          containsAll([
            AutomationActionType.createDraftTransfer,
            AutomationActionType.notifyUser,
          ]),
        );
        final trAction = transferNotify.ruleDraft!.actions.firstWhere(
          (a) => a.type == AutomationActionType.createDraftTransfer,
        );
        expect(trAction.quantityUnits, equals(12));

        // 3. Audit + notification
        final auditNotify = parser.parse(
          'When stock drops below 12 at North Warehouse, log to audit trail and notify owner',
          context: tenantAContext,
        );
        expect(auditNotify.status, AiParseStatus.unsupported);
        expect(auditNotify.isReady, isFalse);
        expect(
          auditNotify.missingFields,
          contains('unsupported_notification_channel'),
        );
        expect(
          auditNotify.ruleDraft!.actions.map((a) => a.type),
          containsAll([
            AutomationActionType.logAuditEvent,
            AutomationActionType.notifyOwner,
          ]),
        );

        // 4. Auto-approve / payout refusal
        final autoApprove = parser.parse(
          'Auto-approve purchase orders and automatically pay suppliers when stock drops below 5',
          context: tenantAContext,
        );
        expect(autoApprove.status, AiParseStatus.unsupported);
        expect(autoApprove.ruleDraft, isNull);
      },
    );
  });

  group(
    'Module 10 Stage 1 Slice 2 — Transfer Intent, Quantity, Trigger State & Preview Consistency',
    () {
      test(
        'preserves threshold 8 and quantity 12 across RuleDraft -> AutomationRule -> JSON -> RuleDraft round trip',
        () {
          final result = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer 12 units from North Warehouse to SoHo Boutique.',
            context: tenantAContext,
          );

          expect(result.status, AiParseStatus.ready);
          final draft = result.ruleDraft!;
          expect(
            draft.triggerType,
            AutomationTriggerType.inventoryBelowThreshold,
          );
          expect(draft.triggerConfig['threshold'], equals(8));
          expect(draft.locationScope.locationIds, equals([locBoutiqueA1]));

          final rule = draft.toAutomationRule(businessId: bizA);
          expect(rule.triggerConfig['threshold'], equals(8));
          expect(rule.actions.length, equals(1));
          expect(
            rule.actions.single.type,
            AutomationActionType.createDraftTransfer,
          );
          expect(rule.actions.single.quantityUnits, equals(12));
          expect(rule.actions.single.sourceLocationId, equals(locWarehouseA));
          expect(
            rule.actions.single.destinationLocationId,
            equals(locBoutiqueA1),
          );

          // Round trip through JSON and RuleDraft.fromRule
          final roundTrippedRule = AutomationRule.fromJson(rule.toJson());
          expect(roundTrippedRule.triggerConfig['threshold'], equals(8));
          expect(roundTrippedRule.actions.single.quantityUnits, equals(12));

          final roundTrippedDraft = RuleDraft.fromRule(roundTrippedRule).copy();
          expect(roundTrippedDraft.triggerConfig['threshold'], equals(8));
          expect(roundTrippedDraft.actions.single.quantityUnits, equals(12));

          // Preview reflects real threshold 8 and quantity 12
          final stepText = roundTrippedDraft.flowSteps
              .map((s) => s.description)
              .join(' ');
          expect(stepText, contains('below 8 units'));
          expect(stepText, contains('12 units'));
        },
      );

      test(
        'transfer without specified trigger does NOT invent inventoryBelowThreshold and remains incomplete',
        () {
          final noTrigger = parser.parse(
            'Transfer 12 units of Silk Shirt Red / S from North Warehouse to SoHo Boutique',
            context: tenantAContext,
          );
          expect(noTrigger.status, AiParseStatus.needsClarification);
          expect(noTrigger.missingFields, contains('trigger'));
          expect(
            noTrigger.ruleDraft!.triggerType,
            isNot(AutomationTriggerType.inventoryBelowThreshold),
          );
          expect(noTrigger.ruleDraft!.actions.single.quantityUnits, equals(12));

          final noQuantity = parser.parse(
            'When Silk Shirt Red / S drops below 8 at SoHo Boutique, transfer from North Warehouse to SoHo Boutique',
            context: tenantAContext,
          );
          expect(noQuantity.status, AiParseStatus.needsClarification);
          expect(noQuantity.missingFields, contains('quantity'));
          expect(noQuantity.ruleDraft!.actions.single.quantityUnits, isNull);
        },
      );

      test(
        'RuleDraft.flowSteps does not fabricate fallback threshold 10 when threshold is missing',
        () {
          final draftWithoutThreshold = RuleDraft(
            ruleName: 'Missing Threshold',
            triggerType: AutomationTriggerType.inventoryBelowThreshold,
          );
          final triggerStep = draftWithoutThreshold.flowSteps.first;
          expect(triggerStep.description, isNot(contains('below 10 units')));
          expect(triggerStep.description, contains('Threshold not configured'));
        },
      );
    },
  );

  group(
    'Module 10 Stage 1 Slice 2 — RuleDraft Explicit Action Preservation & Flag Semantics',
    () {
      test(
        'RuleDraft(actions: [configuredPoAction]) derives autoCreateDraftPo=true and preserves action across conversion, copy, fromRule, and flowSteps',
        () {
          const configuredPo = AutomationAction(
            type: AutomationActionType.createDraftPurchaseOrder,
            supplierId: supAlphaA,
            supplierName: 'Alpha Looms',
            quantityUnits: 35,
            variantId: varShirtRedA,
            variantName: 'Silk Shirt Red / S',
          );

          final draft = RuleDraft(
            ruleName: 'Explicit PO Draft',
            triggerConfig: {'threshold': 6},
            actions: const [configuredPo],
          );

          expect(draft.autoCreateDraftPo, isTrue);
          expect(draft.logToAuditTrail, isFalse);

          // Conversion preserves configured PO action
          final rule = draft.toAutomationRule(businessId: bizA);
          expect(rule.status, AutomationRuleStatus.draft);
          expect(rule.actions.length, equals(1));
          expect(rule.actions.single.supplierId, equals(supAlphaA));
          expect(rule.actions.single.quantityUnits, equals(35));

          // copy() and fromRule() round trips preserve action and flags
          final copied = draft.copy();
          expect(copied.autoCreateDraftPo, isTrue);
          expect(copied.actions.single.quantityUnits, equals(35));

          final fromRule = RuleDraft.fromRule(rule);
          expect(fromRule.autoCreateDraftPo, isTrue);
          expect(fromRule.actions.single.supplierId, equals(supAlphaA));
          expect(fromRule.actions.single.quantityUnits, equals(35));

          // flowSteps stays consistent with serialized rule actions
          final actionSteps = draft.flowSteps
              .where((s) => s.badgeLabel == 'Action')
              .toList();
          expect(actionSteps.length, equals(1));
          expect(actionSteps.single.description, contains('35 units'));
          expect(actionSteps.single.description, contains('Alpha Looms'));
        },
      );

      test(
        'rejects contradictory constructor flags clearly, keeps empty drafts empty, and preserves intentional removal',
        () {
          const configuredPo = AutomationAction(
            type: AutomationActionType.createDraftPurchaseOrder,
            supplierId: supAlphaA,
            supplierName: 'Alpha Looms',
            quantityUnits: 35,
          );

          expect(
            () => RuleDraft(
              actions: const [configuredPo],
              autoCreateDraftPo: false,
            ),
            throwsA(isA<ArgumentError>()),
          );

          expect(
            () => RuleDraft(
              actions: const [
                AutomationAction(type: AutomationActionType.logAuditEvent),
              ],
              logToAuditTrail: false,
            ),
            throwsA(isA<ArgumentError>()),
          );

          // Empty draft stays empty
          final emptyDraft = RuleDraft(ruleName: 'Empty Draft');
          expect(emptyDraft.actions, isEmpty);
          expect(emptyDraft.autoCreateDraftPo, isFalse);
          expect(emptyDraft.logToAuditTrail, isFalse);
          expect(
            emptyDraft.toAutomationRule(businessId: bizA).actions,
            isEmpty,
          );

          // Intentional user removal after construction removes PO action cleanly
          final removable = RuleDraft(actions: const [configuredPo]);
          removable.autoCreateDraftPo = false;
          expect(removable.toAutomationRule(businessId: bizA).actions, isEmpty);
          expect(removable.copy().actions, isEmpty);
          expect(
            removable.flowSteps.where((s) => s.badgeLabel == 'Action'),
            isEmpty,
          );
        },
      );
    },
  );
}
