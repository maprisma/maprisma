import 'dart:io';
import 'support/test_link.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/agent_keys.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:test/test.dart';
import 'support/private_access.dart';
import 'support/private_fixture.dart';
import 'support/provider_helper.dart';

Adapter adapter(Map<String, dynamic> key) => Adapter({
  'command': 'fixture',
  'name': 'Fixture',
  'access': {'how': 'An API key', 'key': key},
});

void main() {
  const key = 'sk-test_0123456789abcdef';

  test(
    'Windows refuses oversized environment edits without changing the file',
    () {
      final home = Directory.systemTemp.createTempSync('maprisma-key-');
      addTearDown(() => home.deleteSync(recursive: true));
      final content = '#' * (64 * 1024);
      final file = writePrivateFixture('${home.path}/.env', content);
      expect(
        () => writeEnv(file.path, 'FIXTURE_API_KEY', key, Posix()),
        throwsA(isA<FileSystemException>()),
      );
      expect(file.readAsStringSync(), content);
    },
    testOn: 'windows',
  );

  test('a key goes into the .env file the agent reads, owner-only', () async {
    final home = Directory.systemTemp.createTempSync('maprisma-key-');
    addTearDown(() => home.deleteSync(recursive: true));
    final file = File('${home.path}/.fixture/.env');
    file.parent.createSync();
    writePrivateFixture(
      file.path,
      'KEEP=1\nexport FIXTURE_API_KEY=old\n# a comment\n',
    );
    final result = await storeKey(
      {'key': ' $key '},
      adapter({'var': 'FIXTURE_API_KEY', 'env_file': '~/.fixture/.env'}),
      home.path,
      const {},
    );
    expect(result, {'ok': true, 'message': ''});
    expect(
      file.readAsStringSync(),
      'KEEP=1\n# a comment\nFIXTURE_API_KEY=$key\n',
    );
    expectPrivateAccess(file.path, 0x180);
  });

  test('a linked environment path never writes through to its target', () {
    final home = Directory.systemTemp.createTempSync('maprisma-key-');
    addTearDown(() => home.deleteSync(recursive: true));
    final target = File('${home.path}/elsewhere')
      ..writeAsStringSync('SECRET=keep\n');
    if (Platform.isWindows) {
      final linked = '${home.path}/link.env';
      createTestLink(linked, home.createTempSync('junction').path);
      expect(
        () => writeEnv(linked, 'FIXTURE_API_KEY', key, Posix()),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        () => writeEnv('$linked/.env', 'FIXTURE_API_KEY', key, Posix()),
        throwsA(isA<FileSystemException>()),
      );
      expect(Directory(linked).listSync(), isEmpty);
      return;
    }
    Link('${home.path}/link.env').createSync(target.path);
    writeEnv('${home.path}/link.env', 'FIXTURE_API_KEY', key, Posix());
    expect(target.readAsStringSync(), 'SECRET=keep\n');
    expect(FileSystemEntity.isLinkSync('${home.path}/link.env'), isFalse);
    expect(
      File('${home.path}/link.env').readAsStringSync(),
      'FIXTURE_API_KEY=$key\n',
    );
  });

  test('a new folder for the .env file is private', () async {
    final home = Directory.systemTemp.createTempSync('maprisma-key-');
    addTearDown(() => home.deleteSync(recursive: true));
    await storeKey(
      {'key': key},
      adapter({'var': 'FIXTURE_API_KEY', 'env_file': '~/.new/deeper/.env'}),
      home.path,
      const {},
    );
    expectPrivateAccess('${home.path}/.new', 0x1c0);
    expectPrivateAccess('${home.path}/.new/deeper', 0x1c0);
  });

  test(
    "the agent's own command gets the key on stdin; its answer hides it",
    () async {
      final home = Directory.systemTemp.createTempSync('maprisma-key-');
      addTearDown(() => home.deleteSync(recursive: true));
      final File script;
      if (Platform.isWindows) {
        await buildProviderHelper(
          home,
          'fixture-login',
          sourceName: 'private_worker_helper.dart',
        );
        script = File('${home.path}/fixture-login.exe');
      } else {
        script = File('${home.path}/fixture-login')
          ..writeAsStringSync(
            '#!/bin/sh\nread k\necho "\${CLAUDECODE:-none} \$*" > "\$0.seen"\necho "stored \$k for you"\n',
          );
        Process.runSync('chmod', ['700', script.path]);
      }
      final result = await storeKey(
        {'key': key},
        adapter({
          'var': 'FIXTURE_API_KEY',
          'stdin': [script.path, 'login', '--with-api-key'],
        }),
        home.path,
        {
          ...helperEnvironment(home),
          if (Platform.isWindows) 'ClaudeCode': '1' else 'CLAUDECODE': '1',
        },
      );
      expect(result['ok'], isTrue);
      expect(result['message'], 'stored … for you');
      // Without the agent-session variables, with its own words only.
      expect(
        File('${script.path}.seen').readAsStringSync(),
        'none login --with-api-key\n',
      );
      expect(result.toString(), isNot(contains(key)));
    },
  );

  test(
    'keys of the wrong shape and agents without a key step are refused',
    () async {
      final step = adapter({'var': 'FIXTURE_API_KEY', 'env_file': '~/.env'});
      expect(
        () => storeKey({'key': 'short'}, step, '/tmp', const {}),
        throwsFormatException,
      );
      expect(
        () => storeKey({'key': 'has space in it'}, step, '/tmp', const {}),
        throwsFormatException,
      );
      expect(
        () => storeKey({'key': key}, adapter({'var': 'X'}), '/tmp', const {}),
        throwsFormatException,
      );
      expect(
        () => storeKey(
          {'key': key},
          adapter({'var': 'FIXTURE_API_KEY', 'env_file': '/etc/env'}),
          '/tmp',
          const {},
        ),
        throwsFormatException,
      );
    },
  );

  test('a preview is used once and must still describe the same step', () {
    var n = 0;
    final keys = AgentKeys(() => 'token${n++}');
    final step = adapter({
      'var': 'FIXTURE_API_KEY',
      'url': 'https://example.org/keys',
      'env_file': '~/.env',
    });
    final preview = keys.preview({'command': 'fixture'}, step, true, 'Fixture');
    expect(preview, {
      'preview': 'token0',
      'name': 'Fixture',
      'variable': 'FIXTURE_API_KEY',
      'url': 'https://example.org/keys',
      'stores': 'file',
      'command': '',
      'file': '~/.env',
    });
    expect(
      () => keys.preview({'command': 'fixture'}, step, false, 'Fixture'),
      throwsFormatException,
    );
    final changed = adapter({'var': 'OTHER_KEY', 'env_file': '~/.env'});
    expect(
      () => keys.apply({'preview': 'token0', 'key': key}, (_) => changed),
      throwsFormatException,
    );
    final again = keys.preview(
      {'command': 'fixture'},
      step,
      true,
      'Fixture',
    )['preview'];
    expect(keys.apply({'preview': again, 'key': key}, (_) => step), isNotEmpty);
    expect(
      () => keys.apply({'preview': again, 'key': key}, (_) => step),
      throwsFormatException,
    );
  });
}
