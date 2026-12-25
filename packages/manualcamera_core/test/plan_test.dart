import 'package:manualcamera_core/manualcamera_core.dart';
import 'package:test/test.dart';

const _map = <Object?, Object?>{
  'id': '0',
  'shutterNs': [100000, 2000000000],
  'iso': [50, 3200],
  'focus': [0, 10],
  'ev': [-2, 2],
  'evStep': 1 / 3,
  'maxFrameDurationNs': 1000000000,
};

void main() {
  final lens = LensInfo.fromMap(_map);

  test('automatic settings send nothing', () {
    expect(capturePlan(lens, const ManualSettings()), isEmpty);
  });

  test('values outside the device range are cut before sending', () {
    final plan = capturePlan(
      lens,
      const ManualSettings(shutterNs: 9e10, iso: 1, focus: 99),
    );
    expect(plan['shutterNs'], 2000000000);
    expect(plan['iso'], 50);
    expect(plan['focus'], 10);
    expect(plan['frameNs'], 1000000000);
    expect(plan['previewShutterNs'], 250000000);
    expect(plan['previewIso'], 400);
  });

  test('a single manual exposure value is paired with the metered one', () {
    final plan = capturePlan(
      lens,
      const ManualSettings(iso: 800, ev: 1),
      const Metered(shutterNs: 5e9),
    );
    expect(plan['shutterNs'], 2000000000);
    expect(plan['iso'], 800);
    expect(plan, isNot(contains('evIndex')));
  });

  test('compensation is snapped to whole steps inside the range', () {
    final plan = capturePlan(lens, const ManualSettings(ev: 7));
    expect(plan['evIndex'], 6);
    expect(plan['evBias'], closeTo(2, 1e-9));
  });

  test('unsupported or malformed controls never reach the platform', () {
    final bare = LensInfo.fromMap(const {
      'id': '1',
      'shutterNs': [5, 5],
      'iso': [100, double.nan],
      'maxWbGain': 4.0,
    });
    final plan = capturePlan(
      bare,
      const ManualSettings(
        shutterNs: 1e7,
        iso: 200,
        focus: 1,
        kelvin: 5000,
        ev: 1,
      ),
    );
    expect(plan, isEmpty);
  });

  test('a physical lens is limited by its logical camera too', () {
    final physical = LensInfo.fromMap({
      ..._map,
      'parent': {
        'shutterNs': [200000, 500000000],
        'iso': [100, 1600],
      },
    });
    expect(physical.shutterNs, const Range(200000, 500000000));
    expect(physical.iso, const Range(100, 1600));
    expect(physical.focus, isNull);
  });

  test('a platform without colour matrices receives the temperature', () {
    final ios = LensInfo.fromMap(const {
      'id': 'x',
      'manualWb': true,
      'maxWbGain': 4.0,
    });
    expect(
      capturePlan(ios, const ManualSettings(kelvin: 100))['kelvin'],
      2500,
    );
  });
}
