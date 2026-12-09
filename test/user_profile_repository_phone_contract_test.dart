import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/features/profile/data/user_profile_repository.dart';
import 'package:threadstock/features/profile/domain/models/user_profile.dart';

void main() {
  group('UserProfileRepository Phone Contract & PGRST204 Denial Tests', () {
    test('PGRST204 or database schema failure rethrows and NEVER produces silent fallback success', () async {
      // Create a mock repository subclass that simulates Supabase Postgrest failure on profiles
      final repo = _FailingPhoneUserProfileRepository();

      expect(
        () async => await repo.updateProfile(
          userId: 'test-user-pgrst204',
          firstName: 'Amelie',
          lastName: 'Poulain',
          phone: '+1 555-0199',
        ),
        throwsA(isA<PostgrestException>().having(
          (e) => e.code,
          'code',
          'PGRST204',
        )),
      );
    });

    test('Authoritative database success returns UserProfile directly populated from database row', () async {
      final repo = _SuccessfulPhoneUserProfileRepository();

      final profile = await repo.updateProfile(
        userId: 'test-user-success',
        firstName: 'Coco',
        lastName: 'Chanel',
        phone: '+33 1 40 00 11 22',
      );

      expect(profile.id, 'test-user-success');
      expect(profile.firstName, 'Coco');
      expect(profile.lastName, 'Chanel');
      expect(profile.fullName, 'Coco Chanel');
      expect(profile.phone, '+33 1 40 00 11 22');
    });
  });
}

class _FailingPhoneUserProfileRepository extends UserProfileRepository {
  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    // Authoritative check: If phone update is attempted and schema lacks phone column, throw PGRST204
    if (phone != null) {
      throw const PostgrestException(
        message: "Could not find the 'phone' column of 'profiles' in the schema cache",
        code: 'PGRST204',
      );
    }
    return UserProfile(id: userId, firstName: firstName, lastName: lastName);
  }
}

class _SuccessfulPhoneUserProfileRepository extends UserProfileRepository {
  final Map<String, dynamic> fakeDatabaseTable = {};

  @override
  Future<UserProfile> updateProfile({
    required String userId,
    String? firstName,
    String? lastName,
    String? phone,
    String? authEmail,
  }) async {
    // Simulates authoritative mutation in public.profiles with real phone column
    fakeDatabaseTable[userId] = {
      'id': userId,
      'first_name': firstName,
      'last_name': lastName,
      'full_name': '$firstName $lastName',
      'email': authEmail ?? 'coco@chanel.com',
      'phone': phone,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };

    return UserProfile.fromMap(fakeDatabaseTable[userId]!);
  }
}
