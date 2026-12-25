import 'dart:math' as math;

import 'lens.dart';

const _shutterSeconds = [
  1 / 32000, 1 / 16000, 1 / 8000, 1 / 6400, 1 / 5000, 1 / 4000, 1 / 3200, //
  1 / 2500, 1 / 2000, 1 / 1600, 1 / 1250, 1 / 1000, 1 / 800, 1 / 640, //
  1 / 500, 1 / 400, 1 / 320, 1 / 250, 1 / 200, 1 / 160, 1 / 125, 1 / 100, //
  1 / 80, 1 / 60, 1 / 50, 1 / 40, 1 / 30, 1 / 25, 1 / 20, 1 / 15, 1 / 13, //
  1 / 10, 1 / 8, 1 / 6, 1 / 5, 1 / 4, 0.3, 0.4, 0.5, 0.6, 0.8, 1.0, 1.3, //
  1.6, 2.0, 2.5, 3.2, 4.0, 5.0, 6.0, 8.0, 10.0, 13.0, 15.0, 20.0, 25.0, //
  30.0, 60.0, 120.0,
];

const _isoValues = [
  25, 32, 40, 50, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 800, //
  1000, 1250, 1600, 2000, 2500, 3200, 4000, 5000, 6400, 8000, 10000, 12800, //
  16000, 20000, 25600, 32000, 40000, 51200, 64000, 80000, 102400,
];

/// Standard stops inside [range], with the range's own ends included.
List<double> _stops(Range range, Iterable<double> standard) => [
      range.min,
      for (final v in standard)
        // Stops within 3 % of an end would read the same as the end.
        if (v > range.min * 1.03 && v < range.max * 0.97) v,
      range.max,
    ];

List<double> shutterStops(Range rangeNs) =>
    _stops(rangeNs, _shutterSeconds.map((s) => s * 1e9));

List<double> isoStops(Range range) =>
    _stops(range, _isoValues.map((v) => v.toDouble()));

/// [count] evenly spaced values covering [range].
List<double> linearStops(Range range, [int count = 41]) => [
      for (var i = 0; i < count; i++)
        i == count - 1
            ? range.max
            : range.min + (range.max - range.min) * i / (count - 1),
    ];

List<double> kelvinStops(Range range) =>
    linearStops(range, ((range.max - range.min) / 100).round() + 1);

List<double> evStops(Range range, double step) => [
      for (var i = (range.min / step - 1e-6).ceil();
          i <= (range.max / step + 1e-6).floor();
          i++)
        range.clamp(i * step),
    ];

/// Index of the stop closest to [value].
int nearestStop(List<double> stops, double value) {
  var best = 0;
  for (var i = 1; i < stops.length; i++) {
    if ((stops[i] - value).abs() < (stops[best] - value).abs()) best = i;
  }
  return best;
}

String formatShutter(double ns) {
  final seconds = ns / 1e9;
  if (seconds < 0.29) return '1/${(1 / seconds).round()}';
  final text = seconds.toStringAsFixed(1);
  return '${text.endsWith('.0') ? text.substring(0, text.length - 2) : text}s';
}

/// Distance for dioptres, percentage towards far for a lens position.
String formatFocus(double value, FocusUnit unit) {
  if (unit == FocusUnit.position) return '${(value * 100).round()}%';
  if (value < 0.01) return '∞';
  final metres = 1 / value;
  return metres < 1
      ? '${(metres * 100).round()} cm'
      : '${metres.toStringAsFixed(1)} m';
}

String formatEv(double ev) =>
    '${ev > 0.05 ? '+' : ''}${(ev.abs() < 0.05 ? 0 : ev).toStringAsFixed(1)}';

/// 35 mm equivalent focal length from the sensor size in millimetres.
double equivalentFocalLength(double focal, double width, double height) =>
    focal * 43.27 / math.sqrt(width * width + height * height);
