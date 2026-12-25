import 'dart:math' as math;

import 'white_balance.dart';

enum Facing { back, front, external }

enum LensKind { ultraWide, wide, telephoto, unknown }

/// Unit of the focus range: dioptres (0 is infinity, larger is nearer) or a
/// lens position (0 is nearest, 1 is farthest).
enum FocusUnit { diopter, position }

/// A closed range reported by the device.
class Range {
  const Range(this.min, this.max);

  final double min;
  final double max;

  /// Null unless [value] is a list of two finite numbers with min < max.
  static Range? parse(Object? value) {
    if (value is! List || value.length != 2) return null;
    final a = value[0], b = value[1];
    if (a is! num || b is! num || !a.isFinite || !b.isFinite || a >= b) {
      return null;
    }
    return Range(a.toDouble(), b.toDouble());
  }

  double clamp(double value) =>
      value.isNaN ? min : math.min(max, math.max(min, value));

  /// The overlap of two ranges, or null when either is missing or disjoint.
  static Range? intersect(Range? a, Range? b) {
    if (a == null || b == null) return null;
    final low = math.max(a.min, b.min), high = math.min(a.max, b.max);
    return low < high ? Range(low, high) : null;
  }

  @override
  bool operator ==(Object other) =>
      other is Range && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);

  @override
  String toString() => '[$min, $max]';
}

/// What one lens can do, as reported by the platform. A null range means the
/// control is not supported.
class LensInfo {
  const LensInfo({
    required this.id,
    this.facing = Facing.back,
    this.kind = LensKind.unknown,
    this.focalLength,
    this.aperture,
    this.level,
    this.shutterNs,
    this.iso,
    this.focus,
    this.focusUnit = FocusUnit.diopter,
    this.ev,
    this.evStep = 0,
    this.kelvin,
    this.wbModel,
    this.maxWbGain = 1,
    this.maxFrameDurationNs,
    this.raw = false,
  });

  final String id;
  final Facing facing;
  final LensKind kind;
  final double? focalLength;
  final double? aperture;

  /// Camera2 hardware level; null on iOS.
  final String? level;
  final Range? shutterNs;
  final Range? iso;
  final Range? focus;
  final FocusUnit focusUnit;

  /// Exposure compensation in EV.
  final Range? ev;
  final double evStep;

  /// Selectable colour temperatures.
  final Range? kelvin;

  /// Sensor colour matrices for computing gains; null when the platform
  /// converts a colour temperature itself.
  final WhiteBalanceModel? wbModel;
  final double maxWbGain;
  final int? maxFrameDurationNs;
  final bool raw;

  static const _kelvin = Range(2500, 8000);

  /// Reads a platform map. A `parent` entry describes the logical camera a
  /// physical lens is opened through; values must then satisfy both.
  factory LensInfo.fromMap(Map<Object?, Object?> map) {
    final parent = map['parent'];
    Range? range(String key) {
      final own = Range.parse(map[key]);
      if (parent is! Map) return own;
      return Range.intersect(own, Range.parse(parent[key]));
    }

    double? positive(String key) {
      final value = map[key];
      return value is num && value.isFinite && value > 0
          ? value.toDouble()
          : null;
    }

    T byName<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.where((v) => v.name == name).firstOrNull ?? fallback;

    final step = positive('evStep') ?? 0;
    final model = WhiteBalanceModel.fromMap(map);
    final manualWb = map['manualWb'] == true;
    final gain = positive('maxWbGain') ?? 1;
    return LensInfo(
      id: '${map['id']}',
      facing: byName(Facing.values, map['facing'], Facing.back),
      kind: byName(LensKind.values, map['kind'], LensKind.unknown),
      focalLength: positive('focalLength'),
      aperture: positive('aperture'),
      level: map['level'] as String?,
      shutterNs: range('shutterNs'),
      iso: range('iso'),
      focus: range('focus'),
      focusUnit: byName(
        FocusUnit.values,
        map['focusUnit'],
        FocusUnit.diopter,
      ),
      ev: step > 0 ? range('ev') : null,
      evStep: step,
      kelvin: manualWb && gain > 1 ? _kelvin : null,
      wbModel: model,
      maxWbGain: gain,
      maxFrameDurationNs: positive('maxFrameDurationNs')?.toInt(),
      raw: map['raw'] == true,
    );
  }
}
