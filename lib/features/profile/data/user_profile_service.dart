import 'package:flutter/foundation.dart';

import '../../../../core/auth/auth_service.dart';
import '../domain/models/user_profile.dart';
import 'user_profile_repository.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Application service managing authenticated user profile state.
///
/// Features:
/// - Provides reactive profile updates to ProfilePage and AppShell via [ChangeNotifier].
/// - Guarantees state clearing on logout and account switching.
/// - Connects to real Supabase public.profiles via [UserProfileRepository].
/// - Provides test overrides for verified automated widget testing.
class UserProfileService extends ChangeNotifier {
  UserProfileService({UserProfileRepository? repository})
      : _repository = repository ?? UserProfileRepository();

  final UserProfileRepository _repository;

  static final UserProfileService instance = UserProfileService();

  UserProfile? _currentProfile;
  bool _isLoading = false;
  String? _lastError;

  UserProfile? get currentProfile => _currentProfile;
  bool get isLoading => _isLoading;
  String? get lastError => _lastError;

  // Testing overrides
  @visibleForTesting
  static UserProfile? Function()? testProfileLoader;

  @visibleForTesting
  static Future<UserProfile> Function({
    required String firstName,
    required String lastName,
    required String phone,
  })? testProfileUpdater;

  @visibleForTesting
  static void resetForTesting() {
    testProfileLoader = null;
    testProfileUpdater = null;
    instance.clear();
  }

  /// Sets an explicit profile for unit and widget testing.
  @visibleForTesting
  void setProfileForTesting(UserProfile? profile) {
    _currentProfile = profile;
    _isLoading = false;
    _lastError = null;
    notifyListeners();
  }

  /// Sets an explicit error for unit and widget testing.
  @visibleForTesting
  void setErrorForTesting(String error) {
    _lastError = error;
    _currentProfile = null;
    _isLoading = false;
    notifyListeners();
  }

  /// Loads the profile for the currently authenticated Supabase user.
  Future<UserProfile?> loadProfile({bool forceRefresh = false}) async {
    if (testProfileLoader != null) {
      _isLoading = true;
      _lastError = null;
      notifyListeners();

      try {
        final profile = testProfileLoader!();
        _currentProfile = profile;
        _isLoading = false;
        notifyListeners();
        return profile;
      } catch (e) {
        _lastError = e.toString();
        _isLoading = false;
        notifyListeners();
        rethrow;
      }
    }

    final user = AuthService.instance.currentUser;
    if (user == null) {
      _currentProfile = null;
      _isLoading = false;
      _lastError = null;
      notifyListeners();
      return null;
    }

    if (!forceRefresh && _currentProfile != null && _currentProfile!.id == user.id) {
      return _currentProfile;
    }

    _isLoading = true;
    _lastError = null;
    notifyListeners();

    try {
      final authPhone = (user.phone != null && user.phone!.trim().isNotEmpty)
          ? user.phone
          : (user.userMetadata?['phone'] as String?);
      final profile = await _repository.getProfile(
        user.id,
        authEmail: user.email,
        authPhone: authPhone,
      );

      // Verify the authenticated user has not switched or logged out while load was in-flight
      if (AuthService.instance.currentUser?.id != user.id) {
        return null;
      }

      _currentProfile = profile;
      _isLoading = false;
      _lastError = null;
      notifyListeners();
      return profile;
    } catch (e) {
      AppLogger.warn('UserProfileService', 'loadProfile failed: $e');
      if (AuthService.instance.currentUser?.id == user.id) {
        _lastError = e.toString();
        _isLoading = false;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Updates personal profile details in public.profiles for the authenticated user.
  Future<UserProfile> updateProfileDetails({
    required String firstName,
    required String lastName,
    String? phone,
  }) async {
    if (testProfileUpdater != null) {
      _isLoading = true;
      _lastError = null;
      notifyListeners();

      try {
        final updated = await testProfileUpdater!(
          firstName: firstName,
          lastName: lastName,
          phone: phone ?? _currentProfile?.phone ?? '',
        );
        _currentProfile = updated;
        _isLoading = false;
        notifyListeners();
        return updated;
      } catch (e) {
        _lastError = e.toString();
        _isLoading = false;
        notifyListeners();
        rethrow;
      }
    }

    final user = AuthService.instance.currentUser;
    if (user == null) {
      throw StateError('Cannot update profile: user is not authenticated.');
    }

    _isLoading = true;
    _lastError = null;
    notifyListeners();

    try {
      final updated = await _repository.updateProfile(
        userId: user.id,
        firstName: firstName,
        lastName: lastName,
        phone: phone,
        authEmail: user.email,
      );

      // Guard against stale update if user switched accounts while request was pending
      if (AuthService.instance.currentUser?.id == user.id) {
        _currentProfile = updated;
        _isLoading = false;
        _lastError = null;
        notifyListeners();
      }
      return updated;
    } catch (e) {
      AppLogger.warn('UserProfileService', 'updateProfileDetails failed: $e');
      if (AuthService.instance.currentUser?.id == user.id) {
        _lastError = e.toString();
        _isLoading = false;
        notifyListeners();
      }
      rethrow;
    }
  }

  /// Clears profile state on sign out or account switch.
  void clear() {
    _currentProfile = null;
    _isLoading = false;
    _lastError = null;
    notifyListeners();
  }
}
