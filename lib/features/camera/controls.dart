import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';
import 'package:sanglimsoft_design/sanglimsoft_design.dart';

import '../../core/tr.dart';
import '../../data/camera_controller.dart';
import 'presets.dart';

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

/// The control the slider and the large number are about.
final _selectedControl = NotifierProvider<_Selection, Control>(_Selection.new);

class _Selection extends Notifier<Control> {
  @override
  Control build() => Control.shutter;

  void select(Control control) => state = control;
}

String _text(_Spec spec) {
  if (spec.stops == null) return '—';
  final shown = spec.value ?? spec.metered;
  return shown == null ? '—' : spec.format(shown);
}

/// The value of the selected control, large.
class SelectedValue extends ConsumerWidget {
  const SelectedValue({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(cameraProvider);
    if (state.session == null) return const SizedBox.shrink();
    final spec = _spec(context, state, ref.watch(_selectedControl));
    return HeroNumber(
      _text(spec),
      caption: spec.value == null
          ? '${spec.label} · ${context.tr('Auto', '자동')}'
          : spec.label,
    );
  }
}

/// The slider of the selected control and one tile per control.
class ManualControls extends ConsumerStatefulWidget {
  const ManualControls({super.key});

  @override
  ConsumerState<ManualControls> createState() => _ManualControlsState();
}

class _ManualControlsState extends ConsumerState<ManualControls> {
  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cameraProvider);
    if (state.session == null) return const SizedBox.shrink();
    final selected = ref.watch(_selectedControl);
    final spec = _spec(context, state, selected);
    final manualExposure =
        state.settings.shutterNs != null || state.settings.iso != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: SlGap.m),
            child: Row(
              children: [
                Expanded(child: _body(context, selected, spec, manualExposure)),
                IconButton(
                  icon: const Icon(Icons.bookmarks_outlined),
                  tooltip: context.tr('Presets', '프리셋'),
                  onPressed: () => showPresets(context),
                ),
              ],
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: SlGap.m),
          child: Row(
            spacing: SlGap.s,
            children: [
              for (final control in Control.values)
                _tile(context, state, control, selected),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tile(
    BuildContext context,
    CameraState state,
    Control control,
    Control selected,
  ) {
    final spec = _spec(context, state, control);
    return SizedBox(
      width: 112,
      height: 60 + MediaQuery.textScalerOf(context).scale(46),
      child: SlTile(
        key: ValueKey(control),
        value: _text(spec),
        label: spec.label,
        caption: spec.stops == null
            ? null
            : spec.value == null
            ? context.tr('Auto', '자동')
            : context.tr('Manual', '수동'),
        selected: selected == control,
        onTap: () => ref.read(_selectedControl.notifier).select(control),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    Control selected,
    _Spec spec,
    bool manualExposure,
  ) {
    Widget note(String text) =>
        Center(heightFactor: 1, child: Text(text, textAlign: TextAlign.center));
    final stops = spec.stops;
    if (stops == null) {
      return note(context.tr('Not supported on this device', '이 기기에서 지원 안 함'));
    }
    if (selected == Control.ev && manualExposure) {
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
