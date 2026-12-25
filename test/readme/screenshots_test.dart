// Walks through the screens a test can draw. The live camera picture stays
// empty here. To save them for the README: SHOTS=1 flutter test test/readme
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manualcamera/app.dart';
import 'package:manualcamera/data/camera_api.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

import 'shot.dart';

class FakeCamera extends CameraApi {
  FakeCamera({this.granted = true, this.failure});

  final bool granted;
  final String? failure;
  final plans = <Map<String, Object>>[];
  final sent = StreamController<Map<Object?, Object?>>.broadcast();

  static final lens = LensInfo.fromMap(const {
    'id': '0',
    'kind': 'wide',
    'level': 'FULL',
    'shutterNs': [100000, 2000000000],
    'iso': [50, 3200],
    'focus': [0, 10],
    'ev': [-2, 2],
    'evStep': 1 / 3,
    'raw': true,
    'maxFrameDurationNs': 1000000000,
  });

  @override
  Stream<Map<Object?, Object?>> get events => sent.stream;

  @override
  Future<bool> requestPermission() async => granted;

  @override
  Future<List<LensInfo>> lenses() async => [lens];

  @override
  Future<CameraSession> open(String id, {required bool raw}) async {
    if (failure != null) throw CameraFailure(failure!);
    return CameraSession(1, 3, 4, lens);
  }

  @override
  Future<void> apply(Map<String, Object> plan) async => plans.add(plan);

  @override
  Future<String> capture(Map<String, Object> plan) async {
    plans.add(plan);
    return 'IMG_1.jpg';
  }

  @override
  Future<void> close() async {}

  @override
  Future<void> setVolumeShutter(bool on) async {}
}

void main() {
  setUpAll(loadShotFonts);

  testWidgets('screenshots', (tester) async {
    usePhone(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [cameraApiProvider.overrideWithValue(FakeCamera())],
        child: const App(locale: Locale('en')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider), const Offset(40, 0));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await saveShot(tester, 'camera');

    await tester.tap(find.byTooltip('Compatibility'));
    await tester.pumpAndSettle();
    await saveShot(tester, 'compatibility');
  });
}
