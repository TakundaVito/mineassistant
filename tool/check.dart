import 'dart:io';

// Run from the repository root: dart run tool/check.dart
// Add --device emulator-5554 to include native integration tests.
Future<void> main(List<String> args) async {
  if (!File('pubspec.yaml').existsSync()) {
    stderr.writeln('Run this command from the repository root.');
    exitCode = 1;
    return;
  }
  if (args.isNotEmpty && (args.length != 2 || args.first != '--device')) {
    stderr.writeln('Usage: dart run tool/check.dart [--device DEVICE_ID]');
    exitCode = 1;
    return;
  }
  final commands = <List<String>>[
    ['flutter', 'pub', 'get', '--enforce-lockfile'],
    [
      'dart',
      'format',
      '--output=none',
      '--set-exit-if-changed',
      'lib',
      'test',
      'integration_test',
      'tool',
    ],
    ['flutter', 'analyze', '--fatal-infos', '--fatal-warnings'],
    ['flutter', 'test', '--coverage', '--reporter', 'expanded'],
    if (args.isNotEmpty)
      ['flutter', 'test', 'integration_test/app_test.dart', '-d', args[1]],
  ];
  for (final command in commands) {
    stdout.writeln('\nRunning: ${command.join(' ')}');
    final process = await Process.start(
      command.first,
      command.skip(1).toList(),
      runInShell: Platform.isWindows,
      mode: ProcessStartMode.inheritStdio,
    );
    final code = await process.exitCode;
    if (code != 0) {
      exitCode = code;
      return;
    }
  }
}
