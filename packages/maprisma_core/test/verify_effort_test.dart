import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/agent_actions.dart';
import 'package:maprisma_core/src/agent_catalog.dart';
import 'package:maprisma_core/src/agent_details.dart';
import 'package:maprisma_core/src/prompt_input.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  late Directory home;
  late CoreService core;

  setUp(() {
    home = Directory.systemTemp.createTempSync('verify-effort-');
    addTearDown(() => home.deleteSync(recursive: true));
    final bin = '${home.path}/bin';
    for (final name in ['codex', 'claude', 'agy', 'pi', 'gemini']) {
      final file = File('$bin/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(r'''#!/bin/sh
printf '%s\n' "$@" > "$HOME/args"
/bin/cat > "$HOME/question"
printf 'Ready.\n'
''');
      Posix().chmodPath(file.path, 0x1c0);
    }
    core = CoreService(
      environment: {
        'HOME': home.path,
        'PATH': bin,
        'MAPRISMA_DESKTOP': 'generic',
        'MAPRISMA_SCAN_PROC': '${home.path}/proc',
        'MAPRISMA_SCAN_SYSTEM_ROOT': home.path,
      },
      migrate: false,
      projectSchedules: false,
    );
    addTearDown(core.actions.sessions.close);
  });

  Map details(String name) =>
      core.dispatch('agents.details', {'command': name})['actions'] as Map;
  Map preview(String name, [String? effort]) => core.dispatch(
    'agents.action_preview',
    {'command': name, 'action': 'verify', 'effort': ?effort},
  );

  for (final name in ['codex', 'claude', 'agy']) {
    test(
      '$name runs exactly the reviewed preset and keeps the prompt on stdin',
      () async {
        expect(details(name)['verify_effort'], true);
        final plain = preview(name);
        expect(plain.containsKey('effort'), false);
        final ask = core.reads.catalog.adapter(name)!.table('ask');
        final args = (ask['argv'] as List).skip(1).cast<String>().toList();
        for (final entry in {
          'quick': 'low',
          'normal': 'medium',
          'deep': 'high',
        }.entries) {
          final expected = [...args];
          if (name == 'codex') {
            expected.insertAll(expected.length - 1, [
              '-c',
              'model_reasoning_effort=${entry.value}',
            ]);
          } else {
            expected.addAll(['--effort', entry.value]);
          }
          final review = preview(name, entry.key);
          expect(review['effort'], entry.key);
          expect(review['commands'], [
            shellJoin(['${home.path}/bin/$name', ...expected]),
          ]);
          final token = review['preview'];
          final dispatch = core.dispatch('agents.action_apply', {
            'preview': token,
          });
          final id = dispatch['session'] as String;
          addTearDown(() => core.actions.forget(id));
          // The Dart test runner can reap a PTY child first. Check the
          // fixture's completion marker and recorded arguments directly.
          final output = StringBuffer();
          for (var i = 0; i < 200; i++) {
            final result = core.actions.sessions.read(id);
            output.write(result['text']);
            if (result['ended'] == true) break;
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(output.toString(), contains('Ready.'));
          expect(File('${home.path}/args').readAsLinesSync(), expected);
          expect(
            File('${home.path}/question').readAsStringSync(),
            promptStdinText(testPrompt, name == 'agy' ? agyStreamJson : true),
          );
          expect(
            () => core.dispatch('agents.action_apply', {'preview': token}),
            throwsFormatException,
          );
        }
        expect(preview(name)['commands'], plain['commands']);
        expect(
          File(
            '${home.path}/.config/maprisma/benchmark-history.json',
          ).existsSync(),
          false,
        );
      },
    );
  }
  test('a missing or replaced program cannot run the reviewed question', () {
    final path = '${home.path}/bin/claude';
    final plan = preview('claude', 'deep');
    File(path).writeAsStringSync('#!/bin/sh\nexit 2\n');
    expect(
      () => core.dispatch('agents.action_apply', {'preview': plan['preview']}),
      throwsFormatException,
    );
    Posix().chmodPath(path, 0x180);
    Directory(
      '${home.path}/.local/share/mise/installs/claude/1.0.0',
    ).createSync(recursive: true);
    expect(details('claude')['verify_effort'], isNot(true));
    expect(() => preview('claude', 'quick'), throwsFormatException);
    expect(File('${home.path}/args').existsSync(), false);
  });
  test(
    'effort cannot change any other agent action or carry command arguments',
    () {
      for (final action in [
        'login',
        'logout',
        'update',
        'install',
        'repair',
        'uninstall',
      ]) {
        expect(
          () => core.dispatch('agents.action_preview', {
            'command': 'claude',
            'action': action,
            'effort': 'quick',
          }),
          throwsFormatException,
        );
      }
      for (final value in [
        null,
        true,
        42,
        '',
        'max',
        'medium',
        '--effort high',
        ['deep'],
      ]) {
        expect(
          () => core.dispatch('agents.action_preview', {
            'command': 'claude',
            'action': 'verify',
            'effort': value,
          }),
          throwsFormatException,
        );
      }
      for (final name in ['pi', 'gemini']) {
        expect(details(name)['verify_effort'], isNot(true));
        expect(() => preview(name, 'quick'), throwsFormatException);
      }
      expect(preview('pi')['runnable'], true);
      final plan = preview('codex', 'quick');
      File('${home.path}/bin/codex').deleteSync();
      expect(details('codex')['verify_effort'], isNot(true));
      expect(
        () =>
            core.dispatch('agents.action_apply', {'preview': plan['preview']}),
        throwsFormatException,
      );
      expect(File('${home.path}/args').existsSync(), false);
    },
  );

  test(
    'adapter markers place options before input and refuse ambiguous options',
    () {
      const choices = {
        'quick': ['--effort', 'low'],
        'normal': ['--effort', 'medium'],
        'deep': ['--effort', 'high'],
      };
      List<String>? args(List<String> tail, [Map choicesMap = choices]) {
        final adapter = Adapter({
          'command': 'fixture',
          'name': 'Fixture',
          'ask': <String, dynamic>{
            'argv': ['fixture', ...tail],
            'stdin': true,
            'effort': choicesMap,
          },
        });
        return verifyEffortArgv(
          AgentRecord(adapter, name: 'Fixture', icon: '', installed: true),
          'normal',
        );
      }

      expect(args(['{effort}', '--quiet', '-']), [
        'fixture',
        '--effort',
        'medium',
        '--quiet',
        '-',
      ]);
      expect(args(['-', '{effort}']), isNull);
      expect(args(['--', '{effort}']), isNull);
      expect(args(['--effort', 'low']), isNull);
      expect(args([], {'quick': choices['quick']}), isNull);
      expect(
        args([], {
          ...choices,
          'deep': ['--effort', '{prompt_file}'],
        }),
        isNull,
      );
    },
  );
}
