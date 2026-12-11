import 'dart:async';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

const inferenceStatus =
    'Preview only · load / partial load / empty belt detection awaits a trained model. No video weight estimate.';

class LiveCameraPage extends StatefulWidget {
  const LiveCameraPage({super.key});
  @override
  State<LiveCameraPage> createState() => _LiveCameraPageState();
}

class _LiveCameraPageState extends State<LiveCameraPage>
    with WidgetsBindingObserver {
  CameraController? camera;
  bool busy = false;
  int generation = 0;
  String? error;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> start() async {
    final request = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    CameraController? next;
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('No camera');
      if (!mounted || request != generation) return;
      final back = cameras.where(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      next = CameraController(
        back.isNotEmpty ? back.first : cameras.first,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await next.initialize();
      if (!mounted || request != generation) {
        await next.dispose();
        return;
      }
      setState(() => camera = next);
    } catch (_) {
      await next?.dispose();
      if (mounted && request == generation) {
        setState(
          () => error =
              'Camera unavailable. Allow camera access in Android settings, then retry.',
        );
      }
    } finally {
      if (mounted && request == generation) setState(() => busy = false);
    }
  }

  Future<void> stop() async {
    generation++;
    final old = camera;
    if (mounted) {
      setState(() {
        camera = null;
        busy = false;
      });
    }
    await old?.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(stop());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Live camera / CCTV screen')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Point the rear camera at the belt or a CCTV monitor. Keep the phone fixed and include the full belt area. Monitor glare and flicker can reduce detection quality.',
        ),
        const SizedBox(height: 12),
        const Text(inferenceStatus),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (busy) const LinearProgressIndicator(),
        if (camera != null && camera!.value.isInitialized)
          AspectRatio(
            aspectRatio: camera!.value.aspectRatio,
            child: CameraPreview(camera!),
          ),
        FilledButton(
          onPressed: busy
              ? null
              : camera == null
              ? start
              : stop,
          child: Text(camera == null ? 'Start camera' : 'Stop camera'),
        ),
      ],
    ),
  );
  @override
  void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(camera?.dispose());
    super.dispose();
  }
}

/// Accept local CCTV RTSP or HTTP video URLs; reject filesystem/other schemes.
Uri? parseCctvUrl(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !{'rtsp', 'rtsps', 'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty) {
    return null;
  }
  return uri;
}

class CctvStreamPage extends StatefulWidget {
  const CctvStreamPage({super.key});
  @override
  State<CctvStreamPage> createState() => _CctvStreamPageState();
}

class _CctvStreamPageState extends State<CctvStreamPage>
    with WidgetsBindingObserver {
  final url = TextEditingController();
  Player? player;
  VideoController? video;
  StreamSubscription<String>? errors;
  String? error;
  bool busy = false;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Future<void> connect() async {
    final address = parseCctvUrl(url.text);
    if (address == null) {
      setState(() => error = 'Enter a valid RTSP or HTTP video-stream URL.');
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final request = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    Player? next;
    try {
      MediaKit.ensureInitialized();
      next = Player();
      final controller = VideoController(next);
      if (!mounted || generation != request) {
        await next.dispose();
        return;
      }
      errors = next.stream.error.listen((_) {
        if (mounted && request == generation) {
          setState(() {
            error =
                'Stream unavailable. Check network, camera URL, credentials and codec.';
            busy = false;
          });
        }
      });
      setState(() {
        player = next;
        video = controller;
      });
      await next.setVolume(0);
      await next
          .open(Media(address.toString()))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      if (mounted && request == generation) {
        await disconnect();
        if (mounted) {
          setState(
            () => error =
                'Could not open CCTV video. Check network, stream URL and credentials.',
          );
        }
      } else {
        await next?.dispose();
      }
    } finally {
      if (mounted && request == generation) setState(() => busy = false);
    }
  }

  Future<void> disconnect() async {
    generation++;
    final old = player;
    await errors?.cancel();
    errors = null;
    if (mounted) {
      setState(() {
        player = null;
        video = null;
        busy = false;
      });
    }
    await old?.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      unawaited(disconnect());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Local CCTV stream')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Connect to the same local network as your CCTV camera or recorder. Enter its RTSP or direct HTTP video URL, not a camera login webpage. Internet is not required for a local stream. The address is not saved.',
        ),
        TextField(
          key: const ValueKey('cctv-url'),
          controller: url,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: TextInputType.url,
          decoration: const InputDecoration(
            labelText: 'CCTV stream URL',
            hintText: 'rtsp://192.168.1.20:554/stream',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        const Text(inferenceStatus),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (busy) const LinearProgressIndicator(),
        if (video != null)
          SizedBox(
            height: 300,
            child: Video(controller: video!, controls: NoVideoControls),
          ),
        FilledButton(
          onPressed: player != null
              ? disconnect
              : busy
              ? null
              : connect,
          child: Text(player != null ? 'Disconnect' : 'Connect'),
        ),
      ],
    ),
  );
  @override
  void dispose() {
    generation++;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(errors?.cancel());
    unawaited(player?.dispose());
    url.dispose();
    super.dispose();
  }
}
