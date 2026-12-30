import 'dart:convert';
import 'dart:io';
import 'support/test_link.dart';

import 'package:crypto/crypto.dart';

import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/system_help.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'support/private_access.dart';
import 'support/private_fixture.dart';

void main() {
  test('the command line only points to a private task file', () {
    final tmp = Directory.systemTemp.createTempSync('maprisma-task-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final env = {'XDG_CACHE_HOME': tmp.path};
    const prompt = 'Fix this: secret path /home/x/.ssh, then rm -rf build';
    final path = taskPromptPath(prompt, env, '/home/x');
    // Same prompt, same file: preview and apply agree.
    expect(taskPromptPath(prompt, env, '/home/x'), path);
    expect(p.dirname(path), p.join(tmp.path, 'maprisma', 'tasks'));
    final line = taskInstruction(prompt, env, '/home/x');
    expect(line, contains(path));
    expect(line, isNot(contains('secret')));
    expect(line, isNot(contains('rm -rf')));
    // Without XDG_CACHE_HOME: ~/.cache, inside the home the session starts in.
    expect(
      taskPromptPath(prompt, const {}, '/home/x'),
      startsWith(
        p.join('/home/x', '.cache', 'maprisma', 'tasks') + p.separator,
      ),
    );
    writeTaskPrompt(prompt, env, '/home/x');
    final file = File(path);
    expect(file.readAsStringSync(), prompt);
    expectPrivateAccess(path, 0x180);
    expectPrivateAccess(p.dirname(path), 0x1c0);
    // Written again (a second start): still one private file.
    writeTaskPrompt(prompt, env, '/home/x');
    expect(Directory(p.dirname(path)).listSync(), hasLength(1));
  });

  test('a task tab gets only the file or the sentence naming it; old task '
      'files are removed', () {
    final tmp = Directory.systemTemp.createTempSync('maprisma-task-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final bin = Directory(p.join(tmp.path, 'bin'))..createSync();
    File('${bin.path}/x')
      ..writeAsStringSync('#!/bin/sh\n')
      ..setLastModifiedSync(DateTime.now());
    if (!Platform.isWindows) {
      Process.runSync('chmod', ['0700', '${bin.path}/x']);
    }
    final env = {'XDG_CACHE_HOME': tmp.path, 'PATH': bin.path};
    const prompt = 'Fix this: secret path /home/x/.ssh';
    final path = taskPromptPath(prompt, env, '/home/x');
    for (final (placeholder, expected) in [
      ('{prompt_file}', path),
      ('{prompt_file_instruction}', taskInstruction(prompt, env, '/home/x')),
      // An add-on signed before 2.2.4: {prompt} means the sentence too.
      ('{prompt}', taskInstruction(prompt, env, '/home/x')),
    ]) {
      final adapter = Adapter({
        'command': 'x',
        'name': 'X',
        'task': {
          'argv': ['x', '-i', placeholder],
        },
        'closed': {
          'task': ['--ask'],
        },
      });
      final argv = taskArgv(adapter, 'x', prompt, env, '/home/x')!;
      expect(argv.first, p.join(bin.path, 'x'));
      expect(argv, containsAllInOrder(['--ask', '-i', expected]));
      expect(argv.join(' '), isNot(contains('secret')));
    }
    expect(
      taskInstruction(prompt, env, '/home/x'),
      'Your task is in $path. Read that file and follow it.',
    );
    // A day-old task file goes when the next task is written.
    Directory(p.dirname(path)).createSync(recursive: true);
    final old = writePrivateFixture(
      taskPromptPath('old task', env, '/home/x'),
      'old task',
    )..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
    writeTaskPrompt(prompt, env, '/home/x');
    expect(old.existsSync(), isFalse);
    expect(File(path).existsSync(), isTrue);
  });

  test('task files: never through a linked folder, NULs dropped, a name '
      'no one can work out from the prompt (review 2.2.4 Medium 2, Low 8)', () {
    final tmp = Directory.systemTemp.createTempSync('maprisma-task-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final env = {'XDG_CACHE_HOME': tmp.path};
    const prompt = 'a task\x00 with a NUL';
    // Not the bare sha256 of the prompt any more.
    final path = taskPromptPath(prompt, env, '/home/x');
    final bare = sha256.convert(utf8.encode(prompt)).toString();
    expect(bare, isNot(startsWith(p.basenameWithoutExtension(path))));
    expect(taskPromptPath(prompt, env, '/home/x'), path); // preview = apply
    writeTaskPrompt(prompt, env, '/home/x');
    expect(File(path).readAsStringSync(), 'a task with a NUL');
    // A tasks folder that is a link to another folder of ours: refused, and
    // that folder is neither made 0700 nor pruned.
    final env2 = {'XDG_CACHE_HOME': '${tmp.path}/other'};
    final target = Directory('${tmp.path}/target')..createSync();
    if (!Platform.isWindows) Process.runSync('chmod', ['0755', target.path]);
    final old = File('${target.path}/old.md')
      ..writeAsStringSync('mine')
      ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 3)));
    Directory('${tmp.path}/other/maprisma').createSync(recursive: true);
    createTestLink('${tmp.path}/other/maprisma/tasks', target.path);
    expect(
      () => writeTaskPrompt('x', env2, '/home/x'),
      throwsA(isA<FileSystemException>()),
    );
    expect(old.existsSync(), isTrue);
    if (!Platform.isWindows) expect(target.statSync().mode & 0x1ff, 0x1ed);
  });
}
