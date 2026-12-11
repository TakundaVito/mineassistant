# BeltFlow — offline Android prototype

For dataset preparation, offline annotation and YOLO bounding-box fine-tuning, see [ml/README.md](ml/README.md).

Flutter Android app with local video recording/import/playback, locally saved feeder calibration, and throughput calculations. Android API 24+. No server or account. No video inference or trained model is included yet.

## Run

With Flutter and Android SDK installed, run `flutter pub get`, `flutter test`, `flutter analyze`, then `flutter run`. Build a development APK with `flutter build apk --debug`. Configure production signing before distribution.

## Measurements

- Batch throughput: kg / seconds × 3.6 = tonnes/hour.
- Geometry throughput: material cross-sectional area (m²) × belt speed (m/s) × bulk density (kg/m³) × 3.6.
- Feeder calibration: interpolate measured kg/second between adjacent weighed runs. No extrapolation. Add at least two distinct frequencies; three or four representative runs are preferable.
- Total tonnes: tonnes/hour × operating seconds / 3600, assuming constant estimated flow.

Frequency is feeder frequency, not belt speed. Area must include material pile height, not top-view image area. Enter mass collected over exactly the entered interval. Calibration applies only to comparable material and machine conditions. Undefined timing examples are deliberately not preloaded.

## Offline use

Import a local MP4, or launch the device camera with Record. Retain the original videos: picker/camera files may be temporary. Cloud gallery items must first be downloaded. Calibration is stored in device preferences and is removed when app data is cleared. This prototype does not contain an archival run database. No uploads or network inference are implemented.

## Model work still required

The supplied clip is about 44.4 seconds at 368 × 496 and appears to show a CCTV display filmed with a phone. It is an initial sample, not a labelled training dataset or physical calibration.

1. Collect direct fixed-camera footage with known dimensions, belt speed, material bulk density and synchronized weighed batches. Include empty belt and varying loads.
2. Annotate material masks and fine-tune pretrained YOLO segmentation. Split evaluation by recording/run rather than adjacent frames.
3. Choose a volume method: measured depth/profile, or an empirical load estimator calibrated against weighed runs. Segmentation alone cannot recover pile height.
4. Validate total mass and flow against held-out weighed runs across operating conditions.
5. Export and bundle a validated model, preprocessing, mask decoding and calibration. Implement temporal integration without counting the same material repeatedly. Test target-phone latency and airplane-mode operation.
6. Add rejection for poor video quality and unsupported camera geometry. Select model licensing appropriate to distribution.

The app explicitly marks video weight estimation UNCALIBRATED and performs no video inference. Its current calculations use entered physical measurements only.

## Automated checks

[![Flutter CI](https://github.com/TakundaVito/mineassistant/actions/workflows/ci.yml/badge.svg)](https://github.com/TakundaVito/mineassistant/actions/workflows/ci.yml)

GitHub Actions runs on every push and pull request. You can also use **Actions → Flutter CI → Run workflow**.

- **Quality:** checks Dart formatting, treats analyzer warnings/info as failures, runs unit and widget tests, and uploads an LCOV coverage report.
- **Android:** builds an installable development APK, uploads it as `BeltFlow-debug-apk`, and runs integration tests on an Android API 35 emulator with Wi-Fi and mobile data disabled. This stage runs after quality passes.

The full-app integration test exercises measured-batch calculations, feeder calibration, interpolation, invalid-frequency feedback, geometry calculations and native calibration storage across rebuilding app state. Camera UI, system gallery interactions, video playback and model accuracy are not yet automated. A passing run does not establish video weight accuracy. No trained model is included.

### Development command

Use Flutter **3.44.2** with its bundled Dart SDK (the same version as CI):

```powershell
dart run tool/check.dart
```

This runs dependency-lock verification, format checking, lint and all unit/widget tests with coverage. It stops at the first failure. Fix formatting with `dart format lib test integration_test tool`.

For full-app tests, start an Android emulator or connect a development phone, find its ID using `flutter devices`, then run:

```powershell
dart run tool/check.dart --device emulator-5554
```

Use a test device. The integration test temporarily replaces calibration and restores the previous value when it finishes; interruption can leave test calibration behind. The script does not disable your device's network; GitHub's dedicated emulator test disables it.

VS Code also provides **Terminal → Run Task → Check: format, lint and tests** and **Test: full app on connected Android**. The second task requires exactly one eligible connected device, or select a device with the command above.

### Results and APK downloads

Open the repository's **Actions** tab, choose a run and inspect each job's logs. Successful Android builds expose the APK in the run's **Artifacts** section. It is a debug build for development, not a production-signed release. GitHub-hosted CI needs internet to install build dependencies; the app tests run with the emulator network disabled.


## Live inputs

Use **Live camera / CCTV screen** for a rear-camera preview, or **Connect CCTV stream** for RTSP/RTSPS or direct HTTP/HTTPS video on your CCTV local network. No internet is required for local camera/file use or an accessible local CCTV stream. The app does not save stream addresses. Stop/restart the source after backgrounding the app.

These views are preview-only. The model pipeline now uses boxes for empty_belt, load and partial_load. No trained detector, frame inference or video-derived weight calculation is installed. See ml/README.md for the label definitions and remaining work. Live camera permission, actual CCTV connectivity/codec support and inference accuracy require device/site validation; current CI does not test your physical cameras or CCTV recorder.
