import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/pty_sessions.dart';
import 'package:maprisma_core/src/reports_library.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/subagent_readers.dart';
import 'package:maprisma_core/src/windows_project_scheduler.dart';
import 'package:maprisma_core/src/windows_activity.dart';
import 'package:maprisma_core/src/windows_scan_files.dart';
import 'package:maprisma_core/src/windows_terminal.dart'
    show windowsSystemDirectory;
import 'package:maprisma_core/src/features/project_schedule_run.dart';
import 'package:path/path.dart' as p;

void check(bool value, String message) {
  if (!value) throw StateError(message);
  print(message);
}

// Run on Windows against a built bundle with MAPRISMA_FEATURE_BUNDLE_ROOT
// and MAPRISMA_FEATURE_PROCESS set. Uses temporary files and a disposable task.
Future<void> main(List<String> args) async {
  if (!Platform.isWindows) return;
  if (args.firstOrNull == '--nested-probe') {
    final sessions = PtySessions();
    try {
      final token = sessions.start(
        'fixture-agent',
        [args[1], '/d', '/q'],
        Directory.current.path,
        {...Platform.environment, 'MAPRISMA_NO_PROVIDERS': '1'},
      );
      final samples = windowsAgents({'fixture-agent'}, pid);
      check(
        !samples.any((sample) => sample.pid == sessions.items[token]!.pid),
        'Nested worker probe excluded',
      );
    } finally {
      sessions.close();
    }
    return;
  }
  if (args.firstOrNull == '--observe-probe') {
    final ids = windowsAgents({
      'fixture-agent',
    }, pid).map((sample) => sample.pid);
    check(
      ids.contains(int.parse(args[1])) && !ids.contains(int.parse(args[2])),
      'Independent observer sees regular agent and excludes probe',
    );
    return;
  }
  final dir = Directory.systemTemp.createTempSync('maprisma-portability');
  final env = {
    ...Platform.environment,
    'LOCALAPPDATA': dir.path,
    'APPDATA': dir.path,
    'USERPROFILE': dir.path,
    'HOME': dir.path,
  };
  final id = DateTime.now().microsecondsSinceEpoch
      .toRadixString(16)
      .padLeft(32, '0');
  try {
    final mixed = AppIdentity(
      environment: {'Path': dir.path},
    ).childEnvironment();
    check(
      mixed['PATH'] == dir.path && mixed.length == 1,
      'Mixed-case Windows Path preserved',
    );
    final pins = decodeWindowsScheduleEnvironment(
      encodeWindowsScheduleEnvironment({
        ...mixed,
        'LOCALAPPDATA': dir.path,
        'UNRELATED_TEST_KEY': 'private',
      }),
    );
    check(
      pins.length == 2 &&
          pins['PATH'] == dir.path &&
          pins['LOCALAPPDATA'] == dir.path,
      'Schedule preserves only configured process paths',
    );
    var acceptedEmpty = false;
    try {
      windowsTriggers([]);
      acceptedEmpty = true;
    } catch (_) {}
    check(!acceptedEmpty, 'Empty task schedule refused');
    final probe = File(p.join(dir.path, 'read-check'))
      ..writeAsStringSync('abc');
    final scans = WindowsScanFiles();
    final verified = scans.readChecked(probe.path, (handle, size) {
      final tail = scans.readAt(handle, size, 1);
      try {
        scans.readAt(handle, -1, 1);
        return false;
      } on FileSystemException {
        return tail.isEmpty;
      }
    });
    check(verified == true, 'File read error distinguished from end of file');
    final lib = ReportsLibrary(dir.path);
    final saved = lib.save(
      {
        'filters': {},
        'helper': 'fixture',
        'generated_at': '2026-01-01',
        'from_day': '2026-01-01',
        'through_day': '2026-01-02',
        'entry_count': 0,
        'total_entries': 0,
        'capped': false,
        'topics': [],
        'text': 'fixture',
      },
      'Fixture',
      null,
    );
    final rid = saved['id'] as int;
    check(
      lib.list('Fixture', null)['reports'].length == 1,
      'Reports saved and listed',
    );
    check(
      lib.update(rid, title: 'Renamed')['title'] == 'Renamed' &&
          lib.delete(rid),
      'Reports edited and deleted',
    );
    final req = writeScheduleRequest(dir.path, id, DateTime.now());
    check(File(req).existsSync(), 'Scheduled request written');
    final scheduler = WindowsProjectScheduler(env);
    try {
      await scheduler.install(id, [
        '*-*-* 23:59:00',
        'Mon,Wed *-*-* 23:59:00',
        '*-01,02~01 23:59:00',
      ]);
      check(
        (await scheduler.installed()).contains(id),
        'Windows task registered',
      );
    } finally {
      await scheduler.remove(id);
    }
    check(!(await scheduler.installed()).contains(id), 'Windows task removed');
    final file = File(
      p.join(dir.path, 'sessions', '2026', '12', '25', 'rollout.jsonl'),
    )..createSync(recursive: true);
    file.writeAsStringSync(
      '${jsonEncode({
        'type': 'session_meta',
        'payload': {
          'id': '12345678-1234-1234-1234-123456789abc',
          'source': {
            'subagent': {
              'thread_spawn': {'parent_thread_id': '12345678-1234-1234-1234-123456789def', 'agent_nickname': 'fixture'},
            },
          },
        },
      })}\n',
    );
    final sr = SubagentReaders(
      ScanFiles(AppIdentity(environment: env)),
      '/proc',
    );
    final found = sr.fromFiles(
      'codex-rollouts',
      'codex',
      DateTime.now().millisecondsSinceEpoch / 1000,
      p.join(dir.path, 'sessions'),
      3600,
    );
    check(found.isNotEmpty, 'Codex child discovered on drive-letter path');
    final shell = p.join(windowsSystemDirectory, 'cmd.exe');
    final fixture = File(shell).copySync(p.join(dir.path, 'fixture-agent.exe'));
    final child = await Process.start(fixture.path, ['/d', '/q']);
    try {
      check(
        windowsAgents({'fixture-agent'}, pid).any((a) => a.pid == child.pid),
        'Same-user live agent identified from process handle',
      );
    } finally {
      child.kill();
      await child.exitCode;
    }
    // A shell copied under the interpreter name holds test argv until stdin closes.
    final node = File(shell).copySync(p.join(dir.path, 'node.exe'));
    final pkg = Directory(
      p.join(dir.path, 'node_modules', '@test', 'custom-package'),
    )..createSync(recursive: true);
    final script = File(p.join(pkg.path, 'index.js'))..writeAsStringSync('');
    File(p.join(pkg.path, 'package.json')).writeAsStringSync(
      jsonEncode({
        'bin': {'custom-agent': 'index.js'},
      }),
    );
    final interactive = await Process.start(node.path, [script.path]);
    try {
      final daemon = await Process.start(node.path, [
        script.path,
        '-s',
        'a',
        '-p',
        'b',
        'app-server',
      ]);
      try {
        final matches = windowsAgents({'custom-agent'}, pid).map((a) => a.pid);
        check(
          matches.contains(interactive.pid) && !matches.contains(daemon.pid),
          'npm bin metadata identifies custom agent and filters late app-server argument',
        );
      } finally {
        daemon.kill();
        await daemon.exitCode;
      }
    } finally {
      interactive.kill();
      await interactive.exitCode;
    }
    final t = PtySessions();
    try {
      final regular = t.start(
        'fixture-agent',
        [fixture.path, '/d', '/q'],
        dir.path,
        env,
      );
      final probe = t.start(
        'fixture-agent',
        [fixture.path, '/d', '/q'],
        dir.path,
        {...env, 'MAPRISMA_NO_PROVIDERS': '1'},
      );
      final observer = await Process.run(Platform.resolvedExecutable, [
        Platform.script.toFilePath(),
        '--observe-probe',
        '${t.items[regular]!.pid}',
        '${t.items[probe]!.pid}',
      ]);
      check(
        observer.exitCode == 0,
        'Independent probe filtering: ${observer.stdout} ${observer.stderr}',
      );
      // This second Dart worker is already inside a different terminal job.
      // Both workers must be able to launch simultaneous probes.
      final nested = t.start(
        'dart',
        [
          Platform.resolvedExecutable,
          Platform.script.toFilePath(),
          '--nested-probe',
          fixture.path,
        ],
        dir.path,
        env,
      );
      var nestedOutput = '';
      int? nestedCode;
      for (var i = 0; i < 300; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final read = t.read(nested);
        nestedOutput += read['text'] as String;
        if (read['ended'] == true) {
          nestedCode = read['exit_code'] as int?;
          break;
        }
      }
      check(
        nestedCode == 0 &&
            nestedOutput.contains('Nested worker probe excluded'),
        'Concurrent probes under independent parent jobs (exit $nestedCode): $nestedOutput',
      );
      final batch = File(p.join(dir.path, 'agent shim.cmd'))
        ..writeAsStringSync('@echo off\r\necho ARG=%~1\r\nexit /b 19\r\n');
      final shim = t.start('fixture', [batch.path, 'two words'], dir.path, env);
      var captured = '';
      int? exit;
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        final read = t.read(shim);
        captured += read['text'] as String;
        if (read['ended'] == true) {
          exit = read['exit_code'] as int?;
          break;
        }
      }
      check(
        exit == 19 && captured.contains('ARG=two words'),
        'Batch shim exit and final output',
      );
      final session = t.start(
        'cmd',
        [p.join(windowsSystemDirectory, 'cmd.exe'), '/d', '/q'],
        dir.path,
        env,
      );
      t.resize(session, 90, 30);
      t.write(session, utf8.encode('echo MAP_TERMINAL_OK\r\nexit /b 7\r\n'));
      var output = '', ended = false;
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 80));
        final r = t.read(session);
        output += r['text'] as String;
        if (r['ended'] == true) {
          ended = r['exit_code'] == 7;
          break;
        }
      }
      check(
        ended && output.contains('MAP_TERMINAL_OK'),
        'ConPTY input, output, resize and exit',
      );
    } finally {
      t.close();
    }
  } finally {
    dir.deleteSync(recursive: true);
  }
}
