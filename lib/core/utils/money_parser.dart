/// ThreadStock safe money parser and validator.
/// Converts user-facing INR decimal inputs safely into minor units (paise)
/// without IEEE-754 floating-point rounding errors.
class MoneyParser {
  const MoneyParser._();

  /// Parses user-entered currency input (e.g. "150", "150.50", "₹150.5", "  ₹ 150.00 ")
  /// into integer minor units (paise) safely using exact string parsing.
  ///
  /// Returns `null` if the input is blank, non-numeric, negative, zero,
  /// or contains more than 2 decimal places.
  static int? parseRupeesToMinor(String? input) {
    if (input == null) return null;
    var cleaned = input.trim();
    if (cleaned.isEmpty) return null;

    // Strip currency symbols (₹, INR, Rs, rs) and spaces
    if (cleaned.startsWith('₹')) {
      cleaned = cleaned.substring(1).trim();
    } else if (cleaned.toLowerCase().startsWith('inr')) {
      cleaned = cleaned.substring(3).trim();
    } else if (cleaned.toLowerCase().startsWith('rs.') ||
        cleaned.toLowerCase().startsWith('rs')) {
      cleaned = cleaned.replaceFirst(RegExp(r'^[rR][sS]\.?'), '').trim();
    }

    // Reject negative numbers or symbols
    if (cleaned.startsWith('-') || cleaned.startsWith('+')) {
      return null;
    }

    // Must match digits and optional single decimal point
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(cleaned)) {
      return null;
    }

    final parts = cleaned.split('.');
    final wholeStr = parts[0];
    final wholeUnits = int.tryParse(wholeStr);
    if (wholeUnits == null) return null;

    int fractionUnits = 0;
    if (parts.length > 1) {
      final fracStr = parts[1];
      // Reject excessive decimal precision (> 2 decimal digits)
      if (fracStr.length > 2) {
        return null;
      }
      if (fracStr.length == 1) {
        fractionUnits = int.parse(fracStr) * 10;
      } else if (fracStr.length == 2) {
        fractionUnits = int.parse(fracStr);
      }
    }

    // Prevent integer overflow with sane upper ceiling (₹100 Crore = 10,000,000,000 paise)
    if (wholeUnits > 100000000) {
      return null;
    }

    final totalMinor = (wholeUnits * 100) + fractionUnits;
    if (totalMinor <= 0) {
      return null;
    }

    return totalMinor;
  }

  /// Returns a user-friendly error message if [input] is invalid, or `null` if valid.
  static String? validateRupeeInput(String? input) {
    if (input == null || input.trim().isEmpty) {
      return 'Price is required';
    }
    var cleaned = input.trim();
    if (cleaned.startsWith('₹')) {
      cleaned = cleaned.substring(1).trim();
    } else if (cleaned.toLowerCase().startsWith('inr')) {
      cleaned = cleaned.substring(3).trim();
    } else if (cleaned.toLowerCase().startsWith('rs.') ||
        cleaned.toLowerCase().startsWith('rs')) {
      cleaned = cleaned.replaceFirst(RegExp(r'^[rR][sS]\.?'), '').trim();
    }

    if (cleaned.isEmpty) {
      return 'Price is required';
    }
    if (cleaned.startsWith('-')) {
      return 'Price cannot be negative';
    }
    if (cleaned.contains('.')) {
      final parts = cleaned.split('.');
      if (parts.length > 2) {
        return 'Enter a valid price';
      }
      if (parts[1].length > 2) {
        return 'Price cannot have more than 2 decimal places';
      }
    }
    if (!RegExp(r'^\d+(\.\d+)?$').hasMatch(cleaned)) {
      return 'Enter a valid numeric price';
    }

    final minor = parseRupeesToMinor(input);
    if (minor == null || minor <= 0) {
      return 'Price must be greater than zero';
    }
    if (minor > 10000000000) {
      return 'Price exceeds allowed maximum limit';
    }
    return null;
  }

  /// Formats an exact minor unit integer into a display rupee string.
  /// Example: 15000 -> "150", 15050 -> "150.50".
  static String formatMinorToRupees(int minorUnits, {bool alwaysTwoDecimals = false}) {
    final whole = minorUnits ~/ 100;
    final frac = minorUnits % 100;
    if (frac == 0 && !alwaysTwoDecimals) {
      return whole.toString();
    }
    return '$whole.${frac.toString().padLeft(2, '0')}';
  }
}
