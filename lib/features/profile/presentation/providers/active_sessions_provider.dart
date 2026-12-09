import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../domain/models/user_session.dart';

/// Reactive controller managing authenticated user sessions via Migration 086
/// server RPCs (`get_user_sessions`, `revoke_user_session`) and GoTrue bulk
/// sign-out (`signOut(scope: SignOutScope.others)`).
class ActiveSessionsController extends AsyncNotifier<List<UserSession>> {
  @override
  Future<List<UserSession>> build() async {
    final service = ref.watch(userSessionServiceProvider);
    return service.getActiveSessions();
  }

  /// Refreshes active sessions from the server.
  Future<void> refresh() async {
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(
      () => ref.read(userSessionServiceProvider).getActiveSessions(),
    );
  }

  /// Revokes a single session by ID via `revoke_user_session` RPC and reloads
  /// the authoritative active session list.
  Future<void> revokeSession(String sessionId) async {
    final service = ref.read(userSessionServiceProvider);
    await service.signOutSession(sessionId);
    final updated = await service.getActiveSessions();
    state = AsyncValue.data(updated);
  }

  /// Revokes all remote sessions while preserving the current session.
  Future<void> signOutAllOtherSessions() async {
    final service = ref.read(userSessionServiceProvider);
    await service.signOutAllOtherSessions();
    final updated = await service.getActiveSessions();
    state = AsyncValue.data(updated);
  }
}

final activeSessionsProvider =
    AsyncNotifierProvider<ActiveSessionsController, List<UserSession>>(
      ActiveSessionsController.new,
    );
