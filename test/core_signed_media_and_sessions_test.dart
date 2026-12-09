import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:threadstock/core/storage/signed_media_url_service.dart';
import 'package:threadstock/features/profile/data/user_session_service.dart';
import 'package:threadstock/features/profile/domain/models/user_session.dart';

void main() {
  group('SignedMediaUrlService', () {
    test('generates valid RFC 4122 UUID v4 non-enumerable product paths', () {
      const bizId = '11111111-1111-4111-8111-111111111111';
      const prodId = '22222222-2222-4222-8222-222222222222';

      final pathA = SignedMediaUrlService.buildProductMediaPath(
        businessId: bizId,
        productId: prodId,
        fileName: 'My Secret Filename (1).PNG',
      );
      final pathB = SignedMediaUrlService.buildProductMediaPath(
        businessId: bizId,
        productId: prodId,
        fileName: 'My Secret Filename (1).PNG',
      );

      final pattern = RegExp(
        '^$bizId/$prodId/[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\\.png\$',
      );
      expect(pathA, matches(pattern));
      expect(pathB, matches(pattern));
      expect(pathA, isNot(equals(pathB)));
      expect(pathA.contains('Secret'), isFalse);
    });

    test('generates non-enumerable company logo paths with safe extensions', () {
      const bizId = '11111111-1111-4111-8111-111111111111';
      final webpPath = SignedMediaUrlService.buildCompanyLogoPath(
        businessId: bizId,
        fileName: 'brand.webp',
      );
      final badExtPath = SignedMediaUrlService.buildCompanyLogoPath(
        businessId: bizId,
        fileName: 'script.svg',
      );

      expect(
        webpPath,
        matches(
          RegExp(
            '^$bizId/company/logo_[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\\.webp\$',
          ),
        ),
      );
      expect(badExtPath.endsWith('.jpg'), isTrue);
    });

    test('caches signed URLs and refreshes before expiry margin', () {
      var now = DateTime.utc(2026, 12, 9, 10, 0, 0);
      final service = SignedMediaUrlService(clock: () => now);
      const path = 'biz/prod/abc.png';
      const signed = 'https://example.supabase.co/storage/v1/object/sign/product-media/biz/prod/abc.png?token=xyz';

      service.cacheSignedUrl(
        storagePath: path,
        signedUrl: signed,
        expiresInSeconds: 3600,
      );

      // Fresh at +49 min (refreshMargin is 10 min)
      now = now.add(const Duration(minutes: 49));
      expect(service.getCachedUrl(path), equals(signed));

      // Stale at +50 min -> proactively evicted
      now = now.add(const Duration(minutes: 1));
      expect(service.getCachedUrl(path), isNull);

      // Explicit eviction works immediately
      service.cacheSignedUrl(
        storagePath: path,
        signedUrl: signed,
        expiresInSeconds: 3600,
      );
      expect(service.getCachedUrl(path), equals(signed));
      service.evict(path);
      expect(service.getCachedUrl(path), isNull);
    });

    test('static guard: no direct product-media getPublicUrl calls outside SignedMediaUrlService/upload adapter', () {
      final libDir = Directory('lib');
      final offenders = <String>[];
      const allowedFiles = <String>{
        'lib/core/storage/signed_media_url_service.dart',
        'lib/features/inventory/data/product_media_repository.dart',
      };

      for (final entity in libDir.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) continue;
        final normalized = entity.path.replaceAll('\\', '/');
        if (allowedFiles.contains(normalized)) continue;
        final content = entity.readAsStringSync();
        if (content.contains('.getPublicUrl(')) {
          offenders.add(normalized);
        }
      }

      expect(
        offenders,
        isEmpty,
        reason: 'All product-media reads must route through SignedMediaUrlService: $offenders',
      );
    });
  });

  group('UserSession & UserSessionService contract', () {
    tearDown(UserSessionService.resetForTesting);

    test('parses get_user_sessions RPC payload and filters expired rows', () async {
      final now = DateTime.now().toUtc();
      final activeRow = <String, dynamic>{
        'id': 'sess-1',
        'user_id': 'user-1',
        'created_at': now.subtract(const Duration(hours: 2)).toIso8601String(),
        'updated_at': now.subtract(const Duration(minutes: 5)).toIso8601String(),
        'refreshed_at': now.subtract(const Duration(minutes: 2)).toIso8601String(),
        'not_after': now.add(const Duration(days: 7)).toIso8601String(),
        'user_agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) Chrome/131.0',
        'ip': '198.51.100.42',
      };
      final expiredRow = <String, dynamic>{
        'id': 'sess-expired',
        'user_id': 'user-1',
        'created_at': now.subtract(const Duration(days: 10)).toIso8601String(),
        'not_after': now.subtract(const Duration(minutes: 1)).toIso8601String(),
        'user_agent': 'Safari on macOS',
        'ip': '198.51.100.43',
      };

      final parsedActive = UserSession.fromMap(
        activeRow,
        currentSessionId: 'sess-1',
      );
      final parsedExpired = UserSession.fromMap(
        expiredRow,
        currentSessionId: 'sess-1',
      );

      expect(parsedActive.isCurrentSession, isTrue);
      expect(parsedActive.isExpired(), isFalse);
      expect(parsedActive.ipAddress, equals('198.51.100.42'));
      expect(parsedExpired.isExpired(), isTrue);

      UserSessionService.testSessionLoader = () => [parsedActive, parsedExpired];
      final sessions = await UserSessionService.instance.getActiveSessions();
      expect(sessions.length, equals(1));
      expect(sessions.first.sessionId, equals('sess-1'));
    });

    test('delegates individual session revocation cleanly', () async {
      String? revokedId;
      UserSessionService.testSignOutSession = (id) async {
        revokedId = id;
      };

      await UserSessionService.instance.signOutSession('remote-session-99');
      expect(revokedId, equals('remote-session-99'));
    });
  });
}
