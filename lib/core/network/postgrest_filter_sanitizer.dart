/// Escapes user-supplied values before passing them into PostgREST filters so
/// reserved PostgREST grammar characters (`,`, `(`, `)`, `"`, `\`, `.`, `:`),
/// PostgREST's `like`/`ilike` `*` wildcard alias, SQL LIKE wildcards (`%`, `_`),
/// and POSIX regular-expression metacharacters cannot alter predicate structure
/// or broaden matching beyond literal text.
class PostgrestFilterSanitizer {
  const PostgrestFilterSanitizer._();

  static final RegExp _regexMetaPattern = RegExp(
    r'[\\.*+?()[\]{}^$|]',
  );

  /// Strips ASCII control characters (including NUL) and trims whitespace.
  static String normalizeInput(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
    return cleaned.trim();
  }

  /// Wraps [value] in PostgREST double-quotes with `\` and `"` escaped so
  /// commas, parentheses, dots, colons, and quotes are treated strictly as a
  /// literal filter operand inside `.or(...)` rather than operator syntax.
  static String quoteValue(String value) {
    final normalized = normalizeInput(value);
    final escaped = normalized
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"');
    return '"$escaped"';
  }

  /// Escapes all PostgreSQL POSIX regex metacharacters (`\`, `.`, `*`, `+`,
  /// `?`, `(`, `)`, `[`, `]`, `{`, `}`, `^`, `$`, `|`) so [value] matches
  /// strictly as literal text under PostgREST `imatch` (`~*`).
  ///
  /// Using `imatch` instead of `ilike` avoids PostgREST's unconditional
  /// `*` -> `%` wildcard alias conversion (which turns even `\*` into `\%`).
  static String escapeRegexLiteral(String value) {
    final normalized = normalizeInput(value);
    return normalized.replaceAllMapped(
      _regexMetaPattern,
      (match) => '\\${match.group(0)}',
    );
  }

  /// Builds a literal case-insensitive prefix pattern (`^<literal>`) for
  /// standalone `.imatchRegex(column, pattern)` calls, or `null` if empty.
  static String? buildPrefixRegexPattern(String value) {
    final escaped = escapeRegexLiteral(value);
    if (escaped.isEmpty) return null;
    return '^$escaped';
  }

  /// Builds a literal case-insensitive substring pattern (`<literal>`) for
  /// standalone `.imatchRegex(column, pattern)` calls, or `null` if empty.
  static String? buildContainsRegexPattern(String value) {
    final escaped = escapeRegexLiteral(value);
    if (escaped.isEmpty) return null;
    return escaped;
  }

  /// Builds a literal case-insensitive exact-match pattern (`^<literal>$`) for
  /// standalone `.imatchRegex(column, pattern)` calls, or `null` if empty.
  static String? buildExactRegexPattern(String value) {
    final escaped = escapeRegexLiteral(value);
    if (escaped.isEmpty) return null;
    return '^$escaped\$';
  }

  /// Escapes [value] as a literal PostgreSQL regex substring and wraps it in
  /// PostgREST double-quotes for use inside `.or('<col>.imatch.<quoted>')`.
  ///
  /// PostgREST unescapes `\\` -> `\` and `\"` -> `"` inside `.or(...)`
  /// double-quoted operands before forwarding the literal regex to Postgres `~*`.
  static String quoteImatchContains(String value) {
    final regexLiteral = escapeRegexLiteral(value);
    final pgQuoted = regexLiteral
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"');
    return '"$pgQuoted"';
  }

  /// Encodes a single text element as a PostgreSQL text-array literal `{...}`
  /// safely double-quoted for use inside PostgREST `.or('tags.cs.<literal>')`.
  ///
  /// Example: input `a,b"c` -> Postgres array `{"a,b\"c"}` -> PostgREST
  /// quoted operand `"{\"a,b\\\"c\"}"`.
  static String quoteTextArrayContainsElement(String value) {
    final normalized = normalizeInput(value);
    // 1. Escape for PostgreSQL double-quoted array element inside {...}
    final pgArrayElem = normalized
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"');
    final pgArrayLiteral = '{"$pgArrayElem"}';
    // 2. Escape the whole array literal as a PostgREST double-quoted value
    final postgrestEscaped = pgArrayLiteral
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"');
    return '"$postgrestEscaped"';
  }

  /// Builds a safe PostgREST `.or(...)` filter matching literal case-insensitive
  /// `name` containment (via `imatch`, immune to PostgREST's `ilike` `*` alias)
  /// OR `tags` exact element containment.
  static String buildCatalogNameOrTagFilter(String query) {
    final namePattern = quoteImatchContains(query);
    final tagArray = quoteTextArrayContainsElement(query);
    return 'name.imatch.$namePattern,tags.cs.$tagArray';
  }

  /// Builds a safe PostgREST `.or(...)` filter matching exact `sku` OR `barcode`.
  static String buildSkuOrBarcodeFilter(String query) {
    final quoted = quoteValue(query);
    return 'sku.eq.$quoted,barcode.eq.$quoted';
  }

  /// Builds a safe PostgREST `.or(...)` filter matching exact `phone` OR
  /// literal substring `cleanDigits` (via `imatch`) when [cleanDigits] is
  /// non-empty; returns `null` when [cleanPhone] normalizes to empty.
  static String? buildCustomerPhoneFilter({
    required String cleanPhone,
    required String cleanDigits,
  }) {
    final normPhone = normalizeInput(cleanPhone);
    if (normPhone.isEmpty) return null;
    final quotedPhone = quoteValue(normPhone);
    final normDigits = normalizeInput(cleanDigits);
    if (normDigits.isEmpty) {
      return 'phone.eq.$quotedPhone';
    }
    final digitsPattern = quoteImatchContains(normDigits);
    return 'phone.eq.$quotedPhone,phone.imatch.$digitsPattern';
  }
}
