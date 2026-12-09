import 'package:flutter/material.dart';

import '../../../../core/responsive/responsive_values.dart';
import '../../../../core/theme/threadstock_typography.dart';
import '../../domain/models/automation_action.dart';
import '../../domain/models/automation_rule.dart';
import '../../domain/services/automation_ai_parser.dart';

typedef AutomationQuantityLoader =
    Future<int?> Function(String variantId, String locationId);

class RunAutomationDialog extends StatefulWidget {
  const RunAutomationDialog({
    super.key,
    required this.rule,
    this.previousContext,
    required this.loadChoices,
    required this.loadAvailableQuantity,
    required this.hasLocationAccess,
    required this.isCurrent,
  });

  final AutomationRule rule;
  final Map<String, dynamic>? previousContext;
  final Future<AutomationParserContext> Function() loadChoices;
  final AutomationQuantityLoader loadAvailableQuantity;
  final bool Function(String locationId) hasLocationAccess;
  final bool Function() isCurrent;

  @override
  State<RunAutomationDialog> createState() => _RunAutomationDialogState();
}

class _RunAutomationDialogState extends State<RunAutomationDialog> {
  static const _fieldBorder = OutlineInputBorder(
    borderRadius: BorderRadius.all(
      Radius.circular(ThreadStockLayout.controlRadius),
    ),
  );

  static const _supportedConditionFields = {
    'available_qty',
    'location_id',
    'variant_id',
    'product_id',
    'source_available',
    'average_daily_sales',
    'regional_surplus',
    'projected_stock_coverage_days',
  };

  final _form = GlobalKey<FormState>();
  final _available = TextEditingController();
  final _source = TextEditingController();
  final _dailySales = TextEditingController();
  late final Future<AutomationParserContext> _choices;
  Future<int?>? _balance;

  String? _variantId;
  String? _locationId;
  bool _confirmed = false;
  bool _usePreviousQuantity = false;

  AutomationRule get _rule => widget.rule;
  late final Set<String> _conditionFields = _rule.conditions
      .map((condition) => condition.field)
      .toSet();
  late final bool _createsDraftDocuments = _rule.actions.any(
    (action) =>
        action.type == AutomationActionType.createDraftPurchaseOrder ||
        action.type == AutomationActionType.createDraftTransfer,
  );
  String? _configured(String key) => _rule.triggerConfig[key]?.toString();
  bool get _needsQuantity =>
      switch (_rule.triggerType) {
        AutomationTriggerType.inventoryBelowThreshold ||
        AutomationTriggerType.inventoryLowStock ||
        AutomationTriggerType.inventoryOutOfStock => true,
        _ => false,
      } ||
      _conditionFields.contains('available_qty') ||
      _conditionFields.contains('projected_stock_coverage_days');
  bool get _needsSource =>
      _conditionFields.contains('regional_surplus') ||
      _conditionFields.contains('source_available');
  bool get _needsDailySales =>
      _conditionFields.contains('projected_stock_coverage_days') ||
      _conditionFields.contains('average_daily_sales');
  bool get _needsProduct =>
      _configured('product_id') != null ||
      _conditionFields.contains('product_id');
  bool get _needsVariant =>
      _needsQuantity ||
      _needsProduct ||
      _configured('variant_id') != null ||
      _conditionFields.contains('variant_id');
  bool get _needsLocation =>
      _needsQuantity ||
      !_rule.locationScope.isAllLocations ||
      _configured('location_id') != null ||
      _conditionFields.contains('location_id');

  @override
  void initState() {
    super.initState();
    final needsChoices =
        _needsVariant || _needsLocation || _createsDraftDocuments;
    _choices = needsChoices && _configurationError == null
        ? _loadChoices()
        : Future.value(AutomationParserContext(businessId: _rule.businessId));
  }

  String? get _configurationError {
    if (!_supportedConditionFields.containsAll(_conditionFields)) {
      return 'This rule uses conditions that aren’t available in Run Now.';
    }
    if (_rule.actions.isEmpty ||
        _rule.actions.any((action) => !action.type.isSupportedInEnvironment)) {
      return 'Review the rule’s actions before running this automation.';
    }
    return null;
  }

  Future<AutomationParserContext> _loadChoices() async {
    final choices = await widget.loadChoices();
    if (!mounted || !widget.isCurrent()) return choices;
    if (choices.businessId != _rule.businessId) {
      throw StateError('Automation business changed while opening Run Now');
    }

    if (_needsVariant) {
      final variants = _matchingVariants(choices);
      _variantId = variants.length == 1
          ? variants.single.id
          : _find(
              variants,
              widget.previousContext?['variant_id'] as String?,
            )?.id;
    }
    if (_needsLocation) {
      final locations = _matchingLocations(choices);
      _locationId = locations.length == 1
          ? locations.single.id
          : _find(
              locations,
              widget.previousContext?['location_id'] as String?,
            )?.id;
    }
    _updateBalance();
    return choices;
  }

  @override
  void dispose() {
    _available.dispose();
    _source.dispose();
    _dailySales.dispose();
    super.dispose();
  }

  List<AutomationTenantEntity> _matchingVariants(
    AutomationParserContext choices,
  ) {
    final actionVariants = _rule.actions
        .map((action) => action.variantId)
        .whereType<String>()
        .toSet();
    final productId = _configured('product_id');
    final variantId =
        _configured('variant_id') ??
        (_needsQuantity && productId == null && actionVariants.length == 1
            ? actionVariants.single
            : null);
    return choices.scopedVariants
        .where(
          (variant) =>
              (variantId == null || variant.id == variantId) &&
              (productId == null || variant.productId == productId) &&
              (!_needsProduct || variant.productId != null),
        )
        .toList(growable: false);
  }

  List<AutomationTenantEntity> _matchingLocations(
    AutomationParserContext choices,
  ) {
    final locationId = _configured('location_id');
    final scope = _rule.locationScope;
    return choices.scopedLocations
        .where(
          (location) =>
              (locationId == null || location.id == locationId) &&
              (scope.isAllLocations ||
                  scope.locationIds.contains(location.id)) &&
              widget.hasLocationAccess(location.id),
        )
        .toList(growable: false);
  }

  void _updateBalance() {
    final variantId = _variantId;
    final locationId = _locationId;
    _usePreviousQuantity = false;
    _available.clear();
    _balance =
        _needsQuantity &&
            variantId != null &&
            locationId != null &&
            widget.hasLocationAccess(locationId)
        ? _readQuantity(variantId, locationId)
        : null;
  }

  int? get _previousQuantity {
    final previous = widget.previousContext;
    final quantity = previous?['available_qty'];
    if (quantity is int &&
        previous?['variant_id'] == _variantId &&
        previous?['location_id'] == _locationId) {
      return quantity;
    }
    return null;
  }

  Future<int?> _readQuantity(String variantId, String locationId) async {
    try {
      final quantity = await widget.loadAvailableQuantity(
        variantId,
        locationId,
      );
      return quantity != null && quantity >= 0 ? quantity : null;
    } catch (_) {
      return null;
    }
  }

  String? _actionSummary(
    AutomationAction action,
    AutomationParserContext choices,
  ) {
    if (action.type == AutomationActionType.logAuditEvent) {
      return 'Record an activity log entry.';
    }
    final variant = _find(choices.scopedVariants, action.variantId);
    final locations = choices.scopedLocations.where(
      (location) => widget.hasLocationAccess(location.id),
    );
    final destination = _find(locations, action.destinationLocationId);
    final units = action.quantityUnits;
    if (variant == null || destination == null || units == null || units <= 0) {
      return null;
    }
    final quantity = units == 1 ? '1 unit' : '$units units';
    if (action.type == AutomationActionType.createDraftPurchaseOrder) {
      final supplier = _find(choices.scopedSuppliers, action.supplierId);
      if (supplier == null) return null;
      return 'Create a draft purchase order for $quantity of ${variant.name} '
          'from ${supplier.name} for delivery to ${destination.name}.';
    }
    final source = _find(locations, action.sourceLocationId);
    if (source == null) return null;
    return 'Create a draft transfer for $quantity of ${variant.name} '
        'from ${source.name} to ${destination.name}.';
  }

  AutomationTenantEntity? _find(
    Iterable<AutomationTenantEntity> entities,
    String? id,
  ) {
    for (final entity in entities) {
      if (entity.id == id) return entity;
    }
    return null;
  }

  void _confirm(AutomationParserContext choices, int? recorded) {
    if (_confirmed || !widget.isCurrent()) return;
    if (_form.currentState?.validate() != true) return;
    if (_rule.actions.any(
      (action) => _actionSummary(action, choices) == null,
    )) {
      return;
    }
    final variant = _find(_matchingVariants(choices), _variantId);
    final location = _find(_matchingLocations(choices), _locationId);
    if ((_needsVariant && variant == null) ||
        (_needsLocation && location == null)) {
      return;
    }
    _confirmed = true;
    Navigator.of(context).pop(<String, dynamic>{
      if (_needsQuantity) 'available_qty': recorded ?? _units(_available.text),
      if (_needsLocation) 'location_id': location!.id,
      if (_needsVariant) 'variant_id': variant!.id,
      if (_needsProduct) 'product_id': variant!.productId,
      if (_needsSource) 'source_available': _units(_source.text),
      if (_needsDailySales) 'average_daily_sales': _rate(_dailySales.text),
    });
  }

  static int? _units(String? raw) {
    final text = raw?.trim() ?? '';
    if (!RegExp(r'^\d+$').hasMatch(text)) return null;
    final value = int.tryParse(text);
    return value != null && value <= 2147483647 ? value : null;
  }

  static num? _rate(String? raw) {
    final text = raw?.trim() ?? '';
    if (!RegExp(r'^(?:\d+(?:[.,]\d+)?|[.,]\d+)$').hasMatch(text)) return null;
    final value = num.tryParse(text.replaceAll(',', '.'));
    return value != null && value.isFinite ? value : null;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AutomationParserContext>(
      future: _choices,
      builder: (context, snapshot) {
        if (!widget.isCurrent()) {
          return _dialog(
            const Text('Your business or access changed. Open Run Now again.'),
          );
        }
        final issue = _configurationError;
        if (issue != null) return _dialog(Text(issue));
        if (snapshot.hasError) {
          return _dialog(
            const Text(
              'Couldn’t load the products and locations for this rule. Close and try again.',
            ),
          );
        }
        final choices = snapshot.data;
        if (choices == null) {
          return _dialog(const LinearProgressIndicator());
        }

        final variants = _matchingVariants(choices);
        final locations = _matchingLocations(choices);
        final summaries = _rule.actions
            .map((action) => _actionSummary(action, choices))
            .toList();
        if ((_needsVariant && variants.isEmpty) ||
            (_needsLocation && locations.isEmpty) ||
            summaries.contains(null)) {
          return _dialog(
            const Text(
              'A product, supplier, or location saved on this rule is unavailable to you. Review the rule before running it.',
            ),
          );
        }
        return FutureBuilder<int?>(
          future: _balance,
          builder: (context, balance) {
            if (!widget.isCurrent()) {
              return _dialog(
                const Text(
                  'Your business or access changed. Open Run Now again.',
                ),
              );
            }
            final loading = balance.connectionState == ConnectionState.waiting;
            final recorded = balance.connectionState == ConnectionState.done
                ? balance.data
                : null;
            final previous = _previousQuantity;
            final quantity = _usePreviousQuantity ? previous : recorded;
            return _dialog(
              Form(
                key: _form,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _rule.name,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (_needsVariant) ...[
                      const SizedBox(height: ThreadStockLayout.sectionGap),
                      _choice(
                        label: 'Product / variant',
                        key: const Key('run_now_variant'),
                        options: variants,
                        selectedId: _variantId,
                        display: (variant) => variant.sku?.isNotEmpty == true
                            ? '${variant.name} · SKU ${variant.sku}'
                            : variant.name,
                        onChanged: (id) => setState(() {
                          _variantId = id;
                          _updateBalance();
                        }),
                      ),
                    ],
                    if (_needsLocation) ...[
                      const SizedBox(height: 12),
                      _choice(
                        label: 'Location',
                        key: const Key('run_now_location'),
                        options: locations,
                        selectedId: _locationId,
                        display: (location) => location.name,
                        onChanged: (id) => setState(() {
                          _locationId = id;
                          _updateBalance();
                        }),
                      ),
                    ],
                    if (_needsQuantity) ...[
                      const SizedBox(height: 12),
                      if (loading)
                        const Text('Checking available stock…')
                      else if (quantity != null)
                        _readOnly(
                          'Available quantity',
                          '$quantity units · ${_usePreviousQuantity ? 'Previous attempt' : 'Recorded stock'}',
                        )
                      else
                        _numberField(
                          fieldKey: const Key('run_now_available_qty'),
                          controller: _available,
                          label: 'Available quantity',
                          helper:
                              'Enter the actual units available at this location.',
                        ),
                      if (!loading && previous != null && previous != recorded)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton(
                            onPressed: () => setState(() {
                              _usePreviousQuantity = !_usePreviousQuantity;
                              if (_usePreviousQuantity) {
                                _source.text =
                                    widget.previousContext?['source_available']
                                        ?.toString() ??
                                    '';
                                _dailySales.text =
                                    widget
                                        .previousContext?['average_daily_sales']
                                        ?.toString() ??
                                    '';
                              }
                            }),
                            child: Text(
                              _usePreviousQuantity
                                  ? (recorded == null
                                        ? 'Enter current quantity'
                                        : 'Use current stock')
                                  : 'Use quantity from previous attempt',
                            ),
                          ),
                        ),
                    ],
                    if (_needsSource) ...[
                      const SizedBox(height: 12),
                      _numberField(
                        fieldKey: const Key('run_now_source_qty'),
                        controller: _source,
                        label: 'Available quantity at the source location',
                      ),
                    ],
                    if (_needsDailySales) ...[
                      const SizedBox(height: 12),
                      _numberField(
                        fieldKey: const Key('run_now_daily_sales'),
                        controller: _dailySales,
                        label: 'Average units sold per day',
                        decimal: true,
                      ),
                    ],
                    const SizedBox(height: ThreadStockLayout.sectionGap),
                    const Divider(height: 1),
                    const SizedBox(height: ThreadStockLayout.sectionGap),
                    Text(
                      'If the rule matches',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    for (final summary in summaries)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(summary!),
                      ),
                    if (_createsDraftDocuments)
                      const Padding(
                        padding: EdgeInsets.only(
                          top: ThreadStockLayout.controlGap,
                        ),
                        child: Text(
                          'Draft documents require approval before ordering or moving stock.',
                        ),
                      ),
                  ],
                ),
              ),
              onConfirm: loading ? null : () => _confirm(choices, quantity),
              showConfirm: true,
            );
          },
        );
      },
    );
  }

  Widget _numberField({
    required Key fieldKey,
    required TextEditingController controller,
    required String label,
    String? helper,
    bool decimal = false,
  }) {
    return TextFormField(
      key: fieldKey,
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      decoration: InputDecoration(
        border: _fieldBorder,
        labelText: label,
        helperText: helper,
        helperMaxLines: 2,
        errorMaxLines: 2,
      ),
      validator: (raw) {
        if (raw == null || raw.trim().isEmpty) return 'Enter a quantity.';
        if (decimal ? _rate(raw) == null : _units(raw) == null) {
          return decimal
              ? 'Enter zero or a positive number.'
              : 'Enter a whole number from 0 to 2,147,483,647.';
        }
        return null;
      },
    );
  }

  Widget _choice({
    required String label,
    required Key key,
    required List<AutomationTenantEntity> options,
    required String? selectedId,
    required String Function(AutomationTenantEntity) display,
    required ValueChanged<String?> onChanged,
  }) {
    if (options.length == 1) return _readOnly(label, display(options.single));
    return DropdownButtonFormField<String>(
      key: key,
      initialValue: _find(options, selectedId)?.id,
      isExpanded: true,
      decoration: InputDecoration(border: _fieldBorder, labelText: label),
      items: [
        for (final option in options)
          DropdownMenuItem(
            value: option.id,
            child: Text(display(option), overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
      validator: (id) => id == null ? 'Choose a ${label.toLowerCase()}.' : null,
    );
  }

  Widget _readOnly(String label, String value) {
    return InputDecorator(
      decoration: InputDecoration(border: _fieldBorder, labelText: label),
      child: Text(value),
    );
  }

  Widget _dialog(
    Widget content, {
    VoidCallback? onConfirm,
    bool showConfirm = false,
  }) {
    return AlertDialog(
      title: Text(
        'Run Automation',
        style: ThreadStockTypography.pageTitle(
          context,
          color: Theme.of(context).colorScheme.onSurface,
        ),
      ),
      scrollable: true,
      titlePadding: const EdgeInsets.fromLTRB(24, 24, 24, 0),
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      actionsAlignment: MainAxisAlignment.end,
      actionsOverflowAlignment: OverflowBarAlignment.end,
      actionsOverflowButtonSpacing: ThreadStockLayout.controlGap,
      content: SizedBox(width: 460, child: content),
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.standard,
            minimumSize: const Size(64, ThreadStockLayout.buttonHeight),
          ),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(showConfirm ? 'Cancel' : 'Close'),
        ),
        if (showConfirm)
          FilledButton(
            key: const Key('run_now_confirm_button'),
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.standard,
              minimumSize: const Size(64, ThreadStockLayout.buttonHeight),
            ),
            onPressed: onConfirm,
            child: const Text('Run Automation'),
          ),
      ],
    );
  }
}
