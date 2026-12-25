import 'dart:math' as math;

import 'lens.dart';

/// The user's choices. A null value means automatic.
class ManualSettings {
  const ManualSettings({
    this.shutterNs,
    this.iso,
    this.focus,
    this.kelvin,
    this.ev,
  });

  final double? shutterNs;
  final double? iso;
  final double? focus;
  final double? kelvin;
  final double? ev;

  ManualSettings copyWith({
    double? Function()? shutterNs,
    double? Function()? iso,
    double? Function()? focus,
    double? Function()? kelvin,
    double? Function()? ev,
  }) =>
      ManualSettings(
        shutterNs: shutterNs == null ? this.shutterNs : shutterNs(),
        iso: iso == null ? this.iso : iso(),
        focus: focus == null ? this.focus : focus(),
        kelvin: kelvin == null ? this.kelvin : kelvin(),
        ev: ev == null ? this.ev : ev(),
      );

  Map<String, Object> toJson() => {
        if (shutterNs != null) 'shutterNs': shutterNs!,
        if (iso != null) 'iso': iso!,
        if (focus != null) 'focus': focus!,
        if (kelvin != null) 'kelvin': kelvin!,
        if (ev != null) 'ev': ev!,
      };

  /// Anything that is not a finite number is read as automatic.
  factory ManualSettings.fromJson(Object? json) {
    if (json is! Map) return const ManualSettings();
    double? read(String key) {
      final value = json[key];
      return value is num && value.isFinite ? value.toDouble() : null;
    }

    return ManualSettings(
      shutterNs: read('shutterNs'),
      iso: read('iso'),
      focus: read('focus'),
      kelvin: read('kelvin'),
      ev: read('ev'),
    );
  }

  /// Drops unsupported controls and pulls the rest into the lens's ranges.
  ManualSettings clampTo(LensInfo lens) {
    double? fit(double? value, Range? range) =>
        value == null || range == null || !value.isFinite
            ? null
            : range.clamp(value);
    return ManualSettings(
      shutterNs: fit(shutterNs, lens.shutterNs),
      iso: fit(iso, lens.iso),
      focus: fit(focus, lens.focus),
      kelvin: fit(kelvin, lens.kelvin),
      ev: fit(ev, lens.ev),
    );
  }
}

/// Last values the camera chose by itself.
class Metered {
  const Metered({this.shutterNs, this.iso, this.focus});

  final double? shutterNs;
  final double? iso;
  final double? focus;
}

/// Longest exposure used for the live preview, so that it keeps moving.
const maxPreviewShutterNs = 250000000.0;

/// The arguments sent to the platform. Only supported, manual controls have
/// keys, and every value is inside the range the device reported.
Map<String, Object> capturePlan(
  LensInfo lens,
  ManualSettings settings, [
  Metered metered = const Metered(),
]) {
  final s = settings.clampTo(lens);
  final plan = <String, Object>{};
  final shutterRange = lens.shutterNs, isoRange = lens.iso;
  final manualExposure = (s.shutterNs != null || s.iso != null) &&
      shutterRange != null &&
      isoRange != null;
  if (manualExposure) {
    // Sensors take both values or neither, so the automatic one is held at the
    // last metered value.
    final shutter = shutterRange.clamp(
      s.shutterNs ?? metered.shutterNs ?? 1e9 / 60,
    );
    final iso = isoRange.clamp(s.iso ?? metered.iso ?? 100);
    final previewShutter = shutterRange.clamp(
      math.min(shutter, maxPreviewShutterNs),
    );
    int whole(Range range, double v) =>
        range.clamp(v).round().clamp(range.min.ceil(), range.max.floor());
    plan['shutterNs'] = whole(shutterRange, shutter);
    plan['iso'] = whole(isoRange, iso);
    plan['previewShutterNs'] = whole(shutterRange, previewShutter);
    plan['previewIso'] = whole(isoRange, iso * shutter / previewShutter);
    final limit = lens.maxFrameDurationNs;
    if (limit != null) {
      int frame(int exposure) => math.min(limit, math.max(exposure, 33333333));
      plan['frameNs'] = frame(plan['shutterNs']! as int);
      plan['previewFrameNs'] = frame(plan['previewShutterNs']! as int);
    }
  } else if (s.ev != null && lens.ev != null) {
    final index = (s.ev! / lens.evStep).round().clamp(
          (lens.ev!.min / lens.evStep - 1e-6).ceil(),
          (lens.ev!.max / lens.evStep + 1e-6).floor(),
        );
    plan['evIndex'] = index;
    plan['evBias'] = lens.ev!.clamp(index * lens.evStep);
  }
  if (s.focus != null) plan['focus'] = s.focus!;
  if (s.kelvin != null) {
    final model = lens.wbModel;
    if (model == null) {
      // The platform converts and limits the gains to maxWbGain.
      plan['kelvin'] = s.kelvin!;
    } else {
      final gains = model.gains(s.kelvin!, lens.maxWbGain);
      if (gains != null) plan['wbGains'] = gains;
    }
  }
  return plan;
}
