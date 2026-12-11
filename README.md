# BeltFlow — offline Android prototype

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
