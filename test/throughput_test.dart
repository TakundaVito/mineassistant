import 'package:flutter_test/flutter_test.dart';
import 'package:belt_throughput/throughput.dart';

void main() {
  test('calibration endpoints retain their measured flow', () {
    final points = [
      CalibrationPoint(20, 100, 20),
      CalibrationPoint(50, 200, 10),
    ];
    expect(Throughput.atFrequency(points, 20), closeTo(18, 1e-9));
    expect(Throughput.atFrequency(points, 50), closeTo(72, 1e-9));
  });
  test('each calibration interval uses its own neighboring measurements', () {
    final points = [
      CalibrationPoint(50, 200, 10),
      CalibrationPoint(20, 100, 20),
      CalibrationPoint(30, 100, 10),
    ];
    expect(Throughput.atFrequency(points, 25), closeTo(27, 1e-9));
    expect(Throughput.atFrequency(points, 40), closeTo(54, 1e-9));
    expect(
      points.first.hz,
      50,
      reason: 'Calculation must not reorder stored runs.',
    );
  });
  test(
    'requires enough calibration and refuses either side of measured range',
    () {
      final point = CalibrationPoint(20, 100, 20);
      expect(() => Throughput.atFrequency([], 20), throwsArgumentError);
      expect(() => Throughput.atFrequency([point], 20), throwsArgumentError);
      expect(
        () =>
            Throughput.atFrequency([point, CalibrationPoint(50, 200, 10)], 19),
        throwsArgumentError,
      );
    },
  );
  test(
    'nonfinite and negative physical measurements cannot produce results',
    () {
      for (final invalid in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
        -1.0,
        0.0,
      ]) {
        expect(() => Throughput.fromMass(invalid, 10), throwsArgumentError);
        expect(() => Throughput.fromMass(10, invalid), throwsArgumentError);
        expect(
          () => Throughput.fromGeometry(0.1, invalid, 1500),
          throwsArgumentError,
        );
        expect(
          () => Throughput.fromGeometry(0.1, 1, invalid),
          throwsArgumentError,
        );
        expect(() => CalibrationPoint(20, invalid, 10), throwsArgumentError);
      }
    },
  );
  test('converts batch weight and geometry to tonnes per hour', () {
    expect(Throughput.fromMass(1000, 60), closeTo(60, 1e-9));
    expect(Throughput.fromGeometry(0.1, 2, 1500), closeTo(1080, 1e-9));
  });
  test('interpolates mass flow rather than mass or timing', () {
    final points = [
      CalibrationPoint(50, 200, 10),
      CalibrationPoint(20, 100, 20),
    ];
    expect(Throughput.atFrequency(points, 35), closeTo(45, 1e-9));
    expect(Throughput.atFrequency(points, 50), closeTo(72, 1e-9));
    expect(() => Throughput.atFrequency(points, 60), throwsArgumentError);
  });
  test('rejects invalid measurements and ambiguous duplicate points', () {
    expect(() => Throughput.fromMass(10, 0), throwsArgumentError);
    expect(
      () => Throughput.fromGeometry(double.nan, 2, 1500),
      throwsArgumentError,
    );
    expect(() => CalibrationPoint(0, 1, 1), throwsArgumentError);
    expect(
      () => Throughput.atFrequency([
        CalibrationPoint(20, 1, 1),
        CalibrationPoint(20, 2, 1),
      ], 20),
      throwsArgumentError,
    );
  });
}
