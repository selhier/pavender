/// Helpers for parsing and rounding decimal monetary/rate inputs across locales.
class DecimalUtils {
  /// Parses a numeric string accepting either `.` or `,` as decimal separator
  /// as well as thousands separators (e.g. `1,250.50` or `125,50`).
  static double? parse(String? raw) {
    if (raw == null) return null;
    var text = raw.trim().replaceAll(RegExp(r'[^0-9,.\-]'), '');
    if (text.isEmpty) return null;

    final hasComma = text.contains(',');
    final hasDot = text.contains('.');

    if (hasComma && hasDot) {
      // Last separator is the decimal separator
      final lastComma = text.lastIndexOf(',');
      final lastDot = text.lastIndexOf('.');
      if (lastComma > lastDot) {
        text = text.replaceAll('.', '').replaceAll(',', '.');
      } else {
        text = text.replaceAll(',', '');
      }
    } else if (hasComma) {
      final parts = text.split(',');
      if (parts.length == 2) {
        text = text.replaceAll(',', '.');
      } else {
        text = text.replaceAll(',', '');
      }
    }

    return double.tryParse(text);
  }

  static double parseOrZero(String? raw) => parse(raw) ?? 0.0;

  static double roundMoney(double value) => (value * 100).roundToDouble() / 100.0;
}
