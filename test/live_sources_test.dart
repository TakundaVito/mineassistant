import 'package:belt_throughput/live_sources.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('accepts CCTV video protocols and rejects non-stream addresses', () {
    for (final address in [
      'rtsp://192.168.1.20:554/stream',
      'rtsps://camera.local/live',
      'http://192.168.1.20/live.m3u8',
      'https://camera.local/video',
    ]) {
      expect(parseCctvUrl(address), isNotNull);
    }
    for (final address in [
      '',
      '192.168.1.20',
      'file:///video.mp4',
      'ftp://host/video',
      'rtsp:///stream',
    ]) {
      expect(parseCctvUrl(address), isNull);
    }
  });
  testWidgets('camera is opt-in and labels preview as uncalibrated', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: LiveCameraPage()));
    expect(find.text('Start camera'), findsOneWidget);
    expect(find.text(inferenceStatus), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'invalid CCTV URLs show an error without opening a native player',
    (tester) async {
      await tester.pumpWidget(const MaterialApp(home: CctvStreamPage()));
      await tester.enterText(
        find.byKey(const ValueKey('cctv-url')),
        'not-a-stream',
      );
      await tester.tap(find.text('Connect'));
      await tester.pump();
      expect(
        find.text('Enter a valid RTSP or HTTP video-stream URL.'),
        findsOneWidget,
      );
      expect(find.text('Disconnect'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
