import 'dart:io';
import 'support/test_link.dart';

import 'package:maprisma_core/src/installers.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:test/test.dart';
import 'support/private_access.dart';
import 'support/private_fixture.dart';

// HANCORE #14694 Medium 3: the installer writes its service and settings
// files only where none is or one with its owner line is; a file of the
// user's or another program's stops an install before anything is
// downloaded, and is never replaced.
void main() {
  late Directory home;
  late OllamaInstaller ollama;
  setUp(() {
    home = Directory.systemTemp.createTempSync('maprisma-owner-');
    ollama = OllamaInstaller(InstallHost(home.path, Posix()));
  });
  tearDown(() => home.deleteSync(recursive: true));

  File file(String path, String text) => writePrivateFixture(path, text);

  test('its files: the settings file and the user unit', () {
    expect(ollama.ownFiles, [
      '${home.path}/.config/ollama/server.env',
      '${home.path}/.config/systemd/user/ollama.service',
    ]);
    expect(
      ollama.ownerLine,
      startsWith('# Written by Maprisma for ollama: it replaces or removes'),
    );
  });

  test('owns: none, ours, or anything else', () {
    final unit = ollama.unitFile!;
    expect(ollama.owns(unit), isNull);
    file(unit, '[Unit]\nDescription=Mine\n');
    expect(ollama.owns(unit), isFalse);
    // The line further down, or another program's version of it, is not it.
    file(unit, '[Unit]\n${ollama.ownerLine}\n');
    expect(ollama.owns(unit), isFalse);
    file(unit, '${ollama.ownerLine} \n');
    expect(ollama.owns(unit), isFalse);
    file(unit, '${ollama.ownerLine}\n[Unit]\n');
    expect(ollama.owns(unit), isTrue);
    // A link to a file of ours is not ours; neither is a folder.
    final elsewhere = file(
      '${home.path}/elsewhere.service',
      '${ollama.ownerLine}\n',
    );
    File(unit).deleteSync();
    if (!fixtureSymlink(unit, elsewhere.path)) return;
    expect(ollama.owns(unit), isFalse);
    Link(unit).deleteSync();
    Directory(unit).createSync();
    expect(ollama.owns(unit), isFalse);
  });

  test('writeOwn starts with the owner line and never replaces a foreign '
      'file', () {
    final env = ollama.envFile;
    ollama.writeOwn(env, 'OLLAMA_HOST=127.0.0.1:11434\n', 0x180);
    expect(
      File(env).readAsStringSync(),
      '${ollama.ownerLine}\nOLLAMA_HOST=127.0.0.1:11434\n',
    );
    expectPrivateAccess(env, 0x180);
    ollama.writeOwn(env, 'OLLAMA_HOST=127.0.0.1:11435\n', 0x180);
    expect(File(env).readAsStringSync(), contains('11435'));
    file(env, 'OLLAMA_HOST=0.0.0.0\n');
    expect(
      () => ollama.writeOwn(env, 'OLLAMA_HOST=127.0.0.1:11434\n', 0x180),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('was not written by Maprisma'),
        ),
      ),
    );
    expect(File(env).readAsStringSync(), 'OLLAMA_HOST=0.0.0.0\n');
  });

  test("invalid service text is refused before writing", () {
    expect(
      () => ollama.writeOwn(ollama.unitFile!, "ExecStart=bad%path"),
      throwsStateError,
    );
    expect(File(ollama.unitFile!).existsSync(), isFalse);
  });

  for (final which in ['unit', 'settings']) {
    test(
      'a foreign $which file stops an install before any download',
      () async {
        final path = which == 'unit' ? ollama.unitFile! : ollama.envFile;
        file(path, 'theirs\n');
        final folder = '${home.path}/.local/share/maprisma/ollama';
        final progress = <String>[];
        await expectLater(
          ollama.install(
            folder,
            '$folder/models',
            true,
            true,
            Gpu(),
            Release(
              'v1.0.0',
              [('ollama-linux-amd64.tar.zst', 'https://example.invalid/o', 10)],
              {'ollama-linux-amd64.tar.zst': 'a' * 64},
            ),
            (_, text) => progress.add(text),
          ),
          throwsA(isA<StateError>()),
        );
        expect(progress, isEmpty);
        expect(Directory(folder).existsSync(), isFalse);
        expect(File(path).readAsStringSync(), 'theirs\n');
      },
    );
  }
}
