import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthClientOptions, AuthFlowType, PostgrestException, Supabase, SupabaseClient;
import 'package:threadstock/core/config/app_environment.dart';

import '../harness/helpers.dart';
import '../harness/recorder.dart';
import 'session.dart';

/// A separate signed-in user (own Supabase client) used to check permissions.
class Actor {
  Actor(this.c, this.userId, this.email, this.role);
  final SupabaseClient c;
  final String userId;
  final String email;
  final String role;
}

/// Retries requests the free-tier gateway rejects while its connection pool is saturated
/// (HTTP 502/503/504, PGRST003). That is an infrastructure hiccup, not an app bug.
class _PatientClient extends http.BaseClient {
  final http.Client _inner = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    // Only requests without a body stream can be replayed safely.
    final body = request is http.Request ? request.bodyBytes : null;
    for (var attempt = 0;; attempt++) {
      final req = request is http.Request
          ? (http.Request(request.method, request.url)
            ..headers.addAll(request.headers)
            ..bodyBytes = body!)
          : request;
      final res = await _inner.send(req);
      final transient = res.statusCode == 502 || res.statusCode == 503 || res.statusCode == 504;
      if (!transient || attempt >= 6 || request is! http.Request) return res;
      await res.stream.drain<void>();
      await Future<void>.delayed(Duration(seconds: 3 * (attempt + 1)));
    }
  }
}

SupabaseClient newClient() => SupabaseClient(
  AppEnvironment.supabaseUrl,
  AppEnvironment.supabasePublishableKey,
  httpClient: _PatientClient(),
  authOptions: const AuthClientOptions(authFlowType: AuthFlowType.implicit),
);

/// Waits (up to [maxMinutes]) until the database answers a trivial query, so a saturated test
/// project does not turn every later case into a false failure. Returns false if it never recovers.
Future<bool> waitForDatabase(WidgetTester t, {int maxMinutes = 6}) async {
  final end = DateTime.now().add(Duration(minutes: maxMinutes));
  var first = true;
  while (DateTime.now().isBefore(end)) {
    try {
      await Supabase.instance.client.from('businesses').select('id').limit(1);
      return true;
    } on PostgrestException catch (e) {
      // "permission denied" (42501 / 401) means the database answered; we are simply signed out.
      if (e.code == '42501' || e.code == '401') return true;
      if (first) {
        Recorder.instance.step('Database not answering yet ($e); waiting for it to recover');
        first = false;
      }
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 10)));
    } catch (e) {
      if (first) {
        Recorder.instance.step('Database not answering yet ($e); waiting for it to recover');
        first = false;
      }
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 10)));
    }
  }
  return false;
}

int nInt(Object? v) => (v as num?)?.toInt() ?? 0;

Future<Map<String, dynamic>> rpcMap(SupabaseClient c, String fn, Map<String, dynamic> params) async {
  final res = await c.rpc(fn, params: params);
  return res is Map ? Map<String, dynamic>.from(res) : {'result': res};
}

Future<String?> rpcErr(SupabaseClient c, String fn, Map<String, dynamic> params) async {
  try {
    final r = await rpcMap(c, fn, params);
    if (r['success'] == false) return '${r['message'] ?? r}';
    return null;
  } on PostgrestException catch (e) {
    return e.message;
  } catch (e) {
    return '$e';
  }
}

/// Runs [action] and returns the database error text, or null if it succeeded.
Future<String?> dbErr(Future<dynamic> Function() action) async {
  try {
    await action();
    return null;
  } on PostgrestException catch (e) {
    return e.message;
  } catch (e) {
    return '$e';
  }
}

/// Signs up a new user, invites them to the business with [role] and accepts.
Future<Actor> createEmployee(TestSession s, {required String role, required String tag, String? locationId}) async {
  final owner = Supabase.instance.client;
  final biz = s.businessId!;
  final roles = await owner.from('roles').select('id, name').eq('business_id', biz);
  String? roleId;
  for (final r in roles as List) {
    if (r['name'] == role) roleId = '${r['id']}';
  }
  if (roleId == null) {
    failTest('Role "$role" not found (available: ${roles.map((r) => r['name']).join(', ')})');
  }
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final email = 'tsx.$tag.$stamp@${RunSettings.emailDomain}';
  final c = newClient();
  final res = await c.auth.signUp(
    email: email,
    password: 'TsAct#59124x',
    data: {'full_name': 'Test ${tag.toUpperCase()}', 'username': 'tsx_${tag}_$stamp'},
  );
  if (res.session == null || res.user == null) {
    failTest('Extra user "$tag" could not be signed in after sign-up (is "Confirm email" off?)');
  }
  final inv = await rpcMap(owner, 'create_team_invitation', {
    'p_business_id': biz,
    'p_email': email,
    'p_role_id': roleId,
    'p_location_id': ?locationId,
  });
  final acc = await rpcMap(c, 'accept_team_invitation', {'p_token': inv['token']});
  check(acc['success'] != false, 'Invitation for "$tag" could not be accepted: $acc');
  return Actor(c, res.user!.id, email, role);
}
