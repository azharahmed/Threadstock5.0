import 'dart:convert';
import 'dart:math';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../logging/app_logger.dart';

class _CachedSignedUrl {
  const _CachedSignedUrl({required this.url, required this.expiresAt});

  final String url;
  final DateTime expiresAt;
}

/// Resolves and caches short-lived signed URLs for private Supabase Storage
/// buckets (`product-media`) and builds non-enumerable tenant-prefixed UUID v4
/// storage paths.
class SignedMediaUrlService {
  SignedMediaUrlService({DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  static final SignedMediaUrlService instance = SignedMediaUrlService();

  static const String productMediaBucket = 'product-media';
  static const int defaultTtlSeconds = 3600;
  static const Duration refreshMargin = Duration(minutes: 10);
  static const int _maxBatchSize = 100;
  static const Set<String> _allowedExtensions = <String>{
    'png',
    'jpg',
    'jpeg',
    'webp',
  };

  static final Random _secureRandom = Random.secure();
  final DateTime Function() _clock;
  final Map<String, _CachedSignedUrl> _cache = <String, _CachedSignedUrl>{};

  /// Generates a cryptographically random RFC 4122 UUID v4 string.
  static String generateUuidV4([Random? random]) {
    final rng = random ?? _secureRandom;
    final bytes = List<int>.generate(16, (_) => rng.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10xx

    String hex(int value) => value.toRadixString(16).padLeft(2, '0');
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      if (i == 4 || i == 6 || i == 8 || i == 10) {
        buffer.write('-');
      }
      buffer.write(hex(bytes[i]));
    }
    return buffer.toString();
  }

  /// Extracts a safe allow-listed lowercase image extension from [fileName].
  static String safeImageExtension(String fileName) {
    final dotIndex = fileName.lastIndexOf('.');
    if (dotIndex < 0 || dotIndex == fileName.length - 1) {
      return 'jpg';
    }
    final raw = fileName.substring(dotIndex + 1).toLowerCase().trim();
    if (_allowedExtensions.contains(raw)) {
      return raw;
    }
    return 'jpg';
  }

  /// Builds a non-enumerable tenant-scoped storage path for a product image:
  /// `<businessId>/<productId>/<uuid-v4>.<ext>`.
  static String buildProductMediaPath({
    required String businessId,
    required String productId,
    required String fileName,
    Random? random,
  }) {
    final ext = safeImageExtension(fileName);
    final token = generateUuidV4(random);
    return '$businessId/$productId/$token.$ext';
  }

  /// Builds a non-enumerable tenant-scoped storage path for a company logo:
  /// `<businessId>/company/logo_<uuid-v4>.<ext>`.
  static String buildCompanyLogoPath({
    required String businessId,
    required String fileName,
    Random? random,
  }) {
    final ext = safeImageExtension(fileName);
    final token = generateUuidV4(random);
    return '$businessId/company/logo_$token.$ext';
  }

  /// Extracts the bucket-relative storage path from a Supabase Storage URL
  /// (`/storage/v1/object/(public|sign|authenticated)/<bucket>/<path>`).
  ///
  /// Returns `null` for non-Supabase URLs (e.g. external CDNs) or URLs for a
  /// different bucket.
  static String? extractStoragePath(
    String input, {
    String bucket = productMediaBucket,
  }) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return trimmed;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    final segments = uri.pathSegments;
    // Expected pattern: [..., 'storage', 'v1', 'object', 'public'|'sign'|'authenticated', bucket, ...objectPath]
    final objectIdx = segments.indexOf('object');
    if (objectIdx < 0 || objectIdx + 3 >= segments.length) {
      return null;
    }
    final mode = segments[objectIdx + 1];
    if (mode != 'public' && mode != 'sign' && mode != 'authenticated') {
      return null;
    }
    if (segments[objectIdx + 2] != bucket) {
      return null;
    }
    final relativeSegments = segments.sublist(objectIdx + 3);
    if (relativeSegments.isEmpty) return null;
    final decoded = relativeSegments.map(Uri.decodeComponent).join('/');
    if (decoded.isEmpty || decoded.contains('..')) return null;
    return decoded;
  }

  /// Returns `true` when [url] is a Supabase Storage URL for [bucket] whose
  /// public access mode is no longer valid (`public`/`authenticated`) or whose
  /// signed JWT `token` query parameter is missing, unparseable, or within
  /// [refreshMargin] of expiry.
  ///
  /// Returns `false` for non-Supabase URLs and for fresh signed URLs.
  static bool needsResigning(
    String url, {
    String bucket = productMediaBucket,
    DateTime? now,
  }) {
    final trimmed = url.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return false;
    }
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return false;
    final segments = uri.pathSegments;
    final objectIdx = segments.indexOf('object');
    if (objectIdx < 0 || objectIdx + 3 >= segments.length) {
      return false;
    }
    if (segments[objectIdx + 2] != bucket) {
      return false;
    }
    final mode = segments[objectIdx + 1];
    if (mode == 'public' || mode == 'authenticated') {
      return true;
    }
    if (mode != 'sign') {
      return false;
    }

    final token = uri.queryParameters['token'];
    if (token == null || token.isEmpty) {
      return true;
    }
    final exp = _extractJwtExpiryUtc(token);
    if (exp == null) {
      return true;
    }
    final currentUtc = (now ?? DateTime.now()).toUtc();
    return !currentUtc.isBefore(exp.subtract(refreshMargin));
  }

  static DateTime? _extractJwtExpiryUtc(String token) {
    final parts = token.split('.');
    if (parts.length != 3) return null;
    try {
      var normalized = parts[1].replaceAll('-', '+').replaceAll('_', '/');
      switch (normalized.length % 4) {
        case 2:
          normalized += '==';
          break;
        case 3:
          normalized += '=';
          break;
      }
      final payload =
          jsonDecode(utf8.decode(base64.decode(normalized)))
              as Map<String, dynamic>;
      final exp = payload['exp'];
      if (exp is num) {
        return DateTime.fromMillisecondsSinceEpoch(
          exp.toInt() * 1000,
          isUtc: true,
        );
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  String _cacheKey(String bucket, String storagePath) => '$bucket::$storagePath';

  String? getCachedUrl(
    String storagePath, {
    String bucket = productMediaBucket,
  }) {
    final entry = _cache[_cacheKey(bucket, storagePath)];
    if (entry == null) return null;
    if (_clock().isBefore(entry.expiresAt.subtract(refreshMargin))) {
      return entry.url;
    }
    _cache.remove(_cacheKey(bucket, storagePath));
    return null;
  }

  void cacheSignedUrl({
    required String storagePath,
    required String signedUrl,
    String bucket = productMediaBucket,
    int expiresInSeconds = defaultTtlSeconds,
  }) {
    if (storagePath.isEmpty || signedUrl.isEmpty) return;
    _cache[_cacheKey(bucket, storagePath)] = _CachedSignedUrl(
      url: signedUrl,
      expiresAt: _clock().add(Duration(seconds: expiresInSeconds)),
    );
  }

  void evict(String storagePath, {String bucket = productMediaBucket}) {
    _cache.remove(_cacheKey(bucket, storagePath));
  }

  /// Clears all cached signed URLs (invoked on sign-out and in tests).
  void clearCache() {
    _cache.clear();
  }

  /// Resolves a single short-lived signed URL, serving from TTL cache when fresh.
  ///
  /// Falls back to `getPublicUrl` only if signed URL creation fails (e.g. local
  /// HTTP test stubs that do not implement `/storage/v1/object/sign`).
  Future<String> resolveUrl({
    required SupabaseClient client,
    required String storagePath,
    String bucket = productMediaBucket,
    int expiresInSeconds = defaultTtlSeconds,
  }) async {
    final trimmed = storagePath.trim();
    if (trimmed.isEmpty) return '';

    String effectivePath = trimmed;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      if (!needsResigning(trimmed, bucket: bucket, now: _clock())) {
        return trimmed;
      }
      final extracted = extractStoragePath(trimmed, bucket: bucket);
      if (extracted == null || extracted.isEmpty) {
        return trimmed;
      }
      effectivePath = extracted;
    }

    final cached = getCachedUrl(effectivePath, bucket: bucket);
    if (cached != null) return cached;

    try {
      final signed = await client.storage
          .from(bucket)
          .createSignedUrl(effectivePath, expiresInSeconds);
      if (signed.isNotEmpty) {
        cacheSignedUrl(
          storagePath: effectivePath,
          signedUrl: signed,
          bucket: bucket,
          expiresInSeconds: expiresInSeconds,
        );
        return signed;
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'SignedMediaUrlService',
        'Signed URL generation failed for $bucket/$effectivePath; using fallback URL',
        error,
        stackTrace,
      );
    }

    return client.storage.from(bucket).getPublicUrl(effectivePath);
  }

  /// Resolves a batch of storage paths into short-lived signed URLs with
  /// caching and chunked `createSignedUrls` requests (avoiding N+1 calls).
  Future<Map<String, String>> resolveUrls({
    required SupabaseClient client,
    required Iterable<String> storagePaths,
    String bucket = productMediaBucket,
    int expiresInSeconds = defaultTtlSeconds,
  }) async {
    final result = <String, String>{};
    final missing = <String>[];
    final seen = <String>{};
    // Maps normalized storagePath -> original keys requested by caller so
    // legacy public/expired URL inputs resolve back under their original key.
    final originalKeysByPath = <String, List<String>>{};

    for (final rawPath in storagePaths) {
      final path = rawPath.trim();
      if (path.isEmpty || !seen.add(path)) continue;

      String effectivePath = path;
      if (path.startsWith('http://') || path.startsWith('https://')) {
        if (!needsResigning(path, bucket: bucket, now: _clock())) {
          result[path] = path;
          continue;
        }
        final extracted = extractStoragePath(path, bucket: bucket);
        if (extracted == null || extracted.isEmpty) {
          result[path] = path;
          continue;
        }
        effectivePath = extracted;
      }

      final cached = getCachedUrl(effectivePath, bucket: bucket);
      if (cached != null) {
        result[path] = cached;
      } else {
        final keys = originalKeysByPath.putIfAbsent(effectivePath, () => []);
        if (keys.isEmpty) {
          missing.add(effectivePath);
        }
        keys.add(path);
      }
    }

    if (missing.isEmpty) return result;

    for (var i = 0; i < missing.length; i += _maxBatchSize) {
      final end = (i + _maxBatchSize > missing.length)
          ? missing.length
          : i + _maxBatchSize;
      final chunk = missing.sublist(i, end);

      try {
        final signedList = await client.storage
            .from(bucket)
            .createSignedUrlsResult(chunk, expiresInSeconds);
        for (final signedObj in signedList.whereType<SignedUrlSuccess>()) {
          final path = signedObj.path;
          final url = signedObj.signedUrl;
          if (path.isNotEmpty && url.isNotEmpty) {
            cacheSignedUrl(
              storagePath: path,
              signedUrl: url,
              bucket: bucket,
              expiresInSeconds: expiresInSeconds,
            );
            for (final originalKey in originalKeysByPath[path] ?? [path]) {
              result[originalKey] = url;
            }
          }
        }
      } catch (error, stackTrace) {
        AppLogger.swallowed(
          'SignedMediaUrlService',
          'Batch createSignedUrls failed for ${chunk.length} paths; resolving individually',
          error,
          stackTrace,
        );
      }

      // Resolve any path missing from the batch response (e.g. partial failure
      // or mock storage backend) without failing the whole catalog load.
      for (final path in chunk) {
        final originalKeys = originalKeysByPath[path] ?? [path];
        if (originalKeys.any((k) => !result.containsKey(k))) {
          final resolved = await resolveUrl(
            client: client,
            storagePath: path,
            bucket: bucket,
            expiresInSeconds: expiresInSeconds,
          );
          for (final originalKey in originalKeys) {
            result[originalKey] = resolved;
          }
        }
      }
    }

    return result;
  }
}
