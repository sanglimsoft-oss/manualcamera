import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

import '../../core/tr.dart';
import '../../data/camera_controller.dart';

enum Control { shutter, iso, focus, kelvin, ev }

class _Spec {
  const _Spec(
    this.label,
    this.stops,
    this.value,
    this.metered,
    this.format,
    this.set,
  );

  final String label;

  /// Null when the lens does not support the control.
  final List<double>? stops;
  final double? value;
  final double? metered;
  final String Function(double) format;
  final ManualSettings Function(double?) set;
}

_Spec _spec(BuildContext context, CameraState state, Control control) {
  final lens = state.session!.lens;
  final s = state.settings, m = state.metered;
  List<double>? stops(Range? r, List<double> Function(Range) build) =>
      r == null ? null : build(r);
  return switch (control) {
    Control.shutter => _Spec(
      context.tr('Shutter', '셔터'),
      stops(lens.shutterNs, shutterStops),
      s.shutterNs,
      m.shutterNs,
      formatShutter,
      (v) => s.copyWith(shutterNs: () => v),
    ),
    Control.iso => _Spec(
      'ISO',
      stops(lens.iso, isoStops),
      s.iso,
      m.iso,
      (v) => '${v.round()}',
      (v) => s.copyWith(iso: () => v),
    ),
    Control.focus => _Spec(
      context.tr('Focus', '초점'),
      stops(lens.focus, linearStops),
      s.focus,
      m.focus,
      (v) => formatFocus(v, lens.focusUnit),
      (v) => s.copyWith(focus: () => v),
    ),
    Control.kelvin => _Spec(
      context.tr('WB', '화이트밸런스'),
      stops(lens.kelvin, kelvinStops),
      s.kelvin,
      null,
      (v) => '${v.round()} K',
      (v) => s.copyWith(kelvin: () => v),
    ),
    Control.ev => _Spec(
      context.tr('EV', '노출 보정'),
      stops(lens.ev, (r) => evStops(r, lens.evStep)),
      s.ev,
      null,
      formatEv,
      (v) => s.copyWith(ev: () => v),
    ),
  };
}

/// One chip per control and the slider of the selected one.
class ManualControls extends ConsumerStatefulWidget {
  const ManualControls({super.key});

  @override
  ConsumerState<ManualControls> createState() => _ManualControlsState();
}

class _ManualControlsState extends ConsumerState<ManualControls> {
  Control _selected = Control.shutter;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cameraProvider);
    if (state.session == null) return const SizedBox.shrink();
    final spec = _spec(context, state, _selected);
    final manualExposure =
        state.settings.shutterNs != null || state.settings.iso != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            children: [
              for (final control in Control.values)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: _chip(context, state, control),
                ),
            ],
          ),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: _body(context, spec, manualExposure),
          ),
        ),
      ],
    );
  }

  Widget _chip(BuildContext context, CameraState state, Control control) {
    final spec = _spec(context, state, control);
    final shown = spec.value ?? spec.metered;
    final auto = context.tr('Auto', '자동');
    final text = spec.stops == null
        ? '—'
        : spec.value != null
        ? spec.format(spec.value!)
        : shown == null
        ? auto
        : '$auto ${spec.format(shown)}';
    return ChoiceChip(
      key: ValueKey(control),
      label: Text('${spec.label} $text'),
      selected: _selected == control,
      onSelected: (_) => setState(() => _selected = control),
    );
  }

  Widget _body(BuildContext context, _Spec spec, bool manualExposure) {
    Widget note(String text) =>
        Center(heightFactor: 1, child: Text(text, textAlign: TextAlign.center));
    final stops = spec.stops;
    if (stops == null) {
      return note(context.tr('Not supported on this device', '이 기기에서 지원 안 함'));
    }
    if (_selected == Control.ev && manualExposure) {
      return note(
        context.tr(
          'Set shutter and ISO to Auto to use EV.',
          '노출 보정은 셔터와 ISO가 자동일 때 씁니다.',
        ),
      );
    }
    final current = spec.value ?? spec.metered ?? stops[stops.length ~/ 2];
    final index = nearestStop(stops, current);
    final controller = ref.read(cameraProvider.notifier);
    return Row(
      children: [
        Expanded(
          child: stops.length < 2
              ? note(spec.format(stops.first))
              : Slider(
                  value: index.toDouble(),
                  max: stops.length - 1,
                  divisions: stops.length - 1,
                  label: spec.format(stops[index]),
                  semanticFormatterCallback: (v) =>
                      spec.format(stops[v.round()]),
                  onChanged: (v) =>
                      controller.change(spec.set(stops[v.round()])),
                ),
        ),
        TextButton(
          onPressed: spec.value == null
              ? null
              : () => controller.change(spec.set(null)),
          child: Text(context.tr('Auto', '자동')),
        ),
      ],
    );
  }
}
