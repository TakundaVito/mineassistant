import 'package:belt_throughput/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'video stays uncalibrated while batch calculation produces a result',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(const BeltApp());
      await tester.pumpAndSettle();
      expect(
        find.textContaining('no trained model is installed'),
        findsOneWidget,
      );
      final mass = find.widgetWithText(TextField, 'Measured mass (kg)');
      final duration = find.widgetWithText(
        TextField,
        'Measurement duration (seconds)',
      );
      await tester.ensureVisible(mass);
      await tester.enterText(mass, '1000');
      await tester.ensureVisible(duration);
      await tester.enterText(duration, '60');
      final button = find.text('Calculate from weight');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      final result = find.textContaining('60.000 tonnes/hour');
      await tester.scrollUntilVisible(
        result,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(result, findsOneWidget);
      expect(find.textContaining('not from video'), findsOneWidget);
    },
  );
}
