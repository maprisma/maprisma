import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/existing_ai.dart' as existing;
import 'package:maprisma_core/src/model_hub.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/system_map_cache.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'support/test_link.dart';

void main() {
  if (!Platform.isWindows) return;
  late Directory home;
  setUp(() {
    home = Directory.systemTemp.createTempSync('model discovery ');
    addTearDown(() => home.deleteSync(recursive: true));
  });
  test(
    'real refresh worker discovers local GGUF and reloads private cache',
    () async {
      final folder = Directory(
        p.join(home.path, '.lmstudio', 'models', 'sample', 'model folder'),
      )..createSync(recursive: true);
      final model = File(p.join(folder.path, 'fixture.gguf'))
        ..writeAsStringSync('sample');
      final cache = p.join(home.path, 'cache', 'system-map.json');
      final command = defaultWorkerCommand({});
      final child = await Process.start(
        command.first,
        command.skip(1).toList(),
        environment: {
          for (final key in ['HOME', 'USERPROFILE', 'APPDATA', 'LOCALAPPDATA'])
            key: home.path,
        },
      );
      final messages = child.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .map(jsonDecode)
          .toList();
      final errors = child.stderr.transform(utf8.decoder).join();
      child.stdin.writeln(
        jsonEncode({
          'operation': 'system.refresh',
          'params': {
            'cache': cache,
            'settings_path': p.join(home.path, 'settings.json'),
            'search': true,
          },
        }),
      );
      await child.stdin.close();
      expect(await child.exitCode, 0, reason: await errors);
      final reply = (await messages).last;
      expect(reply['type'], 'result', reason: '$reply');
      final result = reply['result'] as Map<String, dynamic>;
      expect(result['search_done'], true);
      expect(result['nodes'].first['detail'], contains('Windows'));
      final row = (result['records'] as List).singleWhere(
        (r) => r['path'] == folder.path,
      );
      existing.validate(row as Map);
      saveMapCache(cache, Posix(), result);
      expect(loadMapCache(cache, Posix())['search_done'], true);
      final settings = p.join(home.path, 'config', 'settings.json');
      final config = ConfigFiles(Posix(), home.path);
      final plan = existing.buildPlan(row, null, settings, home.path, config);
      config.apply(plan, p.join(home.path, 'backups'));
      expect(jsonDecode(config.read(settings))['model_folders'], [folder.path]);
      expect(existing.statOf(settings)!.mtimeNs, greaterThan(0));
      model.writeAsStringSync('replacement');
      expect(() => existing.validate(row), throwsFormatException);
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
  test('directory scan refuses a junction and its descendants', () {
    final root = home.createTempSync('scan');
    final other = home.createTempSync('outside');
    File(p.join(other.path, 'hidden.gguf')).createSync();
    final link = p.join(root.path, 'alias');
    createTestLink(link, other.path);
    expect(existing.scan(root.path, (_, _) {})['records'], isEmpty);
    expect(() => existing.scan(link, (_, _) {}), throwsFormatException);
  });
  test(
    'native curl consumes config until EOF and honors output bounds',
    () async {
      final (out, ok) = await boundedOutput([
        'curl',
        '--disable',
        '--config',
        '-',
        '--version',
      ], stdin: utf8.encode('silent\n'));
      expect(ok, isTrue);
      expect(utf8.decode(out), contains('curl '));
      expect(
        (await boundedOutput(['curl', '--version'], maxBytes: 3)).$2,
        isFalse,
      );
      expect(
        (await boundedOutput(['curl', '--version'], timeout: Duration.zero)).$2,
        isFalse,
      );
      await expectLater(
        netFetch('http://example.invalid'),
        throwsA(isA<FetchError>()),
      );
    },
  );
  test('live Qwen3 metadata through Windows system curl', () async {
    final hub = ModelHub();
    final repos = await hub.search('Qwen3', limit: 5);
    expect(repos, isNotEmpty);
    final files = await hub.files(repos.first['id'] as String, vram: 1 << 40);
    expect(files.where((file) => file['recommended'] == true), hasLength(1));
  }, skip: Platform.environment['MAPRISMA_TEST_HUB'] != '1');
}
