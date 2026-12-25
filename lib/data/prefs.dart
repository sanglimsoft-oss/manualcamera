import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';
import 'package:path_provider/path_provider.dart';

class Prefs {
  const Prefs({
    this.lensId,
    this.raw = false,
    this.grid = false,
    this.level = false,
    this.histogram = false,
    this.peaking = false,
    this.timer = 0,
    this.settings = const ManualSettings(),
    this.presets = const [null, null, null],
  });

  final String? lensId;
  final bool raw;
  final bool grid;
  final bool level;
  final bool histogram;
  final bool peaking;

  /// Self-timer in seconds: 0, 3 or 10.
  final int timer;

  static const timers = [0, 3, 10];

  /// The manual controls as they were when the camera last closed.
  final ManualSettings settings;

  /// C1 to C3. A null slot has not been saved yet.
  final List<ManualSettings?> presets;

  Prefs withPreset(int slot, ManualSettings preset) =>
      copyWith(presets: [...presets]..[slot] = preset);

  Prefs copyWith({
    String? lensId,
    bool? raw,
    bool? grid,
    bool? level,
    bool? histogram,
    bool? peaking,
    int? timer,
    ManualSettings? settings,
    List<ManualSettings?>? presets,
  }) => Prefs(
    lensId: lensId ?? this.lensId,
    raw: raw ?? this.raw,
    grid: grid ?? this.grid,
    level: level ?? this.level,
    histogram: histogram ?? this.histogram,
    peaking: peaking ?? this.peaking,
    timer: timer ?? this.timer,
    settings: settings ?? this.settings,
    presets: presets ?? this.presets,
  );

  Map<String, Object?> toJson() => {
    'lensId': lensId,
    'raw': raw,
    'grid': grid,
    'level': level,
    'histogram': histogram,
    'peaking': peaking,
    'timer': timer,
    'settings': settings.toJson(),
    'presets': [for (final preset in presets) preset?.toJson()],
  };

  factory Prefs.fromJson(Object? json) {
    if (json is! Map) return const Prefs();
    bool flag(String key) => json[key] == true;
    final lensId = json['lensId'], timer = json['timer'];
    final saved = json['presets'];
    ManualSettings? preset(int slot) =>
        saved is List && slot < saved.length && saved[slot] is Map
        ? ManualSettings.fromJson(saved[slot])
        : null;
    return Prefs(
      lensId: lensId is String ? lensId : null,
      raw: flag('raw'),
      grid: flag('grid'),
      level: flag('level'),
      histogram: flag('histogram'),
      peaking: flag('peaking'),
      timer: timer is int && timers.contains(timer) ? timer : 0,
      settings: ManualSettings.fromJson(json['settings']),
      presets: [preset(0), preset(1), preset(2)],
    );
  }
}

/// Keeps the preferences in a small JSON file on the device.
class PrefsStore {
  PrefsStore(this.file);

  final File? file;

  static Future<PrefsStore> open() async {
    try {
      final folder = await getApplicationSupportDirectory();
      return PrefsStore(File('${folder.path}/prefs.json'));
    } on Exception {
      return PrefsStore(null);
    }
  }

  Future<Prefs> load() async {
    try {
      return Prefs.fromJson(jsonDecode(await file!.readAsString()));
    } catch (_) {
      return const Prefs();
    }
  }

  void save(Prefs prefs) {
    try {
      file?.writeAsStringSync(jsonEncode(prefs.toJson()));
    } on FileSystemException {
      // Losing a display preference is harmless; shooting continues.
    }
  }
}

final prefsStoreProvider = Provider<PrefsStore>((ref) => PrefsStore(null));
final initialPrefsProvider = Provider<Prefs>((ref) => const Prefs());

class PrefsNotifier extends Notifier<Prefs> {
  @override
  Prefs build() => ref.read(initialPrefsProvider);

  void change(Prefs next) {
    state = next;
    ref.read(prefsStoreProvider).save(next);
  }
}

final prefsProvider = NotifierProvider<PrefsNotifier, Prefs>(PrefsNotifier.new);
