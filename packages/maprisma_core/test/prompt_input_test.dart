import 'dart:convert';
import 'dart:io';

import 'package:maprisma_core/src/prompt_input.dart';
import 'package:maprisma_core/src/pty_sessions.dart';
import 'package:test/test.dart';

void main() {
  test(
    'a private prompt file: 0600 in a 0700 folder, random name, removed',
    () {
      final tmp = Directory.systemTemp.createTempSync('maprisma-prompt-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final runtime = Directory('${tmp.path}/run')..createSync();
      final folder = promptFilesDir({
        'XDG_RUNTIME_DIR': runtime.path,
      }, '${tmp.path}/state');
      expect(folder, '${runtime.path}/maprisma/prompts');
      // No usable runtime folder: the fallback (the app's private state).
      expect(
        promptFilesDir({'XDG_RUNTIME_DIR': 'relative'}, '${tmp.path}/state'),
        '${tmp.path}/state',
      );
      const prompt = 'A private question\x00 with a secret.';
      final first = writePromptFile(prompt, folder);
      final second = writePromptFile(prompt, folder);
      expect(first, isNot(second));
      expect(
        File(first).readAsStringSync(),
        'A private question with a secret.',
      );
      expect(File(first).statSync().mode & 0x1ff, 0x180);
      expect(Directory(folder).statSync().mode & 0x1ff, 0x1c0);
      expect(first.contains('secret'), isFalse);
      final argv = fillPromptFile([
        'agent',
        '-i',
        promptFilePlaceholder,
        promptFileInstructionPlaceholder,
      ], first);
      expect(argv, [
        'agent',
        '-i',
        first,
        'Your task is in $first. Read that file and follow it.',
      ]);
      deletePromptFile(first);
      deletePromptFile(first); // gone already: fine
      expect(File(first).existsSync(), isFalse);
      File(
        second,
      ).setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
      prunePromptFiles(folder);
      expect(File(second).existsSync(), isFalse);
    },
  );

  test('stdin bytes: the text, or one agy stream-json user event', () {
    expect(utf8.decode(promptStdinBytes('a\x00b', true)), 'ab');
    final line = promptStdinText('Say "hi"\n\\ ok', agyStreamJson);
    expect(line, endsWith('}\n'));
    expect(line.trim().contains('\n'), isFalse);
    expect(jsonDecode(line), {
      'event': 'user',
      'message': {
        'role': 'user',
        'content': [
          {'type': 'text', 'text': 'Say "hi"\n\\ ok'},
        ],
      },
    });
    expect(validPromptStdin(true), isTrue);
    expect(validPromptStdin(agyStreamJson), isTrue);
    expect(validPromptStdin('true'), isFalse);
    expect(validPromptStdin(null), isFalse);
  });

  test(
    'agy stream-json: the result event answers, other events are skipped',
    () async {
      const output =
          '{"event":"init","session_id":"s"}\n'
          '{"event":"step_update","step":{"text":"…"}}\n'
          'a diagnostic line\n'
          '{"event":"result","result":{"status":"SUCCESS","response":"Ready."}}\n';
      expect(agyStreamJsonAnswer(output), 'Ready.');
      expect(agyStreamJsonAnswer('{"event":"init"}\n'), isNull);
      expect(
        () => agyStreamJsonAnswer(
          '{"event":"result","result":{"status":"ERROR","error":{"message":"quota"}}}',
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            'agy: quota',
          ),
        ),
      );
      // Split anywhere, as a process's output arrives.
      final chunks = [
        output.substring(0, 17),
        output.substring(17, 90),
        output.substring(90),
      ];
      final text = await Stream.fromIterable(
        chunks,
      ).transform(const AgyStreamJsonText()).join();
      expect(text, 'a diagnostic line\nReady.\n');
    },
  );

  test('a look-up fills only the schema; a prompt in its argv is refused', () {
    expect(
      researchArgv(
        ['agent', '--schema', '{schema}', '-'],
        '/bin/agent',
        '/s.json',
      ),
      ['/bin/agent', '--schema', '/s.json', '-'],
    );
    expect(
      () => researchArgv(['agent', '{prompt}'], '/bin/agent', '/s.json'),
      throwsFormatException,
    );
  });

  test('a terminal session can read its question from a file on stdin, '
      'with the terminal still on stdout', () async {
    final tmp = Directory.systemTemp.createTempSync('maprisma-pty-stdin-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final question = File('${tmp.path}/q.md')
      ..writeAsStringSync('the question 4711');
    final sessions = PtySessions();
    addTearDown(sessions.close);
    final ident = sessions.start(
      't',
      [
        '/bin/sh',
        '-c',
        'read line; printf "got:%s tty:" "\$line"; test -t 1 && echo yes',
      ],
      tmp.path,
      {'PATH': '/usr/bin:/bin'},
      stdinPath: question.path,
    );
    final out = StringBuffer();
    for (var i = 0; i < 200; i++) {
      final r = sessions.read(ident);
      out.write(r['text']);
      if (r['ended'] == true) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(out.toString(), contains('got:the question 4711 tty:yes'));
  });
}
