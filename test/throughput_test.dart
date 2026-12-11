import 'package:flutter_test/flutter_test.dart';
import 'package:belt_throughput/throughput.dart';

void main() {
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
