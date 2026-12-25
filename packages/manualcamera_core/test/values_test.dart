import 'dart:typed_data';

import 'package:manualcamera_core/manualcamera_core.dart';
import 'package:test/test.dart';

/// XYZ to linear sRGB, standing in for a sensor matrix.
const _srgb = [
  3.2406, -1.5372, -0.4986, //
  -0.9689, 1.8758, 0.0415, //
  0.0557, -0.2040, 1.0570,
];

void main() {
  test('shutter and ISO stops stay inside the range and keep its ends', () {
    final stops = shutterStops(const Range(123456, 3e8));
    expect(stops.first, 123456);
    expect(stops.last, 3e8);
    expect(stops.every((s) => s >= 123456 && s <= 3e8), isTrue);
    expect(isoStops(const Range(55, 700)), [
      55, 64, 80, 100, 125, 160, 200, 250, 320, 400, 500, 640, 700, //
    ]);
  });

  test('labels', () {
    expect(formatShutter(1e9 / 125), '1/125');
    expect(formatShutter(2e9), '2s');
    expect(formatFocus(0, FocusUnit.diopter), '∞');
    expect(formatFocus(4, FocusUnit.diopter), '25 cm');
    expect(formatEv(-0.0), '0.0');
  });

  test('warm light needs more blue gain, cool light more red', () {
    const model = WhiteBalanceModel(_srgb, 6500);
    final warm = model.gains(3000, 8)!, cool = model.gains(8000, 8)!;
    expect(warm[2], greaterThan(warm[0]));
    expect(cool[0] / cool[2], greaterThan(warm[0] / warm[2]));
    expect(model.gains(2500, 1.5)!.every((g) => g >= 1 && g <= 1.5), isTrue);
  });

  test('histogram is scaled to its fullest bin', () {
    final frame = LumaFrame(Uint8List.fromList([0, 0, 255, 255]), 2, 2);
    final bins = histogram(frame, bins: 4);
    expect(bins, [1, 0, 0, 1]);
  });

  test('peaking marks edges only', () {
    final flat = LumaFrame(Uint8List(9), 3, 3);
    expect(focusPeaks(flat), isEmpty);
    final edge = LumaFrame(Uint8List.fromList([0, 255, 0, 255]), 2, 2);
    expect(focusPeaks(edge), [0.25, 0.25]);
  });

  test('frames are rotated upright and mirrored', () {
    // 1 2 3 / 4 5 6
    final frame = LumaFrame(Uint8List.fromList([1, 2, 3, 4, 5, 6]), 3, 2);
    expect(frame.upright(90).bytes, [4, 1, 5, 2, 6, 3]);
    expect(frame.upright(180).bytes, [6, 5, 4, 3, 2, 1]);
    expect(frame.upright(270).bytes, [3, 6, 2, 5, 1, 4]);
    expect(frame.upright(0, mirror: true).bytes, [3, 2, 1, 6, 5, 4]);
  });

  test('level tilt is measured from the nearest quarter', () {
    expect(levelTilt(0, 9.8)!.degrees, 0);
    expect(levelTilt(9.8, 0)!.quarter, 1);
    expect(levelTilt(0, 0.5), isNull);
  });

  test('copied table says when a control is unsupported', () {
    final text = compatText(
      const [LensInfo(id: '0', raw: true)],
      label: (f) => f.name,
      unsupported: 'no',
    );
    expect(text, contains('shutter\tno'));
    expect(text, contains('raw\tDNG'));
  });
}
