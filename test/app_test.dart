import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manualcamera/app.dart';
import 'package:manualcamera/data/camera_api.dart';
import 'package:manualcamera/features/camera/controls.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

class FakeCamera extends CameraApi {
  FakeCamera({this.granted = true, this.failure});

  final bool granted;
  final String? failure;
  final plans = <Map<String, Object>>[];
  final sent = StreamController<Map<Object?, Object?>>.broadcast();

  static final lens = LensInfo.fromMap(const {
    'id': '0',
    'kind': 'wide',
    'level': 'LIMITED',
    'shutterNs': [1000000, 100000000],
    'iso': [100, 800],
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

Future<void> pumpApp(
  WidgetTester tester,
  FakeCamera camera, {
  String language = 'en',
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [cameraApiProvider.overrideWithValue(camera)],
      child: App(locale: Locale(language)),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('takes a photo and reports the file name', (tester) async {
    final camera = FakeCamera();
    await pumpApp(tester, camera);
    await tester.tap(find.byKey(const ValueKey('shutter')));
    await tester.pumpAndSettle();
    expect(find.text('Saved IMG_1.jpg'), findsOneWidget);
    expect(camera.plans.last, isEmpty);
  });

  testWidgets('a moved slider sends values inside the range', (tester) async {
    final camera = FakeCamera();
    await pumpApp(tester, camera);
    await tester.drag(find.byType(Slider), const Offset(600, 0));
    await tester.pumpAndSettle();
    expect(camera.plans.last['shutterNs'], 100000000);
    expect(camera.plans.last['iso'], 100);
  });

  testWidgets('a loaded preset is applied to the running camera', (
    tester,
  ) async {
    final camera = FakeCamera();
    await pumpApp(tester, camera);
    await tester.drag(find.byType(Slider), const Offset(600, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Presets'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('save0')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(camera.plans.last['shutterNs'], 1000000);
    await tester.tap(find.byTooltip('Presets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('C1'));
    await tester.pumpAndSettle();
    expect(camera.plans.last['shutterNs'], 100000000);
  });

  testWidgets('names unsupported controls', (tester) async {
    await pumpApp(tester, FakeCamera());
    final chip = find.byKey(const ValueKey(Control.focus));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('Not supported on this device'), findsOneWidget);
  });

  testWidgets('explains a busy camera and a denied permission', (tester) async {
    await pumpApp(tester, FakeCamera(failure: 'in_use'));
    expect(find.textContaining('Another app'), findsOneWidget);
    await pumpApp(tester, FakeCamera(granted: false));
    expect(find.textContaining('denied'), findsOneWidget);
  });

  testWidgets('copies the compatibility table', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await pumpApp(tester, FakeCamera());
    await tester.tap(find.byTooltip('Compatibility'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Copy'));
    await tester.pumpAndSettle();
    expect(copied, contains('LIMITED'));
    expect(copied, contains('Not supported'));
  });

  for (final language in ['en', 'ko']) {
    testWidgets('fits a 360x640 screen in $language', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpApp(tester, FakeCamera(), language: language);
      expect(tester.takeException(), isNull);
    });
  }
}
