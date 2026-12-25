import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

import '../../core/tr.dart';
import '../../data/camera_controller.dart';
import '../../data/prefs.dart';

/// Saves the manual controls to C1 to C3 and loads them back.
Future<void> showPresets(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  builder: (_) => const _PresetSheet(),
);

class _PresetSheet extends ConsumerWidget {
  const _PresetSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final presets = ref.watch(prefsProvider.select((p) => p.presets));
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var slot = 0; slot < presets.length; slot++)
              ListTile(
                title: Text('C${slot + 1}'),
                subtitle: Text(_summary(context, presets[slot])),
                onTap: presets[slot] == null
                    ? null
                    : () {
                        // The controller keeps only what this lens supports.
                        ref
                            .read(cameraProvider.notifier)
                            .change(presets[slot]!);
                        Navigator.of(context).pop();
                      },
                trailing: TextButton(
                  key: ValueKey('save$slot'),
                  onPressed: () {
                    final prefs = ref.read(prefsProvider);
                    ref
                        .read(prefsProvider.notifier)
                        .change(
                          prefs.withPreset(
                            slot,
                            ref.read(cameraProvider).settings,
                          ),
                        );
                  },
                  child: Text(context.tr('Save', '저장')),
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _summary(BuildContext context, ManualSettings? s) {
    if (s == null) return context.tr('Empty', '비어 있음');
    final parts = [
      if (s.shutterNs != null) formatShutter(s.shutterNs!),
      if (s.iso != null) 'ISO ${s.iso!.round()}',
      if (s.focus != null) context.tr('Manual focus', '수동 초점'),
      if (s.kelvin != null) '${s.kelvin!.round()} K',
      if (s.ev != null) formatEv(s.ev!),
    ];
    return parts.isEmpty ? context.tr('All auto', '모두 자동') : parts.join(' · ');
  }
}
