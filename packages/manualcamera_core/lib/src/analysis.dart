import 'dart:math' as math;
import 'dart:typed_data';

/// An 8-bit brightness image.
class LumaFrame {
  const LumaFrame(this.bytes, this.width, this.height);

  final Uint8List bytes;
  final int width;
  final int height;

  bool get isValid =>
      width > 0 && height > 0 && bytes.length >= width * height;

  /// Rotates clockwise by [degrees] (a multiple of 90), then mirrors
  /// left to right when [mirror] is set.
  LumaFrame upright(int degrees, {bool mirror = false}) {
    final turn = (degrees ~/ 90) % 4;
    final outW = turn.isOdd ? height : width;
    final outH = turn.isOdd ? width : height;
    final out = Uint8List(outW * outH);
    for (var y = 0; y < outH; y++) {
      for (var x = 0; x < outW; x++) {
        final u = mirror ? outW - 1 - x : x;
        final (sx, sy) = switch (turn) {
          1 => (y, height - 1 - u),
          2 => (width - 1 - u, height - 1 - y),
          3 => (width - 1 - y, u),
          _ => (u, y),
        };
        out[y * outW + x] = bytes[sy * width + sx];
      }
    }
    return LumaFrame(out, outW, outH);
  }
}

/// Counts per brightness bin, scaled so that the fullest bin is 1.
List<double> histogram(LumaFrame frame, {int bins = 64}) {
  final counts = List.filled(bins, 0);
  final length = frame.width * frame.height;
  for (var i = 0; i < length; i++) {
    counts[frame.bytes[i] * bins ~/ 256]++;
  }
  final top = counts.fold(0, math.max);
  return [for (final c in counts) top == 0 ? 0 : c / top];
}

/// Pixel centres with a strong brightness step, as x, y pairs in 0..1.
Float32List focusPeaks(LumaFrame frame, {int threshold = 48}) {
  final w = frame.width, h = frame.height, b = frame.bytes;
  final points = <double>[];
  for (var y = 0; y < h - 1; y++) {
    for (var x = 0; x < w - 1; x++) {
      final i = y * w + x;
      final step = (b[i + 1] - b[i]).abs() + (b[i + w] - b[i]).abs();
      if (step >= threshold) points.addAll([(x + 0.5) / w, (y + 0.5) / h]);
    }
  }
  return Float32List.fromList(points);
}

/// Tilt of the phone from gravity along its screen axes (x right, y up, at
/// rest upright the reading is y = +g). [degrees] is measured from the nearest
/// of portrait or landscape; positive means turned anticlockwise. Null when the
/// phone lies too flat to tell.
({double degrees, int quarter})? levelTilt(double x, double y) {
  if (!x.isFinite || !y.isFinite || math.sqrt(x * x + y * y) < 3) return null;
  final angle = math.atan2(x, y) * 180 / math.pi;
  final quarter = (angle / 90).round();
  return (degrees: angle - quarter * 90, quarter: quarter % 4);
}
