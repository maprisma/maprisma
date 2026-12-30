import 'dart:io';

// A real, independently identifiable Windows process for progress and job tests.
Future<void> main(List<String> args) async {
  if (args.first == 'mcp') {
    final child = await Process.start(
      args[1],
      args.sublist(2),
      mode: ProcessStartMode.inheritStdio,
    );
    exitCode = await child.exitCode;
    return;
  }
  if (args.first == 'tree') {
    final child = await Process.start(Platform.resolvedExecutable, ['wait']);
    File('child.pid').writeAsStringSync('${child.pid}');
    if (args.last == 'orphan') exit(0);
  }
  await Future<void>.delayed(const Duration(seconds: 90));
}
