class CalibrationPoint {
  final double hz, kg, seconds;
  CalibrationPoint(this.hz, this.kg, this.seconds) {
    if (![hz, kg, seconds].every((v) => v.isFinite && v > 0)) {
      throw ArgumentError('Frequency, weight and duration must be positive.');
    }
  }
  double get kgPerSecond => kg / seconds;
  Map<String, double> toJson() => {'hz': hz, 'kg': kg, 'seconds': seconds};
}

class Throughput {
  static double fromMass(double kg, double seconds) {
    _positive([kg, seconds]);
    return kg / seconds * 3.6;
  }

  static double fromGeometry(double areaM2, double speedMps, double density) {
    _positive([areaM2, speedMps, density]);
    return 3.6 * areaM2 * speedMps * density;
  }

  // Interpolate measured mass flow, never an undefined "timing" quantity.
  static double atFrequency(List<CalibrationPoint> points, double hz) {
    _positive([hz]);
    final sorted = [...points]..sort((a, b) => a.hz.compareTo(b.hz));
    if (sorted.length < 2) {
      throw ArgumentError('Add at least two measured runs.');
    }
    for (var i = 1; i < sorted.length; i++) {
      if (sorted[i].hz == sorted[i - 1].hz) {
        throw ArgumentError('Use distinct calibration frequencies.');
      }
    }
    if (hz < sorted.first.hz || hz > sorted.last.hz) {
      throw ArgumentError('Frequency is outside the measured range.');
    }
    for (var i = 1; i < sorted.length; i++) {
      final a = sorted[i - 1], b = sorted[i];
      if (hz <= b.hz) {
        return (a.kgPerSecond +
                (b.kgPerSecond - a.kgPerSecond) * (hz - a.hz) / (b.hz - a.hz)) *
            3.6;
      }
    }
    throw StateError('No interval found.');
  }

  static void _positive(List<double> values) {
    if (!values.every((v) => v.isFinite && v > 0)) {
      throw ArgumentError('Enter positive, finite measurements.');
    }
  }
}
