import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Host side of the App Store screenshot run. When the app asks for a
/// screenshot, the simulator itself is captured (full screen, with the status
/// bar), so the image is exactly what a customer sees on the device.
Future<void> main() async {
  final udid = Platform.environment['SIM_UDID'] ?? 'booted';
  final out = Platform.environment['SHOT_DIR'] ?? 'screenshots';
  await Directory(out).create(recursive: true);
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      final result = await Process.run('xcrun', [
        'simctl',
        'io',
        udid,
        'screenshot',
        '--type=png',
        '$out/$name.png',
      ]);
      if (result.exitCode != 0) {
        // Fall back to the Flutter surface only.
        await File('$out/$name.png').writeAsBytes(bytes);
      }
      return true;
    },
  );
}
