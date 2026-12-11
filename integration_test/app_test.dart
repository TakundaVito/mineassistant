import 'package:belt_throughput/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('offline calculations and native calibration persistence', (
    tester,
  ) async {
    // This test uses real Android preferences, not a platform mock.
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString('calibration');
    await prefs.remove('calibration');
    addTearDown(() async {
      if (previous == null) {
        await prefs.remove('calibration');
      } else {
        await prefs.setString('calibration', previous);
      }
    });
    await tester.pumpWidget(const BeltApp());
    await tester.pumpAndSettle();

    Future<void> reveal(Finder target) async {
      // ListView children exist even offscreen; reset before each search so the
      // test works on phones with different viewport sizes.
      final list = find.byKey(const ValueKey('dashboard-scroll'));
      final state = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      state.position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        target,
        250,
        scrollable: find
            .descendant(of: list, matching: find.byType(Scrollable))
            .first,
        maxScrolls: 60,
      );
      await tester.pumpAndSettle();
    }

    Future<void> enter(String key, String value) async {
      final field = find.byKey(ValueKey(key));
      await reveal(field);
      await tester.enterText(field, value);
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
    }

    Future<void> tap(String text) async {
      final target = find.text(text);
      await reveal(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Future<void> resultContains(String text) async {
      final result = find.byKey(const ValueKey('throughput-result'));
      await reveal(result);
      expect(tester.widget<SelectableText>(result).data, contains(text));
    }

    expect(
      find.textContaining('no trained model is installed'),
      findsOneWidget,
    );
    await enter('mass', '1000');
    await enter('time', '60');
    await tap('Calculate from weight');
    await resultContains('60.000 tonnes/hour');
    await resultContains('1.0000 tonnes over 60.0 seconds');

    Future<void> addRun(String hz, String kg, String seconds) async {
      await enter('hz', hz);
      await enter('kg', kg);
      await enter('seconds', seconds);
      await tap('Save measured run');
    }

    await addRun('20', '100', '20');
    await addRun('50', '200', '10');
    // Rebuild application state and reload from the native preference store.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await prefs.reload();
    expect(prefs.getString('calibration'), contains('50.0'));
    await tester.pumpWidget(const BeltApp());
    await tester.pumpAndSettle();
    await enter('target', '35');
    await enter('run', '80');
    await tap('Estimate from calibrated runs');
    await resultContains('45.000 tonnes/hour');
    await resultContains('1.0000 tonnes over 80.0 seconds');

    await enter('target', '60');
    await tap('Estimate from calibrated runs');
    expect(
      find.text('Frequency is outside the measured range.'),
      findsOneWidget,
    );

    await enter('area', '0.1');
    await enter('speed', '2');
    await enter('density', '1500');
    await tap('Calculate from geometry');
    await resultContains('1080.000 tonnes/hour');
  });
}
