import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:raahsetu/app/theme.dart';
import 'package:raahsetu/core/utils/formatters.dart';
import 'package:raahsetu/models/app_location.dart';
import 'package:raahsetu/widgets/pickers.dart';

const Size _phoneSize = Size(360, 780);

AppLocation _location(String name, String town) => AppLocation(
      id: '$name-$town',
      name: name,
      town: town,
      address: '$name, $town',
      latitude: 13.0,
      longitude: 77.0,
      mapX: 0.5,
      mapY: 0.5,
    );

Future<void> _pumpField(
  WidgetTester tester,
  Widget field, {
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = _phoneSize * 3;
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);

  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      debugShowCheckedModeBanner: false,
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: SingleChildScrollView(child: field),
        ),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void _expectLabelAboveBody(
  WidgetTester tester, {
  required String label,
  required String body,
}) {
  expect(find.text(label), findsOneWidget);
  expect(find.text(body), findsOneWidget);

  final Finder decorator = find.byType(InputDecorator);
  expect(decorator, findsOneWidget);
  final int textCount = find
      .descendant(
        of: decorator,
        matching: find.byType(Text),
      )
      .evaluate()
      .length;
  expect(textCount, 2, reason: 'Only the floating label and one body text');

  final Rect decoratorRect = tester.getRect(decorator);
  final Rect labelRect = tester.getRect(find.text(label));
  final Rect bodyRect = tester.getRect(find.text(body));
  expect(
    labelRect.top,
    lessThan(decoratorRect.top + 1),
    reason: 'The label is a floating label',
  );
  expect(
    labelRect.bottom,
    lessThanOrEqualTo(bodyRect.top),
    reason: 'The label and body text must not overlap',
  );
  expect(
    bodyRect.right,
    lessThanOrEqualTo(_phoneSize.width - 20),
    reason: 'Long values must ellipsize inside the field',
  );
  expect(tester.takeException(), isNull);
}

void main() {
  final AppLocation shortLocation = _location('Melukote', 'Tumakuru');
  final AppLocation longLocation = _location(
    'Very long warehouse and collection centre name',
    'Hosadurga taluk, Tumakuru district, Karnataka',
  );

  for (final double scale in <double>[1.0, 2.0]) {
    testWidgets('LocationPickerField empty label and hint at ${scale}x', (
      WidgetTester tester,
    ) async {
      await _pumpField(
        tester,
        LocationPickerField(
          label: 'Pickup location',
          value: null,
          onChanged: (_) {},
        ),
        textScale: scale,
      );
      _expectLabelAboveBody(
        tester,
        label: 'Pickup location',
        body: 'Choose a location',
      );
    });

    testWidgets('LocationPickerField short value at ${scale}x', (
      WidgetTester tester,
    ) async {
      await _pumpField(
        tester,
        LocationPickerField(
          label: 'Pickup location',
          value: shortLocation,
          onChanged: (_) {},
        ),
        textScale: scale,
      );
      expect(find.text('Choose a location'), findsNothing);
      _expectLabelAboveBody(
        tester,
        label: 'Pickup location',
        body: shortLocation.shortLabel,
      );
    });

    testWidgets('LocationPickerField long value at ${scale}x', (
      WidgetTester tester,
    ) async {
      await _pumpField(
        tester,
        LocationPickerField(
          label: 'Delivery location',
          value: longLocation,
          onChanged: (_) {},
        ),
        textScale: scale,
      );
      expect(find.text('Choose a location'), findsNothing);
      _expectLabelAboveBody(
        tester,
        label: 'Delivery location',
        body: longLocation.shortLabel,
      );
    });

    testWidgets('AppDateField empty label and hint at ${scale}x', (
      WidgetTester tester,
    ) async {
      await _pumpField(
        tester,
        AppDateField(
          label: 'Pickup date',
          value: null,
          onChanged: (_) {},
        ),
        textScale: scale,
      );
      _expectLabelAboveBody(
        tester,
        label: 'Pickup date',
        body: 'Select a date',
      );
    });

    testWidgets('AppDateField selected value at ${scale}x', (
      WidgetTester tester,
    ) async {
      final DateTime date = DateTime(2026, 12, 1);
      await _pumpField(
        tester,
        AppDateField(
          label: 'Delivery deadline',
          value: date,
          onChanged: (_) {},
        ),
        textScale: scale,
      );
      expect(find.text('Select a date'), findsNothing);
      _expectLabelAboveBody(
        tester,
        label: 'Delivery deadline',
        body: formatDate(date),
      );
    });
  }
}
