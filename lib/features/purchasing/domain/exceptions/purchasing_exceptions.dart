import 'package:supabase_flutter/supabase_flutter.dart';

/// Base exception for all purchasing domain failures.
abstract class PurchasingException implements Exception {
  final String userMessage;
  final String? technicalDetails;
  final String? code;

  const PurchasingException({
    required this.userMessage,
    this.technicalDetails,
    this.code,
  });

  @override
  String toString() =>
      '$runtimeType: $userMessage (code: $code, technical: $technicalDetails)';
}

/// Thrown when a Purchase Order or line is not found (P0002).
class PurchaseOrderNotFoundException extends PurchasingException {
  const PurchaseOrderNotFoundException({
    super.userMessage = 'Purchase order not found.',
    super.technicalDetails,
    super.code = 'P0002',
  });
}

/// Thrown when a Purchase Order cannot be received due to lifecycle status (22023).
class PurchaseOrderNotReceivableException extends PurchasingException {
  const PurchaseOrderNotReceivableException({
    super.userMessage =
        'Purchase order cannot receive items in its current status.',
    super.technicalDetails,
    super.code = '22023',
  });
}

/// Thrown when a Purchase Order has no destination location specified (22023).
class PurchaseOrderDestinationMissingException extends PurchasingException {
  const PurchaseOrderDestinationMissingException({
    super.userMessage =
        'Purchase order has no destination location. Set a Ship To location before receiving inventory.',
    super.technicalDetails,
    super.code = '22023',
  });
}

/// Thrown when destination location is inactive or invalid (22023).
class PurchaseOrderDestinationInactiveException extends PurchasingException {
  const PurchaseOrderDestinationInactiveException({
    super.userMessage =
        'Destination location is inactive or invalid for this business.',
    super.technicalDetails,
    super.code = '22023',
  });
}

/// Thrown when attempting to receive more units than ordered (22023 or check constraint).
class PurchaseOrderOverReceiptException extends PurchasingException {
  const PurchaseOrderOverReceiptException({
    super.userMessage = 'Received quantity exceeds remaining ordered quantity.',
    super.technicalDetails,
    super.code = '22023',
  });
}

/// Thrown when caller lacks purchasing permissions or authentication (42501).
class PurchasingPermissionDeniedException extends PurchasingException {
  const PurchasingPermissionDeniedException({
    super.userMessage =
        'Permission denied: purchasing.receive permission required.',
    super.technicalDetails,
    super.code = '42501',
  });
}

/// Thrown when a concurrency conflict, lock timeout, or duplicate key occurs (23505 / 40001).
class PurchaseOrderConcurrencyConflictException extends PurchasingException {
  const PurchaseOrderConcurrencyConflictException({
    super.userMessage =
        'A concurrency conflict occurred. Please retry your request.',
    super.technicalDetails,
    super.code = '23505',
  });
}

/// Thrown when receiving payload format, quantities, or line IDs are invalid (22023).
class InvalidReceiptPayloadException extends PurchasingException {
  const InvalidReceiptPayloadException({
    super.userMessage =
        'Invalid receiving payload. Please check line IDs and quantities.',
    super.technicalDetails,
    super.code = '22023',
  });
}

/// Thrown on network or connection errors when communicating with backend.
class PurchasingNetworkException extends PurchasingException {
  const PurchasingNetworkException({
    super.userMessage =
        'Network error while connecting to purchasing service. Please check your connection.',
    super.technicalDetails,
    super.code,
  });
}

/// Thrown when data received from backend violates local domain invariants.
class PurchasingDataValidationException extends PurchasingException {
  const PurchasingDataValidationException({
    required super.userMessage,
    super.technicalDetails,
    super.code,
  });
}

/// Generic fallback for unclassified purchasing errors.
class GenericPurchasingException extends PurchasingException {
  const GenericPurchasingException({
    super.userMessage =
        'An unexpected error occurred while processing the purchase order.',
    super.technicalDetails,
    super.code,
  });
}

/// Maps any raw error/PostgrestException to a typed domain PurchasingException.
PurchasingException mapPurchasingError(Object error) {
  if (error is PurchasingException) {
    return error;
  }

  if (error is PostgrestException) {
    final code = error.code ?? '';
    final msg = error.message;
    final details = error.details?.toString() ?? error.hint?.toString();

    // 42501 - Permission / Auth
    if (code == '42501' ||
        msg.contains('Permission denied') ||
        msg.contains('Authentication required')) {
      return PurchasingPermissionDeniedException(
        userMessage: 'Permission denied: purchasing.receive required.',
        technicalDetails: msg,
        code: code,
      );
    }

    // P0002 - Not Found
    if (code == 'P0002' ||
        msg.contains('Purchase order not found') ||
        msg.contains('do not exist in purchase order')) {
      return PurchaseOrderNotFoundException(
        userMessage: 'Purchase order or specified line items not found.',
        technicalDetails: msg,
        code: code,
      );
    }

    // 23505 - Unique constraint / duplicate key conflict
    if (code == '23505' ||
        msg.contains('already been used for another purchase order')) {
      return PurchaseOrderConcurrencyConflictException(
        userMessage:
            'The receipt idempotency key has already been used for another purchase order.',
        technicalDetails: msg,
        code: code,
      );
    }

    // 22023 - Data / Logic Invariants
    if (code == '22023') {
      if (msg.contains('has no destination location')) {
        return PurchaseOrderDestinationMissingException(
          userMessage:
              'Purchase order has no destination location. Set a Ship To location before receiving inventory.',
          technicalDetails: msg,
          code: code,
        );
      }
      if (msg.contains('is inactive') ||
          msg.contains('does not belong to business')) {
        return PurchaseOrderDestinationInactiveException(
          userMessage: 'Destination location is inactive or invalid.',
          technicalDetails: msg,
          code: code,
        );
      }
      if (msg.contains('remain to be received') || msg.contains('exceeds')) {
        return PurchaseOrderOverReceiptException(
          userMessage: 'Cannot receive more units than remain to be received.',
          technicalDetails: msg,
          code: code,
        );
      }
      if (msg.contains('Cannot receive items for purchase order in')) {
        return PurchaseOrderNotReceivableException(
          userMessage:
              'Cannot receive items for a purchase order in this status.',
          technicalDetails: msg,
          code: code,
        );
      }
      if (msg.contains('Invalid line_id') ||
          msg.contains('Invalid quantity') ||
          msg.contains('Duplicate line_id')) {
        return InvalidReceiptPayloadException(
          userMessage: 'Invalid receiving payload format or quantity.',
          technicalDetails: msg,
          code: code,
        );
      }
    }

    return GenericPurchasingException(
      userMessage: 'Failed to process purchase order operation.',
      technicalDetails: '$msg ($details)',
      code: code,
    );
  }

  final str = error.toString();
  if (str.toLowerCase().contains('network') ||
      str.toLowerCase().contains('socket') ||
      str.toLowerCase().contains('connection refused') ||
      str.toLowerCase().contains('timeout')) {
    return PurchasingNetworkException(
      userMessage:
          'Network error. Please verify your connection and try again.',
      technicalDetails: str,
    );
  }

  return GenericPurchasingException(
    userMessage: 'An unexpected purchasing error occurred.',
    technicalDetails: str,
  );
}
