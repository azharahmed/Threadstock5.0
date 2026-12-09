/// Centralized SKU Generation and Validation Service for ThreadStock.
///
/// Ensures the System SKU Identifier acts as the canonical base SKU/prefix
/// for all product variants, and normalizes attribute abbreviations (colors/sizes)
/// consistently across all businesses and products.
class SkuGeneratorService {
  const SkuGeneratorService._();

  /// Canonical dictionary of standardized color codes.
  static const Map<String, String> canonicalColorCodes = {
    'off white': 'OFF',
    'white': 'WHT',
    'black': 'BLK',
    'grey': 'GRY',
    'gray': 'GRY',
    'navy': 'NAV',
    'beige': 'BEI',
    'red': 'RED',
    'blue': 'BLU',
    'green': 'GRN',
    'yellow': 'YLW',
    'purple': 'PRP',
    'orange': 'ORG',
    'brown': 'BRN',
    'burgundy': 'BUR',
    'charcoal': 'CHA',
    'sage green': 'SAG',
    'cream': 'CRM',
    'pink': 'PNK',
    'olive': 'OLV',
    'khaki': 'KHK',
    'teal': 'TEA',
    'maroon': 'MAR',
    'coral': 'COR',
    'lavender': 'LAV',
    'tan': 'TAN',
  };

  /// Normalizes a base SKU identifier.
  ///
  /// - Trims leading/trailing whitespace
  /// - Converts to uppercase
  /// - Replaces spaces and invalid characters with '-'
  /// - Collapses repeated hyphens into a single hyphen
  /// - Strips leading or trailing hyphens
  ///
  /// Example: 'bg pro 27516' -> 'BG-PRO-27516'
  static String normalizeBaseSku(String raw) {
    if (raw.trim().isEmpty) return '';
    var clean = raw.trim().toUpperCase();
    clean = clean.replaceAll(RegExp(r'[^A-Z0-9\-_]'), '-');
    clean = clean.replaceAll(RegExp(r'-+'), '-');
    clean = clean.replaceAll(RegExp(r'^-+|-+$'), '');
    return clean;
  }

  /// Formats a color string into a standard, deterministic 3-letter abbreviation.
  ///
  /// - Known canonical colors return their designated code (e.g., 'Off White' -> 'OFF')
  /// - Custom multi-word colors produce a deterministic abbreviation
  /// - Falls back to the first 3 alphanumeric characters
  static String formatColorCode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    final normalized = trimmed.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (canonicalColorCodes.containsKey(normalized)) {
      return canonicalColorCodes[normalized]!;
    }

    // Check words
    final words = normalized.split(' ').where((w) => w.isNotEmpty).toList();
    if (words.length >= 2) {
      // Check if first word is known modifier like 'dark', 'light', 'deep', 'pale'
      final first = words[0];
      final second = words[1];
      if (canonicalColorCodes.containsKey(second)) {
        return '${first[0].toUpperCase()}${canonicalColorCodes[second]!.substring(0, 2)}';
      }
    }

    // Fallback: extract alphanumeric characters, take up to 3 uppercase
    final alphaNum = trimmed
        .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
        .toUpperCase();
    if (alphaNum.length >= 3) {
      return alphaNum.substring(0, 3);
    }
    return alphaNum;
  }

  /// Formats a size string into a standard, uppercase abbreviation.
  ///
  /// - Standard sizes remain unchanged (e.g. 'XS', 'S', 'M', 'L', 'XL', 'XXL')
  /// - Slashes (e.g. '32W/34L') are normalized to hyphens or preserved
  static String formatSizeCode(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';

    final upper = trimmed.toUpperCase();
    // Normalize slashes or repeated spaces
    final clean = upper.replaceAll('/', '-').replaceAll(RegExp(r'\s+'), '-');
    return clean;
  }

  /// Formats an arbitrary option value (color or size).
  static String formatOptionCode(String raw, String optionType) {
    if (optionType.toLowerCase() == 'color') {
      return formatColorCode(raw);
    } else {
      return formatSizeCode(raw);
    }
  }

  /// Generates the canonical variant SKU given a base SKU, color, size, and optional attributes.
  ///
  /// Formula:
  /// `{baseSku}-{colorCode}-{sizeCode}`
  ///
  /// Examples:
  /// - base: 'BG-PRO-27516', color: 'Off White', size: 'XS' -> 'BG-PRO-27516-OFF-XS'
  /// - base: 'BG-PRO-27516', color: 'Grey', size: 'XL'      -> 'BG-PRO-27516-GRY-XL'
  /// - base: 'DRS-2026-001', color: 'Off White', size: 'M'  -> 'DRS-2026-001-OFF-M'
  static String generateVariantSku({
    required String baseSku,
    String? color,
    String? size,
    String? otherOptions,
  }) {
    final cleanBase = normalizeBaseSku(baseSku);
    final effectiveBase = cleanBase.isNotEmpty ? cleanBase : 'TS-PROD';

    final parts = <String>[effectiveBase];

    if (color != null && color.trim().isNotEmpty) {
      final cCode = formatColorCode(color);
      if (cCode.isNotEmpty) parts.add(cCode);
    }

    if (size != null && size.trim().isNotEmpty) {
      final sCode = formatSizeCode(size);
      if (sCode.isNotEmpty) parts.add(sCode);
    }

    if (otherOptions != null && otherOptions.trim().isNotEmpty) {
      final oCode = normalizeBaseSku(otherOptions);
      if (oCode.isNotEmpty) parts.add(oCode);
    }

    // If neither color nor size was provided
    if (parts.length == 1) {
      parts.add('VAR');
    }

    return parts.join('-');
  }

  /// Automatically generates a fresh base SKU identifier.
  ///
  /// Formula:
  /// `{brandCode}-{prefix}-{code}` or `TS-{prefix}-{code}`
  static String generateBaseSku({String? brandName, String? productName}) {
    String prefix = 'PRD';

    final name = (productName ?? '').trim();
    if (name.isNotEmpty) {
      final words = name
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (words.length >= 2) {
        prefix = '${words[0][0]}${words[1][0]}'.toUpperCase();
      } else if (words.isNotEmpty && words.first.length >= 3) {
        prefix = words.first.substring(0, 3).toUpperCase();
      }
    }

    String? brandCode;
    if (brandName != null && brandName.trim().isNotEmpty) {
      final bWords = brandName
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.isNotEmpty)
          .toList();
      if (bWords.length >= 2) {
        brandCode = '${bWords[0][0]}${bWords[1][0]}'.toUpperCase();
      } else {
        final bClean = brandName
            .trim()
            .replaceAll(RegExp(r'[^a-zA-Z0-9]'), '')
            .toUpperCase();
        if (bClean.length >= 2) {
          brandCode = bClean.substring(0, 2);
        }
      }
    }

    final code = (DateTime.now().millisecondsSinceEpoch % 100000)
        .toString()
        .padLeft(5, '0');
    if (brandCode != null && brandCode.isNotEmpty) {
      return '$brandCode-$prefix-$code';
    }
    return 'TS-$prefix-$code';
  }
}
