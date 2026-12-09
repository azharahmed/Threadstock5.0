import 'package:threadstock/core/logging/app_logger.dart';

/// Deterministic range-pagination helper for high-volume Supabase PostgREST queries.
///
/// PostgREST caps single responses at its server `max-rows` (typically 1,000),
/// which silently truncates unbounded `.select()` queries once a tenant exceeds
/// 1,000 SKUs, balances, or sales. All multi-row reads on high-volume tables
/// should either invoke a server-side aggregation RPC or page explicitly via
/// [fetchAllPaged] / `.range(from, to)` / `.limit(n)`.
class SupabasePagination {
  SupabasePagination._();

  /// Default rows fetched per PostgREST range request (safely below 1,000 max-rows).
  static const int defaultPageSize = 500;

  /// Hard upper bound on page count to prevent runaway memory/bandwidth loops.
  static const int defaultMaxPages = 100;

  /// Fetches rows across deterministic `.range(from, to)` pages until a short
  /// page is returned or [maxPages] is reached.
  ///
  /// Callers MUST apply a deterministic `.order(...)` (e.g., `.order('id')`)
  /// inside [fetchPage] before `.range(from, to)` so rows never skip or duplicate
  /// across page boundaries.
  static Future<List<Map<String, dynamic>>> fetchAllPaged(
    Future<dynamic> Function(int from, int to) fetchPage, {
    required String tag,
    required String entity,
    int pageSize = defaultPageSize,
    int maxPages = defaultMaxPages,
  }) async {
    assert(pageSize > 0, 'pageSize must be positive');
    assert(maxPages > 0, 'maxPages must be positive');

    final results = <Map<String, dynamic>>[];
    for (var page = 0; page < maxPages; page++) {
      final from = page * pageSize;
      final to = from + pageSize - 1;
      final raw = await fetchPage(from, to);
      if (raw is! List || raw.isEmpty) {
        break;
      }
      for (final item in raw) {
        if (item is Map<String, dynamic>) {
          results.add(item);
        } else if (item is Map) {
          results.add(Map<String, dynamic>.from(item));
        }
      }
      if (raw.length < pageSize) {
        break;
      }
      if (page == maxPages - 1) {
        AppLogger.warn(
          tag,
          'Pagination safety ceiling reached for $entity',
          context: {
            'entity': entity,
            'pageSize': pageSize,
            'maxPages': maxPages,
            'rowsFetched': results.length,
          },
        );
      }
    }
    return results;
  }
}
