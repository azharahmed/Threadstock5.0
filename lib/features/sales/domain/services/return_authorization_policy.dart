import 'package:flutter/foundation.dart';

import '../../../../core/auth/authorization_service.dart';
import '../models/sale.dart';
import '../models/sale_return.dart';

/// Distinct authorization states for return operations.
enum ReturnPermissionStatus {
  loading,
  authorized,
  unauthorized,
  error,
}

/// Result of evaluating return eligibility on a specific sale.
@immutable
class ReturnEligibilityResult {
  const ReturnEligibilityResult({
    required this.isEligible,
    this.reason,
  });

  final bool isEligible;
  final String? reason;
}

/// Unified authorization and eligibility evaluation for sale returns.
@immutable
class ReturnAuthorizationResult {
  const ReturnAuthorizationResult({
    required this.permissionStatus,
    this.permissionMessage,
    required this.eligibilityResult,
  });

  final ReturnPermissionStatus permissionStatus;
  final String? permissionMessage;
  final ReturnEligibilityResult eligibilityResult;

  bool get isAuthorized =>
      permissionStatus == ReturnPermissionStatus.authorized;
  bool get isLoading => permissionStatus == ReturnPermissionStatus.loading;
  bool get isError => permissionStatus == ReturnPermissionStatus.error;
  bool get isUnauthorized =>
      permissionStatus == ReturnPermissionStatus.unauthorized;

  bool get isEligible => eligibilityResult.isEligible;
  String? get eligibilityMessage => eligibilityResult.reason;

  /// True ONLY when user has valid permission AND the sale is returnable.
  bool get canInitiateReturn => isAuthorized && isEligible;

  /// User-facing tooltip or helper text explaining why the action is disabled.
  String? get disabledReason {
    if (isLoading) {
      return 'Verifying return permissions...';
    }
    if (isError) {
      return 'Unable to verify return permission. Retry.';
    }
    if (isUnauthorized) {
      return permissionMessage ??
          "Your role doesn't have permission to process returns.";
    }
    if (!isEligible) {
      return eligibilityMessage ?? 'This sale is not eligible for returns.';
    }
    return null;
  }
}

/// Canonical single source of truth for sale return permissions and eligibility.
class ReturnAuthorizationPolicy {
  ReturnAuthorizationPolicy({AuthorizationService? auth})
      : _authService = auth;

  final AuthorizationService? _authService;

  static final ReturnAuthorizationPolicy instance =
      ReturnAuthorizationPolicy();

  AuthorizationService get _auth =>
      _authService ?? AuthorizationService.instance;

  /// Evaluates user permission to perform returns (`sales.refund`).
  ReturnPermissionStatus evaluatePermission({AuthorizationService? auth}) {
    final service = auth ?? _auth;

    if (service.isLoading) {
      return ReturnPermissionStatus.loading;
    }

    if (service.hasLoadError) {
      return ReturnPermissionStatus.error;
    }

    if (!service.isLoaded) {
      return ReturnPermissionStatus.loading;
    }

    if (service.can('sales.refund')) {
      return ReturnPermissionStatus.authorized;
    }

    return ReturnPermissionStatus.unauthorized;
  }

  /// Evaluates sale eligibility separate from user authorization.
  ReturnEligibilityResult evaluateSaleEligibility(
    Sale? sale, {
    List<SaleReturn>? returns,
  }) {
    if (sale == null) {
      return const ReturnEligibilityResult(
        isEligible: false,
        reason: 'Sale record not found.',
      );
    }

    final normalizedStatus = sale.status.toLowerCase().trim();

    if (normalizedStatus == 'refunded') {
      return const ReturnEligibilityResult(
        isEligible: false,
        reason: 'This sale has already been fully refunded.',
      );
    }

    if (normalizedStatus == 'cancelled' || normalizedStatus == 'void') {
      return const ReturnEligibilityResult(
        isEligible: false,
        reason: 'Cancelled sales cannot be returned.',
      );
    }

    if (normalizedStatus != 'completed' &&
        normalizedStatus != 'partially_refunded') {
      return ReturnEligibilityResult(
        isEligible: false,
        reason:
            'Only completed sales can be returned (current status: ${sale.status}).',
      );
    }

    if (sale.items.isEmpty) {
      return const ReturnEligibilityResult(
        isEligible: false,
        reason: 'This sale contains no purchased items.',
      );
    }

    // Inspect returnable quantities if returns history is provided
    if (returns != null) {
      final relevantReturns = returns.where(
        (r) =>
            (r.saleId == sale.id || r.saleNumber == sale.saleNumber) &&
            r.status == 'completed',
      );

      final totalSold =
          sale.items.fold<int>(0, (sum, item) => sum + item.quantity);
      final totalReturned = relevantReturns
          .expand((r) => r.lines)
          .fold<int>(0, (sum, line) => sum + line.quantity);

      if (totalSold > 0 && totalReturned >= totalSold) {
        return const ReturnEligibilityResult(
          isEligible: false,
          reason: 'All items in this sale have already been returned.',
        );
      }
    }

    return const ReturnEligibilityResult(isEligible: true);
  }

  /// Evaluates both authorization and eligibility together.
  ReturnAuthorizationResult evaluate({
    required Sale? sale,
    List<SaleReturn>? returns,
    AuthorizationService? auth,
  }) {
    final permStatus = evaluatePermission(auth: auth);
    final String? permMessage = permStatus ==
            ReturnPermissionStatus.unauthorized
        ? "Your role doesn't have permission to process returns."
        : permStatus == ReturnPermissionStatus.error
            ? 'Unable to verify return permission. Retry.'
            : null;

    final eligResult = evaluateSaleEligibility(sale, returns: returns);

    return ReturnAuthorizationResult(
      permissionStatus: permStatus,
      permissionMessage: permMessage,
      eligibilityResult: eligResult,
    );
  }
}
