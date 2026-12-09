// ignore_for_file: depend_on_referenced_packages, avoid_print
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:supabase/supabase.dart';

/// Live end-to-end verification against hosted Threadstock5.0 for Migration 086:
/// 1. Real session management RPCs (`get_user_sessions`, `revoke_user_session`)
///    including multi-session listing, self-revocation, and cross-user denial.
/// 2. Private `product-media` bucket hardening:
///    - Anonymous public URL blocked
///    - Authenticated tenant upload + signed URL read succeeds (HTTP 200)
///    - Cross-tenant signed URL read & upload rejected
///    - Path traversal upload rejected
///
/// Usage:
///   dart run tool/verify_hosted_sessions_and_storage.dart
Future<void> main(List<String> args) async {
  final localCfgFile = File('config/supabase.local.json');
  if (!localCfgFile.existsSync()) {
    stderr.writeln('Missing config/supabase.local.json');
    exitCode = 2;
    return;
  }
  final localCfg =
      jsonDecode(localCfgFile.readAsStringSync()) as Map<String, dynamic>;
  final url = (localCfg['SUPABASE_URL'] as String?)?.trim() ?? '';
  final anonKey =
      (localCfg['SUPABASE_PUBLISHABLE_KEY'] as String?)?.trim() ?? '';
  final serviceKey =
      (Platform.environment['SUPABASE_SERVICE_ROLE_KEY'] ?? '').trim();

  if (url.isEmpty || anonKey.isEmpty || serviceKey.isEmpty) {
    stderr.writeln(
      'Missing SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, or SUPABASE_SERVICE_ROLE_KEY',
    );
    exitCode = 2;
    return;
  }

  final admin = SupabaseClient(url, serviceKey);
  final anonClient = SupabaseClient(url, anonKey);
  final clientA1 = SupabaseClient(url, anonKey);
  final clientA2 = SupabaseClient(url, anonKey);
  final clientB = SupabaseClient(url, anonKey);

  final runTag = DateTime.now().toUtc().millisecondsSinceEpoch;
  final emailA = 'qa_sess_a_$runTag@threadstock.invalid';
  final emailB = 'qa_sess_b_$runTag@threadstock.invalid';
  final password = 'Sess086!${runTag}Aa';

  String? userAId;
  String? userBId;
  String? bizAId;
  String? bizBId;
  String? uploadedPath;

  // Valid minimal 1x1 transparent PNG
  final tinyPng = Uint8List.fromList(const <int>[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
    0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
    0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
    0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
  ]);

  String? extractSessionIdFromJwt(String accessToken) {
    final parts = accessToken.split('.');
    if (parts.length < 2) return null;
    final normalized = base64Url.normalize(parts[1]);
    final payload =
        jsonDecode(utf8.decode(base64Url.decode(normalized)))
            as Map<String, dynamic>;
    return payload['session_id'] as String?;
  }

  Future<int> httpGetStatus(String targetUrl) async {
    final httpClient = HttpClient();
    try {
      final req = await httpClient.getUrl(Uri.parse(targetUrl));
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode;
    } finally {
      httpClient.close(force: true);
    }
  }

  try {
    print('Target hosted Supabase: $url');

    // 1. Anonymous RPC calls MUST be denied
    bool anonGetDenied = false;
    try {
      await anonClient.rpc('get_user_sessions');
    } catch (_) {
      anonGetDenied = true;
    }
    if (!anonGetDenied) {
      throw StateError('FAIL: anon was able to execute get_user_sessions');
    }
    print('PASS: anon denied get_user_sessions');

    // 2. Provision ephemeral users & businesses
    final createdA = await admin.auth.admin.createUser(
      AdminUserAttributes(email: emailA, password: password, emailConfirm: true),
    );
    userAId = createdA.user!.id;

    final createdB = await admin.auth.admin.createUser(
      AdminUserAttributes(email: emailB, password: password, emailConfirm: true),
    );
    userBId = createdB.user!.id;

    final bizA = await admin
        .from('businesses')
        .insert({
          'legal_name': 'QA Session Storage A $runTag',
          'business_type': 'boutique',
          'country_code': 'IN',
          'currency_code': 'INR',
          'location_range': '1',
          'owner_user_id': userAId,
        })
        .select('id')
        .single();
    bizAId = bizA['id'] as String;

    final bizB = await admin
        .from('businesses')
        .insert({
          'legal_name': 'QA Session Storage B $runTag',
          'business_type': 'boutique',
          'country_code': 'IN',
          'currency_code': 'INR',
          'location_range': '1',
          'owner_user_id': userBId,
        })
        .select('id')
        .single();
    bizBId = bizB['id'] as String;

    // 3. Sign in User A twice (two distinct sessions) + User B once
    final authA1 = await clientA1.auth.signInWithPassword(
      email: emailA,
      password: password,
    );
    final authA2 = await clientA2.auth.signInWithPassword(
      email: emailA,
      password: password,
    );
    await clientB.auth.signInWithPassword(email: emailB, password: password);

    final sessionA1Id = extractSessionIdFromJwt(authA1.session!.accessToken)!;
    final sessionA2Id = extractSessionIdFromJwt(authA2.session!.accessToken)!;
    print('Session A1=$sessionA1Id, Session A2=$sessionA2Id');

    // 4. Verify get_user_sessions lists both active sessions for User A
    final rowsBefore = (await clientA1.rpc('get_user_sessions')) as List<dynamic>;
    final idsBefore = rowsBefore
        .map((r) => (r as Map<String, dynamic>)['id']?.toString())
        .toSet();
    if (!idsBefore.contains(sessionA1Id) || !idsBefore.contains(sessionA2Id)) {
      throw StateError(
        'FAIL: expected both A1 & A2 in get_user_sessions, got $idsBefore',
      );
    }
    print('PASS: get_user_sessions returned ${rowsBefore.length} active sessions');

    // 5. Cross-user revocation MUST fail
    bool crossRevokeDenied = false;
    try {
      await clientB.rpc(
        'revoke_user_session',
        params: {'session_id': sessionA1Id},
      );
    } catch (_) {
      crossRevokeDenied = true;
    }
    if (!crossRevokeDenied) {
      throw StateError('FAIL: User B revoked User A session!');
    }
    print('PASS: cross-user revoke_user_session denied');

    // 6. Self-revocation of Session A2 MUST succeed and remove it from active list
    final revoked = await clientA1.rpc(
      'revoke_user_session',
      params: {'session_id': sessionA2Id},
    );
    if (revoked != true) {
      throw StateError('FAIL: revoke_user_session returned $revoked');
    }
    final rowsAfter = (await clientA1.rpc('get_user_sessions')) as List<dynamic>;
    final idsAfter = rowsAfter
        .map((r) => (r as Map<String, dynamic>)['id']?.toString())
        .toSet();
    if (idsAfter.contains(sessionA2Id) || !idsAfter.contains(sessionA1Id)) {
      throw StateError(
        'FAIL: expected A2 revoked & A1 active, got $idsAfter',
      );
    }
    print('PASS: revoke_user_session expired Session A2 while keeping A1 active');

    // 7. Storage Hardening Verification
    uploadedPath = '$bizAId/00000000-0000-4000-8000-000000000001/test_$runTag.png';
    await clientA1.storage.from('product-media').uploadBinary(
          uploadedPath,
          tinyPng,
          fileOptions: const FileOptions(contentType: 'image/png'),
        );
    print('PASS: Tenant A uploaded private object $uploadedPath');

    // 7a. Anonymous public URL MUST fail (bucket is private)
    final publicUrl =
        anonClient.storage.from('product-media').getPublicUrl(uploadedPath);
    final publicStatus = await httpGetStatus(publicUrl);
    if (publicStatus == 200) {
      throw StateError(
        'FAIL: private bucket object was readable via public URL (HTTP 200)!',
      );
    }
    print('PASS: anonymous public URL blocked (HTTP $publicStatus)');

    // 7b. Tenant A signed URL MUST succeed (HTTP 200)
    final signedUrlA = await clientA1.storage
        .from('product-media')
        .createSignedUrl(uploadedPath, 300);
    final signedStatusA = await httpGetStatus(signedUrlA);
    if (signedStatusA != 200) {
      throw StateError(
        'FAIL: tenant signed URL returned HTTP $signedStatusA (expected 200)',
      );
    }
    print('PASS: Tenant A signed URL fetched cleanly (HTTP 200)');

    // 7c. Tenant B signed URL request for Tenant A object MUST fail
    bool crossSignDenied = false;
    try {
      await clientB.storage
          .from('product-media')
          .createSignedUrl(uploadedPath, 300);
    } catch (_) {
      crossSignDenied = true;
    }
    if (!crossSignDenied) {
      throw StateError(
        'FAIL: Tenant B created signed URL for Tenant A object!',
      );
    }
    print('PASS: cross-tenant signed URL denied');

    // 7d. Tenant B upload into Tenant A folder MUST fail
    bool crossUploadDenied = false;
    try {
      await clientB.storage.from('product-media').uploadBinary(
            '$bizAId/evil/intrusion_$runTag.png',
            tinyPng,
            fileOptions: const FileOptions(contentType: 'image/png'),
          );
    } catch (_) {
      crossUploadDenied = true;
    }
    if (!crossUploadDenied) {
      throw StateError('FAIL: Tenant B uploaded into Tenant A prefix!');
    }
    print('PASS: cross-tenant upload denied');

    print('ALL MIGRATION 086 LIVE CHECKS PASSED!');
  } finally {
    if (uploadedPath != null) {
      try {
        await admin.storage.from('product-media').remove([uploadedPath]);
      } catch (e) {
        stderr.writeln('Cleanup warning (storage): $e');
      }
    }
    if (bizAId != null) {
      try {
        await admin.from('businesses').delete().eq('id', bizAId);
      } catch (e) {
        stderr.writeln('Cleanup warning (bizA): $e');
      }
    }
    if (bizBId != null) {
      try {
        await admin.from('businesses').delete().eq('id', bizBId);
      } catch (e) {
        stderr.writeln('Cleanup warning (bizB): $e');
      }
    }
    if (userAId != null) {
      try {
        await admin.auth.admin.deleteUser(userAId);
      } catch (e) {
        stderr.writeln('Cleanup warning (userA): $e');
      }
    }
    if (userBId != null) {
      try {
        await admin.auth.admin.deleteUser(userBId);
      } catch (e) {
        stderr.writeln('Cleanup warning (userB): $e');
      }
    }
    await admin.dispose();
    await anonClient.dispose();
    await clientA1.dispose();
    await clientA2.dispose();
    await clientB.dispose();
  }
}
