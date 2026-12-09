/// Operator for evaluating conditions.
enum ConditionOperator {
  equals,
  notEquals,
  greaterThan,
  lessThan,
  greaterThanOrEqual,
  lessThanOrEqual,
  contains,
  inList;

  static ConditionOperator fromString(String op) {
    switch (op.toLowerCase()) {
      case '=':
      case '==':
      case 'equals':
        return ConditionOperator.equals;
      case '!=':
      case '<>':
      case 'not_equals':
        return ConditionOperator.notEquals;
      case '>':
      case 'greater_than':
        return ConditionOperator.greaterThan;
      case '<':
      case 'less_than':
        return ConditionOperator.lessThan;
      case '>=':
      case 'greater_than_or_equal':
        return ConditionOperator.greaterThanOrEqual;
      case '<=':
      case 'less_than_or_equal':
        return ConditionOperator.lessThanOrEqual;
      case 'contains':
        return ConditionOperator.contains;
      case 'in':
      case 'in_list':
        return ConditionOperator.inList;
      default:
        return ConditionOperator.equals;
    }
  }

  String toDisplayString() {
    switch (this) {
      case ConditionOperator.equals:
        return 'is equal to';
      case ConditionOperator.notEquals:
        return 'is not equal to';
      case ConditionOperator.greaterThan:
        return 'is greater than';
      case ConditionOperator.lessThan:
        return 'is less than';
      case ConditionOperator.greaterThanOrEqual:
        return 'is at least';
      case ConditionOperator.lessThanOrEqual:
        return 'is at most';
      case ConditionOperator.contains:
        return 'contains';
      case ConditionOperator.inList:
        return 'is in';
    }
  }

  String toDbString() {
    switch (this) {
      case ConditionOperator.equals:
        return 'equals';
      case ConditionOperator.notEquals:
        return 'not_equals';
      case ConditionOperator.greaterThan:
        return 'greater_than';
      case ConditionOperator.lessThan:
        return 'less_than';
      case ConditionOperator.greaterThanOrEqual:
        return 'greater_than_or_equal';
      case ConditionOperator.lessThanOrEqual:
        return 'less_than_or_equal';
      case ConditionOperator.contains:
        return 'contains';
      case ConditionOperator.inList:
        return 'in_list';
    }
  }
}

/// Represents a condition within an automation rule.
class AutomationCondition {
  const AutomationCondition({
    required this.field,
    required this.operator,
    required this.value,
    this.label,
    this.secondaryLocationId,
    this.reserveBuffer = 0,
    this.lookbackDays,
  });

  final String field;
  final ConditionOperator operator;
  final dynamic value;
  final String? label;

  /// For regional surplus conditions: protected buffer at source location
  final String? secondaryLocationId;
  final int reserveBuffer;

  /// For stock coverage days calculation: sales history lookback period
  final int? lookbackDays;

  bool evaluate(Map<String, dynamic> context) {
    // Special handling for regional warehouse surplus:
    // source_available - protected_reserve > surplus_threshold
    if (field == 'regional_surplus') {
      final sourceAvailable =
          (context['source_available'] as num?)?.toDouble() ?? 0.0;
      final effectiveSurplus = sourceAvailable - reserveBuffer;
      final targetThreshold = (value as num?)?.toDouble() ?? 0.0;
      return effectiveSurplus > targetThreshold;
    }

    // Special handling for projected stock coverage in days
    if (field == 'projected_stock_coverage_days') {
      final availableQty =
          (context['available_qty'] as num?)?.toDouble() ?? 0.0;
      final avgDailySales =
          (context['average_daily_sales'] as num?)?.toDouble() ?? 0.0;

      // Prevent divide-by-zero: if zero sales velocity, no measurable depletion
      if (avgDailySales <= 0.0001) {
        return false;
      }
      final coverageDays = availableQty / avgDailySales;
      final threshold = (value as num?)?.toDouble() ?? 0.0;
      return coverageDays < threshold;
    }

    final dynamic actualValue = context[field];
    if (actualValue == null) return false;

    switch (operator) {
      case ConditionOperator.equals:
        return actualValue.toString() == value.toString();
      case ConditionOperator.notEquals:
        return actualValue.toString() != value.toString();
      case ConditionOperator.greaterThan:
        if (actualValue is num && value is num) {
          return actualValue > value;
        }
        return false;
      case ConditionOperator.lessThan:
        if (actualValue is num && value is num) {
          return actualValue < value;
        }
        return false;
      case ConditionOperator.greaterThanOrEqual:
        if (actualValue is num && value is num) {
          return actualValue >= value;
        }
        return false;
      case ConditionOperator.lessThanOrEqual:
        if (actualValue is num && value is num) {
          return actualValue <= value;
        }
        return false;
      case ConditionOperator.contains:
        return actualValue.toString().toLowerCase().contains(
          value.toString().toLowerCase(),
        );
      case ConditionOperator.inList:
        if (value is List) {
          return value
              .map((e) => e.toString())
              .contains(actualValue.toString());
        }
        return false;
    }
  }

  Map<String, dynamic> toJson() {
    return {
      'field': field,
      'operator': operator.toDbString(),
      'value': value,
      if (label != null) 'label': label,
      if (secondaryLocationId != null)
        'secondary_location_id': secondaryLocationId,
      if (reserveBuffer > 0) 'reserve_buffer': reserveBuffer,
      if (lookbackDays != null) 'lookback_days': lookbackDays,
    };
  }

  factory AutomationCondition.fromJson(Map<String, dynamic> json) {
    return AutomationCondition(
      field: json['field']?.toString() ?? '',
      operator: ConditionOperator.fromString(
        json['operator']?.toString() ?? 'equals',
      ),
      value: json['value'],
      label: json['label']?.toString(),
      secondaryLocationId: json['secondary_location_id']?.toString(),
      reserveBuffer: (json['reserve_buffer'] as num?)?.toInt() ?? 0,
      lookbackDays: (json['lookback_days'] as num?)?.toInt(),
    );
  }
}
