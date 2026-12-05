import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:grid/core/providers/app_providers.dart';
import 'package:grid/core/theme/app_theme.dart';
import 'package:grid/features/properties/add_edit_property_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';

Future<void> _pump(
  WidgetTester tester, {
  double lat = 5.682,
  double lng = -0.240,
}) async {
  await tester.binding.setSurfaceSize(const Size(400, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        servicesApiProvider.overrideWithValue(FakeServicesApi()),
        deviceLocationProvider.overrideWithValue(FakeDeviceLocation(lat, lng)),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        home: const AddEditPropertyScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

String _field(WidgetTester tester, String label) => tester
    .widget<TextField>(find.widgetWithText(TextField, label))
    .controller!
    .text;

void main() {
  testWidgets('my location fills in the area GRID serves there', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.text('Use my current location'));
    await tester.pumpAndSettle();

    expect(
      find.text('Location saved. This home is in Kwabenya.'),
      findsOneWidget,
    );
    expect(_field(tester, 'Area'), 'Kwabenya');
    expect(_field(tester, 'City'), 'Accra');
    expect(find.text('Update location'), findsOneWidget);
  });

  testWidgets('a location GRID does not serve still saves, with a note', (
    tester,
  ) async {
    await _pump(tester, lat: 10.78, lng: -0.85);
    await tester.tap(find.text('Use my current location'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('doesn’t book services here yet'),
      findsOneWidget,
    );
    expect(_field(tester, 'Area'), isEmpty);
  });

  testWidgets('the area is chosen from GRID’s list, or typed when missing', (
    tester,
  ) async {
    await _pump(tester);
    await tester.tap(find.widgetWithText(TextField, 'Area'));
    await tester.pumpAndSettle();
    expect(find.text('Choose your area'), findsOneWidget);
    expect(find.text('GREATER ACCRA'), findsOneWidget);

    await tester.tap(find.text('Madina'));
    await tester.pumpAndSettle();
    expect(_field(tester, 'Area'), 'Madina');
    expect(_field(tester, 'City'), 'Accra');

    await tester.tap(find.widgetWithText(TextField, 'Area'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Search, e.g. Kwabenya'),
      'Ho',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use “Ho”'));
    await tester.pumpAndSettle();
    expect(_field(tester, 'Area'), 'Ho');
  });
}
