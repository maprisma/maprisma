import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/windows_config.dart';

/// Simulate a file belonging to this user even when CI runs elevated and
/// ordinary files created by the runner belong to the Administrators group.
File writePrivateFixture(String path, String text) {
  final file = File(path);
  file.parent.createSync(recursive: true);
  if (Platform.isWindows) {
    createWindowsConfig(path, bytes: utf8.encode(text), replace: true);
  } else {
    file.writeAsStringSync(text);
  }
  return file;
}
