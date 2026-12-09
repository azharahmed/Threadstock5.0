import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:threadstock/core/network/postgrest_filter_sanitizer.dart';
import 'package:threadstock/features/catalog/data/catalog_search_repository.dart';
import 'package:threadstock/features/inventory/data/product_repository.dart';
import 'package:threadstock/features/sales/data/sales_repository.dart';

class _CapturingHttpClient extends http.BaseClient {
  final List<Uri> capturedUris = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    capturedUris.add(request.url);
    final body = utf8.encode('[]');
    return http.StreamedResponse(
      Stream.value(body),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

/// Simulates Supabase Auth token sign-in + PostgREST `/rest/v1/customers`
/// evaluation (`eq`, `imatch`, `ilike` trap, `order`, `limit`) while recording
/// every emitted HTTP request URI for wire-level assertions.
class _CustomerSearchMockHttpClient extends http.BaseClient {
  _CustomerSearchMockHttpClient(this.rows);

  final List<Map<String, dynamic>> rows;
  final List<Uri> customerUris = [];
  final List<Uri> allRestUris = [];

  static bool _matchesFilter(String? fieldVal, String filterExpr) {
    if (fieldVal == null) return false;
    if (filterExpr.startsWith('eq.')) {
      return fieldVal == filterExpr.substring(3);
    }
    if (filterExpr.startsWith('imatch.')) {
      final pattern = filterExpr.substring('imatch.'.length);
      return RegExp(pattern, caseSensitive: false).hasMatch(fieldVal);
    }
    if (filterExpr.startsWith('ilike.')) {
      // Simulate PostgREST's `*` -> `%` wildcard alias so any regression back
      // to `ilike` immediately reproduces the wildcard-broadening bug.
      final raw = filterExpr.substring('ilike.'.length).replaceAll('*', '%');
      final regex = StringBuffer('^');
      for (var i = 0; i < raw.length; i++) {
        final ch = raw[i];
        if (ch == '%') {
          regex.write('.*');
        } else if (ch == '_') {
          regex.write('.');
        } else {
          regex.write(RegExp.escape(ch));
        }
      }
      regex.write(r'$');
      return RegExp(regex.toString(), caseSensitive: false).hasMatch(fieldVal);
    }
    return false;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.path.contains('/auth/v1/token')) {
      final sessionJson = jsonEncode({
        'access_token': 'test-access-token',
        'token_type': 'bearer',
        'expires_in': 3600,
        'refresh_token': 'test-refresh-token',
        'user': {
          'id': '00000000-0000-4000-8000-000000000001',
          'aud': 'authenticated',
          'role': 'authenticated',
          'email': 'tester@example.com',
          'app_metadata': <String, dynamic>{},
          'user_metadata': <String, dynamic>{},
          'created_at': '2026-01-01T00:00:00Z',
        },
      });
      return http.StreamedResponse(
        Stream.value(utf8.encode(sessionJson)),
        200,
        request: request,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    if (request.url.path.contains('/rest/v1/')) {
      allRestUris.add(request.url);
    }

    if (request.url.path.endsWith('/rest/v1/customers')) {
      customerUris.add(request.url);
      final qp = request.url.queryParameters;
      var filtered = rows.where((row) {
        for (final col in const ['business_id', 'name', 'email', 'phone']) {
          final expr = qp[col];
          if (expr != null) {
            final val = row[col]?.toString();
            if (!_matchesFilter(val, expr)) return false;
          }
        }
        return true;
      }).toList();

      final limit = int.tryParse(qp['limit'] ?? '');
      if (limit != null && filtered.length > limit) {
        filtered = filtered.take(limit).toList();
      }
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(filtered))),
        200,
        request: request,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    }

    return http.StreamedResponse(
      Stream.value(utf8.encode('[]')),
      200,
      request: request,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

void main() {
  group('PostgrestFilterSanitizer — S3 filter-injection & wildcard-alias defenses', () {
    test('buildPrefixRegexPattern escapes literal * and regex metacharacters without using ilike', () {
      expect(
        PostgrestFilterSanitizer.buildPrefixRegexPattern('*'),
        r'^\*',
      );
      expect(
        PostgrestFilterSanitizer.buildPrefixRegexPattern('a*'),
        r'^a\*',
      );
      expect(
        PostgrestFilterSanitizer.buildPrefixRegexPattern('Co'),
        '^Co',
      );
      expect(
        PostgrestFilterSanitizer.buildPrefixRegexPattern('%_'),
        '^%_',
      );
      expect(
        PostgrestFilterSanitizer.buildPrefixRegexPattern('   \x00\n '),
        isNull,
      );
    });

    test('buildCatalogNameOrTagFilter uses imatch and escapes *, quotes, backslashes, commas, parens, and regex metachars', () {
      final injected = PostgrestFilterSanitizer.buildCatalogNameOrTagFilter(
        'shirt,status.eq.archived,id.neq.0)',
      );
      expect(
        injected,
        r'name.imatch."shirt,status\\.eq\\.archived,id\\.neq\\.0\\)",'
        r'tags.cs."{\"shirt,status.eq.archived,id.neq.0)\"}"',
      );

      expect(
        PostgrestFilterSanitizer.buildCatalogNameOrTagFilter('***'),
        r'name.imatch."\\*\\*\\*",tags.cs."{\"***\"}"',
      );
      expect(
        PostgrestFilterSanitizer.buildCatalogNameOrTagFilter('a*star'),
        r'name.imatch."a\\*star",tags.cs."{\"a*star\"}"',
      );

      final mixed = PostgrestFilterSanitizer.buildCatalogNameOrTagFilter(
        r'50%_cotton*a"b\c(d)',
      );
      expect(
        mixed,
        r'name.imatch."50%_cotton\\*a\"b\\\\c\\(d\\)",'
        r'tags.cs."{\"50%_cotton*a\\\"b\\\\c(d)\"}"',
      );

      expect(
        PostgrestFilterSanitizer.buildCatalogNameOrTagFilter('Cotton'),
        r'name.imatch."Cotton",tags.cs."{\"Cotton\"}"',
      );
    });

    test('buildContainsRegexPattern escapes *, %, _, and POSIX regex metacharacters literally', () {
      expect(PostgrestFilterSanitizer.buildContainsRegexPattern('*'), r'\*');
      expect(PostgrestFilterSanitizer.buildContainsRegexPattern('*@*'), r'\*@\*');
      expect(
        PostgrestFilterSanitizer.buildContainsRegexPattern('a*b@example.com'),
        r'a\*b@example\.com',
      );
      expect(PostgrestFilterSanitizer.buildContainsRegexPattern('%'), '%');
      expect(PostgrestFilterSanitizer.buildContainsRegexPattern('_'), '_');
      expect(
        PostgrestFilterSanitizer.buildContainsRegexPattern(r'[A+B](1).c^$|?\'),
        r'\[A\+B\]\(1\)\.c\^\$\|\?\\',
      );
      expect(PostgrestFilterSanitizer.buildContainsRegexPattern('Ali'), 'Ali');
      expect(
        PostgrestFilterSanitizer.buildContainsRegexPattern('  \x00\n\t '),
        isNull,
      );
    });

    test('buildExactRegexPattern prevents literal * in email lookup from matching unrelated customers', () {
      expect(
        PostgrestFilterSanitizer.buildExactRegexPattern('*'),
        r'^\*$',
      );
      expect(
        PostgrestFilterSanitizer.buildExactRegexPattern('*@*'),
        r'^\*@\*$',
      );
      expect(
        PostgrestFilterSanitizer.buildExactRegexPattern('a*b@example.com'),
        r'^a\*b@example\.com$',
      );
      expect(
        PostgrestFilterSanitizer.buildExactRegexPattern('alice@example.com'),
        r'^alice@example\.com$',
      );
      expect(
        PostgrestFilterSanitizer.buildExactRegexPattern('  \t '),
        isNull,
      );
    });

    test('buildSkuOrBarcodeFilter safely quotes PostgREST metacharacters and preserves normal SKUs', () {
      expect(
        PostgrestFilterSanitizer.buildSkuOrBarcodeFilter('SKU-100-M'),
        'sku.eq."SKU-100-M",barcode.eq."SKU-100-M"',
      );

      final injected = PostgrestFilterSanitizer.buildSkuOrBarcodeFilter(
        'X,id.neq.00000000-0000-0000-0000-000000000000',
      );
      expect(
        injected,
        'sku.eq."X,id.neq.00000000-0000-0000-0000-000000000000",'
        'barcode.eq."X,id.neq.00000000-0000-0000-0000-000000000000"',
      );

      final withQuotes = PostgrestFilterSanitizer.buildSkuOrBarcodeFilter(
        r'SKU"1\2(3)*',
      );
      expect(
        withQuotes,
        r'sku.eq."SKU\"1\\2(3)*",barcode.eq."SKU\"1\\2(3)*"',
      );
    });

    test('buildCustomerPhoneFilter quotes phone metacharacters, uses imatch for digits, and avoids empty wildcard', () {
      expect(
        PostgrestFilterSanitizer.buildCustomerPhoneFilter(
          cleanPhone: '+44 1234-5678',
          cleanDigits: '4412345678',
        ),
        'phone.eq."+44 1234-5678",phone.imatch."4412345678"',
      );

      expect(
        PostgrestFilterSanitizer.buildCustomerPhoneFilter(
          cleanPhone: 'foo,email.ilike.%@%',
          cleanDigits: '',
        ),
        'phone.eq."foo,email.ilike.%@%"',
      );

      expect(
        PostgrestFilterSanitizer.buildCustomerPhoneFilter(
          cleanPhone: '555*1234',
          cleanDigits: '555*1234',
        ),
        r'phone.eq."555*1234",phone.imatch."555\\*1234"',
      );

      expect(
        PostgrestFilterSanitizer.buildCustomerPhoneFilter(
          cleanPhone: '  \x00\n\t  ',
          cleanDigits: '',
        ),
        isNull,
      );
    });

    test('normalizeInput strips NUL and ASCII control characters', () {
      expect(
        PostgrestFilterSanitizer.normalizeInput('  abc\x00\x07\ndef  '),
        'abcdef',
      );
    });
  });

  group('Repository wire-level regressions — exact PostgREST query parameters', () {
    test('CatalogSearchRepository emits imatch (never ilike) for prefix and contains * searches and ordinary controls', () async {
      final httpClient = _CapturingHttpClient();
      final sb = SupabaseClient(
        'https://example.supabase.co',
        'anon-key-placeholder',
        httpClient: httpClient,
      );
      final repo = CatalogSearchRepository(client: sb);

      await repo.searchRemoteProducts(businessId: 'biz-1', query: '*');
      await repo.searchRemoteProducts(businessId: 'biz-1', query: 'a*');
      await repo.searchRemoteProducts(businessId: 'biz-1', query: 'Co');
      await repo.searchRemoteProducts(businessId: 'biz-1', query: '***');
      await repo.searchRemoteProducts(businessId: 'biz-1', query: 'a*star');
      await repo.searchRemoteProducts(businessId: 'biz-1', query: 'Cotton');

      expect(httpClient.capturedUris.length, 6);
      expect(httpClient.capturedUris[0].queryParameters['name'], r'imatch.^\*');
      expect(httpClient.capturedUris[1].queryParameters['name'], r'imatch.^a\*');
      expect(httpClient.capturedUris[2].queryParameters['name'], 'imatch.^Co');
      expect(
        httpClient.capturedUris[3].queryParameters['or'],
        r'(name.imatch."\\*\\*\\*",tags.cs."{\"***\"}")',
      );
      expect(
        httpClient.capturedUris[4].queryParameters['or'],
        r'(name.imatch."a\\*star",tags.cs."{\"a*star\"}")',
      );
      expect(
        httpClient.capturedUris[5].queryParameters['or'],
        r'(name.imatch."Cotton",tags.cs."{\"Cotton\"}")',
      );
      for (final uri in httpClient.capturedUris) {
        expect(uri.toString().contains('ilike'), isFalse);
      }
    });

    test('ProductRepository.findVariantBySkuOrBarcode quotes metacharacters and literal * in .or()', () async {
      final httpClient = _CapturingHttpClient();
      final sb = SupabaseClient(
        'https://example.supabase.co',
        'anon-key-placeholder',
        httpClient: httpClient,
      );
      final repo = ProductRepository(client: sb);

      await repo.findVariantBySkuOrBarcode('X,id.neq.0*');
      expect(httpClient.capturedUris.length, 1);
      expect(
        httpClient.capturedUris.first.queryParameters['or'],
        '(sku.eq."X,id.neq.0*",barcode.eq."X,id.neq.0*")',
      );
    });

    test('ProductRepository.checkSkuAvailable uses exact imatch (never ilike) for literal * SKUs', () async {
      final httpClient = _CustomerSearchMockHttpClient(const []);
      final sb = SupabaseClient(
        'https://example.supabase.co',
        'anon-key-placeholder',
        httpClient: httpClient,
      );
      await sb.auth.signInWithPassword(
        email: 'tester@example.com',
        password: 'irrelevant-mock-password',
      );
      final repo = ProductRepository(client: sb);
      final unique = await repo.checkSkuAvailable(
        sku: 'SKU*100%',
        productId: 'prod-1',
      );
      expect(unique, isTrue);
      expect(httpClient.allRestUris.length, 1);
      expect(
        httpClient.allRestUris.first.queryParameters['sku'],
        r'imatch.^SKU\*100%$',
      );
      expect(httpClient.allRestUris.first.toString().contains('ilike'), isFalse);
      await sb.dispose();
    });

    test('SalesRepository.findDuplicateCustomer does not return unrelated customer on literal * email', () async {
      final repo = SalesRepository();
      final bizId = 'biz-star-email-${DateTime.now().microsecondsSinceEpoch}';
      final created = await repo.createCustomer(
        businessId: bizId,
        name: 'Unrelated Alice',
        email: 'alice@example.com',
      );
      expect(created, isNotNull);

      final starOnly = await repo.findDuplicateCustomer(
        businessId: bizId,
        email: '*',
      );
      final starAtStar = await repo.findDuplicateCustomer(
        businessId: bizId,
        email: '*@*',
      );
      final starMixed = await repo.findDuplicateCustomer(
        businessId: bizId,
        email: 'a*e@example.com',
      );
      final exactControl = await repo.findDuplicateCustomer(
        businessId: bizId,
        email: 'ALICE@example.com',
      );

      expect(starOnly, isNull);
      expect(starAtStar, isNull);
      expect(starMixed, isNull);
      expect(exactControl?.id, created!.id);
    });

    test(
      'SalesRepository.searchCustomers uses imatch literal filters across name/email/phone and preserves ordinary controls, phone normalization, scoping, limits, and deduplication',
      () async {
        const bizId = '11111111-1111-4111-8111-111111111101';
        const otherBizId = '22222222-2222-4222-8222-222222222202';
        final mockRows = <Map<String, dynamic>>[
          {
            'id': 'cust-alice',
            'business_id': bizId,
            'name': 'Alice Ordinary',
            'email': 'Alice@Example.com',
            'phone': '+447700900123',
            'updated_at': '2026-11-30T10:00:00Z',
          },
          {
            'id': 'cust-bob',
            'business_id': bizId,
            'name': 'Bob Unrelated',
            'email': 'axxxb@example.com',
            'phone': '+447700900456',
            'updated_at': '2026-11-30T09:00:00Z',
          },
          {
            'id': 'cust-literal-special',
            'business_id': bizId,
            'name': 'Star VIP *50%_Pro',
            'email': 'a*b@example.com',
            'phone': '+447700900789',
            'updated_at': '2026-11-30T08:00:00Z',
          },
          {
            'id': 'cust-regex-meta',
            'business_id': bizId,
            'name': 'Regex [A+B](x).c',
            'email': 'meta.user+tag@example.com',
            'phone': '+447700900999',
            'updated_at': '2026-11-30T07:00:00Z',
          },
          {
            'id': 'cust-other-biz',
            'business_id': otherBizId,
            'name': 'Alice Ordinary',
            'email': 'alice@example.com',
            'phone': '+447700900123',
            'updated_at': '2026-11-30T11:00:00Z',
          },
        ];

        final httpClient = _CustomerSearchMockHttpClient(mockRows);
        final sb = SupabaseClient(
          'https://example.supabase.co',
          'anon-key-placeholder',
          httpClient: httpClient,
        );
        await sb.auth.signInWithPassword(
          email: 'tester@example.com',
          password: 'irrelevant-mock-password',
        );
        expect(sb.auth.currentUser, isNotNull);

        final repo = SalesRepository(client: sb);

        Future<List<String>> runAndAssertFilters(
          String query, {
          required String expectedPattern,
          String defaultIsd = '+44',
        }) async {
          final startIdx = httpClient.customerUris.length;
          final res = await repo.searchCustomers(
            businessId: bizId,
            query: query,
            defaultIsd: defaultIsd,
          );
          final emitted = httpClient.customerUris.sublist(startIdx);
          expect(emitted.length, greaterThanOrEqualTo(3));
          expect(emitted[0].queryParameters['name'], 'imatch.$expectedPattern');
          expect(emitted[1].queryParameters['email'], 'imatch.$expectedPattern');
          for (final uri in emitted) {
            expect(uri.queryParameters['business_id'], 'eq.$bizId');
            expect(uri.queryParameters['order'], 'updated_at.desc.nullslast');
            expect(uri.queryParameters['limit'], '20');
            expect(uri.toString().contains('ilike'), isFalse);
          }
          return res.map((c) => c.id).toList();
        }

        expect(
          await runAndAssertFilters('*', expectedPattern: r'\*'),
          equals(['cust-literal-special']),
        );

        expect(
          await runAndAssertFilters('*@*', expectedPattern: r'\*@\*'),
          isEmpty,
        );

        expect(
          await runAndAssertFilters(
            'a*b@example.com',
            expectedPattern: r'a\*b@example\.com',
          ),
          equals(['cust-literal-special']),
        );

        expect(
          await runAndAssertFilters('%', expectedPattern: '%'),
          equals(['cust-literal-special']),
        );
        expect(
          await runAndAssertFilters('_', expectedPattern: '_'),
          equals(['cust-literal-special']),
        );

        expect(
          await runAndAssertFilters(
            '[A+B](x).c',
            expectedPattern: r'\[A\+B\]\(x\)\.c',
          ),
          equals(['cust-regex-meta']),
        );
        expect(
          await runAndAssertFilters(
            'meta.user+tag@example.com',
            expectedPattern: r'meta\.user\+tag@example\.com',
          ),
          equals(['cust-regex-meta']),
        );
        expect(
          await runAndAssertFilters(
            r'^$|?\',
            expectedPattern: r'\^\$\|\?\\',
          ),
          isEmpty,
        );

        expect(
          await runAndAssertFilters('ali', expectedPattern: 'ali'),
          equals(['cust-alice']),
        );

        expect(
          await runAndAssertFilters(
            'alice@example.com',
            expectedPattern: r'alice@example\.com',
          ),
          equals(['cust-alice']),
        );

        final beforePhoneIdx = httpClient.customerUris.length;
        final phoneHits = await repo.searchCustomers(
          businessId: bizId,
          query: '+44 7700 900123',
          defaultIsd: '+44',
        );
        final phoneUris = httpClient.customerUris.sublist(beforePhoneIdx);
        final phoneFilters = phoneUris
            .map((u) => u.queryParameters['phone'])
            .whereType<String>()
            .toSet();
        expect(
          phoneFilters,
          containsAll([
            r'imatch.\+44 7700 900123',
            'imatch.447700900123',
            r'imatch.\+447700900123',
          ]),
        );
        for (final uri in phoneUris) {
          expect(uri.toString().contains('ilike'), isFalse);
          expect(uri.queryParameters['business_id'], 'eq.$bizId');
          expect(uri.queryParameters['limit'], '20');
        }
        expect(phoneHits.map((c) => c.id).toList(), equals(['cust-alice']));

        final beforeCtrlIdx = httpClient.customerUris.length;
        final ctrlHits = await repo.searchCustomers(
          businessId: bizId,
          query: '  \x00\n\t  ',
        );
        expect(ctrlHits, isEmpty);
        expect(httpClient.customerUris.length, beforeCtrlIdx);

        await sb.dispose();
      },
    );
  });
}
