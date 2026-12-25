import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:manualcamera_core/manualcamera_core.dart';

/// An open camera: the preview texture, its upright size and the lens's ranges.
class CameraSession {
  const CameraSession(this.textureId, this.width, this.height, this.lens);

  final int textureId;
  final int width;
  final int height;
  final LensInfo lens;
}

/// A platform error code: permission, in_use, camera, busy, save_failed or
/// save_denied.
class CameraFailure implements Exception {
  const CameraFailure(this.code);

  final String code;

  @override
  String toString() => 'CameraFailure($code)';
}

/// The native camera. Overridden in tests.
class CameraApi {
  static const _methods = MethodChannel('app.manualcamera/camera');
  static const _events = EventChannel('app.manualcamera/events');

  late final Stream<Map<Object?, Object?>> events = _events
      .receiveBroadcastStream()
      .where((e) => e is Map)
      .cast<Map<Object?, Object?>>();

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    try {
      return await _methods.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw CameraFailure(e.code);
    } on MissingPluginException {
      throw const CameraFailure('camera');
    }
  }

  Future<bool> requestPermission() async =>
      await _call<bool>('permission') ?? false;

  Future<List<LensInfo>> lenses() async => [
    for (final m in await _call<List<Object?>>('lenses') ?? const [])
      LensInfo.fromMap(m! as Map<Object?, Object?>),
  ];

  Future<CameraSession> open(String id, {required bool raw}) async {
    final map = await _call<Map<Object?, Object?>>('open', {
      'id': id,
      'raw': raw,
    });
    if (map == null) throw const CameraFailure('camera');
    return CameraSession(
      map['textureId']! as int,
      map['width']! as int,
      map['height']! as int,
      LensInfo.fromMap(map['lens']! as Map<Object?, Object?>),
    );
  }

  Future<void> apply(Map<String, Object> plan) =>
      _call<void>('apply', {'plan': plan});

  /// Takes and saves a photo, returning its file name.
  Future<String> capture(Map<String, Object> plan) async =>
      await _call<String>('capture', {'plan': plan}) ?? '';

  Future<void> close() => _call<void>('close');

  Future<void> setVolumeShutter(bool on) =>
      _call<void>('volumeShutter', {'on': on});
}

final cameraApiProvider = Provider<CameraApi>((ref) => CameraApi());
