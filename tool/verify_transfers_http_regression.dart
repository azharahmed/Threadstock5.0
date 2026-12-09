// ==============================================================================
// ThreadStock 5.0 — Genuine Authenticated Transfers HTTP Regression Runner
// Target: public.list_stock_transfers(p_business_id uuid)
//
// Description:
//   Authenticated API verification with no business-data or schema writes.
//   Captures actual HTTP transport status codes and PostgREST error codes.
//   Enforces local loopback host and port 55321 before authentication.
//   Rejects URL credentials, unexpected base path, queries, and fragments.
//   Disables redirects (request.followRedirects = false) and treats them as failures.
//   Separates login identity verification from RPC assertions.
//   Clears transport status before each RPC and captures its response specifically.
//   Uses ephemeral Supabase clients per persona with local-only session signout.
//   Fails hard (exit code 1) when observed outcomes deviate from post-fix assertions.
// ==============================================================================

import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:supabase/supabase.dart';

/// Enforced local loopback port for Docker Supabase PostgREST
const int kEnforcedPort = 55321;

/// Supported transport boundary capturing the actual HTTP status code.
class _StatusCapturingHttpClient extends http.BaseClient {
  _StatusCapturingHttpClient(this._inner);

  final http.Client _inner;
  int? lastStatusCode;

  void validateUri(Uri uri) {
    if (uri.scheme != 'http' && uri.scheme != 'https') {
      throw StateError('Invalid endpoint scheme: ${uri.scheme}. Expected http or https.');
    }
    final host = uri.host.toLowerCase();
    if (host != '127.0.0.1' && host != 'localhost') {
      throw StateError('Rejected non-loopback host: $host. Only local loopback endpoints are permitted.');
    }
    if (uri.userInfo.isNotEmpty) {
      throw StateError('Endpoint contains URL credentials, which is strictly forbidden.');
    }
    if (uri.port != kEnforcedPort) {
      throw StateError('Rejected unexpected port ${uri.port}. Expected local Docker port $kEnforcedPort.');
    }
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    validateUri(request.url);
    request.followRedirects = false;
    final response = await _inner.send(request);
    lastStatusCode = response.statusCode;
    if (response.isRedirect || (response.statusCode >= 300 && response.statusCode < 400)) {
      throw StateError('Redirect response (HTTP ${response.statusCode}) to ${response.headers['location']} is forbidden. Redirects are treated as failures.');
    }
    return response;
  }

  @override
  void close() {
    _inner.close();
  }
}

/// Helper to authenticate and verify expected authenticated identity before RPC calls.
Future<bool> _authenticateAndConfirm({
  required SupabaseClient client,
  required String email,
  required String password,
  required String testName,
  required void Function(String, String) recordFailure,
}) async {
  try {
    final authRes = await client.auth.signInWithPassword(email: email, password: password);
    final user = authRes.user;
    if (user == null) {
      recordFailure(testName, 'Authentication succeeded but user object is null.');
      return false;
    }
    if (user.email?.toLowerCase() != email.toLowerCase()) {
      recordFailure(testName, 'Authentication returned unexpected identity: ${user.email} (expected $email).');
      return false;
    }
    return true;
  } catch (e) {
    recordFailure(testName, 'Authentication failed for $email: ${e.runtimeType}');
    return false;
  }
}

Future<void> main(List<String> args) async {
  stdout.writeln('====================================================================');
  stdout.writeln(' THREADSTOCK 5.0 — GENUINE AUTHENTICATED TRANSFERS HTTP RUNNER      ');
  stdout.writeln(' Mode: Post-Fix Fail-Closed Assertion Verification                   ');
  stdout.writeln(' Scope: Authenticated API verification (no business-data/schema writes)');
  stdout.writeln('====================================================================');

  // 1. Load local Supabase configuration
  final configFile = File('config/supabase.local.json');
  if (!configFile.existsSync()) {
    stderr.writeln('[ERROR] Local Supabase config not found at config/supabase.local.json');
    exit(1);
  }

  final config = jsonDecode(configFile.readAsStringSync()) as Map<String, dynamic>;
  final supabaseUrl = config['SUPABASE_URL'] as String?;
  final publishableKey = config['SUPABASE_PUBLISHABLE_KEY'] as String?;

  if (supabaseUrl == null || publishableKey == null) {
    stderr.writeln('[ERROR] Invalid config: SUPABASE_URL or SUPABASE_PUBLISHABLE_KEY missing');
    exit(1);
  }

  // 2. Parse and enforce local loopback endpoint and port 55321 before any network call
  final uri = Uri.parse(supabaseUrl);
  if (uri.scheme != 'http' && uri.scheme != 'https') {
    stderr.writeln('[ERROR] Invalid endpoint scheme: ${uri.scheme}');
    exit(1);
  }
  final host = uri.host.toLowerCase();
  if (host != '127.0.0.1' && host != 'localhost') {
    stderr.writeln('[ERROR] Rejected non-loopback endpoint: $host');
    exit(1);
  }
  if (uri.userInfo.isNotEmpty) {
    stderr.writeln('[ERROR] URL contains embedded credentials.');
    exit(1);
  }
  if (uri.port != kEnforcedPort) {
    stderr.writeln('[ERROR] Rejected port ${uri.port}. Permitted local port is strictly $kEnforcedPort.');
    exit(1);
  }
  if (uri.path.isNotEmpty && uri.path != '/') {
    stderr.writeln('[ERROR] Rejected unexpected base path in SUPABASE_URL: ${uri.path}');
    exit(1);
  }
  if (uri.hasQuery) {
    stderr.writeln('[ERROR] Rejected query string in SUPABASE_URL: ${uri.query}');
    exit(1);
  }
  if (uri.hasFragment) {
    stderr.writeln('[ERROR] Rejected fragment in SUPABASE_URL: ${uri.fragment}');
    exit(1);
  }

  // 3. Read test credentials securely from environment
  final testPassword = Platform.environment['THREADSTOCK_TEST_PASSWORD'] ??
      Platform.environment['TEST_PASSWORD'];
  if (testPassword == null || testPassword.isEmpty) {
    stderr.writeln('[ERROR] Environment variable THREADSTOCK_TEST_PASSWORD is not set.');
    stderr.writeln('        Set THREADSTOCK_TEST_PASSWORD to execute authenticated HTTP verification.');
    exit(1);
  }

  stdout.writeln('[INFO] Target endpoint: http://${uri.host}:$kEnforcedPort (Loopback verified)');
  stdout.writeln('[INFO] Client credentials: REDACTED (Loaded from environment)');

  const pilotBusinessId = '11111111-1111-1111-1111-111111111111';
  const rivalBusinessId = '99999999-9999-9999-9999-999999999999';
  const nonexistentBusinessId = '00000000-0000-0000-0000-000000000000';

  var testCount = 0;
  var failureCount = 0;

  void recordFailure(String testName, String reason) {
    failureCount++;
    stderr.writeln('  [FAIL] $testName: $reason');
  }

  void recordSuccess(String testName, String details) {
    stdout.writeln('  [PASS] $testName: $details');
  }

  // ----------------------------------------------------------------------------
  // CASE 1: Anonymous Caller (no JWT) -> Expected: HTTP 401/403 and code 42501
  // ----------------------------------------------------------------------------
  testCount++;
  stdout.writeln('\n--- [TEST 1/7] Anonymous Unauthenticated Caller against Pilot Business ---');
  {
    final transport = _StatusCapturingHttpClient(http.Client());
    final anonClient = SupabaseClient(
      supabaseUrl,
      publishableKey,
      httpClient: transport,
    );
    try {
      transport.lastStatusCode = null;
      final res = await anonClient.rpc(
        'list_stock_transfers',
        params: {'p_business_id': pilotBusinessId},
      );
      final count = (res is List) ? res.length : -1;
      final httpStatus = transport.lastStatusCode;
      recordFailure(
        'Anonymous Caller',
        'Unauthorized call succeeded with HTTP $httpStatus and returned $count rows. Expected 401/403 with code 42501.',
      );
    } catch (e) {
      final httpStatus = transport.lastStatusCode;
      if (e is PostgrestException && e.code == '42501' && (httpStatus == 401 || httpStatus == 403)) {
        recordSuccess(
          'Anonymous Caller',
          'Denied as expected (HTTP $httpStatus, PostgREST code: ${e.code})',
        );
      } else if (e is PostgrestException) {
        recordFailure(
          'Anonymous Caller',
          'Denied with unexpected PostgREST code: ${e.code} (HTTP $httpStatus). Expected code 42501 and HTTP 401/403.',
        );
      } else {
        recordFailure(
          'Anonymous Caller',
          'Unexpected error: ${e.runtimeType} (HTTP $httpStatus).',
        );
      }
    } finally {
      try {
        await anonClient.dispose();
      } catch (de) {
        stderr.writeln('  [CLEANUP WARNING] Client disposal failed: ${de.runtimeType}');
      }
      transport.close();
    }
  }

  // ----------------------------------------------------------------------------
  // CASE 2: Authorized Owner -> Expected: HTTP 200 and exactly 19 transfers
  // ----------------------------------------------------------------------------
  testCount++;
  stdout.writeln('\n--- [TEST 2/7] Authorized Business Owner (owner@pilot.local) ---');
  {
    final transport = _StatusCapturingHttpClient(http.Client());
    final client = SupabaseClient(
      supabaseUrl,
      publishableKey,
      httpClient: transport,
    );
    try {
      final loginOk = await _authenticateAndConfirm(
        client: client,
        email: 'owner@pilot.local',
        password: testPassword,
        testName: 'Authorized Owner',
        recordFailure: recordFailure,
      );
      if (loginOk) {
        transport.lastStatusCode = null;
        final res = await client.rpc(
          'list_stock_transfers',
          params: {'p_business_id': pilotBusinessId},
        );
        final httpStatus = transport.lastStatusCode;
        if (httpStatus != 200) {
          recordFailure(
            'Authorized Owner',
            'Unexpected HTTP status: $httpStatus (expected HTTP 200).',
          );
        } else if (res is! List) {
          recordFailure(
            'Authorized Owner',
            'Malformed response type: ${res.runtimeType} (expected List).',
          );
        } else if (res.length != 19) {
          recordFailure(
            'Authorized Owner',
            'Unexpected transfer count: ${res.length} (expected exactly 19).',
          );
        } else {
          recordSuccess(
            'Authorized Owner',
            'Successfully retrieved exactly 19 transfers (HTTP 200).',
          );
        }
      }
    } catch (e) {
      final httpStatus = transport.lastStatusCode;
      recordFailure(
        'Authorized Owner',
        'Unexpected RPC error: ${e is PostgrestException ? e.code : e.runtimeType} (HTTP $httpStatus).',
      );
    } finally {
      try {
        await client.auth.signOut(scope: SignOutScope.local);
      } catch (ce) {
        stderr.writeln('  [CLEANUP WARNING] Local session signout failed: ${ce.runtimeType}');
      }
      try {
        await client.dispose();
      } catch (de) {
        stderr.writeln('  [CLEANUP WARNING] Client disposal failed: ${de.runtimeType}');
      }
      transport.close();
    }
  }

  // ----------------------------------------------------------------------------
  // CASE 3: Unauthorized Rival Tenant -> Expected: HTTP 403 and code 42501
  // ----------------------------------------------------------------------------
  testCount++;
  stdout.writeln('\n--- [TEST 3/7] Unauthorized Rival Tenant (rival@pilot.local) against Pilot ---');
  {
    final transport = _StatusCapturingHttpClient(http.Client());
    final client = SupabaseClient(
      supabaseUrl,
      publishableKey,
      httpClient: transport,
    );
    try {
      final loginOk = await _authenticateAndConfirm(
        client: client,
        email: 'rival@pilot.local',
        password: testPassword,
        testName: 'Unauthorized Rival',
        recordFailure: recordFailure,
      );
      if (loginOk) {
        transport.lastStatusCode = null;
        final res = await client.rpc(
          'list_stock_transfers',
          params: {'p_business_id': pilotBusinessId},
        );
        final count = (res is List) ? res.length : -1;
        final httpStatus = transport.lastStatusCode;
        recordFailure(
          'Unauthorized Rival',
          'Cross-tenant access succeeded with HTTP $httpStatus and leaked $count rows! Expected HTTP 403 and code 42501.',
        );
      }
    } catch (e) {
      final httpStatus = transport.lastStatusCode;
      if (e is PostgrestException && e.code == '42501' && httpStatus == 403) {
        recordSuccess(
          'Unauthorized Rival',
          'Cross-tenant call rejected with HTTP 403 and SQLSTATE 42501.',
        );
      } else {
        recordFailure(
          'Unauthorized Rival',
          'Unexpected error: ${e is PostgrestException ? e.code : e.runtimeType} (HTTP $httpStatus). Expected HTTP 403 and code 42501.',
        );
      }
    } finally {
      try {
        await client.auth.signOut(scope: SignOutScope.local);
      } catch (ce) {
        stderr.writeln('  [CLEANUP WARNING] Local session signout failed: ${ce.runtimeType}');
      }
      try {
        await client.dispose();
      } catch (de) {
        stderr.writeln('  [CLEANUP WARNING] Client disposal failed: ${de.runtimeType}');
      }
      transport.close();
    }
  }

  // ----------------------------------------------------------------------------
  // CASE 4: Same-Business Cashier lacking permission -> Expected: HTTP 403 and code 42501
  // ----------------------------------------------------------------------------
  testCount++;
  stdout.writeln('\n--- [TEST 4/7] Cashier without transfers.view (cashier@pilot.local) against Pilot ---');
  {
    final transport = _StatusCapturingHttpClient(http.Client());
    final client = SupabaseClient(
      supabaseUrl,
      publishableKey,
      httpClient: transport,
    );
    try {
      final loginOk = await _authenticateAndConfirm(
        client: client,
        email: 'cashier@pilot.local',
        password: testPassword,
        testName: 'Unauthorized Cashier',
        recordFailure: recordFailure,
      );
      if (loginOk) {
        transport.lastStatusCode = null;
        final res = await client.rpc(
          'list_stock_transfers',
          params: {'p_business_id': pilotBusinessId},
        );
        final count = (res is List) ? res.length : -1;
        final httpStatus = transport.lastStatusCode;
        recordFailure(
          'Unauthorized Cashier',
          'RBAC bypass succeeded with HTTP $httpStatus and leaked $count rows! Expected HTTP 403 and code 42501.',
        );
      }
    } catch (e) {
      final httpStatus = transport.lastStatusCode;
      if (e is PostgrestException && e.code == '42501' && httpStatus == 403) {
        recordSuccess(
          'Unauthorized Cashier',
          'Cashier correctly rejected with HTTP 403 and SQLSTATE 42501.',
        );
      } else {
        recordFailure(
          'Unauthorized Cashier',
          'Unexpected error: ${e is PostgrestException ? e.code : e.runtimeType} (HTTP $httpStatus). Expected HTTP 403 and code 42501.',
        );
      }
    } finally {
      try {
        await client.auth.signOut(scope: SignOutScope.local);
      } catch (ce) {
        stderr.writeln('  [CLEANUP WARNING] Local session signout failed: ${ce.runtimeType}');
      }
      try {
        await client.dispose();
      } catch (de) {
        stderr.writeln('  [CLEANUP WARNING] Client disposal failed: ${de.runtimeType}');
      }
      transport.close();
    }
  }

  // ----------------------------------------------------------------------------
  // CASE 5: Authorized Rival on Own Empty Business -> Expected: HTTP 200 and 0 rows
  // ----------------------------------------------------------------------------
  testCount++;
  stdout.writeln('\n--- [TEST 5/7] Authorized Rival on Own Business (rival@pilot.local) ---');
  {
    final transport = _StatusCapturingHttpClient(http.Client());
    final client = SupabaseClient(
      supabaseUrl,
      publishableKey,
      httpClient: transport,
    );
    try {
      final loginOk = await _authenticateAndConfirm(
        client: client,
        email: 'rival@pilot.local',
        password: testPassword,
        testName: 'Authorized True-Empty',
        recordFailure: recordFailure,
      );
      if (loginOk) {
        transport.lastStatusCode = null;
        final res = await client.rpc(
          'list_stock_transfers',
          params: {'p_business_id': rivalBusinessId},
        );
        final httpStatus = transport.lastStatusCode;
        if (httpStatus != 200) {
          recordFailure(
            'Authorized True-Empty',
            'Unexpected HTTP status: $httpStatus (expected HTTP 200).',
          );
        } else if (res is! List) {
          recordFailure(
            'Authorized True-Empty',
            'Malformed response type: ${res.runtimeType} (expected List).',
          );
        } else if (res.isNotEmpty) {
          recordFailure(
            'Authorized True-Empty',
            'Unexpected row count: ${res.length} (expected 0).',
          );
        } else {
          recordSuccess(
            'Authorized True-Empty',
            'Clean empty array returned (HTTP 200, 0 rows).',
          );
        }
      }
    } catch (e) {
      final httpStatus = transport.lastStatusCode;
      recordFailure(
        'Authorized True-Empty',
        'Authorized caller unexpectedly denied on own business: ${e is PostgrestException ? e.code : e.runtimeType} (HTTP $httpStatus).',
      );
    } finally {
      try {
        await client.auth.signOut(scope: SignOutScope.local);
      } catch (ce) {
        stderr.writeln('  [CLEANUP WARNING] Local session signout failed: ${ce.runtimeType}');
      }
      try {
        await client.dispose();
      } catch (de) {
        stderr.writeln('  [CLEANUP WARNING] Client disposal failed: ${de.runtimeType}');
      }
      transport.close();
    }
  }

  // ----------------------------------------------------------------------------
  // CASE 6: NULL Business ID Parameter -> Expected: HTTP 403 and code 42501
  // ----------------------------------------------------------------------------
  testCount++;
  stdout.writeln('\n--- [TEST 6/7] NULL Business ID Parameter by Authenticated Owner ---');
  {
    final transport = _StatusCapturingHttpClient(http.Client());
    final client = SupabaseClient(
      supabaseUrl,
      publishableKey,
      httpClient: transport,
    );
    try {
      final loginOk = await _authenticateAndConfirm(
        client: client,
        email: 'owner@pilot.local',
        password: testPassword,
        testName: 'NULL Business ID',
        recordFailure: recordFailure,
      );
      if (loginOk) {
        transport.lastStatusCode = null;
        final res = await client.rpc(
          'list_stock_transfers',
          params: {'p_business_id': null},
        );
        final count = (res is List) ? res.length : -1;
        final httpStatus = transport.lastStatusCode;
        recordFailure(
          'NULL Business ID',
          'NULL business ID call unexpectedly succeeded (HTTP $httpStatus, returned $count rows). Expected HTTP 403 and code 42501.',
        );
      }
    } catch (e) {
      final httpStatus = transport.lastStatusCode;
      if (e is PostgrestException && e.code == '42501' && httpStatus == 403) {
        recordSuccess(
          'NULL Business ID',
          'NULL business ID rejected with HTTP 403 and SQLSTATE 42501.',
        );
      } else {
        recordFailure(
          'NULL Business ID',
          'Unexpected error: ${e is PostgrestException ? e.code : e.runtimeType} (HTTP $httpStatus). Expected HTTP 403 and code 42501.',
        );
      }
    } finally {
      try {
        await client.auth.signOut(scope: SignOutScope.local);
      } catch (ce) {
        stderr.writeln('  [CLEANUP WARNING] Local session signout failed: ${ce.runtimeType}');
      }
      try {
        await client.dispose();
      } catch (de) {
        stderr.writeln('  [CLEANUP WARNING] Client disposal failed: ${de.runtimeType}');
      }
      transport.close();
    }
  }

  // ----------------------------------------------------------------------------
  // CASE 7: Nonexistent Business ID Parameter -> Expected: HTTP 403 and code 42501
  // ----------------------------------------------------------------------------
  testCount++;
  stdout.writeln('\n--- [TEST 7/7] Nonexistent Business ID by Authenticated Owner ---');
  {
    final transport = _StatusCapturingHttpClient(http.Client());
    final client = SupabaseClient(
      supabaseUrl,
      publishableKey,
      httpClient: transport,
    );
    try {
      final loginOk = await _authenticateAndConfirm(
        client: client,
        email: 'owner@pilot.local',
        password: testPassword,
        testName: 'Nonexistent Business ID',
        recordFailure: recordFailure,
      );
      if (loginOk) {
        transport.lastStatusCode = null;
        final res = await client.rpc(
          'list_stock_transfers',
          params: {'p_business_id': nonexistentBusinessId},
        );
        final count = (res is List) ? res.length : -1;
        final httpStatus = transport.lastStatusCode;
        recordFailure(
          'Nonexistent Business ID',
          'Nonexistent business ID unexpectedly succeeded (HTTP $httpStatus, returned $count rows). Expected HTTP 403 and code 42501.',
        );
      }
    } catch (e) {
      final httpStatus = transport.lastStatusCode;
      if (e is PostgrestException && e.code == '42501' && httpStatus == 403) {
        recordSuccess(
          'Nonexistent Business ID',
          'Nonexistent business ID rejected with HTTP 403 and SQLSTATE 42501.',
        );
      } else {
        recordFailure(
          'Nonexistent Business ID',
          'Unexpected error: ${e is PostgrestException ? e.code : e.runtimeType} (HTTP $httpStatus). Expected HTTP 403 and code 42501.',
        );
      }
    } finally {
      try {
        await client.auth.signOut(scope: SignOutScope.local);
      } catch (ce) {
        stderr.writeln('  [CLEANUP WARNING] Local session signout failed: ${ce.runtimeType}');
      }
      try {
        await client.dispose();
      } catch (de) {
        stderr.writeln('  [CLEANUP WARNING] Client disposal failed: ${de.runtimeType}');
      }
      transport.close();
    }
  }

  // ----------------------------------------------------------------------------
  // SUMMARY AND EXIT
  // ----------------------------------------------------------------------------
  stdout.writeln('\n====================================================================');
  stdout.writeln(' HTTP REGRESSION RUN SUMMARY                                        ');
  stdout.writeln(' Total Tests: $testCount | Failures: $failureCount                  ');
  stdout.writeln('====================================================================');

  if (failureCount > 0) {
    stderr.writeln('[VERIFICATION FAILURE] $failureCount of $testCount assertions failed.');
    exit(1);
  } else {
    stdout.writeln('[VERIFICATION SUCCESS] All $testCount assertions passed.');
    exit(0);
  }
}
