import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:maprisma_core/src/draft_validation.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/ollama_probe.dart';
import 'package:maprisma_core/src/provider_config.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:test/test.dart';
import 'support/provider_config_fixture.dart';

void main() {
  const size = 'OLLAMA_CONTEXT_LENGTH',
      cache = 'OLLAMA_KV_CACHE_TYPE',
      flash = 'OLLAMA_FLASH_ATTENTION',
      parallel = 'OLLAMA_NUM_PARALLEL',
      loaded = 'OLLAMA_MAX_LOADED_MODELS';
  const base = {
    'key': 'ollama',
    'model': 'owner/model:tag',
    'values': {size: 8192},
    'compare': true,
  };
  test('only explicit local tags and known tuning fields', () {
    expect(validDraftRequest(base), Platform.isLinux);
    for (final extra in [
      for (final name in [
        '',
        'x',
        'x/../../a:t',
        'x:/etc',
        ':tag',
        'bad:\n',
        'owner/item:v:4',
        'bad/*:tag',
        'x/a/b:v',
      ])
        {'model': name},
      {
        'values': {'OLLAMA_HOST': '127.0.0.1'},
      },
      {
        'values': {'OLLAMA_MODELS': '/other'},
      },
      {
        'values': {'ctx-size': 8192},
      },
      {'compare': 'true'},
    ]) {
      expect(validDraftRequest({...base, ...extra}), isFalse);
    }
  });
  test(
    'saved global context must be known, overrides affect the private server only',
    () {
      final facts = configFixture(key: 'ollama');
      final fields = <String, dynamic>{parallel: 1, loaded: 1};
      facts['settings'] = {'*': fields};
      facts['configured'] = {'*': fields.keys.toList()};
      final cfg = ConfigMath(facts, 'model');
      expect(() => ollamaOptions(cfg, {}), throwsFormatException);
      expect(ollamaOptions(cfg, {size: 2048}), {
        size: '2048',
        parallel: '1',
        loaded: '1',
      });
      fields[size] = 4096;
      facts['configured'] = {'*': fields.keys.toList()};
      expect(ollamaOptions(cfg, {})[size], '4096');
      expect(ollamaOptions(cfg, {size: 16384, cache: 'q8_0', flash: '1'}), {
        size: '16384',
        parallel: '1',
        loaded: '1',
        cache: 'q8_0',
        flash: '1',
      });
      for (final edit in [
        {size: 2047},
        {size: 131073},
        {size: null},
        {size: '4096'},
        {parallel: 2},
        {loaded: 2},
        {cache: 'bad'},
        {flash: 'bad'},
        {cache: 'q4_0', flash: '0'},
        {'OLLAMA_HOST': 'invalid'},
      ]) {
        expect(() => ollamaOptions(cfg, edit), throwsFormatException);
      }
      expect(fields, {parallel: 1, loaded: 1, size: 4096});
    },
  );

  if (!Platform.isLinux) return;
  for (final legacy in [true, false]) {
    test('only the selected local layers are exposed, legacy=$legacy', () {
      final home = Directory.systemTemp.createTempSync('ollama-fixture-');
      addTearDown(() => home.deleteSync(recursive: true));
      final root = home.path;
      final files = ScanFiles(
        AppIdentity(environment: {'HOME': root, 'PATH': '$root/bin'}),
      );
      File write(String path, String content) => File('$root/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(content);
      final binary = write('bin/ollama', 'fixture');
      expect(Process.runSync('chmod', ['700', binary.path]).exitCode, 0);
      Map layer(String label) {
        final hash = sha256.convert(utf8.encode(label));
        write('blobs/sha256-$hash', label);
        return {
          'digest': 'sha256:$hash',
          'mediaType': 'application/vnd.ollama.image.$label',
          'size': label.length,
        };
      }

      final weights = layer('model');
      final doc = jsonEncode({
        'schemaVersion': 2,
        'config': layer('config'),
        'layers': [weights],
      });
      final digest = sha256.convert(utf8.encode(doc)).toString();
      const v1 = 'manifests/registry.ollama.ai/library/demo/latest',
          v2 = 'manifests-v2/ollama.com/library/demo/latest';
      if (legacy) {
        write(v1, doc);
      } else {
        write('blobs/sha256-$digest', doc);
        Link(
          '$root/$v2',
        ).createSync('../../../../blobs/sha256-$digest', recursive: true);
      }
      OllamaProbe read() => OllamaProbe(files, root, 'demo:latest');
      final first = read();
      expect(first.digest, digest);
      expect(first.mounts, isNot(contains('$root/blobs')));
      expect(first.mounts, isNot(contains('--bind')));
      final path = '$root/blobs/sha256-${sha256.convert(utf8.encode('model'))}';
      expect(first.mounts, contains(path));
      expect(read().identity, first.identity);
      write(legacy ? v2 : v1, doc);
      expect(read, throwsFormatException);
      File('$root/${legacy ? v2 : v1}').deleteSync();
      File(path).deleteSync();
      Link(path).createSync(write('another', 'model').path);
      expect(read, throwsFormatException);
    });
  }
}
