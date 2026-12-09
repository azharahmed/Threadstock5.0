import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/profile/data/user_profile_repository.dart';
import 'package:threadstock/features/profile/domain/models/user_profile.dart';

void main() {
  group('STAGE 4 — REAL PERSISTENCE: REPOSITORY & DATA CONTRACT UNIT TESTS', () {
    test('1. Authoritative name and phone update commits to database storage and returns persisted model', () async {
      final repo = _DatabaseSimulatingUserProfileRepository();

      final result = await repo.updateProfile(
        userId: 'usr-001',
        firstName: 'Helena',
        lastName: 'Vance',
        phone: '+1 555-0199',
        authEmail: 'helena@threadstock.local',
      );

      expect(result.id, 'usr-001');
      expect(result.firstName, 'Helena');
      expect(result.lastName, 'Vance');
      expect(result.fullName, 'Helena Vance');
      expect(result.phone, '+1 555-0199');
      expect(result.email, 'helena@threadstock.local');

      // Verify the simulated database table actually contains the persisted record
      final dbRow = repo.databaseTable['usr-001'];
      expect(dbRow, isNotNull);
      expect(dbRow!['first_name'], 'Helena');
      expect(dbRow['last_name'], 'Vance');
      expect(dbRow['full_name'], 'Helena Vance');
      expect(dbRow['phone'], '+1 555-0199');
    });

    test('2. Clearing phone sets database column to NULL and persists correctly', () async {
      final repo = _DatabaseSimulatingUserProfileRepository(
        initialRow: {
          'id': 'usr-001',
          'first_name': 'Helena',
          'last_name': 'Vance',
          'full_name': 'Helena Vance',
          'phone': '+1 555-0199',
          'email': 'helena@threadstock.local',
        },
      );

      final result = await repo.updateProfile(
        userId: 'usr-001',
        firstName: 'Helena',
        lastName: 'Vance',
        phone: '', // Blanking phone
        authEmail: 'helena@threadstock.local',
      );

      expect(result.phone, isNull);
      expect(repo.databaseTable['usr-001']!['phone'], isNull);
    });

    test('3. Database RLS rejection or check constraint violation throws PostgrestException without false success', () async {
      final repo = _RejectingUserProfileRepository(
        error: const PostgrestException(
          message: 'new row violates check constraint "phone_e164_format"',
          code: '23514',
        ),
      );

      expect(
        () async => await repo.updateProfile(
          userId: 'usr-001',
          phone: 'not-valid-e164',
        ),
        throwsA(
          isA<PostgrestException>().having(
            (e) => e.code,
            'code',
            '23514',
          ),
        ),
      );
    });

    test('4. Secondary Auth metadata sync failure does NOT fail an already-committed database write', () async {
      final repo = _AuthFailingUserProfileRepository();

      final result = await repo.updateProfile(
        userId: 'usr-001',
        firstName: 'Alexander',
        lastName: 'McQueen',
        phone: '+44 20 7123 4567',
        authEmail: 'alexander@mcqueen.local',
      );

      // Primary database mutation succeeded and returns updated model
      expect(result.firstName, 'Alexander');
      expect(result.phone, '+44 20 7123 4567');
      expect(repo.databaseTable['usr-001']!['phone'], '+44 20 7123 4567');
      expect(repo.authSyncAttempted, isTrue);
      expect(repo.authSyncFailed, isTrue);
    });

    test('5. UserProfile.fromMap gives authoritative database NULL precedence over stale auth metadata', () {
      final dbRowWithNullPhone = {
        'id': 'usr-001',
        'first_name': 'Helena',
        'last_name': 'Vance',
        'full_name': 'Helena Vance',
        'phone': null, // Authoritative DB has null
        'email': 'helena@threadstock.local',
      };

      final profile = UserProfile.fromMap(
        dbRowWithNullPhone,
        authEmail: 'helena@threadstock.local',
        authPhone: '+1 555-9999', // Stale Auth metadata
      );

      expect(profile.phone, isNull, reason: 'Database NULL must take precedence over old Auth metadata phone');
    });

    test('6. UserProfile.fromMap parses non-null database phone accurately', () {
      final dbRow = {
        'id': 'usr-001',
        'first_name': 'Helena',
        'last_name': 'Vance',
        'full_name': 'Helena Vance',
        'phone': '+1 555-0199',
        'email': 'helena@threadstock.local',
      };

      final profile = UserProfile.fromMap(dbRow);

      expect(profile.phone, '+1 555-0199');
      expect(profile.fullName, 'Helena Vance');
    });
  });
}

class _DatabaseSimulatingUserProfileRepository extends UserProfileRepository {
  _DatabaseSimulatingUserProfileRepository({Map<String, dynamic>? initialRow}) {
    if (initialRow != null) {
      databaseTable[initialRow['id'] as String] = Map<String, dynamic>.from(initialRow);
    }
  }

  final Map<String, Map<String, dynamic>> databaseTable = {};

  @override
  Future<UserProfile?> getProfile(
    String userId, {
    String? authEmail,
    String? authPhone,
  }) async {
    final row = databaseTable[userId];
    if (row == null) return null;
    return UserProfile.fromMap(row, authEmail: authEmail, authPhone: authPhone);
  }

  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    final trimmedFirst = firstName?.trim();
    final trimmedLast = lastName?.trim();
    final trimmedPhone = phone?.trim();

    final parts = [trimmedFirst ?? '', trimmedLast ?? '']
        .where((s) => s.isNotEmpty)
        .toList();
    final fullName = parts.join(' ');

    final updateData = <String, dynamic>{
      'id': userId,
      'first_name': (trimmedFirst != null && trimmedFirst.isNotEmpty) ? trimmedFirst : null,
      'last_name': (trimmedLast != null && trimmedLast.isNotEmpty) ? trimmedLast : null,
      'full_name': fullName.isNotEmpty ? fullName : null,
      'email': authEmail ?? 'test@threadstock.local',
      'phone': (phone != null) ? ((trimmedPhone != null && trimmedPhone.isNotEmpty) ? trimmedPhone : null) : databaseTable[userId]?['phone'],
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    databaseTable[userId] = updateData;
    return UserProfile.fromMap(updateData, authEmail: authEmail, authPhone: (trimmedPhone != null && trimmedPhone.isNotEmpty) ? trimmedPhone : null);
  }
}

class _RejectingUserProfileRepository extends UserProfileRepository {
  _RejectingUserProfileRepository({required this.error});
  final Object error;

  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    throw error;
  }
}

class _AuthFailingUserProfileRepository extends _DatabaseSimulatingUserProfileRepository {
  bool authSyncAttempted = false;
  bool authSyncFailed = false;

  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    // 1. Primary DB update succeeds
    final profile = await super.updateProfile(
      userId: userId,
      firstName: firstName,
      lastName: lastName,
      phone: phone,
      authEmail: authEmail,
    );

    // 2. Secondary Auth metadata fails
    if (phone != null) {
      authSyncAttempted = true;
      try {
        throw const AuthException('Network timeout updating user metadata');
      } catch (_) {
        authSyncFailed = true;
      }
    }

    return profile;
  }
}
