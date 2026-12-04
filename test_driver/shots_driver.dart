import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Host side: saves exactly the pixels Flutter rendered for each screenshot
/// request and prints a fingerprint so identical images are visible in the log.
Future<void> main() async {
  final out = Platform.environment['SHOT_DIR'] ?? 'screenshots';
  await Directory(out).create(recursive: true);
  await integrationDriver(
    onScreenshot: (name, bytes, [args]) async {
      var h = 17;
      for (var i = 0; i < bytes.length; i += 97) {
        h = (h * 31 + bytes[i]) & 0x7fffffff;
      }
      stdout.writeln('SHOT $name bytes=${bytes.length} fp=$h');
      await File('$out/$name.png').writeAsBytes(bytes);
      return true;
    },
  );
}
