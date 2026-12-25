import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

import 'camera_api.dart';
import 'prefs.dart';

class CameraState {
  const CameraState({
    this.lenses = const [],
    this.session,
    this.settings = const ManualSettings(),
    this.metered = const Metered(),
    this.failure,
    this.countdown = 0,
    this.capturing = false,
  });

  final List<LensInfo> lenses;

  /// Null while the camera is closed or opening.
  final CameraSession? session;
  final ManualSettings settings;
  final Metered metered;

  /// Why the camera is not running.
  final String? failure;
  final int countdown;
  final bool capturing;

  CameraState copyWith({
    List<LensInfo>? lenses,
    CameraSession? Function()? session,
    ManualSettings? settings,
    Metered? metered,
    String? Function()? failure,
    int? countdown,
    bool? capturing,
  }) => CameraState(
    lenses: lenses ?? this.lenses,
    session: session == null ? this.session : session(),
    settings: settings ?? this.settings,
    metered: metered ?? this.metered,
    failure: failure == null ? this.failure : failure(),
    countdown: countdown ?? this.countdown,
    capturing: capturing ?? this.capturing,
  );
}

/// Histogram and focus peaks of the latest preview frame.
typedef Analysis = ({List<double>? histogram, Float32List? peaks});

/// The result of one shot: a file name or a failure code.
typedef ShotResult = ({String? name, String? failure});

class CameraController extends Notifier<CameraState> {
  Timer? _timer;
  int _generation = 0;
  bool _unsent = false;
  Future<void>? _sending;

  /// Frame data changes many times a second, so it is kept apart from [state].
  final analysis = StreamController<Analysis>.broadcast();
  final tilt = StreamController<({double degrees, int quarter})?>.broadcast();
  final shots = StreamController<ShotResult>.broadcast();

  CameraApi get _api => ref.read(cameraApiProvider);
  Prefs get _prefs => ref.read(prefsProvider);

  @override
  CameraState build() {
    final subscription = ref
        .read(cameraApiProvider)
        .events
        .listen(_onEvent, onError: (Object _) {});
    ref.onDispose(() {
      _timer?.cancel();
      subscription.cancel();
      analysis.close();
      tilt.close();
      shots.close();
    });
    return CameraState(settings: ref.read(prefsProvider).settings);
  }

  /// Asks for permission and opens the preferred lens.
  Future<void> start() async {
    final generation = ++_generation;
    state = state.copyWith(failure: () => null);
    try {
      if (!await _api.requestPermission()) {
        throw const CameraFailure('permission');
      }
      if (generation != _generation) return;
      final lenses = state.lenses.isEmpty ? await _api.lenses() : state.lenses;
      if (generation != _generation) return;
      if (lenses.isEmpty) throw const CameraFailure('camera');
      state = state.copyWith(lenses: lenses);
      final lens = lenses.firstWhere(
        (l) => l.id == _prefs.lensId,
        orElse: () => lenses.firstWhere(
          (l) => l.facing == Facing.back,
          orElse: () => lenses.first,
        ),
      );
      final session = await _api.open(lens.id, raw: _prefs.raw && lens.raw);
      if (generation != _generation) return;
      state = state.copyWith(
        session: () => session,
        settings: state.settings.clampTo(session.lens),
        metered: const Metered(),
      );
      await _api.apply(_plan(session));
      await _api.setVolumeShutter(true);
    } on CameraFailure catch (e) {
      if (generation == _generation) _lose(e.code);
    }
  }

  Future<void> stop() async {
    _generation++;
    _cancelTimer();
    if (state.session != null) {
      ref
          .read(prefsProvider.notifier)
          .change(_prefs.copyWith(settings: state.settings));
    }
    state = state.copyWith(session: () => null, capturing: false);
    try {
      await _api.setVolumeShutter(false);
      await _api.close();
    } on CameraFailure {
      // There is nothing left to release.
    }
  }

  void _lose(String code) {
    _cancelTimer();
    state = state.copyWith(
      session: () => null,
      failure: () => code,
      capturing: false,
    );
    unawaited(_api.close().catchError((Object _) {}));
  }

  Future<void> selectLens(String id) async {
    ref.read(prefsProvider.notifier).change(_prefs.copyWith(lensId: id));
    await stop();
    await start();
  }

  Future<void> setRaw(bool raw) async {
    ref.read(prefsProvider.notifier).change(_prefs.copyWith(raw: raw));
    await stop();
    await start();
  }

  Map<String, Object> _plan(CameraSession session) =>
      capturePlan(session.lens, state.settings, state.metered);

  /// Updates the controls. While the platform is busy with an earlier plan,
  /// only the newest settings are kept and sent once it returns.
  Future<void> change(ManualSettings settings) {
    final session = state.session;
    if (session == null) return Future.value();
    state = state.copyWith(settings: settings.clampTo(session.lens));
    _unsent = true;
    return _sending ??= _send();
  }

  Future<void> _send() async {
    // Lets [change] store this future before the loop can finish.
    await null;
    try {
      while (_unsent) {
        _unsent = false;
        final session = state.session;
        if (session == null) break;
        await _api.apply(_plan(session));
      }
    } on CameraFailure catch (e) {
      _lose(e.code);
    } finally {
      _sending = null;
    }
  }

  /// Starts the self-timer or takes the photo; pressing again cancels.
  void shutter() {
    if (state.session == null || state.capturing) return;
    if (_timer != null) return _cancelTimer();
    if (_prefs.timer == 0) {
      unawaited(_capture());
      return;
    }
    state = state.copyWith(countdown: _prefs.timer);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state.countdown > 1) {
        state = state.copyWith(countdown: state.countdown - 1);
      } else {
        _cancelTimer();
        unawaited(_capture());
      }
    });
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
    if (state.countdown != 0) state = state.copyWith(countdown: 0);
  }

  Future<void> _capture() async {
    final session = state.session;
    if (session == null) return;
    final generation = _generation;
    state = state.copyWith(capturing: true);
    ShotResult result;
    try {
      result = (name: await _api.capture(_plan(session)), failure: null);
    } on CameraFailure catch (e) {
      result = (name: null, failure: e.code);
    }
    if (shots.isClosed) return;
    if (generation == _generation) state = state.copyWith(capturing: false);
    shots.add(result);
  }

  void _onEvent(Map<Object?, Object?> event) {
    if (state.session == null) return;
    switch (event['type']) {
      case 'frame':
        final bytes = event['bytes'], w = event['width'], h = event['height'];
        final prefs = _prefs;
        if (!prefs.histogram && !prefs.peaking) return;
        if (bytes is! Uint8List || w is! int || h is! int) return;
        final raw = LumaFrame(bytes, w, h);
        if (!raw.isValid) return;
        final frame = raw.upright(
          event['rotation'] as int? ?? 0,
          mirror: event['mirrored'] == true,
        );
        analysis.add((
          histogram: prefs.histogram ? histogram(frame) : null,
          peaks: prefs.peaking ? focusPeaks(frame) : null,
        ));
      case 'meter':
        double? value(String key, double? old) =>
            (event[key] as num?)?.toDouble() ?? old;
        final old = state.metered;
        state = state.copyWith(
          metered: Metered(
            shutterNs: value('shutterNs', old.shutterNs),
            iso: value('iso', old.iso),
            focus: value('focus', old.focus),
          ),
        );
      case 'level':
        final x = event['x'], y = event['y'];
        if (x is num && y is num) {
          tilt.add(levelTilt(x.toDouble(), y.toDouble()));
        }
      case 'volume':
        shutter();
      case 'error':
        _generation++;
        _lose('${event['code']}');
    }
  }
}

final cameraProvider = NotifierProvider<CameraController, CameraState>(
  CameraController.new,
);
