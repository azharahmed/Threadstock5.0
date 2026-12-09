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
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }

    final cached = getCachedUrl(trimmed, bucket: bucket);
    if (cached != null) return cached;

    try {
      final signed = await client.storage
          .from(bucket)
          .createSignedUrl(trimmed, expiresInSeconds);
      if (signed.isNotEmpty) {
        cacheSignedUrl(
          storagePath: trimmed,
          signedUrl: signed,
          bucket: bucket,
          expiresInSeconds: expiresInSeconds,
        );
        return signed;
      }
    } catch (error, stackTrace) {
      AppLogger.swallowed(
        'SignedMediaUrlService',
        'Signed URL generation failed for $bucket/$trimmed; using fallback URL',
        error,
        stackTrace,
      );
    }

    return client.storage.from(bucket).getPublicUrl(trimmed);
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

    for (final rawPath in storagePaths) {
      final path = rawPath.trim();
      if (path.isEmpty || !seen.add(path)) continue;
      if (path.startsWith('http://') || path.startsWith('https://')) {
        result[path] = path;
        continue;
      }
      final cached = getCachedUrl(path, bucket: bucket);
      if (cached != null) {
        result[path] = cached;
      } else {
        missing.add(path);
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
            result[path] = url;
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
        if (!result.containsKey(path)) {
          result[path] = await resolveUrl(
            client: client,
            storagePath: path,
            bucket: bucket,
            expiresInSeconds: expiresInSeconds,
          );
        }
      }
    }

    return result;
  }
}
