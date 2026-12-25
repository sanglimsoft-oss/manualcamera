import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

import '../../data/camera_api.dart';
import '../../data/camera_controller.dart';
import '../../data/prefs.dart';
import 'overlays.dart';

/// The live picture with the grid, level, peaking, histogram and countdown.
class Preview extends ConsumerWidget {
  const Preview({super.key, required this.session});

  final CameraSession session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(prefsProvider);
    final countdown = ref.watch(cameraProvider.select((s) => s.countdown));
    final controller = ref.watch(cameraProvider.notifier);
    // The iOS frames arrive mirrored already.
    final mirror =
        defaultTargetPlatform == TargetPlatform.android &&
        session.lens.facing == Facing.front;
    return Center(
      child: AspectRatio(
        aspectRatio: session.width / session.height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Transform.flip(
              flipX: mirror,
              child: Texture(textureId: session.textureId),
            ),
            if (prefs.histogram || prefs.peaking)
              StreamBuilder<Analysis>(
                stream: controller.analysis.stream,
                builder: (context, snapshot) {
                  final peaks = snapshot.data?.peaks;
                  final bins = snapshot.data?.histogram;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (prefs.peaking && peaks != null)
                        CustomPaint(painter: PeakingPainter(peaks)),
                      if (prefs.histogram && bins != null)
                        Positioned(
                          left: 8,
                          top: 8,
                          width: 128,
                          height: 64,
                          child: CustomPaint(painter: HistogramPainter(bins)),
                        ),
                    ],
                  );
                },
              ),
            if (prefs.grid) const CustomPaint(painter: GridPainter()),
            if (prefs.level)
              StreamBuilder(
                stream: controller.tilt.stream,
                builder: (context, snapshot) {
                  final tilt = snapshot.data;
                  return tilt == null
                      ? const SizedBox.shrink()
                      : CustomPaint(
                          painter: LevelPainter(tilt.degrees, tilt.quarter),
                        );
                },
              ),
            if (countdown > 0)
              Center(
                child: Text(
                  '$countdown',
                  style: Theme.of(context).textTheme.displayLarge?.copyWith(
                    color: Colors.white,
                    shadows: const [Shadow(blurRadius: 8)],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
