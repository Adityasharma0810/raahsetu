import 'package:flutter_test/flutter_test.dart';

import 'package:raahsetu/core/json_parsing.dart';

void main() {
  group('parseDouble', () {
    test('accepts an int', () {
      expect(parseDouble(12, 'weight_kg'), 12.0);
    });

    test('accepts a double', () {
      expect(parseDouble(12.5, 'weight_kg'), 12.5);
    });

    test('accepts a decimal encoded as a string', () {
      expect(parseDouble('1000.00', 'capacity_kg'), 1000.0);
      expect(parseDouble(' 2.5 ', 'capacity_m3'), 2.5);
    });

    test('accepts null', () {
      expect(parseDouble(null, 'confirmed_cost'), isNull);
    });

    test('rejects non-numeric strings and names the field', () {
      expect(
        () => parseDouble('abc', 'quantity_kg'),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            contains('quantity_kg'),
          ),
        ),
      );
    });
  });

  group('parseDoubleRequired', () {
    test('accepts ints, doubles and numeric strings', () {
      expect(parseDoubleRequired(1, 'quantity_kg'), 1.0);
      expect(parseDoubleRequired(1.25, 'quantity_kg'), 1.25);
      expect(parseDoubleRequired('1000.00', 'quantity_kg'), 1000.0);
    });

    test('rejects null and names the field', () {
      expect(
        () => parseDoubleRequired(null, 'quantity_kg'),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            contains('quantity_kg'),
          ),
        ),
      );
    });

    test('rejects invalid strings and names the field', () {
      expect(
        () => parseDoubleRequired('abc', 'quantity_kg'),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            contains('quantity_kg'),
          ),
        ),
      );
    });
  });

  group('parseInteger', () {
    test('accepts ints and numeric strings', () {
      expect(parseInteger(3, 'stop_sequence'), 3);
      expect(parseInteger('4', 'stop_sequence'), 4);
    });

    test('rejects fractions and names the field', () {
      expect(
        () => parseInteger('2.5', 'stop_sequence'),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            contains('stop_sequence'),
          ),
        ),
      );
    });
  });

  group('parseDateTime', () {
    test('normalises timestamps to UTC', () {
      expect(
        parseDateTime('2026-12-01T09:00:00+05:30', 'pickup_time')!.toIso8601String(),
        '2026-12-01T03:30:00.000Z',
      );
      expect(parseDateTime(null, 'accepted_at'), isNull);
    });

    test('rejects non-date strings and names the field', () {
      expect(
        () => parseDateTime('not-a-date', 'pickup_time'),
        throwsA(
          isA<FormatException>().having(
            (FormatException error) => error.message,
            'message',
            contains('pickup_time'),
          ),
        ),
      );
    });
  });
}
