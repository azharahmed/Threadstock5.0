import 'dart:convert';
import 'package:threadstock/core/logging/app_logger.dart';

/// Helper to safely inspect, trace, and decode JSON responses and persisted files.
///
/// Prevents passing empty strings, HTML error responses, or plain text into [jsonDecode],
/// which would otherwise throw opaque "Unable to parse JSON message: The document is empty" errors.
class JsonResponseHelper {
  JsonResponseHelper._();

  /// Decodes [raw] into a typed JSON value [T].
  ///
  /// Distinguishes:
  /// - Empty or whitespace-only bodies -> throws [FormatException] (or returns `null as T` if [allowEmpty] is true).
  /// - HTTP 204 No Content -> throws [FormatException] (or returns `null as T` if [allowEmpty] is true).
  /// - HTML error pages or non-JSON plain text -> throws [FormatException].
  /// - Malformed JSON -> throws descriptive [FormatException].
  ///
  /// Emits a structured [JsonParseTrace] in debug mode without exposing secrets.
  static T decodeJsonResponse<T>(
    String? raw, {
    required String source,
    int? statusCode,
    String? contentType,
    bool allowEmpty = false,
  }) {
    final trimmed = raw?.trim() ?? '';

    // Safe sanitization: truncate long bodies and avoid secrets
    final preview = trimmed.isEmpty
        ? '<empty>'
        : (trimmed.length > 120 ? '${trimmed.substring(0, 120)}...' : trimmed);

    AppLogger.debug('JsonParseTrace', '\n'
      '  source: $source\n'
      '  statusCode: ${statusCode ?? "n/a"}\n'
      '  contentType: ${contentType ?? "n/a"}\n'
      '  bodyLength: ${trimmed.length}\n'
      '  bodyPreview: $preview');

    // 1. Status 204 No Content
    if (statusCode == 204) {
      if (allowEmpty) {
        return null as T;
      }
      throw FormatException(
        '[$source] Received HTTP 204 No Content where non-empty JSON was expected.',
      );
    }

    // 2. Empty body
    if (trimmed.isEmpty) {
      if (allowEmpty) {
        return null as T;
      }
      throw FormatException(
        '[$source] Expected JSON response but received an empty body.',
      );
    }

    // 3. Inspect Content-Type / HTML payloads
    if (contentType != null) {
      final lowerCt = contentType.toLowerCase();
      if (lowerCt.contains('text/html') ||
          trimmed.startsWith('<!DOCTYPE') ||
          trimmed.startsWith('<html')) {
        throw FormatException(
          '[$source] Expected JSON but received HTML response (status: ${statusCode ?? "n/a"}).',
        );
      }
      if (lowerCt.contains('text/plain') &&
          !trimmed.startsWith('{') &&
          !trimmed.startsWith('[')) {
        throw FormatException(
          '[$source] Expected JSON but received plain-text message: "$preview".',
        );
      }
    } else {
      if (trimmed.startsWith('<!DOCTYPE') || trimmed.startsWith('<html')) {
        throw FormatException(
          '[$source] Expected JSON but received HTML error page.',
        );
      }
    }

    // 4. Safe jsonDecode execution
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! T) {
        throw FormatException(
          '[$source] Expected JSON of type $T, but parsed ${decoded.runtimeType}.',
        );
      }
      return decoded;
    } on FormatException catch (e) {
      throw FormatException('[$source] Malformed JSON payload: ${e.message}');
    }
  }

  /// Convenience wrapper for endpoints or cache files where an empty body is legitimately allowed
  /// and should resolve to `null` rather than throwing an exception.
  static T? decodeOptionalJsonResponse<T>(
    String? raw, {
    required String source,
    int? statusCode,
    String? contentType,
  }) {
    final trimmed = raw?.trim() ?? '';
    if (trimmed.isEmpty || statusCode == 204) {
      AppLogger.debug('JsonParseTrace', '\n'
        '  source: $source\n'
        '  statusCode: ${statusCode ?? "n/a"}\n'
        '  contentType: ${contentType ?? "n/a"}\n'
        '  bodyLength: 0\n'
        '  bodyPreview: <empty>');
      return null;
    }
    return decodeJsonResponse<T>(
      trimmed,
      source: source,
      statusCode: statusCode,
      contentType: contentType,
      allowEmpty: true,
    );
  }
}
