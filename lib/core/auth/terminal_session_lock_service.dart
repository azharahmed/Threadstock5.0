import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../config/app_preferences_service.dart';
import '../logging/app_logger.dart';
import 'auth_service.dart';

enum TerminalIdleAction {
  lockScreen,
  signOut,
}

class TerminalUnlockResult {
  const TerminalUnlockResult({
    required this.unlocked,
    this.forcedSignOut = false,
    this.errorMessage,
    this.remainingAttempts,
  });

  final bool unlocked;
  final bool forcedSignOut;
  final String? errorMessage;
  final int? remainingAttempts;
}

/// Manages shared-POS terminal idle locking, automatic idle sign-out, and
/// authoritative password re-authentication (SEC-9).
///
/// On shared Windows POS workstations where multiple cashiers share a single
/// OS user account (DPAPI per-user scope), this controller ensures:
/// 1. Inactivity either locks the workspace behind a full re-authentication
///    overlay or signs the operator out completely (configurable).
/// 2. Cashiers can manually lock the terminal in one click when stepping away.
/// 3. Unlocking requires live password re-authentication against Supabase Auth;
///    [maxUnlockAttempts] consecutive failures force a full sign-out and wipe
///    all local runtime caches.
class TerminalSessionLockService extends ChangeNotifier {
  TerminalSessionLockService._();

  static final TerminalSessionLockService instance =
      TerminalSessionLockService._();

  static const int maxUnlockAttempts = 5;
  static const Duration _activityThrottle = Duration(seconds: 2);

  bool _isLocked = false;
  String? _lockReason;
  int _failedUnlockAttempts = 0;
  int _attachedShellCount = 0;
  Timer? _idleTimer;
  DateTime? _lastActivityResetAt;

  /// Optional test hook overriding idle duration (e.g. milliseconds in tests).
  @visibleForTesting
  Duration? idleTimeoutOverrideForTesting;

  /// In `FLUTTER_TEST=true`, automatic timers stay inert unless a test opts in
  /// explicitly, preventing unrelated widget tests from hitting pending-timer
  /// assertions.
  @visibleForTesting
  bool enableIdleTimerInTests = false;

  /// Optional test hook replacing live Supabase password verification.
  @visibleForTesting
  Future<bool> Function(String email, String password)?
      reauthenticateOverrideForTesting;

  /// Optional test hook intercepting sign-out during lock/idle tests.
  @visibleForTesting
  Future<void> Function()? signOutOverrideForTesting;

  bool get isLocked => _isLocked;
  String? get lockReason => _lockReason;
  int get failedUnlockAttempts => _failedUnlockAttempts;
  int get remainingUnlockAttempts =>
      (maxUnlockAttempts - _failedUnlockAttempts).clamp(0, maxUnlockAttempts);

  int get idleTimeoutMinutes =>
      AppPreferencesService.instance.terminalIdleTimeoutMinutes;

  TerminalIdleAction get idleAction =>
      AppPreferencesService.instance.terminalAutoSignOutOnIdle
          ? TerminalIdleAction.signOut
          : TerminalIdleAction.lockScreen;

  Duration get effectiveIdleTimeout {
    if (idleTimeoutOverrideForTesting != null) {
      return idleTimeoutOverrideForTesting!;
    }
    return Duration(minutes: idleTimeoutMinutes);
  }

  bool get _shouldArmTimer {
    if (_attachedShellCount <= 0) return false;
    if (_isLocked) return false;
    if (!AuthService.instance.isAuthenticated) return false;
    if (effectiveIdleTimeout <= Duration.zero) return false;
    if (Platform.environment['FLUTTER_TEST'] == 'true' &&
        !enableIdleTimerInTests) {
      return false;
    }
    return true;
  }

  /// Called by [AppShell.initState] to begin idle monitoring.
  void attachShell() {
    _attachedShellCount++;
    _armIdleTimer();
  }

  /// Called by [AppShell.dispose] to cleanly cancel idle timers.
  void detachShell() {
    if (_attachedShellCount > 0) {
      _attachedShellCount--;
    }
    if (_attachedShellCount == 0) {
      _cancelIdleTimer();
    }
  }

  /// Updates idle timeout minutes and re-arms the active timer immediately.
  Future<void> setIdleTimeoutMinutes(int minutes) async {
    await AppPreferencesService.instance.setTerminalIdleTimeoutMinutes(minutes);
    _armIdleTimer();
    notifyListeners();
  }

  /// Updates whether inactivity locks the screen or performs full sign-out.
  Future<void> setAutoSignOutOnIdle(bool enabled) async {
    await AppPreferencesService.instance.setTerminalAutoSignOutOnIdle(enabled);
    _armIdleTimer();
    notifyListeners();
  }

  /// Records pointer/keyboard activity to reset the idle countdown.
  void recordActivity() {
    if (_isLocked) return;
    if (!_shouldArmTimer) return;
    final now = DateTime.now();
    if (_lastActivityResetAt != null &&
        now.difference(_lastActivityResetAt!) < _activityThrottle &&
        idleTimeoutOverrideForTesting == null) {
      return;
    }
    _lastActivityResetAt = now;
    _armIdleTimer();
  }

  /// Locks the terminal immediately behind the re-authentication overlay.
  void lockNow({String reason = 'Terminal locked manually'}) {
    _cancelIdleTimer();
    _isLocked = true;
    _lockReason = reason;
    _failedUnlockAttempts = 0;
    AppLogger.info('TerminalSessionLock', 'Terminal locked: $reason');
    notifyListeners();
  }

  /// Verifies the active operator's password authoritatively before unlocking.
  Future<TerminalUnlockResult> unlockWithPassword(String password) async {
    final trimmed = password.trim();
    if (trimmed.isEmpty) {
      return TerminalUnlockResult(
        unlocked: false,
        errorMessage: 'Enter your account password to unlock this terminal.',
        remainingAttempts: remainingUnlockAttempts,
      );
    }

    final email = AuthService.instance.currentUser?.email?.trim();
    if (email == null || email.isEmpty) {
      await switchCashierAndSignOut();
      return const TerminalUnlockResult(
        unlocked: false,
        forcedSignOut: true,
        errorMessage: 'Active session expired. Please sign in again.',
        remainingAttempts: 0,
      );
    }

    bool verified = false;
    try {
      if (reauthenticateOverrideForTesting != null) {
        verified = await reauthenticateOverrideForTesting!(email, password);
      } else {
        final response = await AuthService.instance.signInWithPassword(
          email: email,
          password: password,
        );
        verified = response.user != null && response.session != null;
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'TerminalSessionLock',
        'Password re-authentication rejected during terminal unlock',
        error,
        stackTrace,
      );
      verified = false;
    }

    if (verified) {
      _isLocked = false;
      _lockReason = null;
      _failedUnlockAttempts = 0;
      _lastActivityResetAt = DateTime.now();
      _armIdleTimer();
      notifyListeners();
      return const TerminalUnlockResult(unlocked: true);
    }

    _failedUnlockAttempts++;
    final remaining = remainingUnlockAttempts;
    if (_failedUnlockAttempts >= maxUnlockAttempts) {
      AppLogger.warn(
        'TerminalSessionLock',
        'Max unlock failures reached; forcing full sign-out and cache wipe.',
      );
      await switchCashierAndSignOut();
      return const TerminalUnlockResult(
        unlocked: false,
        forcedSignOut: true,
        errorMessage:
            'Too many failed unlock attempts. Operator signed out and local caches wiped.',
        remainingAttempts: 0,
      );
    }

    notifyListeners();
    return TerminalUnlockResult(
      unlocked: false,
      errorMessage:
          'Incorrect password. $remaining attempt${remaining == 1 ? '' : 's'} remaining before automatic sign-out.',
      remainingAttempts: remaining,
    );
  }

  /// Signs out the current cashier immediately and wipes all local caches.
  Future<void> switchCashierAndSignOut() async {
    _cancelIdleTimer();
    _isLocked = false;
    _lockReason = null;
    _failedUnlockAttempts = 0;
    notifyListeners();
    if (signOutOverrideForTesting != null) {
      await signOutOverrideForTesting!();
    } else {
      await AuthService.instance.signOut();
    }
  }

  /// Invoked by [AuthService] whenever a session signs out.
  void handleSignedOut() {
    _cancelIdleTimer();
    final changed = _isLocked || _failedUnlockAttempts > 0 || _lockReason != null;
    _isLocked = false;
    _lockReason = null;
    _failedUnlockAttempts = 0;
    _lastActivityResetAt = null;
    if (changed) {
      notifyListeners();
    }
  }

  void _armIdleTimer() {
    _cancelIdleTimer();
    if (!_shouldArmTimer) return;
    final timeout = effectiveIdleTimeout;
    _idleTimer = Timer(timeout, () {
      unawaited(_handleIdleTimeoutElapsed());
    });
  }

  Future<void> _handleIdleTimeoutElapsed() async {
    if (!_shouldArmTimer) return;
    if (idleAction == TerminalIdleAction.signOut) {
      AppLogger.info(
        'TerminalSessionLock',
        'Idle timeout reached ($idleTimeoutMinutes min); auto-signing out cashier.',
      );
      await switchCashierAndSignOut();
    } else {
      lockNow(
        reason: idleTimeoutOverrideForTesting != null
            ? 'Locked after inactivity'
            : 'Locked after $idleTimeoutMinutes minutes of inactivity',
      );
    }
  }

  void _cancelIdleTimer() {
    _idleTimer?.cancel();
    _idleTimer = null;
  }

  @visibleForTesting
  void resetForTesting() {
    _cancelIdleTimer();
    _isLocked = false;
    _lockReason = null;
    _failedUnlockAttempts = 0;
    _attachedShellCount = 0;
    _lastActivityResetAt = null;
    idleTimeoutOverrideForTesting = null;
    enableIdleTimerInTests = false;
    reauthenticateOverrideForTesting = null;
    signOutOverrideForTesting = null;
  }
}
