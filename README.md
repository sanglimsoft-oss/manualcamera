# Manual Camera

A free, open-source manual camera for Android (Camera2) and iOS (AVFoundation).
No ads, no account, no analytics, no network access.

| Camera | Compatibility |
|---|---|
| <img src="docs/camera.png" width="240" alt="Manual shutter control, without a live preview"> | <img src="docs/compatibility.png" width="240" alt="What a camera supports"> |

## Features

- Every lens the system reports, front and back.
- Shutter, ISO, focus, white balance and exposure compensation, each limited to
  the range the lens reports and each returnable to automatic. Unsupported
  controls are shown as not supported.
- JPEG, or RAW (DNG) on lenses that support it, saved to the photo gallery with
  the metadata written by the camera.
- Grid, level, histogram, focus peaking, self-timer, and volume-button shutter
  on Android.
- A compatibility table of each lens (Camera2 level, ranges, RAW) that can be
  copied.
- Settings are restored on the next launch, with three presets (C1–C3).
- English and Korean.

## Structure

- `packages/manualcamera_core`: pure Dart for range clamping, stops, white
  balance gains and frame analysis. It decides which values reach the camera.
- `lib/`: Flutter UI and the channel client (`lib/data/camera_api.dart`).
- `android/app/src/main/kotlin/app/manualcamera/`: Camera2 channel.
- `ios/Runner/CameraBridge.swift`: AVFoundation channel.

## Build

```sh
flutter pub get
flutter run
```

Tests: `flutter test`, and `dart test` inside `packages/manualcamera_core`.
The app needs a physical device with a camera.

## Known limitations

- The native camera code has not been run on physical devices. Preview
  orientation, lens switching, manual values, RAW files and saving all need
  checking on real hardware.
- Android white balance is computed from the sensor's colour matrices without
  per-unit calibration, so the kelvin figures are approximate. Camera2 reports no
  gain limit; gains are capped at 3.
- Physical lenses behind a multi-camera depend on the vendor accepting the
  stream combination; if not, the app reports that the camera could not open.
- The live preview uses at most a 1/4 s exposure; longer exposures apply to the
  photo itself. The longest exposure is whatever the device reports.
- The volume buttons do not take photos on iOS.
- The interface is portrait only. The save folder cannot be chosen: Android uses
  `DCIM/ManualCamera`, iOS the photo library.

## License

Apache License 2.0. See `LICENSE` and `NOTICE`. The app name and "SanglimSoft"
are not licensed for reuse.
