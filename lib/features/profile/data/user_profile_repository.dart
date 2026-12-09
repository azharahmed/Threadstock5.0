import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../domain/models/user_profile.dart';
import 'package:threadstock/core/logging/app_logger.dart';

/// Repository responsible for loading and updating public.profiles data in Supabase.
///
/// Complies with ThreadStock data integrity rules:
/// - Strictly scopes queries and mutations to the authenticated user ID (`eq('id', userId)`).
/// - Operates under server-authoritative RLS (`profiles_select_own`, `profiles_update_own`).
/// - Never fabricates fake demo data or hardcoded mock names.
class UserProfileRepository {
  UserProfileRepository({this.client});

  final SupabaseClient? client;

  SupabaseClient? get _resolvedClient {
    if (client != null) return client;
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Fetches the profile from public.profiles for the given authenticated user.
  /// If no profile row exists, returns a basic profile populated with the auth identity.
  Future<UserProfile?> getProfile(
    String userId, {
    String? authEmail,
    String? authPhone,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      return UserProfile(id: userId, email: authEmail, phone: authPhone);
    }

    try {
      final response = await sb
          .from('profiles')
          .select()
          .eq('id', userId)
          .maybeSingle();

      if (response == null) {
        return UserProfile(id: userId, email: authEmail, phone: authPhone);
      }

      return UserProfile.fromMap(
        Map<String, dynamic>.from(response),
        authEmail: authEmail,
        authPhone: authPhone,
      );
    } catch (e) {
      debugPrint('[UserProfileRepository] getProfile error: $e');
      rethrow;
    }
  }

  /// Updates personal profile details for the authenticated user in public.profiles.
  /// Only mutates first_name, last_name, full_name, phone, and updated_at.
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    final sb = _resolvedClient;
    if (sb == null) {
      throw StateError('Supabase client is not available.');
    }

    final trimmedFirst = firstName?.trim();
    final trimmedLast = lastName?.trim();
    final trimmedPhone = phone?.trim();

    final parts = [trimmedFirst ?? '', trimmedLast ?? '']
        .where((s) => s.isNotEmpty)
        .toList();
    final fullName = parts.join(' ');

    final updateData = <String, dynamic>{
      'first_name': (trimmedFirst != null && trimmedFirst.isNotEmpty)
          ? trimmedFirst
          : null,
      'last_name': (trimmedLast != null && trimmedLast.isNotEmpty)
          ? trimmedLast
          : null,
      'full_name': fullName.isNotEmpty ? fullName : null,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    String? normalizedPhone;
    if (trimmedPhone != null && trimmedPhone.isNotEmpty) {
      final stripped = trimmedPhone.replaceAll(RegExp(r'[\s\-\(\)]'), '');
      normalizedPhone = stripped;
    }

    if (phone != null) {
      updateData['phone'] = normalizedPhone;
    }

    try {
      final response = await sb
          .from('profiles')
          .update(updateData)
          .eq('id', userId)
          .select()
          .maybeSingle();

      if (response == null) {
        throw const PostgrestException(
          message: 'Profile update affected 0 rows. Authorization or profile record missing.',
          code: 'PGRST116',
        );
      }

      final updatedProfile = UserProfile.fromMap(
        Map<String, dynamic>.from(response),
        authEmail: authEmail,
        authPhone: normalizedPhone,
      );

      // Primary database mutation succeeded. Synchronize Auth user metadata as secondary if phone was updated.
      String? syncWarning;
      if (phone != null) {
        try {
          await sb.auth.updateUser(
            UserAttributes(
              data: {
                'phone': normalizedPhone,
              },
            ),
          );
        } catch (authError) {
          debugPrint('[UserProfileRepository] Auth user_metadata sync warning: $authError');
          syncWarning = 'Auth user metadata synchronization encountered a warning: $authError';
        }
      }

      return updatedProfile.copyWith(syncWarning: syncWarning);
    } catch (e) {
      // Safe read-back for uncertain commit (e.g. network interruption after server commit)
      if (e is TimeoutException ||
          e.toString().contains('ClientException') ||
          e.toString().contains('SocketException') ||
          e.toString().contains('TimeoutException') ||
          e.toString().contains('Failed host lookup')) {
        try {
          final readBack = await sb.from('profiles').select().eq('id', userId).maybeSingle();
          if (readBack != null &&
              readBack['first_name'] == updateData['first_name'] &&
              readBack['last_name'] == updateData['last_name'] &&
              (!updateData.containsKey('phone') || readBack['phone'] == updateData['phone'])) {
            debugPrint('[UserProfileRepository] Network response was interrupted, but safe read-back confirmed update was committed.');
            return UserProfile.fromMap(
              Map<String, dynamic>.from(readBack),
              authEmail: authEmail,
              authPhone: normalizedPhone,
              syncWarning: 'Network interrupted after server commit; verified saved via read-back.',
            );
          }
        } catch (error, stackTrace) {
          // Read-back failed or data mismatch, rethrow original error
          AppLogger.swallowed('UserProfileRepository', 'Handled exception in commit', error, stackTrace);
        }
      }
      debugPrint('[UserProfileRepository] updateProfile authoritative database error: $e');
      rethrow;
    }
  }
}
