import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:maprisma_core/src/features/windows_history_io.dart';
import 'package:maprisma_core/src/mcp_tools.dart';
import 'package:test/test.dart';

const _server = r'''
import json, sys
for line in sys.stdin:
    q = json.loads(line)
    if "id" not in q:
        continue
    if q["method"] == "initialize":
        r = {"capabilities": {}, "serverInfo": {"name": "fixture", "version": "1"}}
    else:
        r = {"tools": [{"name": "hello", "description": "Says hello"}]}
    print(json.dumps({"jsonrpc": "2.0", "id": q["id"], "result": r}), flush=True)
''';

Map<String, dynamic> _entry(String script) => {
  'transport': 'stdio',
  'command': Platform.isWindows ? 'python' : 'python3',
  'args': [script],
  'env': {'SECRET_KEY': 'kept-private'},
  'url': '',
  'headers': <String, String>{},
};

void main() {
  late Directory home;
  late String script;
  setUp(() {
    home = Directory.systemTemp.createTempSync('maprisma-mcp-tools-');
    script = '${home.path}/server.py';
    File(script).writeAsStringSync(_server);
  });
  tearDown(() => home.deleteSync(recursive: true));
  test('Windows cache persists only the public tools response', () async {
    final io = WindowsHistoryIo();
    final result = await askAndKeep(
      'fixture',
      _entry(script),
      home: home.path,
      environment: Platform.environment,
      write: io.atomicWrite,
    );
    expect(result['status'], 'ok');
    final path = toolsCacheFile(home.path, 'fixture');
    final text = utf8.decode(io.readRegular(path, maxLine));
    expect(text, isNot(contains('kept-private')));
    expect(jsonDecode(text)['tools'], result['tools']);
  }, testOn: 'windows');

  test('Windows refuses embedded NULs before starting a server', () async {
    final entry = _entry(script);
    final marker = File("${home.path}/started");
    File(script).writeAsStringSync("open('started', 'w').close()\n$_server");
    final executable =
        (Process.runSync("python", [
                  "-c",
                  "import sys; print(sys.executable)",
                ]).stdout
                as String)
            .trim();
    expect(File(executable).existsSync(), isTrue);
    for (final change in [
      {'command': '$executable\x00.exe'},
      {
        'args': ['$script\x00.py'],
      },
      {
        'env': {'VALUE': 'x\x00OTHER=y'},
      },
    ]) {
      await expectLater(
        askTools(
          {...entry, ...change},
          home: home.path,
          environment: Platform.environment,
        ),
        throwsA(isA<AskError>()),
      );
      expect(marker.existsSync(), isFalse);
    }
    for (final name in ['BAD=KEY', 'BAD\x00KEY']) {
      await expectLater(
        askTools(
          {
            ...entry,
            'env': {name: 'v'},
          },
          home: home.path,
          environment: Platform.environment,
        ),
        throwsFormatException,
      );
      expect(marker.existsSync(), isFalse);
    }
    await askTools(
      {...entry, 'command': executable},
      home: home.path,
      environment: Platform.environment,
    );
    expect(marker.existsSync(), isTrue);
  }, testOn: 'windows');

  test('a set-up server asked through the private worker', () async {
    final tasks = CoreTasks([
      Platform.resolvedExecutable,
      '--disable-dart-dev',
      '--packages=.dart_tool/package_config.json',
      'bin/maprisma-core.dart',
      'worker',
    ]);
    final started = tasks.startPrivate(
      'mcp.tools_test',
      utf8.encode(jsonEncode({'entry': _entry(script)})),
    );
    var status = tasks.status(started['task'] as String);
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (status['state'] == 'running' && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      status = tasks.status(started['task'] as String);
    }
    expect(status['state'], 'done', reason: '$status');
    final result = status['result'] as Map;
    expect(result['status'], 'ok');
    expect(result['server'], 'fixture 1');
    expect((result['tools'] as List).single['name'], 'hello');
  });

  test('the answer, or the failure, is kept under the server name', () async {
    final written = <String, List<int>>{};
    final ok = await askAndKeep(
      'fixture',
      _entry(script),
      home: home.path,
      environment: Platform.environment,
      write: (path, bytes) => written[path] = bytes,
    );
    expect(ok['status'], 'ok');
    final path = '${home.path}/.cache/maprisma/mcp-tools/fixture.json';
    expect(jsonDecode(utf8.decode(written[path]!))['tools'], ok['tools']);
    final failed = await askAndKeep(
      'broken',
      {..._entry(script), 'command': '${home.path}/missing'},
      home: home.path,
      environment: Platform.environment,
      write: (path, bytes) => written[path] = bytes,
    );
    expect(failed['status'], 'failed');
    expect(failed['error'], 'the server stopped');
    expect(() => toolsCacheFile(home.path, 'bad\nname'), throwsFormatException);
    File(path)
      ..createSync(recursive: true)
      ..writeAsBytesSync(written[path]!);
    expect(cachedTools(home.path, 'fixture')!['status'], 'ok');
    expect(cachedTools(home.path, 'missing'), isNull);
  });

  test('a noisy stdio server exceeding maxLine fails fast and stops', () async {
    final noisy = '${home.path}/noisy.py';
    final pidFile = '${home.path}/noisy.pid';
    File(noisy).writeAsStringSync('''
import os, sys
with open(${jsonEncode(pidFile)}, "w") as f:
    f.write(str(os.getpid()))
sys.stdout.write("x" * (${maxLine + 4096}))
sys.stdout.flush()
for _ in sys.stdin:
    pass
''');
    final result = await askAndKeep(
      'noisy',
      _entry(noisy),
      home: home.path,
      environment: Platform.environment,
      write: (_, _) {},
    );
    expect(result['status'], 'failed');
    expect(result['error'], 'answer too large');
    final pid = int.tryParse(File(pidFile).readAsStringSync().trim());
    expect(pid, isNotNull);
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    bool alive() {
      if (!Platform.isWindows) return Directory('/proc/$pid').existsSync();
      final list = Process.runSync('tasklist.exe', [
        '/fi',
        'PID eq $pid',
        '/fo',
        'csv',
        '/nh',
      ]);
      expect(list.exitCode, 0);
      return list.stdout.toString().contains(',"$pid",');
    }

    while (alive() && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(alive(), isFalse);
  });

  test(
    'two back-to-back lines totaling over maxLine still succeed if each line fits',
    () async {
      final multi = '${home.path}/multi.py';
      final pad = 'a' * (maxLine - 500);
      File(multi).writeAsStringSync('''
import json, sys
for line in sys.stdin:
    q = json.loads(line)
    if "id" not in q:
        continue
    if q["method"] == "initialize":
        r = {"capabilities": {}, "serverInfo": {"name": "fixture", "version": "1"}, "pad": "$pad"}
        sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": q["id"], "result": r}) + "\\n" + ("b" * 2048) + "\\n")
        sys.stdout.flush()
    else:
        r = {"tools": [{"name": "hello", "description": "Says hello"}]}
        sys.stdout.write(json.dumps({"jsonrpc": "2.0", "id": q["id"], "result": r}) + "\\n")
        sys.stdout.flush()
''');
      final result = await askAndKeep(
        'multi',
        _entry(multi),
        home: home.path,
        environment: Platform.environment,
        write: (_, _) {},
      );
      expect(result['status'], 'ok');
      expect((result['tools'] as List).single['name'], 'hello');
    },
  );
}
