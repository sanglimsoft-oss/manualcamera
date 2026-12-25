import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

// Camera overlays sit on the picture, so their colours do not follow the theme.
const _line = Color(0x99FFFFFF);
const _level = Color(0xFF7CFC8A);
const _peak = Color(0xFFFF3B30);
const _backing = Color(0x88000000);

class GridPainter extends CustomPainter {
  const GridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = _line
      ..strokeWidth = 1;
    for (var i = 1; i < 3; i++) {
      final x = size.width * i / 3, y = size.height * i / 3;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(GridPainter oldDelegate) => false;
}

class LevelPainter extends CustomPainter {
  const LevelPainter(this.degrees, this.quarter);

  final double degrees;
  final int quarter;

  @override
  void paint(Canvas canvas, Size size) {
    final angle = (quarter * 90 + degrees) * math.pi / 180;
    final half = size.shortestSide * 0.25;
    final direction = Offset(math.cos(angle), math.sin(angle)) * half;
    final centre = size.center(Offset.zero);
    canvas.drawLine(
      centre - direction,
      centre + direction,
      Paint()
        ..color = degrees.abs() < 1 ? _level : _line
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(LevelPainter old) =>
      old.degrees != degrees || old.quarter != quarter;
}

class PeakingPainter extends CustomPainter {
  const PeakingPainter(this.peaks);

  /// x, y pairs in 0..1.
  final Float32List peaks;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawPoints(
      PointMode.points,
      [
        for (var i = 0; i + 1 < peaks.length; i += 2)
          Offset(peaks[i] * size.width, peaks[i + 1] * size.height),
      ],
      Paint()
        ..color = _peak
        ..strokeWidth = 2,
    );
  }

  @override
  bool shouldRepaint(PeakingPainter old) => old.peaks != peaks;
}

class HistogramPainter extends CustomPainter {
  const HistogramPainter(this.bins);

  final List<double> bins;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = _backing);
    final width = size.width / bins.length;
    final paint = Paint()..color = _line;
    for (var i = 0; i < bins.length; i++) {
      final height = bins[i] * size.height;
      canvas.drawRect(
        Rect.fromLTWH(i * width, size.height - height, width, height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(HistogramPainter old) => old.bins != bins;
}
