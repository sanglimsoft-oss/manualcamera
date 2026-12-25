import 'dart:math' as math;

/// CIE XYZ (Y = 1) of a black body or daylight white at [kelvin], using the
/// Kim et al. cubic approximation of the Planckian locus.
List<double> whitePointXyz(double kelvin) {
  final t = kelvin.clamp(1667.0, 25000.0);
  final t2 = t * t, t3 = t2 * t;
  final x = t <= 4000
      ? -0.2661239e9 / t3 - 0.2343589e6 / t2 + 0.8776956e3 / t + 0.179910
      : -3.0258469e9 / t3 + 2.1070379e6 / t2 + 0.2226347e3 / t + 0.240390;
  final x2 = x * x, x3 = x2 * x;
  final y = t <= 2222
      ? -1.1063814 * x3 - 1.34811020 * x2 + 2.18555832 * x - 0.20219683
      : t <= 4000
      ? -0.9549476 * x3 - 1.37418593 * x2 + 2.09137015 * x - 0.16748867
      : 3.0817580 * x3 - 5.87338670 * x2 + 3.75112997 * x - 0.37001483;
  return [x / y, 1, (1 - x - y) / y];
}

/// Sensor colour matrices (XYZ to camera RGB, row major) at one or two
/// reference illuminants, as in the DNG specification.
class WhiteBalanceModel {
  const WhiteBalanceModel(
    this.matrix1,
    this.kelvin1, [
    this.matrix2,
    this.kelvin2,
  ]);

  final List<double> matrix1;
  final double kelvin1;
  final List<double>? matrix2;
  final double? kelvin2;

  static WhiteBalanceModel? fromMap(Map<Object?, Object?> map) {
    List<double>? matrix(Object? v) =>
        v is List && v.length == 9 && v.every((e) => e is num && e.isFinite)
        ? [for (final e in v) (e as num).toDouble()]
        : null;
    double? kelvin(Object? v) => v is num && v > 0 ? v.toDouble() : null;
    final m1 = matrix(map['colorMatrix1']), k1 = kelvin(map['kelvin1']);
    if (m1 == null || k1 == null) return null;
    return WhiteBalanceModel(
      m1,
      k1,
      matrix(map['colorMatrix2']),
      kelvin(map['kelvin2']),
    );
  }

  List<double> _matrixAt(double kelvin) {
    final m2 = matrix2, k2 = kelvin2;
    if (m2 == null || k2 == null || k2 == kelvin1) return matrix1;
    // Interpolation is linear in reciprocal temperature.
    final w = ((1 / kelvin - 1 / k2) / (1 / kelvin1 - 1 / k2)).clamp(0.0, 1.0);
    return [for (var i = 0; i < 9; i++) w * matrix1[i] + (1 - w) * m2[i]];
  }

  /// Red, green and blue gains that render a white lit at [kelvin] neutral.
  /// Every gain lies in 1..[maxGain]. Null if the matrix is unusable.
  List<double>? gains(double kelvin, double maxGain) {
    final m = _matrixAt(kelvin);
    final xyz = whitePointXyz(kelvin);
    final rgb = [
      for (var row = 0; row < 3; row++)
        m[row * 3] * xyz[0] +
            m[row * 3 + 1] * xyz[1] +
            m[row * 3 + 2] * xyz[2],
    ];
    if (rgb.any((v) => !v.isFinite || v <= 0)) return null;
    final strongest = rgb.reduce(math.max);
    final top = math.max(1.0, maxGain);
    return [for (final v in rgb) math.min(top, math.max(1.0, strongest / v))];
  }
}
