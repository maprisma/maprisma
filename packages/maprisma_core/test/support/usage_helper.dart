import 'dart:convert';
import 'dart:io';

// Test-only executables copied into an isolated PATH on Windows.
Future<void> main(List<String> args) async {
  final exe = File(Platform.resolvedExecutable);
  final name = exe.uri.pathSegments.last;
  final home = Platform.environment['HOME']!;
  if (name == 'omarchy-agent-usage-update.exe') {
    File(
        '${Platform.environment['XDG_STATE_HOME']}/omarchy/agents/usage/${args.single}.json',
      )
      ..createSync(recursive: true)
      ..writeAsStringSync('{}');
    return;
  }
  if (name == 'omarchy-agent-usage-gemini.exe') exit(3);
  if (name == 'omarchy-agent-usage-grok.exe') {
    stdout.writeln('not json');
    return;
  }
  if (name == 'omarchy-agent-usage-codex.exe') {
    stdout.writeln(
      '{"tierLabel":"Plus","limits":[{"label":"Weekly","percent":0.25}]}',
    );
    return;
  }
  if (name == 'child.exe') {
    await Future<void>.delayed(const Duration(minutes: 1));
    return;
  }
  if (name != 'codex.exe') exit(9);
  if (args.join(' ') == 'app-server') {
    final child = File('${exe.parent.path}/child.exe');
    await Process.start(child.path, const []);
    File('$home/slow.pid').writeAsStringSync('$pid');
    await Future<void>.delayed(const Duration(minutes: 1));
    return;
  }
  if (args.join(' ') != '-s read-only -a on-request app-server') exit(8);
  final reply = File('${exe.parent.path}/reply');
  if (reply.existsSync() && reply.lengthSync() == 0) return;
  void expectMethod(String method) {
    if (jsonDecode(stdin.readLineSync()!)['method'] != method) exit(7);
  }

  expectMethod('initialize');
  stdout.writeln('{"id":1,"result":{}}');
  await stdout.flush();
  expectMethod('initialized');
  expectMethod('account/rateLimits/read');
  if (reply.existsSync()) {
    stdout.writeln('{"id":2,${reply.readAsStringSync()}}');
    return;
  }
  File('$home/app-server.pid').writeAsStringSync('$pid');
  stdout.writeln('{"method":"note","params":{}}');
  stdout.writeln(
    '{"id":2,"result":{"rateLimits":{"planType":"plus","primary":{"usedPercent":25,"windowDurationMins":300,"resetsAt":4102444800},"secondary":{"usedPercent":60,"windowDurationMins":10080,"resetsAt":4102531200}}}}',
  );
  await stdout.flush();
  await Future<void>.delayed(const Duration(minutes: 1));
}
