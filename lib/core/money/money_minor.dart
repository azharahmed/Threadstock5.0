/// Exact integer minor-unit (paise/cents) financial arithmetic and formatting
/// helpers.
///
/// Per ThreadStock's financial precision contract, monetary totals and
/// accumulations must use exact integer minor units (`int`) rather than IEEE
/// 754 `double` values. Conversions to `double` are strictly limited to
/// chart ratios or backward-compatible read-only display edges.
abstract final class MoneyMinor {
  /// Number of minor units per major currency unit (100 paise = ₹1.00).
  static const int scale = 100;

  /// Converts a major-unit numeric amount (e.g. `123.45`) into exact minor
  /// units (`12345`) with half-away-from-zero rounding.
  static int fromMajor(num majorUnits) => (majorUnits * scale).round();

  /// Converts integer minor units to a major-unit `double` strictly for
  /// read-only interop/display boundaries (never accumulate the returned value).
  static double toMajorDouble(int minorUnits) => minorUnits / scale;

  /// Exact integer line-total calculation (`unitMinor * quantity`).
  static int multiply(int unitMinor, int quantity) => unitMinor * quantity;

  /// Exact integer sum of minor-unit amounts without floating-point drift.
  static int sum(Iterable<int> minorValues) {
    var total = 0;
    for (final value in minorValues) {
      total += value;
    }
    return total;
  }

  /// Computes a percentage of [minorAmount] expressed in basis points
  /// (`100 bps = 1%`, `180 bps = 1.8%`) using integer half-up rounding.
  static int applyBasisPoints(int minorAmount, int basisPoints) {
    if (minorAmount == 0 || basisPoints == 0) return 0;
    final product = minorAmount * basisPoints;
    final sign = product < 0 ? -1 : 1;
    return sign * ((product.abs() + 5000) ~/ 10000);
  }

  /// Computes a rounded integer share percentage (0..100) from exact minor totals.
  static int sharePercentRounded(int partMinor, int totalMinor) {
    if (totalMinor <= 0 || partMinor <= 0) return 0;
    return ((partMinor * 100) / totalMinor).round();
  }

  /// Computes a display percentage (0.0..100.0) from exact minor totals.
  static double sharePercent(int partMinor, int totalMinor) {
    if (totalMinor <= 0) return 0.0;
    return (partMinor * 100.0) / totalMinor;
  }

  /// Formats integer minor units in Indian compact notation (`₹1.2Cr`, `₹3.5L`,
  /// `₹12,450`, `₹450`), matching Stock Ageing currency formatting.
  static String formatIndianCompact(int minorUnits, {String symbol = '₹'}) {
    final isNegative = minorUnits < 0;
    final absMinor = minorUnits.abs();
    final prefix = isNegative ? '-$symbol' : symbol;

    if (absMinor >= 1000000000) {
      // >= 1 Crore (10,000,000 major = 1,000,000,000 minor)
      return '$prefix${(absMinor / 1000000000).toStringAsFixed(1)}Cr';
    }
    if (absMinor >= 10000000) {
      // >= 1 Lakh (100,000 major = 10,000,000 minor)
      return '$prefix${(absMinor / 10000000).toStringAsFixed(1)}L';
    }
    final roundedMajor = (absMinor + 50) ~/ scale;
    if (roundedMajor >= 1000) {
      final grouped = roundedMajor.toString().replaceAllMapped(
        RegExp(r'(\d+?)(?=(\d\d)+(\d)(?!\d))'),
        (m) => '${m[1]},',
      );
      return '$prefix$grouped';
    }
    return '$prefix$roundedMajor';
  }

  /// Formats integer minor units in Dead Stock compact notation
  /// (`₹1.25L`, `₹12.5K`, `₹450.00`).
  static String formatCompactK(int minorUnits, {String symbol = '₹'}) {
    final isNegative = minorUnits < 0;
    final absMinor = minorUnits.abs();
    final prefix = isNegative ? '-$symbol' : symbol;

    if (absMinor >= 10000000) {
      return '$prefix${(absMinor / 10000000).toStringAsFixed(2)}L';
    }
    if (absMinor >= 100000) {
      return '$prefix${(absMinor / 100000).toStringAsFixed(1)}K';
    }
    final major = absMinor ~/ scale;
    final minor = absMinor % scale;
    return '$prefix$major.${minor.toString().padLeft(2, '0')}';
  }

  /// Formats exact integer minor units with standard thousands grouping when
  /// whole, or exact 2-decimal paise/cents when fractional.
  static String formatWholeOrExact(int minorUnits, {String symbol = '₹'}) {
    final isNegative = minorUnits < 0;
    final absMinor = minorUnits.abs();
    final prefix = isNegative ? '-$symbol' : symbol;
    final major = absMinor ~/ scale;
    final minor = absMinor % scale;

    if (minor == 0) {
      final grouped = major.toString().replaceAllMapped(
        RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
        (Match m) => '${m[1]},',
      );
      return '$prefix$grouped';
    }
    return '$prefix$major.${minor.toString().padLeft(2, '0')}';
  }
}
