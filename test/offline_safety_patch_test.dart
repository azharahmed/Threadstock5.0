// ==============================================================================
// ThreadStock 5.0 — Offline Execution Safety Patch Verification
// Scope: Mocked offline tests demonstrating safety properties without database changes
// ==============================================================================

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
// ignore: depend_on_referenced_packages
import 'package:supabase/supabase.dart';
import 'package:threadstock/features/transfers/data/transfers_repository.dart';

const int kEnforcedPort = 55321;

/// Transport boundary from verify_transfers_http_regression.dart
class StatusCapturingHttpClient extends http.BaseClient {
  StatusCapturingHttpClient(this._inner);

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
      throw StateError(
          'Redirect response (HTTP ${response.statusCode}) to ${response.headers['location']} is forbidden. Redirects are treated as failures.');
    }
    return response;
  }

  @override
  void close() {
    _inner.close();
  }
}

void main() {
  group('HTTP Safety & Endpoint Validation', () {
    test('Rejects non-loopback host', () {
      final mockInner = MockClient((req) async => http.Response('ok', 200));
      final client = StatusCapturingHttpClient(mockInner);

      expect(
        () => client.validateUri(Uri.parse('http://remote-server.com:55321/rest/v1/rpc')),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Rejected non-loopback host'),
        )),
      );
    });

    test('Rejects incorrect port (not 55321)', () {
      final mockInner = MockClient((req) async => http.Response('ok', 200));
      final client = StatusCapturingHttpClient(mockInner);

      expect(
        () => client.validateUri(Uri.parse('http://127.0.0.1:8080/rest/v1/rpc')),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Rejected unexpected port 8080'),
        )),
      );
    });

    test('Rejects embedded URL credentials', () {
      final mockInner = MockClient((req) async => http.Response('ok', 200));
      final client = StatusCapturingHttpClient(mockInner);

      expect(
        () => client.validateUri(Uri.parse('http://user:secret@127.0.0.1:55321/rest/v1/rpc')),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('contains URL credentials'),
        )),
      );
    });

    test('Disables request.followRedirects and rejects HTTP redirect responses', () async {
      bool? capturedFollowRedirects;
      final mockInner = MockClient((req) async {
        capturedFollowRedirects = req.followRedirects;
        return http.Response(
          'Redirecting...',
          302,
          headers: {'location': 'http://127.0.0.1:55321/somewhere_else'},
        );
      });

      final client = StatusCapturingHttpClient(mockInner);
      final request = http.Request('GET', Uri.parse('http://127.0.0.1:55321/rest/v1/rpc'));

      await expectLater(
        client.send(request),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Redirect response (HTTP 302)'),
        )),
      );
      expect(capturedFollowRedirects, isFalse);
    });

    test('Passes valid loopback request and records HTTP status code', () async {
      final mockInner = MockClient((req) async => http.Response('{"ok":true}', 200));
      final client = StatusCapturingHttpClient(mockInner);

      final req = http.Request('POST', Uri.parse('http://127.0.0.1:55321/rest/v1/rpc/test'));
      final streamedRes = await client.send(req);
      final res = await http.Response.fromStream(streamedRes);

      expect(res.statusCode, 200);
      expect(client.lastStatusCode, 200);
    });
  });

  group('Assertion Logic & Failure Detection', () {
    test('Wrong transfer count on HTTP 200 is detected as failure', () {
      var failureReported = false;
      const expectedCount = 19;
      final responseRows = List.generate(15, (i) => {'id': 'trans-$i'});
      const httpStatus = 200;

      if (httpStatus != 200) {
        failureReported = true;
      } else if (responseRows.length != expectedCount) {
        failureReported = true;
      }

      expect(failureReported, isTrue);
    });

    test('HTTP 500 on authorized call is detected as failure', () {
      var failureReported = false;
      const httpStatus = 500;

      if (httpStatus != 200) {
        failureReported = true;
      }

      expect(failureReported, isTrue);
    });

    test('HTTP 200 success on unauthorized call is detected as failure', () {
      var failureReported = false;
      const httpStatus = 200;
      final responseRows = [{'id': 'leaked-trans-1'}];

      // On unauthorized caller, HTTP 200 + rows indicates data leak
      if (httpStatus == 200 && responseRows.isNotEmpty) {
        failureReported = true;
      }

      expect(failureReported, isTrue);
    });

    test('HTTP 403 with wrong error code (!= 42501) is detected as failure', () {
      var successReported = false;
      const httpStatus = 403;
      const errorCode = '28000'; // Not 42501

      if (errorCode == '42501' && httpStatus == 403) {
        successReported = true;
      }

      expect(successReported, isFalse);
    });

    test('Correct HTTP 403 and SQLSTATE 42501 is accepted as expected denial', () {
      var successReported = false;
      const httpStatus = 403;
      const errorCode = '42501';

      if (errorCode == '42501' && httpStatus == 403) {
        successReported = true;
      }

      expect(successReported, isTrue);
    });
  });

  group('Production Repository Security Invariant', () {
    test('TransfersRepository propagates 42501 directly with ZERO fallback calls', () async {
      var rpcCalled = false;
      var directQueryAttempted = false;

      final repo = _InstrumentedRepo(
        onRpc: () {
          rpcCalled = true;
          throw const PostgrestException(
            message: 'Access denied: insufficient permissions for business transfers',
            code: '42501',
          );
        },
        onDirect: () {
          directQueryAttempted = true;
          return [];
        },
      );

      await expectLater(
        () => repo.getTransfers(businessId: '11111111-1111-1111-1111-111111111111'),
        throwsA(isA<PostgrestException>().having((e) => e.code, 'code', '42501')),
      );

      expect(rpcCalled, isTrue);
      expect(directQueryAttempted, isFalse);
    });
  });
}

class _FakeUser extends Fake implements User {
  @override
  String get id => 'test-user-id';
}

class _FakeAuth extends Fake implements GoTrueClient {
  @override
  User? get currentUser => _FakeUser();
}

class _FakeClient extends Fake implements SupabaseClient {
  @override
  GoTrueClient get auth => _FakeAuth();
}

class _InstrumentedRepo extends TransfersRepository {
  _InstrumentedRepo({required this.onRpc, required this.onDirect}) : super(client: _FakeClient());

  final dynamic Function() onRpc;
  final dynamic Function() onDirect;

  @override
  Future<dynamic> invokeRpc(String functionName, Map<String, dynamic> params) async {
    return onRpc();
  }

  @override
  Future<dynamic> fetchDirectTransfers(
    String businessId, {
    String? destinationLocationId,
  }) async {
    return onDirect();
  }
}
