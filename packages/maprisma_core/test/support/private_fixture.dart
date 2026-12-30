import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/windows_config.dart';

Directory privateFixtureDirectory(String path) {
  final dir = Directory(path);
  if (!Platform.isWindows) return dir..createSync(recursive: true);
  if (!dir.existsSync()) {
    if (dir.parent.path == dir.path) {
      throw FileSystemException('Missing root', path);
    }
    privateFixtureDirectory(dir.parent.path);
    createWindowsConfig(path);
  }
  return dir;
}

/// Simulate a file belonging to this user even when CI runs elevated and
/// ordinary files created by the runner belong to the Administrators group.
File writePrivateFixture(String path, String text) {
  final file = File(path);
  privateFixtureDirectory(file.parent.path);
  if (Platform.isWindows) {
    createWindowsConfig(path, bytes: utf8.encode(text), replace: true);
  } else {
    file.writeAsStringSync(text);
  }
  return file;
}
