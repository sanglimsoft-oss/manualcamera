import 'package:manualcamera_core/manualcamera_core.dart';
import 'package:test/test.dart';

void main() {
  test('settings survive a JSON round trip', () {
    const settings = ManualSettings(shutterNs: 1e7, iso: 400, ev: -0.5);
    final read = ManualSettings.fromJson(settings.toJson());
    expect(read.shutterNs, 1e7);
    expect(read.iso, 400);
    expect(read.focus, isNull);
    expect(read.ev, -0.5);
  });

  test('broken values are read as automatic', () {
    expect(ManualSettings.fromJson('x').iso, isNull);
    expect(ManualSettings.fromJson({'iso': 'high'}).iso, isNull);
  });
}
