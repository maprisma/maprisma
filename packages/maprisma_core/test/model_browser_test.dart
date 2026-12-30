import 'dart:io';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/model_capacity.dart';
import 'package:maprisma_core/src/model_hub.dart';
import 'package:maprisma_core/src/provider_ops.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:test/test.dart';

void main() {
  late Directory root;
  late ScanFiles files;
  late ProviderScans scans;

  setUp(() {
    root = Directory.systemTemp.createTempSync('model-capacity-');
    files = ScanFiles(
      AppIdentity(
        environment: {
          'HOME': root.path,
          'MAPRISMA_SCAN_PROC': root.path,
          'MAPRISMA_SCAN_GPU': root.path,
        },
      ),
    );
    scans = ProviderScans(files);
  });
  tearDown(() => root.deleteSync(recursive: true));

  Map<String, dynamic> file(String path, [int size = 10]) => {
    'type': 'file',
    'path': path,
    'size': size,
  };

  Future<Map<String, dynamic>> browse(List<Map<String, dynamic>> rows) async {
    var requests = 0;
    final result = await ProviderOps(files, scans).execute(
      'models.files',
      {'repo': 'owner/model'},
      hub: ModelHub(
        jsonList: (url) async {
          expect(
            url,
            'https://huggingface.co/api/models/owner/model/tree/main?recursive=1',
          );
          requests++;
          return rows;
        },
      ),
    );
    expect(requests, 1);
    return result;
  }

  test('exclude catalog sidecars without hiding integrated models', () async {
    final result = await browse([
      file('imatrix_unsloth.gguf'),
      file('MTP/mtp-Qwen3.8-27B-Q4_0.gguf'),
      file('mtp-Qwen-Q4_0.gguf'),
      file('mtp/Qwen-Q4_K_M.gguf'),
      file('mmproj-model-f16.gguf'),
      file('ggml-vocab-llama.gguf'),
      file('Qwen-MTP-Q4_K_M.gguf'),
      file('Chat-imatrix-Q5_K_M.gguf'),
    ]);
    expect(
      [for (final row in result['files']) row['name']],
      ['Qwen-MTP-Q4_K_M', 'Chat-imatrix-Q5_K_M'],
    );
  });

  test(
    'preserves complete shard sets, rejects missing, duplicate and mixed parts',
    () async {
      final result = await browse([
        file('a-00002-of-00002.gguf'),
        file('a-00001-of-00002.gguf'),
        file('b-00002-of-00002.gguf'),
        file('c-00001-of-00002.gguf'),
        file('c-00001-of-00002.gguf'),
        file('d.gguf'),
        file('d-00001-of-00001.gguf'),
        file('folder/e-Q8_0.gguf'),
        file('f-Q4_K_M.gguf'),
        file('g-Q4_K_M.gguf'),
      ]);
      final byName = {for (final row in result['files']) row['name']: row};
      expect(byName['a']['download_issue'], isNull);
      expect(byName['a']['pull_issue'], 'split');
      expect(byName['a']['size'], 20);
      expect(byName['a']['paths'], [
        'a-00001-of-00002.gguf',
        'a-00002-of-00002.gguf',
      ]);
      for (final name in ['b', 'c', 'd']) {
        expect(byName[name]['download_issue'], 'incomplete');
      }
      expect(byName['e-Q8_0']['pull_issue'], 'folder');
      expect(byName['f-Q4_K_M']['pull_issue'], 'tag');
      expect(byName['g-Q4_K_M']['pull_issue'], 'tag');
    },
  );

  test(
    'duplicate basename beyond the display limit blocks the visible file',
    () async {
      final result = await browse([
        file('a/m-Q4_K_M.gguf'),
        for (var i = 1; i < 100; i++) file('m$i.gguf'),
        file('b/m-Q4_K_M.gguf', 100),
      ]);
      expect(result['files'], hasLength(100));
      expect(result['files'][0]['download_issue'], 'ambiguous');
    },
  );

  test(
    'Linux reports available zero, chooses one GPU and skips unsafe recommendations',
    () async {
      expect(await modelCapacity(files, scans), isEmpty);
      File(
        '${root.path}/meminfo',
      ).writeAsStringSync('MemTotal: 4096 kB\nMemAvailable: 0 kB\n');
      for (var card = 1; card <= 2; card++) {
        File('${root.path}/card$card/device/mem_info_vram_total')
          ..createSync(recursive: true)
          ..writeAsStringSync('${card * 500}');
      }
      final result = await browse([
        file('m-Q4_K_M-00001-of-00002.gguf'),
        file('m-Q5_K_M.gguf', 799),
        file('m-Q6_K.gguf', 800),
      ]);
      expect(result['hardware'], {
        'ram_total': 4194304,
        'ram_available': 0,
        'vram_total': 1000,
      });
      expect(result['files'][0]['recommended'], isFalse);
      expect(result['files'][1]['recommended'], isTrue);
      expect(result['files'][2]['fits'], isFalse);
    },
    skip: !Platform.isLinux,
  );

  test('native physical memory counters are measured in bytes', () async {
    final local = ScanFiles(
      AppIdentity(environment: {'MAPRISMA_SCAN_GPU': root.path}),
    );
    final facts = await modelCapacity(local, ProviderScans(local));
    expect(facts['ram_total'], greaterThan(1024 * 1024));
    expect(facts['ram_available'], inInclusiveRange(0, facts['ram_total']!));
  }, skip: !Platform.isLinux && !Platform.isWindows);
}
