import 'dart:convert';
import 'dart:io';

// Compiled under distinct fixture names. No installed agent is invoked.
Future<void> main(List<String> args) async {
  final exe = File(Platform.resolvedExecutable);
  final env = Platform.environment;
  final command = exe.uri.pathSegments.last;
  if (command == 'fixture-login.exe') {
    final key = stdin.readLineSync();
    File(
      '${exe.path}.seen',
    ).writeAsStringSync("${env['CLAUDECODE'] ?? 'none'} ${args.join(' ')}\n");
    stdout.writeln('stored $key for you');
    return;
  }
  File fixture(String name) => File('${env['HOME']}/$name');
  if (command == 'report-worker.exe') {
    final deadline = DateTime.now().add(const Duration(seconds: 30));
    while (!fixture('release-worker').existsSync()) {
      if (DateTime.now().isAfter(deadline)) exit(2);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    final worker = await Process.start(env['TEST_DART']!, [
      '--disable-dart-dev',
      '--packages=.dart_tool/package_config.json',
      'bin/maprisma-core.dart',
      ...args,
    ], mode: ProcessStartMode.inheritStdio);
    exitCode = await worker.exitCode;
    return;
  }
  if (args.firstOrNull == '--version') {
    stdout.writeln('2.0.0 (Claude Code)');
    return;
  }
  fixture('report-argv').writeAsStringSync("${args.join('\n')}\n");
  fixture(
    'report-prompt',
  ).writeAsStringSync(await utf8.decoder.bind(stdin).join());
  stdout.add(fixture('answer.json').readAsBytesSync());
}
