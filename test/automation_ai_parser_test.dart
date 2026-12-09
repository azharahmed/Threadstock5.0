import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/features/automations/domain/models/automation_action.dart';
import 'package:threadstock/features/automations/domain/models/automation_rule.dart';
import 'package:threadstock/features/automations/domain/services/automation_ai_parser.dart';

void main() {
  const bizA = '11111111-1111-4111-8111-111111111111';
  const locCentral = 'aaaaaaaa-1111-4111-8111-111111111111';
  const variantLinen = 'bbbbbbbb-1111-4111-8111-111111111111';
  const supplierApex = 'cccccccc-1111-4111-8111-111111111111';

  const tenantContext = AutomationParserContext(
    businessId: bizA,
    locations: [
      AutomationTenantEntity(
        id: locCentral,
        businessId: bizA,
        name: 'Central Showroom',
      ),
    ],
    variants: [
      AutomationTenantEntity(
        id: variantLinen,
        businessId: bizA,
        name: 'Linen Blazer / M',
        aliases: ['Linen Blazer M'],
      ),
    ],
    suppliers: [
      AutomationTenantEntity(
        id: supplierApex,
        businessId: bizA,
        name: 'Apex Textiles',
      ),
    ],
  );

  group('AutomationAiParser Tests', () {
    const parser = AutomationAiParser.instance;

    test(
      '"say hi to owner" returns NEEDS_CLARIFICATION without fabricating stock triggers',
      () {
        final result = parser.parse('say hi to owner');

        expect(result.status, equals(AiParseStatus.needsClarification));
        expect(result.ruleDraft, isNotNull);

        // Verify the parsed action is honest: unsupported notifyOwner preserved
        final draft = result.ruleDraft!;
        expect(draft.actions.length, equals(1));
        expect(
          draft.actions.first.type,
          equals(AutomationActionType.notifyOwner),
        );
        expect(draft.actions.first.message, equals('Hi'));
        expect(draft.logToAuditTrail, isFalse);

        // CRITICAL: Must NOT fabricate stock coverage or transfer dispatch
        expect(draft.conditions, isEmpty);
        expect(draft.autoCreateDraftPo, isFalse);
        expect(
          draft.actions.any(
            (a) => a.type == AutomationActionType.createDraftTransfer,
          ),
          isFalse,
        );
        expect(
          draft.actions.any(
            (a) => a.type == AutomationActionType.createDraftPurchaseOrder,
          ),
          isFalse,
        );

        // Verify clarification question, options, and honest unsupported marker
        expect(result.clarificationQuestion, isNotNull);
        expect(result.clarificationOptions, isNotNull);
        expect(result.clarificationOptions, contains('Run manually'));
        expect(result.clarificationOptions, contains('Daily at 09:00 AM'));
        expect(
          result.clarificationOptions,
          contains('Weekly on Monday at 09:00 AM'),
        );
        expect(
          result.missingFields,
          contains('unsupported_notification_channel'),
        );
      },
    );

    test(
      'low stock notification prompt returns UNSUPPORTED while preserving notifyUser and tenant context',
      () {
        final result = parser.parse(
          'When Linen Blazer M drops below 10 at Central Showroom, notify me',
          context: tenantContext,
        );

        expect(result.status, equals(AiParseStatus.unsupported));
        final draft = result.ruleDraft!;
        expect(
          draft.triggerType,
          equals(AutomationTriggerType.inventoryBelowThreshold),
        );
        expect(draft.triggerConfig['threshold'], equals(10));
        expect(draft.triggerConfig['location_id'], equals(locCentral));
        expect(draft.triggerConfig['location_name'], equals('Central Showroom'));
        expect(draft.triggerConfig['variant_id'], equals(variantLinen));
        expect(draft.triggerConfig['product_name'], equals('Linen Blazer / M'));

        expect(draft.actions.length, equals(1));
        expect(
          draft.actions.first.type,
          equals(AutomationActionType.notifyUser),
        );
        expect(draft.autoCreateDraftPo, isFalse);
        expect(draft.logToAuditTrail, isFalse);
      },
    );

    test(
      'draft replenishment PO prompt parses to READY only with explicit tenant-scoped entities',
      () {
        final result = parser.parse(
          'When Linen Blazer M drops below 10 at Central Showroom, create a draft PO for 40 from Apex Textiles',
          context: tenantContext,
        );

        expect(result.status, equals(AiParseStatus.ready));
        final draft = result.ruleDraft!;
        expect(
          draft.triggerType,
          equals(AutomationTriggerType.inventoryBelowThreshold),
        );
        expect(draft.triggerConfig['threshold'], equals(10));

        expect(draft.actions.length, equals(1));
        final poAction = draft.actions.single;
        expect(poAction.type, AutomationActionType.createDraftPurchaseOrder);
        expect(poAction.supplierId, equals(supplierApex));
        expect(poAction.supplierName, equals('Apex Textiles'));
        expect(poAction.variantId, equals(variantLinen));
        expect(poAction.destinationLocationId, equals(locCentral));
        expect(poAction.quantityUnits, equals(40));
        expect(draft.autoCreateDraftPo, isTrue);
      },
    );

    test(
      'replenishment PO prompt without supplier/qty asks for clarification without demo defaults',
      () {
        final result = parser.parse(
          'When stock drops below 10, create a draft PO',
        );

        expect(result.status, equals(AiParseStatus.needsClarification));
        expect(result.missingFields, contains('supplier'));
        expect(result.missingFields, contains('quantity'));
        expect(result.clarificationOptions, isNull);
        final poAction = result.ruleDraft!.actions.single;
        expect(poAction.supplierId, isNull);
        expect(poAction.supplierName, isNull);
        expect(poAction.quantityUnits, isNull);
      },
    );

    test(
      'unsupported external logistics like Uber returns UNSUPPORTED honestly',
      () {
        final result = parser.parse('Order a truck from Uber when stock drops');

        expect(result.status, equals(AiParseStatus.unsupported));
        expect(result.message, contains('Uber'));
        expect(result.ruleDraft, isNull);
      },
    );

    test('empty or whitespace input requests clarification', () {
      final result = parser.parse('   ');

      expect(result.status, equals(AiParseStatus.needsClarification));
      expect(result.clarificationOptions, isNotEmpty);
    });
  });
}
