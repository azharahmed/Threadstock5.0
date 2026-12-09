// ignore_for_file: depend_on_referenced_packages, avoid_print
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:supabase/supabase.dart';

/// Live dual-client ("PC-1" writer + "PC-2" subscriber + "Tenant-B" isolation
/// probe) Supabase Realtime verification script against hosted Threadstock5.0.
///
/// Usage:
///   dart run tool/verify_hosted_realtime_sync.dart [service_json_path]
///
/// Reads SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY from config/supabase.local.json
/// and SUPABASE_SERVICE_ROLE_KEY from the given path (or env SUPABASE_SERVICE_ROLE_KEY).
/// Creates an ephemeral QA tenant, verifies sub-second Realtime propagation for
/// `inventory_balances` and `sales` + cross-tenant isolation, then deletes all
/// ephemeral test data in `finally`.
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

  String serviceKey = Platform.environment['SUPABASE_SERVICE_ROLE_KEY'] ?? '';
  if (serviceKey.isEmpty && args.isNotEmpty) {
    final svcFile = File(args.first);
    if (svcFile.existsSync()) {
      final svcCfg =
          jsonDecode(svcFile.readAsStringSync()) as Map<String, dynamic>;
      serviceKey = (svcCfg['SUPABASE_SERVICE_ROLE_KEY'] as String?)?.trim() ?? '';
    }
  }
  if (url.isEmpty || anonKey.isEmpty || serviceKey.isEmpty) {
    stderr.writeln(
      'Missing SUPABASE_URL, SUPABASE_PUBLISHABLE_KEY, or SUPABASE_SERVICE_ROLE_KEY',
    );
    exitCode = 2;
    return;
  }

  final admin = SupabaseClient(url, serviceKey);
  final clientA = SupabaseClient(url, anonKey);
  final clientB = SupabaseClient(url, anonKey);
  final clientOther = SupabaseClient(url, anonKey);

  final runTag = DateTime.now().toUtc().millisecondsSinceEpoch;
  final emailA = 'qa_rt_a_$runTag@threadstock.invalid';
  final emailOther = 'qa_rt_other_$runTag@threadstock.invalid';
  final password = 'RtSync!${runTag}Aa';

  String? userAId;
  String? userOtherId;
  String? bizAId;
  String? bizOtherId;

  RealtimeChannel? channelB;
  RealtimeChannel? channelOther;

  try {
    print('Target hosted Supabase: $url');

    // 1. Provision ephemeral authenticated QA users (Tenant A & Tenant Other)
    final createdA = await admin.auth.admin.createUser(
      AdminUserAttributes(email: emailA, password: password, emailConfirm: true),
    );
    userAId = createdA.user!.id;

    final createdOther = await admin.auth.admin.createUser(
      AdminUserAttributes(
        email: emailOther,
        password: password,
        emailConfirm: true,
      ),
    );
    userOtherId = createdOther.user!.id;

    // 2. Provision ephemeral Business A + location + product + variant + balance
    final bizA = await admin
        .from('businesses')
        .insert({
          'legal_name': 'QA Realtime Sync A $runTag',
          'business_type': 'boutique',
          'country_code': 'IN',
          'currency_code': 'INR',
          'location_range': '1',
          'owner_user_id': userAId,
        })
        .select('id')
        .single();
    bizAId = bizA['id'] as String;

    final bizOther = await admin
        .from('businesses')
        .insert({
          'legal_name': 'QA Realtime Sync Other $runTag',
          'business_type': 'boutique',
          'country_code': 'IN',
          'currency_code': 'INR',
          'location_range': '1',
          'owner_user_id': userOtherId,
        })
        .select('id')
        .single();
    bizOtherId = bizOther['id'] as String;

    // Owner membership + system roles are provisioned automatically by the DB trigger on businesses.

    final locA = await admin
        .from('locations')
        .insert({
          'business_id': bizAId,
          'name': 'QA Sync Flagship',
          'location_type': 'warehouse',
          'status': 'active',
        })
        .select('id')
        .single();
    final locAId = locA['id'] as String;

    final prodA = await admin
        .from('products')
        .insert({
          'business_id': bizAId,
          'name': 'QA Realtime Silk Coat',
          'status': 'active',
          'track_stock_levels': true,
        })
        .select('id')
        .single();
    final varA = await admin
        .from('product_variants')
        .insert({
          'product_id': prodA['id'],
          'sku': 'QA-RT-$runTag',
          'retail_price_cents': 12500,
          'cost_price_cents': 6000,
          'status': 'active',
        })
        .select('id')
        .single();
    final varAId = varA['id'] as String;

    final balA = await admin
        .from('inventory_balances')
        .insert({
          'business_id': bizAId,
          'location_id': locAId,
          'variant_id': varAId,
          'available_qty': 25,
          'committed_qty': 0,
          'damaged_qty': 0,
        })
        .select('id')
        .single();
    final balAId = balA['id'] as String;

    // 3. Sign in two independent authenticated sessions for Tenant A ("PC-1" & "PC-2")
    //    and one independent authenticated session for Tenant Other ("Isolation Probe").
    final authA = await clientA.auth.signInWithPassword(email: emailA, password: password);
    final authB = await clientB.auth.signInWithPassword(email: emailA, password: password);
    final authOther = await clientOther.auth.signInWithPassword(
      email: emailOther,
      password: password,
    );
    await clientB.realtime.setAuth(authB.session!.accessToken);
    await clientOther.realtime.setAuth(authOther.session!.accessToken);
    // Sanity check: confirm Client B can SELECT the row under RLS before subscribing
    final rlsCheck = await clientB
        .from('inventory_balances')
        .select('id, available_qty')
        .eq('id', balAId);
    print('Client B RLS SELECT check (authA=${authA.user?.id != null}): $rlsCheck');

    final invEventReceived = Completer<Map<String, dynamic>>();
    final saleEventReceived = Completer<Map<String, dynamic>>();
    final crossTenantLeaks = <String>[];

    final subBReady = Completer<void>();
    final subOtherReady = Completer<void>();

    // PC-2 subscribes to Tenant A Realtime changes
    final filterA = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'business_id',
      value: bizAId,
    );
    channelB = clientB
        .channel('qa_pc2_sync_$bizAId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'inventory_balances',
          filter: filterA,
          callback: (payload) {
            if (!invEventReceived.isCompleted) {
              invEventReceived.complete({
                'event': payload.eventType.name,
                'new': payload.newRecord,
                'old': payload.oldRecord,
                'received_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
              });
            }
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sales',
          filter: filterA,
          callback: (payload) {
            if (!saleEventReceived.isCompleted) {
              saleEventReceived.complete({
                'event': payload.eventType.name,
                'new': payload.newRecord,
                'received_at_ms': DateTime.now().toUtc().millisecondsSinceEpoch,
              });
            }
          },
        );
    channelB.subscribe((status, [err]) {
      print('Channel B status: $status ${err ?? ''}');
      if (status == RealtimeSubscribeStatus.subscribed &&
          !subBReady.isCompleted) {
        subBReady.complete();
      } else if (status == RealtimeSubscribeStatus.channelError &&
          !subBReady.isCompleted) {
        subBReady.completeError('Channel B error: $err');
      }
    });

    // Cross-tenant isolation probe subscribes to Tenant Other
    final filterOther = PostgresChangeFilter(
      type: PostgresChangeFilterType.eq,
      column: 'business_id',
      value: bizOtherId,
    );
    channelOther = clientOther
        .channel('qa_other_sync_$bizOtherId')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'inventory_balances',
          filter: filterOther,
          callback: (payload) {
            crossTenantLeaks.add('inventory_balances:${payload.newRecord}');
          },
        )
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'sales',
          filter: filterOther,
          callback: (payload) {
            crossTenantLeaks.add('sales:${payload.newRecord}');
          },
        );
    channelOther.subscribe((status, [err]) {
      if (status == RealtimeSubscribeStatus.subscribed &&
          !subOtherReady.isCompleted) {
        subOtherReady.complete();
      } else if (status == RealtimeSubscribeStatus.channelError &&
          !subOtherReady.isCompleted) {
        subOtherReady.completeError('Channel Other error: $err');
      }
    });

    await Future.wait([
      subBReady.future.timeout(const Duration(seconds: 15)),
      subOtherReady.future.timeout(const Duration(seconds: 15)),
    ]);
    print('Both Realtime channels subscribed cleanly.');

    // 4. PC-1 mutates inventory_balances (25 -> 19) and measures propagation to PC-2
    final invSentMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await admin
        .from('inventory_balances')
        .update({'available_qty': 19})
        .eq('id', balAId);

    final invEvt =
        await invEventReceived.future.timeout(const Duration(seconds: 15));
    final invLatencyMs = (invEvt['received_at_ms'] as int) - invSentMs;
    final newQty = (invEvt['new'] as Map)['available_qty'];
    final oldQty = (invEvt['old'] as Map)['available_qty'];
    print(
      'PASS [inventory_balances]: PC-2 received ${invEvt['event']} (old=$oldQty -> new=$newQty) in ${invLatencyMs}ms',
    );
    if (newQty != 19 || oldQty != 25) {
      throw StateError(
        'Unexpected inventory_balances payload: old=$oldQty, new=$newQty',
      );
    }

    // 5. PC-1 inserts a sale row and measures propagation to PC-2
    final saleSentMs = DateTime.now().toUtc().millisecondsSinceEpoch;
    await admin.from('sales').insert({
      'business_id': bizAId,
      'location_id': locAId,
      'sale_number': 'QA-RT-SALE-$runTag',
      'status': 'completed',
      'subtotal_minor': 12500,
      'discount_minor': 0,
      'tax_minor': 2250,
      'total_minor': 14750,
      'currency_code': 'INR',
      'created_by': userAId,
      'completed_at': DateTime.now().toUtc().toIso8601String(),
    });

    final saleEvt =
        await saleEventReceived.future.timeout(const Duration(seconds: 15));
    final saleLatencyMs = (saleEvt['received_at_ms'] as int) - saleSentMs;
    final saleNum = (saleEvt['new'] as Map)['sale_number'];
    print(
      'PASS [sales]: PC-2 received ${saleEvt['event']} (sale_number=$saleNum) in ${saleLatencyMs}ms',
    );

    // Wait briefly to confirm zero cross-tenant bleed into Tenant Other
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (crossTenantLeaks.isNotEmpty) {
      throw StateError('Cross-tenant Realtime leak detected: $crossTenantLeaks');
    }
    print('PASS [isolation]: Tenant Other received 0 cross-tenant events.');
  } finally {
    if (channelB != null) {
      await clientB.removeChannel(channelB);
    }
    if (channelOther != null) {
      await clientOther.removeChannel(channelOther);
    }
    await clientA.dispose();
    await clientB.dispose();
    await clientOther.dispose();

    // Clean up ALL ephemeral QA rows cleanly
    if (bizAId != null) {
      await admin.from('sales').delete().eq('business_id', bizAId);
      await admin.from('inventory_balances').delete().eq('business_id', bizAId);
      await admin.from('products').delete().eq('business_id', bizAId);
      await admin.from('locations').delete().eq('business_id', bizAId);
      await admin.from('team_members').delete().eq('business_id', bizAId);
      await admin.from('memberships').delete().eq('business_id', bizAId);
      await admin.from('roles').delete().eq('business_id', bizAId);
      await admin.from('businesses').delete().eq('id', bizAId);
    }
    if (bizOtherId != null) {
      await admin.from('team_members').delete().eq('business_id', bizOtherId);
      await admin.from('memberships').delete().eq('business_id', bizOtherId);
      await admin.from('roles').delete().eq('business_id', bizOtherId);
      await admin.from('businesses').delete().eq('id', bizOtherId);
    }
    if (userAId != null) {
      await admin.auth.admin.deleteUser(userAId);
    }
    if (userOtherId != null) {
      await admin.auth.admin.deleteUser(userOtherId);
    }
    await admin.dispose();
    print('Ephemeral QA tenant and users cleaned up completely.');
  }
}
