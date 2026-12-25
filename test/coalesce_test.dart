import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manualcamera/data/camera_api.dart';
import 'package:manualcamera/data/camera_controller.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

import 'app_test.dart' show FakeCamera;

class SlowCamera extends FakeCamera {
  Completer<void>? gate;

  @override
  Future<void> apply(Map<String, Object> plan) async {
    await super.apply(plan);
    await gate?.future;
  }
}

void main() {
  test('only the newest settings are sent after a busy platform', () async {
    final camera = SlowCamera();
    final container = ProviderContainer(
      overrides: [cameraApiProvider.overrideWithValue(camera)],
    );
    addTearDown(container.dispose);
    final controller = container.read(cameraProvider.notifier);
    await controller.start();
    camera.plans.clear();
    camera.gate = Completer<void>();

    final first = controller.change(const ManualSettings(iso: 100));
    await Future<void>.delayed(Duration.zero);
    for (final iso in [200.0, 400.0, 800.0]) {
      unawaited(controller.change(ManualSettings(iso: iso)));
    }
    camera.gate!.complete();
    await first;

    expect(camera.plans.length, 2);
    expect(camera.plans.last['iso'], 800);
  });
}
