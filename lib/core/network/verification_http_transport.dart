import 'dart:async';
import 'dart:convert';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
import '../config/app_environment.dart';

/// Exception thrown when an unauthorized write or mutation is intercepted in verification mode.
class VerificationWriteBlockedException implements Exception {
  const VerificationWriteBlockedException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Exception thrown when auth traffic (login/refresh) is intercepted in verification mode.
class VerificationAuthBlockedException implements Exception {
  const VerificationAuthBlockedException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Exception thrown when destination origin, credentials, or path validation fails in verification mode.
class VerificationSecurityBlockedException implements Exception {
  const VerificationSecurityBlockedException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// An HTTP transport boundary for the shared Supabase client that enforces
/// read-only verification constraints, fail-closed destination checks, and
/// strict RPC allowlisting before network forwarding.
class VerificationHttpTransport extends http.BaseClient {
  VerificationHttpTransport({
    http.Client? inner,
    this.allowSingleOwnerLogin = false,
  })  : _inner = inner ?? http.Client(),
        _loginBudget = allowSingleOwnerLogin ? 1 : 0;

  final http.Client _inner;

  /// Explicit, separate option to permit exactly one owner login.
  /// Defaults to false (preserving complete auth denial).
  final bool allowSingleOwnerLogin;

  /// Strictly bounded single-attempt login budget.
  /// Reserved synchronously immediately before forwarding; never restored on error/failure.
  int _loginBudget;

  /// Current remaining login budget for testing and diagnostics.
  int get loginBudget => _loginBudget;

  static const String approvedOwnerEmail = 'owner@pilot.local';
  static const String approvedOwnerUserId =
      'b5859677-b28c-4154-8f10-444b2232770c';

  /// The six authoritative transfer mutation RPCs prohibited in verification mode.
  static const Set<String> prohibitedTransferMutationRpcs = {
    'create_stock_transfer',
    'ship_stock_transfer',
    'receive_stock_transfer',
    'cancel_stock_transfer',
    'resolve_transfer_discrepancy',
    'recover_resolved_transfer_stock',
  };

  /// The strict allowlist of documented read-only RPCs and their permitted HTTP methods.
  /// Only documented read-only RPCs with demonstrated necessity are included.
  static const Map<String, Set<String>> allowedReadOnlyRpcMethods = {
    'list_stock_transfers': {'POST'},
  };

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Only enforce verification guards if verification mode is active
    if (!AppEnvironment.isVerificationMode) {
      return _inner.send(request);
    }

    // 1. Destination validation (Origin & UserInfo):
    // Enforce exact approved origin: http://127.0.0.1:55321
    final uri = request.url;
    if (uri.scheme.toLowerCase() != 'http' ||
        uri.host != '127.0.0.1' ||
        uri.port != 55321) {
      throw VerificationSecurityBlockedException(
        'VERIFICATION DESTINATION GUARD: Request destination "${uri.scheme}://${uri.host}:${uri.port}" is not authorized. Must be "http://127.0.0.1:55321".',
      );
    }

    if (uri.userInfo.isNotEmpty) {
      throw const VerificationSecurityBlockedException(
        'VERIFICATION DESTINATION GUARD: Request contains user credentials in URL.',
      );
    }

    final path = uri.path;
    final method = request.method.toUpperCase();

    // 2. Separate classification for Auth traffic:
    if (path.contains('/auth/v1/')) {
      return _handleAuthRequest(request, uri, path, method);
    }

    // 3. RPC Endpoint Routing: Must fail closed for every unapproved RPC across ALL methods.
    // The ONLY permitted RPC endpoint is POST /rest/v1/rpc/list_stock_transfers.
    final hasRpcSegment =
        uri.pathSegments.contains('rpc') || path.contains('/rpc');
    if (hasRpcSegment) {
      // Reject any alternate or foreign prefixes (e.g. /functions/v1/rpc/..., /rpc/...)
      if (!path.startsWith('/rest/v1/rpc/')) {
        if (path == '/rest/v1/rpc') {
          throw const VerificationWriteBlockedException(
            'VERIFICATION GUARD: Malformed RPC endpoint path "/rest/v1/rpc".',
          );
        }
        throw VerificationSecurityBlockedException(
          'VERIFICATION SECURITY GUARD: Foreign or alternate RPC endpoint prefix in "$path" is strictly prohibited. Permitted RPC path prefix is "/rest/v1/rpc/".',
        );
      }

      final segments = uri.pathSegments;
      if (segments.length != 4 ||
          segments[0] != 'rest' ||
          segments[1] != 'v1' ||
          segments[2] != 'rpc' ||
          segments[3].isEmpty ||
          segments.any((s) => s.isEmpty)) {
        throw VerificationWriteBlockedException(
          'VERIFICATION GUARD: Malformed RPC endpoint path "$path".',
        );
      }

      final rpcName = segments[3];

      // Prohibit all six transfer mutation RPCs explicitly
      if (prohibitedTransferMutationRpcs.contains(rpcName)) {
        throw VerificationWriteBlockedException(
          'VERIFICATION GUARD: Mutating transfer RPC "$rpcName" is strictly prohibited in verification mode.',
        );
      }

      // Check against explicit allowlist of documented read-only RPCs and required methods
      final allowedMethods = allowedReadOnlyRpcMethods[rpcName];
      if (allowedMethods == null) {
        throw VerificationWriteBlockedException(
          'VERIFICATION GUARD: Unapproved RPC "$rpcName" with method [$method] is strictly prohibited in verification mode.',
        );
      }

      if (!allowedMethods.contains(method)) {
        throw VerificationWriteBlockedException(
          'VERIFICATION GUARD: RPC "$rpcName" method [$method] is not in permitted methods $allowedMethods.',
        );
      }

      // Approved read-only RPC with allowed method (POST /rest/v1/rpc/list_stock_transfers)
      return _inner.send(request);
    }

    // 4. REST Table Endpoints (/rest/v1/<table>)
    if (path.startsWith('/rest/v1/')) {
      // Direct table writes: POST (insert), PATCH (update), PUT (upsert), DELETE (delete)
      if (method == 'POST' ||
          method == 'PATCH' ||
          method == 'PUT' ||
          method == 'DELETE') {
        throw VerificationWriteBlockedException(
          'VERIFICATION GUARD: Direct table write [$method] on "$path" is strictly prohibited in verification mode.',
        );
      }

      // Permitted table reads: GET or HEAD
      if (method == 'GET' || method == 'HEAD') {
        return _inner.send(request);
      }

      throw VerificationWriteBlockedException(
        'VERIFICATION GUARD: Unexpected HTTP method [$method] on "$path" is prohibited in verification mode.',
      );
    }

    // 5. Any other foreign or unexpected path
    throw VerificationSecurityBlockedException(
      'VERIFICATION GUARD: Unrecognized endpoint path "$path" is prohibited in verification mode.',
    );
  }

  Future<http.StreamedResponse> _handleAuthRequest(
    http.BaseRequest request,
    Uri uri,
    String path,
    String method,
  ) async {
    // A. Minimum exact authenticated user-read endpoint needed by supported SDK flow:
    // GET /auth/v1/user with no query parameters
    if (path == '/auth/v1/user') {
      if (method == 'GET' && uri.queryParameters.isEmpty) {
        return _inner.send(request);
      }
      throw const VerificationSecurityBlockedException(
        'VERIFICATION AUTH GUARD: Only parameterless GET is permitted on "/auth/v1/user".',
      );
    }

    // B. Token endpoint (/auth/v1/token)
    if (path == '/auth/v1/token') {
      // 1. Default denial: if single-owner-login option is NOT enabled, fail closed.
      if (!allowSingleOwnerLogin) {
        throw const VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Auth endpoint "/auth/v1/token" (login/refresh) is not authorized in default verification mode.',
        );
      }

      // 2. Reject non-POST methods without consuming the password-login allowance.
      if (method != 'POST') {
        throw const VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Authentication endpoint requires POST method.',
        );
      }

      // 3. Require exactly one query parameter 'grant_type=password'; reject ambiguous/duplicate/extraneous parameters.
      final grantParams = uri.queryParametersAll['grant_type'];
      if (uri.queryParametersAll.length != 1 ||
          grantParams == null ||
          grantParams.length != 1) {
        throw const VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Ambiguous, missing, or extraneous query parameters on auth endpoint. Must contain exactly one "grant_type=password".',
        );
      }

      // 4. Reject prohibited refresh requests or unsupported grants without consuming the password-login allowance.
      if (grantParams.first != 'password') {
        if (grantParams.first == 'refresh_token') {
          throw const VerificationAuthBlockedException(
            'VERIFICATION AUTH GUARD: Token refresh is prohibited in verification mode.',
          );
        }
        throw VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Unsupported grant_type "${grantParams.first}". Only "password" is permitted.',
        );
      }

      // 5. Unsupported request forms (must be http.Request)
      if (request is! http.Request) {
        throw const VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Unsupported request payload form on auth endpoint.',
        );
      }

      final contentType = request.headers['content-type'] ?? '';
      if (!contentType.toLowerCase().contains('application/json')) {
        throw const VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Auth request must specify Content-Type application/json.',
        );
      }

      // 6. Inspect payload for email owner@pilot.local without logging credentials
      Map<String, dynamic> bodyJson;
      try {
        final decoded = jsonDecode(request.body);
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Payload is not a JSON object');
        }
        bodyJson = decoded;
      } catch (_) {
        throw const VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Malformed or unparseable JSON payload on auth endpoint.',
        );
      }

      if (bodyJson['email'] != approvedOwnerEmail) {
        throw const VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Single owner login is strictly restricted to "owner@pilot.local".',
        );
      }

      // 7. ALL ELIGIBILITY CHECKS PASSED: Synchronously reserve single-attempt allowance immediately before forwarding.
      // The budget is never restored upon failure, timeout, redirect, or rejected response.
      if (_loginBudget <= 0) {
        throw const VerificationAuthBlockedException(
          'VERIFICATION AUTH GUARD: Single owner login budget exhausted. No further authentication requests are permitted.',
        );
      }
      _loginBudget--; // synchronously reserved immediately before forwarding

      // Disable redirect following on forwarded authentication request
      request.followRedirects = false;
      request.maxRedirects = 0;

      final response = await _inner.send(request);

      // Reject redirect responses
      if (response.statusCode >= 300 && response.statusCode < 400) {
        throw VerificationSecurityBlockedException(
          'VERIFICATION AUTH GUARD: Redirect response (${response.statusCode}) from auth endpoint is strictly prohibited.',
        );
      }

      // If response is not 200 (e.g. 400, 401, 500), forward response to SDK for clean error presentation.
      // Note: budget was already synchronously decremented and remains 0.
      if (response.statusCode != 200) {
        return response;
      }

      // Validate successful response in memory before releasing to SDK
      final responseBytes = await response.stream.toBytes();
      Map<String, dynamic> resJson;
      try {
        final decoded = jsonDecode(utf8.decode(responseBytes));
        if (decoded is! Map<String, dynamic>) {
          throw const FormatException('Auth response is not a JSON object');
        }
        resJson = decoded;
      } catch (_) {
        throw const VerificationSecurityBlockedException(
          'VERIFICATION AUTH GUARD: Malformed or unparseable JSON in auth response.',
        );
      }

      // Validate user identity and role
      final user = resJson['user'];
      if (user is! Map<String, dynamic>) {
        throw const VerificationSecurityBlockedException(
          'VERIFICATION AUTH GUARD: Missing or invalid "user" object in auth response.',
        );
      }
      if (user['id'] != approvedOwnerUserId) {
        throw VerificationSecurityBlockedException(
          'VERIFICATION AUTH GUARD: User identity "${user['id']}" in auth response does not match approved owner UUID "$approvedOwnerUserId".',
        );
      }
      if (user['role'] != 'authenticated') {
        throw VerificationSecurityBlockedException(
          'VERIFICATION AUTH GUARD: User role "${user['role']}" in auth response is not "authenticated".',
        );
      }

      // Validate access token presence
      final accessToken = resJson['access_token'];
      if (accessToken is! String || accessToken.isEmpty) {
        throw const VerificationSecurityBlockedException(
          'VERIFICATION AUTH GUARD: Missing or empty access_token in auth response.',
        );
      }

      // Decoding JWT claims is a consistency check; this is NOT cryptographic signature verification.
      _validateJwtClaimsConsistency(accessToken);

      return http.StreamedResponse(
        http.ByteStream.fromBytes(responseBytes),
        response.statusCode,
        contentLength: responseBytes.length,
        request: response.request,
        headers: response.headers,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
        reasonPhrase: response.reasonPhrase,
      );
    }

    // All other auth endpoints (recover, signup, magiclink, otp, logout, etc.) are blocked
    throw VerificationAuthBlockedException(
      'VERIFICATION AUTH GUARD: Auth endpoint "$path" is strictly prohibited in verification mode.',
    );
  }

  /// Consistency check on JWT claims in memory (sub, role, future exp).
  /// NOTE: This is a payload sanity check, NOT cryptographic signature verification.
  static void _validateJwtClaimsConsistency(String token) {
    final parts = token.split('.');
    if (parts.length != 3) {
      throw const VerificationSecurityBlockedException(
        'VERIFICATION AUTH GUARD: JWT access token must consist of exactly 3 parts.',
      );
    }
    Map<String, dynamic> claims;
    try {
      final normalized = base64Url.normalize(parts[1]);
      final payloadBytes = base64Url.decode(normalized);
      final decoded = jsonDecode(utf8.decode(payloadBytes));
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('JWT payload is not a JSON object');
      }
      claims = decoded;
    } catch (_) {
      throw const VerificationSecurityBlockedException(
        'VERIFICATION AUTH GUARD: Failed to decode JWT payload for claims consistency check.',
      );
    }

    if (claims['sub'] != approvedOwnerUserId) {
      throw VerificationSecurityBlockedException(
        'VERIFICATION AUTH GUARD: JWT subject "${claims['sub']}" does not match approved owner UUID "$approvedOwnerUserId".',
      );
    }

    if (claims['role'] != 'authenticated') {
      throw VerificationSecurityBlockedException(
        'VERIFICATION AUTH GUARD: JWT role "${claims['role']}" is not "authenticated".',
      );
    }

    final exp = claims['exp'];
    if (exp is! int) {
      throw const VerificationSecurityBlockedException(
        'VERIFICATION AUTH GUARD: JWT exp claim must be an integer.',
      );
    }
    final nowSeconds = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    if (exp <= nowSeconds) {
      throw const VerificationSecurityBlockedException(
        'VERIFICATION AUTH GUARD: JWT token expiry is in the past (expired token).',
      );
    }
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}
