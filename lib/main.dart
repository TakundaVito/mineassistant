import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:video_player/video_player.dart';
import 'throughput.dart';
import 'live_sources.dart';

void main() => runApp(const BeltApp());

class BeltApp extends StatelessWidget {
  const BeltApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'BeltFlow',
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff087f8c)),
      useMaterial3: true,
    ),
    home: const Dashboard(),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  final fields = <String, TextEditingController>{};
  final points = <CalibrationPoint>[];
  VideoPlayerController? player;
  String? videoName;
  String result = 'Enter measurements to calculate throughput.';
  bool busy = false;
  TextEditingController controller(String key) =>
      fields.putIfAbsent(key, () => TextEditingController());
  double number(String key) =>
      double.tryParse(controller(key).text.trim()) ?? double.nan;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final rows = jsonDecode(prefs.getString('calibration') ?? '[]') as List;
      final loaded = rows
          .map(
            (r) => CalibrationPoint(
              (r['hz'] as num).toDouble(),
              (r['kg'] as num).toDouble(),
              (r['seconds'] as num).toDouble(),
            ),
          )
          .toList();
      if (mounted) setState(() => points.addAll(loaded));
    } catch (_) {
      message('Saved calibration could not be loaded.');
    }
  }

  Future<void> save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final ok = await prefs.setString(
        'calibration',
        jsonEncode(points.map((p) => p.toJson()).toList()),
      );
      if (!ok) message('Calibration could not be saved.');
    } catch (_) {
      message('Calibration could not be saved.');
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  void calculate(double Function() calculation, {double? duration}) {
    try {
      final tph = calculation();
      if (!tph.isFinite || tph <= 0) {
        throw ArgumentError('Result is outside the supported range.');
      }
      if (duration != null && (!duration.isFinite || duration <= 0)) {
        throw ArgumentError('Enter a positive run duration.');
      }
      setState(
        () => result =
            '${tph.toStringAsFixed(3)} tonnes/hour${duration == null ? '' : '\n${(tph * duration / 3600).toStringAsFixed(4)} tonnes over ${duration.toStringAsFixed(1)} seconds'}\nCalculated from entered measurements; not from video.',
      );
    } catch (e) {
      message(e is ArgumentError ? '${e.message}' : 'Check your measurements.');
    }
  }

  Future<void> selectVideo(ImageSource source) async {
    if (busy) return;
    setState(() => busy = true);
    VideoPlayerController? next;
    try {
      final file = await ImagePicker().pickVideo(source: source);
      if (file == null) return;
      next = VideoPlayerController.file(File(file.path));
      await next.initialize();
      if (!mounted) {
        await next.dispose();
        return;
      }
      final old = player;
      setState(() {
        player = next;
        videoName = file.name;
      });
      await old?.dispose();
    } catch (_) {
      await next?.dispose();
      message('Could not open video. Try a local MP4 file.');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget input(String key, String label) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      key: ValueKey(key),
      controller: controller(key),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
    ),
  );
  Widget panel(String title, List<Widget> children) => Card(
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('BeltFlow · Offline')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 700),
        child: ListView(
          key: const ValueKey('dashboard-scroll'),
          padding: const EdgeInsets.all(12),
          children: [
            panel('Video inspection', [
              const Text(
                'Import a local recording or capture a new one. Video weight estimation: UNCALIBRATED — no trained model is installed.',
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const LiveCameraPage(),
                      ),
                    ),
                    icon: const Icon(Icons.camera_alt),
                    label: const Text('Live camera / CCTV screen'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CctvStreamPage(),
                      ),
                    ),
                    icon: const Icon(Icons.connected_tv),
                    label: const Text('Connect CCTV stream'),
                  ),
                  FilledButton.icon(
                    onPressed: busy
                        ? null
                        : () => selectVideo(ImageSource.gallery),
                    icon: const Icon(Icons.video_library),
                    label: const Text('Import video'),
                  ),
                  OutlinedButton.icon(
                    onPressed: busy
                        ? null
                        : () => selectVideo(ImageSource.camera),
                    icon: const Icon(Icons.videocam),
                    label: const Text('Record'),
                  ),
                ],
              ),
              if (busy) const LinearProgressIndicator(),
              if (player != null && player!.value.isInitialized) ...[
                const SizedBox(height: 12),
                AspectRatio(
                  aspectRatio: player!.value.aspectRatio,
                  child: VideoPlayer(player!),
                ),
                Text(
                  '$videoName · ${(player!.value.duration.inMilliseconds / 1000).toStringAsFixed(1)} s',
                ),
                VideoProgressIndicator(player!, allowScrubbing: true),
                TextButton(
                  onPressed: () {
                    setState(() {
                      player!.value.isPlaying
                          ? player!.pause()
                          : player!.play();
                    });
                  },
                  child: Text(player!.value.isPlaying ? 'Pause' : 'Play'),
                ),
              ],
            ]),
            panel('Measured batch', [
              const Text(
                'Use the mass that passed during exactly this measurement interval.',
              ),
              input('mass', 'Measured mass (kg)'),
              input('time', 'Measurement duration (seconds)'),
              FilledButton(
                onPressed: () => calculate(
                  () => Throughput.fromMass(number('mass'), number('time')),
                  duration: number('time'),
                ),
                child: const Text('Calculate from weight'),
              ),
            ]),
            panel('Feeder calibration', [
              const Text(
                'Add 3–4 weighed runs at different frequencies, under the same material and machine conditions. Timing here means the measured collection duration.',
              ),
              input('hz', 'Calibration frequency (Hz)'),
              input('kg', 'Collected mass (kg)'),
              input('seconds', 'Collection duration (seconds)'),
              OutlinedButton(
                onPressed: () async {
                  try {
                    final p = CalibrationPoint(
                      number('hz'),
                      number('kg'),
                      number('seconds'),
                    );
                    if (points.any((r) => r.hz == p.hz)) {
                      throw ArgumentError(
                        'This frequency already exists. Delete it before replacing it.',
                      );
                    }
                    setState(() {
                      points.add(p);
                      points.sort((a, b) => a.hz.compareTo(b.hz));
                    });
                    await save();
                  } catch (e) {
                    message(
                      e is ArgumentError
                          ? '${e.message}'
                          : 'Check calibration inputs.',
                    );
                  }
                },
                child: const Text('Save measured run'),
              ),
              for (final p in points)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${p.hz} Hz · ${(p.kgPerSecond * 3.6).toStringAsFixed(3)} t/h',
                  ),
                  subtitle: Text('${p.kg} kg / ${p.seconds} seconds'),
                  trailing: IconButton(
                    tooltip: 'Delete calibration',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () async {
                      setState(() => points.remove(p));
                      await save();
                    },
                  ),
                ),
              input('target', 'Operating feeder frequency (Hz)'),
              input('run', 'Operating duration (seconds)'),
              FilledButton(
                onPressed: () => calculate(
                  () => Throughput.atFrequency(points, number('target')),
                  duration: number('run'),
                ),
                child: const Text('Estimate from calibrated runs'),
              ),
              const Text(
                'Interpolation only within the measured frequency range. Feeder frequency is not belt speed.',
              ),
            ]),
            panel('Measured belt geometry', [
              const Text(
                'Use the material cross-sectional area perpendicular to belt travel, including pile height. A top-view pixel area is not this measurement.',
              ),
              input('area', 'Material cross-sectional area (m²)'),
              input('speed', 'Belt speed (m/s)'),
              input('density', 'Bulk density (kg/m³)'),
              FilledButton(
                onPressed: () => calculate(
                  () => Throughput.fromGeometry(
                    number('area'),
                    number('speed'),
                    number('density'),
                  ),
                ),
                child: const Text('Calculate from geometry'),
              ),
            ]),
            panel('Result', [
              SelectableText(
                result,
                key: const ValueKey('throughput-result'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ]),
            const Padding(
              padding: EdgeInsets.all(12),
              child: Text(
                'All processing in this prototype stays on the device. Calibration is stored locally. Imported video previews are temporary; retain your original files. No video inference is performed.',
              ),
            ),
          ],
        ),
      ),
    ),
  );
  @override
  void dispose() {
    for (final c in fields.values) {
      c.dispose();
    }
    player?.dispose();
    super.dispose();
  }
}
