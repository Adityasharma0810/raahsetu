// Tolerant, explicit parsers for values coming from the JSON API.
//
// The backend may encode decimal columns using JSON numbers or numeric
// strings, so callers must never cast API values directly to num. Every
// failure names the field, which makes bad responses easy to diagnose.

/// Parses a nullable numeric field. Accepts [num] and numeric [String] values.
double? parseDouble(Object? value, [String field = 'value']) {
  if (value == null) return null;
  if (value is num) {
    final double parsed = value.toDouble();
    if (!parsed.isFinite) {
      throw FormatException('$field must be a finite number', value);
    }
    return parsed;
  }
  if (value is String) {
    final num? parsed = num.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed.toDouble();
  }
  throw FormatException('$field must be a number', value);
}

/// Parses a required numeric field; null and non-numeric values throw.
double parseDoubleRequired(Object? value, String field) {
  final double? parsed = parseDouble(value, field);
  if (parsed == null) {
    throw FormatException('$field must not be null', value);
  }
  return parsed;
}

/// Parses an integer field, including integer values encoded using strings.
int parseInteger(Object? value, String field) {
  final double parsed = parseDoubleRequired(value, field);
  if (parsed != parsed.roundToDouble()) {
    throw FormatException('$field must be a whole number', value);
  }
  return parsed.round();
}

/// Parses an ISO-8601 timestamp and normalises it to UTC.
DateTime? parseDateTime(Object? value, String field) {
  if (value == null) return null;
  if (value is String) {
    final DateTime? parsed = DateTime.tryParse(value.trim());
    if (parsed != null) return parsed.toUtc();
  }
  throw FormatException('$field must be an ISO-8601 date string', value);
}
