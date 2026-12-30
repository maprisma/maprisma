import 'dart:io';

// A shared Windows TEMP can permit other accounts to replace descendants.
// Exercise the same ancestor checks as the default Pictures destination.
Directory screenshotHome(String prefix) {
  final parent = Platform.isWindows
      ? Directory(Platform.environment['USERPROFILE']!)
      : Directory.systemTemp;
  return parent.createTempSync(prefix);
}
