import 'dart:convert';
import 'dart:io';
import 'support/test_link.dart';

import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/prompt_input.dart';
import 'package:maprisma_core/src/pty_sessions.dart';
import 'package:maprisma_core/src/features/windows_history_io.dart';
import 'package:maprisma_core/src/windows_terminal.dart';
import 'package:test/test.dart';

void main() {
  test(
    'a private prompt file: 0600 in a 0700 folder, random name, removed',
    () {
      final tmp = Directory.systemTemp.createTempSync('maprisma-prompt-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final runtime = Directory('${tmp.path}/run')..createSync();
      if (!Platform.isWindows) {
        Process.runSync('chmod', ['0700', runtime.path]);
      }
      final folder = promptFilesDir({
        'XDG_RUNTIME_DIR': runtime.path,
      }, '${tmp.path}/state');
      expect(
        folder,
        Platform.isWindows
            ? '${tmp.path}/state'
            : '${runtime.path}/maprisma/prompts',
      );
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
      if (Platform.isWindows) {
        expect(WindowsHistoryIo().lstatFull(first)?.mode, 0x8000);
        for (final path in [first, Directory(folder).absolute.path]) {
          final saved = File('${tmp.path}/permissions.txt');
          final acl = Process.runSync('icacls.exe', [
            path.replaceAll('/', r'\'),
            '/save',
            saved.path.replaceAll('/', r'\'),
          ]);
          expect(acl.exitCode, 0, reason: acl.stderr.toString());
          final bytes = saved.readAsBytesSync();
          final sddl = String.fromCharCodes([
            for (var i = 0; i + 1 < bytes.length; i += 2)
              bytes[i] | (bytes[i + 1] << 8),
          ]);
          expect(sddl, contains('D:P'));
          final grants = RegExp(r'\(A;[^)]*;;;([^)]+)\)').allMatches(sddl);
          expect(
            grants.map((m) => m[1]),
            unorderedEquals([anyOf('OW', 'S-1-3-4'), anyOf('SY', 'S-1-5-18')]),
          );
          saved.deleteSync();
        }
      } else {
        expect(File(first).statSync().mode & 0x1ff, 0x180);
        expect(Directory(folder).statSync().mode & 0x1ff, 0x1c0);
      }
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
      final progress = <String>[];
      final text = await Stream.fromIterable(
        chunks,
      ).transform(AgyStreamJsonText(onProgress: progress.add)).join();
      expect(text, 'a diagnostic line\nReady.\n');
      expect(progress, ['…']);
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
      Platform.isWindows
          ? ['$windowsSystemDirectory\\findstr.exe', '.']
          : [
              '/bin/sh',
              '-c',
              'read line; printf "got:%s tty:" "\$line"; test -t 1 && echo yes',
            ],
      tmp.path,
      Platform.isWindows ? Platform.environment : {'PATH': '/usr/bin:/bin'},
      stdinPath: question.path,
    );
    final out = StringBuffer();
    for (var i = 0; i < 200; i++) {
      final r = sessions.read(ident);
      out.write(r['text']);
      if (r['ended'] == true) break;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(
      out.toString(),
      contains(
        Platform.isWindows
            ? 'the question 4711'
            : 'got:the question 4711 tty:yes',
      ),
    );
  });

  test('agy stream-json: a line over the cap is left out, never decoded, '
      'and the next line still answers (review 2.2.4 Medium 1)', () async {
    const ok =
        '{"event":"result","result":{"status":"SUCCESS","response":"Ready."}}\n';
    // A huge newline-less stream in many chunks, then a result line.
    final flood = List.filled(200, 'y' * 50);
    final text = await Stream.fromIterable([
      ...flood,
      '\n',
      '{"event":"result","result":{"status":"SUCCESS","response":"${'z' * 500}"}}\n',
      ok,
    ]).transform(const AgyStreamJsonText(maxLine: 256)).join();
    expect(text, contains('Ready.\n'));
    expect(text, isNot(contains('yyyy')));
    expect(text, isNot(contains('zzzz')));
    expect(RegExp('left out').allMatches(text).length, 2, reason: text);
    // An oversized unfinished line at the end is left out too.
    final tail = await Stream.fromIterable([
      ok,
      'q' * 300,
    ]).transform(const AgyStreamJsonText(maxLine: 256)).join();
    expect(tail, startsWith('Ready.\n'));
    expect(tail, isNot(contains('qqqq')));
    // \r\n lines are lines.
    final crlf = await Stream.fromIterable([
      ok.replaceAll('\n', '\r\n'),
    ]).transform(const AgyStreamJsonText()).join();
    expect(crlf, 'Ready.\n');
  });

  test('prompt folders: XDG_RUNTIME_DIR only when it is a real 0700 folder '
      'of ours (review 2.2.4 Medium 2)', () {
    final tmp = Directory.systemTemp.createTempSync('maprisma-prompt-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final fallback = '${tmp.path}/state';
    final open = Directory('${tmp.path}/open')..createSync();
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['0755', open.path]);
    }
    expect(promptFilesDir({'XDG_RUNTIME_DIR': open.path}, fallback), fallback);
    final private = Directory('${tmp.path}/private')..createSync();
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['0700', private.path]);
    }
    final link = Link('${tmp.path}/link');
    createTestLink('${tmp.path}/link', private.path);
    expect(promptFilesDir({'XDG_RUNTIME_DIR': link.path}, fallback), fallback);
    expect(
      promptFilesDir({'XDG_RUNTIME_DIR': private.path}, fallback),
      Platform.isWindows ? fallback : '${private.path}/maprisma/prompts',
    );
  });

  test('prompt folders that are links are refused; pruning never follows '
      'one (review 2.2.4 Medium 2)', () {
    final tmp = Directory.systemTemp.createTempSync('maprisma-prompt-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final elsewhere = Directory('${tmp.path}/elsewhere')..createSync();
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['0755', elsewhere.path]);
    }
    final old = File('${elsewhere.path}/notes.md')
      ..writeAsStringSync('mine')
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
    final folder = '${tmp.path}/prompts';
    createTestLink(folder, elsewhere.path);
    expect(
      () => writePromptFile('p', folder),
      throwsA(isA<FileSystemException>()),
    );
    // Trailing slash must not cause lstat to follow the symlink.
    expect(
      () => writePromptFile('p', '$folder/'),
      throwsA(isA<FileSystemException>()),
    );
    if (Platform.isWindows) {
      prunePromptFiles(folder);
      expect(old.existsSync(), isTrue);
      final nested = '$folder/nested';
      expect(
        () => writePromptFile('p', nested, posix: Posix()),
        throwsA(isA<FileSystemException>()),
      );
      expect(Directory('${elsewhere.path}/nested').existsSync(), isFalse);
      final real = '${tmp.path}/real';
      final stale = File(writePromptFile('old', real))
        ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
      final other = File('$real/notes.md')
        ..writeAsStringSync('keep')
        ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
      final fresh = writePromptFile('new', '$real/', posix: Posix());
      expect(stale.existsSync(), isFalse);
      expect(other.readAsStringSync(), 'keep');
      expect(File(fresh).readAsStringSync(), 'new');
      return;
    }
    expect(
      () => pinPromptDir('$folder/', Posix()),
      throwsA(isA<FileSystemException>()),
    );
    prunePromptFiles(folder);
    prunePromptFiles('$folder/');
    expect(old.existsSync(), isTrue);
    expect(elsewhere.statSync().mode & 0x1ff, 0x1ed);
    // A real folder with trailing slash still works.
    final realTrail = Directory('${tmp.path}/real-trail')..createSync();
    final staleTrail = File('${realTrail.path}/stale.md')
      ..writeAsStringSync('stale')
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
    prunePromptFiles('${realTrail.path}/');
    expect(staleTrail.existsSync(), isFalse);
    final writtenTrail = writePromptFile('hello', '${realTrail.path}/');
    expect(File(writtenTrail).existsSync(), isTrue);
    // In a real folder: an old file's link is removed, its target is not.
    final real = Directory('${tmp.path}/real')..createSync();
    final linked = Link('${real.path}/old.md')..createSync(old.path);
    final kept = File('${real.path}/new.md')..writeAsStringSync('new');
    final stale = File('${real.path}/stale.md')
      ..writeAsStringSync('stale')
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
    prunePromptFiles(real.path);
    expect(old.existsSync(), isTrue);
    expect(linked.existsSync(), isTrue); // not a file of ours: left alone
    expect(kept.existsSync(), isTrue);
    expect(stale.existsSync(), isFalse);
    // writePromptFile prunes the pinned folder itself.
    stale
      ..writeAsStringSync('stale')
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
    final fresh = writePromptFile('new prompt', real.path, posix: Posix());
    expect(stale.existsSync(), isFalse);
    expect(File(fresh).existsSync(), isTrue);
    expect(real.statSync().mode & 0x1ff, 0x1c0);
  });

  test('a look-up without argv, or with a prompt file, is refused '
      '(review 2.2.4 Low 7)', () {
    expect(() => researchArgv([], '/bin/a', '/s'), throwsFormatException);
    for (final placeholder in promptFilePlaceholders) {
      expect(
        () => researchArgv(['a', placeholder], '/bin/a', '/s'),
        throwsFormatException,
      );
    }
  });
}
