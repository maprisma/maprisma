import 'dart:io';
import 'dart:isolate';
import 'package:path/path.dart' as p;

Map<String, String> helperEnvironment(Directory home) => {
  'HOME': home.path,
  'PATH': Platform.isWindows ? home.path : '${home.path}:/usr/bin:/bin',
  if (Platform.isWindows)
    for (final entry in Platform.environment.entries)
      if (entry.key.toUpperCase() == 'SYSTEMROOT') entry.key: entry.value,
};

Future<void> buildProviderHelper(
  Directory home,
  String command, {
  String sourceName = 'research_helper.dart',
}) async {
  final source = Isolate.resolvePackageUriSync(
    Uri.parse('package:maprisma_core/maprisma_core.dart'),
  )!.resolve('../test/support/$sourceName');
  final dart = p.join(p.dirname(Platform.resolvedExecutable), 'dart.exe');
  final built = await Process.run(File(dart).existsSync() ? dart : 'dart.exe', [
    'compile',
    'exe',
    source.toFilePath(),
    '-o',
    p.join(home.path, '$command.exe'),
  ]);
  if (built.exitCode != 0) throw StateError('${built.stdout}\n${built.stderr}');
}
