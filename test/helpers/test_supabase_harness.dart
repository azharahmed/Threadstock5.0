// ignore_for_file: depend_on_referenced_packages, deprecated_member_use

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:shared_preferences/shared_preferences.dart';

class TestSupabaseHarness {
  static bool _initialized = false;

  /// Initializes a hermetic, mock/offline Supabase instance for tests.
  /// Never makes live network calls to production Supabase.
  static Future<void> initialize() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});

    if (!_initialized) {
      try {
        await Supabase.initialize(
          url: 'https://test.threadstock.local',
          anonKey:
              'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZS1kZW1vIiwicm9sZSI6ImFub24iLCJleHAiOjE5ODM0MTM5NDl9.dummy_test_anon_key_for_hermetic_unit_tests_only',
          debug: false,
        );
        _initialized = true;
      } catch (e) {
        _initialized = true;
      }
    }
    await ensureHermetic();
  }

  /// Ensures no authenticated session or persisted tokens leak across test suites.
  static Future<void> ensureHermetic() async {
    try {
      if (_initialized) {
        final client = Supabase.instance.client;
        if (client.auth.currentSession != null) {
          await client.auth.signOut();
        }
      }
    } catch (_) {}
  }
}

void main() {
  test('TestSupabaseHarness initializes hermetic Supabase', () async {
    await TestSupabaseHarness.initialize();
    expect(Supabase.instance, isNotNull);
    expect(Supabase.instance.client, isNotNull);
    expect(Supabase.instance.client.rest.url, isNotNull);
  });
}
