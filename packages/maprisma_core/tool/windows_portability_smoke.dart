import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/pty_sessions.dart';
import 'package:maprisma_core/src/reports_library.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/subagent_readers.dart';
import 'package:maprisma_core/src/windows_project_scheduler.dart';
import 'package:maprisma_core/src/features/project_schedule_run.dart';
import 'package:path/path.dart' as p;

void check(bool value, String message) {
  if (!value) throw StateError(message);
  print(message);
}

// Run on Windows against a built bundle with MAPRISMA_FEATURE_BUNDLE_ROOT
// and MAPRISMA_FEATURE_PROCESS set. Uses temporary files and a disposable task.
Future<void> main() async {
  if (!Platform.isWindows) return;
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
    final t = PtySessions();
    try {
      final session = t.start(
        'cmd',
        [
          p.join(Platform.environment['SystemRoot']!, 'System32', 'cmd.exe'),
          '/d',
          '/q',
        ],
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
