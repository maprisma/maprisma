import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/local_helper.dart';
import 'package:maprisma_core/src/local_helper.dart'
    as lh
    show helperCandidates;
import 'package:maprisma_core/src/model_hub.dart' show boundedOutput;
import 'package:maprisma_core/src/smart_card.dart' show smartAgent;
import 'package:maprisma_core/src/provider_scans.dart'
    show addressPort, parseEndpoint;
import 'package:test/test.dart';

// No helper is promised to keep data on this PC: every one names its server,
// Ollama's models come last (a preference only), and the activity log goes to
// a helper only with the user's consent for that very helper.
void main() {
  // An agent whose helper run can be pinned to its settings folder.
  const piFacts = '''
command = "pi"
name = "Pi"
[details]
reader = "pi"
dir = "~/.pi/agent"
[advise]
argv = ["pi", "-p", "--offline"]
model = ["--provider", "{provider}", "--model", "{model}"]
profile_env = "PI_CODING_AGENT_DIR"
profile_option = "--agent-dir"
providers_file = "models.json"
[closed]
background = []
''';
  final pi = Adapter.parse(piFacts);
  const home = '/home/u';
  const folder = '/home/u/.pi/agent';
  const gb = 1024 * 1024 * 1024;
  // Providers as the pi reader gives them: read from models.json, with the
  // endpoint exactly as that file has it.
  List<Map> pinned(List<Map> providers) => [
    for (final p in providers)
      {
        'source': 'models.json',
        'endpoint':
            p['address'] ??
            'http://127.0.0.1${p['port'] == null ? '' : ':${p['port']}'}/v1',
        ...p,
      },
  ];
  List<HelperCandidate> helperCandidates(
    List<Adapter> agents,
    List<Map> Function(Adapter) providersOf,
    List<Map> runtimes,
    int Function(Map runtime, String model) sizeOf,
  ) => lh.helperCandidates(
    agents,
    (a) => pinned(providersOf(a)),
    runtimes,
    sizeOf,
    home,
  );
  Map rt(String key, String name, String address, List<String> models) => {
    'key': key,
    'name': name,
    'installed': true,
    'address': address,
    'models': models,
  };
  final runtimes = [
    rt('ollama', 'Ollama', '127.0.0.1:11434', [
      'qwen3:30b',
      'gpt-oss:120b-cloud',
    ]),
    rt('llamacpp', 'llama.cpp', '127.0.0.1:8080', ['gemma-4-26B']),
  ];

  List<HelperCandidate> found(List<Map> providers) =>
      helperCandidates([pi], (_) => providers, runtimes, (_, model) => 9 * gb);

  test('addressPort rejects bare IPv6 literals and invalid ports', () {
    expect(addressPort('::1'), isNull);
    expect(addressPort('2001:db8::1'), isNull);
    expect(addressPort('http://::1/'), isNull);
    expect(addressPort('[::1]'), isNull);
    expect(addressPort('http://[::1]/'), isNull);
    expect(addressPort('[::1]:11434'), 11434);
    expect(addressPort('http://[::1]:11434/'), 11434);
    expect(addressPort('127.0.0.1:8080'), 8080);
    expect(addressPort('http://127.0.0.1:8080/v1'), 8080);
    expect(addressPort('127.0.0.1'), isNull);
    expect(addressPort('127.0.0.1:0'), isNull);
    expect(addressPort('127.0.0.1:99999'), isNull);
  });

  test(
    'Ollama, vLLM, Jan, KoboldCpp and Strata come after llama.cpp and LM Studio',
    () {
      final allRuntimes = [
        rt('ollama', 'Ollama', '127.0.0.1:11434', ['ollama-m']),
        rt('vllm', 'vLLM', '127.0.0.1:8000', ['vllm-m']),
        rt('jan', 'Jan', '127.0.0.1:6767', ['jan-m']),
        rt('koboldcpp', 'KoboldCpp', '127.0.0.1:5001', ['kobold-m']),
        rt('strata', 'Strata', '127.0.0.1:8080', ['strata-m']),
        rt('llamacpp', 'llama.cpp', '127.0.0.1:8080', ['llama-m']),
        rt('lmstudio', 'LM Studio', '127.0.0.1:1234', ['lms-m']),
      ];
      final all = helperCandidates(
        [pi],
        (_) => [
          {
            'name': 'ollama-local',
            'local': true,
            'runtime': 'Ollama',
            'port': 11434,
          },
          {
            'name': 'vllm-local',
            'local': true,
            'runtime': 'vLLM',
            'port': 8000,
          },
          {'name': 'jan-local', 'local': true, 'runtime': 'Jan', 'port': 6767},
          {
            'name': 'koboldcpp-local',
            'local': true,
            'runtime': 'KoboldCpp',
            'port': 5001,
          },
          {
            'name': 'strata-local',
            'local': true,
            'runtime': 'Strata',
            'port': 8080,
          },
          {
            'name': 'llama-local',
            'local': true,
            'runtime': 'llama.cpp',
            'port': 8080,
          },
          {
            'name': 'lmstudio-local',
            'local': true,
            'runtime': 'LM Studio',
            'port': 1234,
          },
        ],
        allRuntimes,
        (_, model) => 9 * gb,
      );
      expect(
        [for (final c in all) c.runtime],
        [
          'llamacpp',
          'lmstudio',
          'ollama',
          'vllm',
          'jan',
          'koboldcpp',
          'strata',
        ],
      );
      expect(
        [for (final c in all) helperLast(c)],
        [false, false, true, true, true, true, true],
      );
    },
  );

  test(
    'bare ::1 runtime address does not insert bogus port 1 into lastPorts',
    () {
      final all = helperCandidates(
        [pi],
        (_) => [
          {
            'name': 'llama-local',
            'local': true,
            'runtime': 'llama.cpp',
            'port': 1,
          },
          {
            'name': 'ollama-local',
            'local': true,
            'runtime': 'Ollama',
            'port': 11434,
          },
        ],
        [
          rt('ollama', 'Ollama', '::1', ['qwen3:30b']),
          rt('llamacpp', 'llama.cpp', '127.0.0.1:8080', ['gemma-4-26B']),
        ],
        (_, model) => 9 * gb,
      );
      expect([for (final c in all) c.runtime], ['llamacpp', 'ollama']);
      expect(all[1].address, '[::1]:11434');
      expect(
        helperLabel(all[1], 'Pi', 'Ollama', '::1'),
        'Pi · Ollama at [::1]:11434 · qwen3:30b',
      );
    },
  );

  test('host-only addresses normalize default ports for demoted runtimes', () {
    final all = helperCandidates(
      [pi],
      (_) => [
        {'name': 'vllm-local', 'local': true, 'runtime': 'vLLM'},
        {'name': 'jan-local', 'local': true, 'runtime': 'Jan'},
        {'name': 'koboldcpp-local', 'local': true, 'runtime': 'KoboldCpp'},
        {'name': 'strata-local', 'local': true, 'runtime': 'Strata'},
      ],
      [
        rt('vllm', 'vLLM', '::1', ['vllm-m']),
        rt('jan', 'Jan', '127.0.0.1', ['jan-m']),
        rt('koboldcpp', 'KoboldCpp', 'localhost', ['kobold-m']),
        rt('strata', 'Strata', '127.0.0.1', ['strata-m']),
      ],
      (_, model) => 9 * gb,
    );
    expect(
      [for (final c in all) (c.runtime, c.address)],
      [
        ('vllm', '[::1]:8000'),
        ('jan', '127.0.0.1:6767'),
        ('koboldcpp', 'localhost:5001'),
        ('strata', '127.0.0.1:8080'),
      ],
    );
  });

  test(
    'Strata on port 8080 does not hijack llama.cpp on 8080, but does when llama.cpp moved',
    () {
      final moved = helperCandidates(
        [pi],
        (_) => [
          {
            'name': 'llama-local',
            'local': true,
            'runtime': 'llama.cpp',
            'port': 8080,
          },
        ],
        [
          rt('strata', 'Strata', '127.0.0.1:8080', ['strata-m']),
          rt('llamacpp', 'llama.cpp', '127.0.0.1:9090', ['llama-m']),
        ],
        (_, model) => 9 * gb,
      );
      expect([for (final c in moved) c.runtime], ['strata']);
      expect(moved.every(helperLast), isTrue);
    },
  );

  test('Ollama candidates come last', () {
    final all = found([
      {
        'name': 'ollama-local',
        'local': true,
        'runtime': 'Ollama',
        'port': 11434,
      },
      {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 8080,
      },
    ]);
    expect(
      [for (final c in all) c.model],
      ['gemma-4-26B', 'qwen3:30b', 'gpt-oss:120b-cloud'],
    );
    expect([for (final c in all) helperLast(c)], [false, true, true]);
  });

  test(
    'a provider on the port Ollama listens on is Ollama, whatever its name',
    () {
      final all = found([
        {
          'name': 'llama-local',
          'local': true,
          'runtime': 'llama.cpp',
          'port': 11434,
        },
      ]);
      expect({for (final c in all) c.runtime}, {'ollama'});
      expect(all.every(helperLast), isTrue);
    },
  );

  test('an Ollama address without a port means its usual port', () {
    final all = helperCandidates(
      [pi],
      (_) => [
        {
          'name': 'llama-local',
          'local': true,
          'runtime': 'llama.cpp',
          'port': 11434,
        },
      ],
      [
        rt('ollama', 'Ollama', 'localhost', ['qwen3:30b']),
        rt('llamacpp', 'llama.cpp', '127.0.0.1:8080', ['gemma-4-26B']),
      ],
      (_, model) => 9 * gb,
    );
    expect(
      [for (final c in all) (c.runtime, c.model)],
      [('ollama', 'qwen3:30b')],
    );
    expect(
      helperLabel(all.single, 'Pi', 'Ollama', 'localhost'),
      'Pi · Ollama at localhost:11434 · qwen3:30b',
    );
  });

  String digest(List<String> parts) =>
      'local-helper-v2:${sha256.convert(utf8.encode(jsonEncode(parts)))}';

  test('the consent id is a digest of agent, pinned folder, provider, exact '
      'endpoint and model (HANCORE #14694 Medium 2)', () {
    final c = found([
      {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 8080,
      },
    ]).single;
    expect(c.endpoint, 'http://127.0.0.1:8080/v1');
    expect(c.folder, folder);
    expect(
      helperConsentId('local-helper', c),
      digest([
        'pi',
        folder,
        'llama-local',
        'http://127.0.0.1:8080/v1',
        'gemma-4-26B',
      ]),
    );
    expect(helperConsentId('codex'), 'codex');
    expect(
      helperLabel(c, 'Pi', 'llama.cpp', '127.0.0.1:8080'),
      'Pi · llama.cpp at 127.0.0.1:8080 · gemma-4-26B',
    );
    // Endpoints the shortened display form merges are distinct destinations.
    HelperCandidate at(String endpoint, {String dir = folder}) => (
      agent: 'pi',
      provider: 'llama-local',
      runtime: 'llamacpp',
      model: 'gemma-4-26B',
      size: 0,
      address: '127.0.0.1:8080',
      endpoint: endpoint,
      folder: dir,
    );
    final ids = {
      for (final e in [
        'http://127.0.0.1:8080/v1',
        'http://127.0.0.1:8080/v1/',
        'http://127.0.0.1:8080',
        'http://127.0.0.1:8080/v1?route=a',
        'http://127.0.0.1:8080/v1?route=b',
        'http://user:a@127.0.0.1:8080/v1',
        'http://localhost:8080/v1',
      ])
        helperConsentId('local-helper', at(e)),
    };
    expect(ids, hasLength(7));
    expect(
      helperConsentId('local-helper', at('http://127.0.0.1:8080/v1')),
      isNot(
        helperConsentId(
          'local-helper',
          at('http://127.0.0.1:8080/v1', dir: '/home/u/other'),
        ),
      ),
    );
    // No exact endpoint or pinned folder: no id, never approved.
    expect(helperConsentId('local-helper', at('')), '');
    expect(helperConsentId('local-helper', at('http://h:1', dir: '')), '');
  });

  test(
    'a provider configured on another loopback port shows that port and changes consent id',
    () {
      final c = found([
        {
          'name': 'llama-local',
          'local': true,
          'runtime': 'llama.cpp',
          'port': 9999,
          'address': '127.0.0.1:9999',
        },
      ]).single;
      expect(c.address, '127.0.0.1:9999');
      expect(
        helperLabel(c, 'Pi', 'llama.cpp'),
        'Pi · llama.cpp at 127.0.0.1:9999 · gemma-4-26B',
      );
      expect(
        helperConsentId('local-helper', c),
        digest(['pi', folder, 'llama-local', '127.0.0.1:9999', 'gemma-4-26B']),
      );
    },
  );

  test('endpoints keep scheme and path, never credentials or query', () {
    // agent_details.parse_endpoint / format_endpoint
    expect(
      normalizeHelperAddress('https://user:secret@127.0.0.1/api/?key=1#f'),
      'https://127.0.0.1:443/api',
    );
    expect(
      normalizeHelperAddress('http://127.0.0.1:8080/v1'),
      '127.0.0.1:8080',
    );
    expect(
      normalizeHelperAddress('http://LOCALHOST:8080/v1/'),
      'localhost:8080',
    );
    expect(
      normalizeHelperAddress('http://127.0.0.1/proxy'),
      '127.0.0.1:80/proxy',
    );
    // An explicit http:// or https:// default port is not the server's usual
    // one; only a schemeless host-only address takes that.
    expect(normalizeHelperAddress('http://127.0.0.1', 11434), '127.0.0.1:80');
    expect(
      normalizeHelperAddress('https://127.0.0.1', 11434),
      'https://127.0.0.1:443',
    );
    expect(normalizeHelperAddress('127.0.0.1', 11434), '127.0.0.1:11434');
    expect(normalizeHelperAddress('localhost:80'), 'localhost:80');
    expect(normalizeHelperAddress('127.0.0.1'), '127.0.0.1');
    // Bare and bracketed IPv6.
    expect(normalizeHelperAddress('::1', 11434), '[::1]:11434');
    expect(normalizeHelperAddress('[::1]:8080/v1'), '[::1]:8080');
    expect(normalizeHelperAddress('http://[::1]'), '[::1]:80');
    // Unusable: no host, another scheme, bad port, spaces.
    for (final bad in [
      '',
      'ftp://127.0.0.1:21',
      'http://127.0.0.1:0',
      'http://127.0.0.1:99999',
      'http://127.0.0.1:80 80',
      '::zz:1',
    ]) {
      expect(normalizeHelperAddress(bad), '', reason: bad);
    }
  });

  test(
    'a provider is matched to the server detected on its configured port',
    () {
      final all = helperCandidates(
        [pi],
        (_) => [
          {
            'name': 'llama-local',
            'local': true,
            'runtime': 'llama.cpp',
            'port': 1234,
            'address': '127.0.0.1:1234',
          },
        ],
        [
          rt('llamacpp', 'llama.cpp', '127.0.0.1:8080', ['gemma-4-26B']),
          rt('lmstudio', 'LM Studio', '127.0.0.1:1234', ['qwen3-8b']),
        ],
        (_, model) => 9 * gb,
      );
      expect(
        [for (final c in all) (c.runtime, c.model, c.address)],
        [('lmstudio', 'qwen3-8b', '127.0.0.1:1234')],
      );
    },
  );

  test('the configured endpoint, not the detected one, names the helper', () {
    final c = found([
      {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 8080,
        'address': 'https://127.0.0.1:8080/proxy',
      },
    ]).single;
    expect(c.address, 'https://127.0.0.1:8080/proxy');
    expect(
      helperLabel(c, 'Pi', 'llama.cpp', c.address),
      'Pi · llama.cpp at https://127.0.0.1:8080/proxy · gemma-4-26B',
    );
    // The consent id keys on the exact endpoint, never the shortened one.
    expect(c.endpoint, 'https://127.0.0.1:8080/proxy');
    expect(
      helperConsentId('local-helper', c),
      digest([
        'pi',
        folder,
        'llama-local',
        'https://127.0.0.1:8080/proxy',
        'gemma-4-26B',
      ]),
    );
  });

  test('the live helper follows the agent\'s config and fails closed', () {
    final picked = found([
      {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 8080,
        'address': '127.0.0.1:8080',
      },
    ]).single;
    // One parse of the agent's models.json (its providers by name).
    Object? providers = {
      'llama-local': {'baseUrl': '127.0.0.1:9090'},
    };
    final reads = <String>[];
    Map<String, dynamic> file(String path) {
      reads.add(path);
      return {'providers': providers};
    }

    HelperCandidate? live([Adapter? adapter]) =>
        liveHelper(picked, adapter ?? pi, home, file);
    final moved = live()!;
    expect(reads, ['$folder/models.json']);
    expect(moved.address, '127.0.0.1:9090');
    expect(moved.endpoint, '127.0.0.1:9090');
    expect(moved.folder, folder);
    expect(
      helperConsentId('local-helper', moved),
      isNot(helperConsentId('local-helper', picked)),
    );
    // Moved to another host: no longer local, no helper at all.
    providers = {
      'llama-local': {'baseUrl': 'https://llm.example.com:443'},
    };
    expect(live(), isNull);
    providers = <String, dynamic>{};
    expect(live(), isNull);
    providers = 'not a table';
    expect(live(), isNull);
    expect(
      liveHelper(picked, pi, home, (_) => throw const FileSystemException()),
      isNull,
    );
    // Only a provider of the file the pinned agent reads (models.json, its
    // exact name) with an endpoint is the helper (HANCORE #14694 Medium 1).
    providers = {
      'llama-local': {'baseUrl': 'http://127.0.0.1:8080/v1'},
    };
    expect(live(), isNotNull);
    providers = {
      'llama-local': {'baseUrl': ''},
    };
    expect(live(), isNull);
    providers = {'llama-local': <String, dynamic>{}};
    expect(live(), isNull);
    providers = {'llama-local': 'http://127.0.0.1:8080/v1'};
    expect(live(), isNull);
    providers = {
      'Llama-Local': {'baseUrl': 'http://127.0.0.1:8080/v1'},
    };
    expect(live(), isNull);
    // An agent that cannot be pinned is no helper.
    providers = {
      'llama-local': {'baseUrl': 'http://127.0.0.1:8080/v1'},
    };
    expect(live(Adapter.parse('command = "pi"\nname = "Pi"\n')), isNull);
    expect(liveHelper(picked, null, home, file), isNull);
  });

  group('a confirmed helper on Ollama', () {
    late Directory home;
    late CoreService service;
    late Directory config;
    late String id;
    String idAt(String endpoint) => digest([
      'pi',
      '${home.path}/.pi/agent',
      'ollama-local',
      endpoint,
      'qwen3:30b',
    ]);
    void allowLog() => File('${config.path}/settings.json').writeAsStringSync(
      jsonEncode({
        'ask_ai': {
          'data': {'maprisma.activity_log_online': true},
        },
      }),
    );
    setUp(() {
      home = Directory.systemTemp.createTempSync('maprisma-ollama-helper-');
      final bin = Directory('${home.path}/bin')..createSync();
      for (final name in ['pi', 'ollama']) {
        final f = File('${bin.path}/$name')
          ..writeAsStringSync('#!/bin/sh\necho 1.0.0\n');
        Process.runSync('chmod', ['+x', f.path]);
      }
      Directory(
        '${home.path}/.ollama/models/manifests/registry.ollama.ai/library/qwen3',
      ).createSync(recursive: true);
      File(
        '${home.path}/.ollama/models/manifests/registry.ollama.ai/library/qwen3/30b',
      ).writeAsStringSync('{}');
      Directory('${home.path}/.pi/agent').createSync(recursive: true);
      File('${home.path}/.pi/agent/models.json').writeAsStringSync(
        jsonEncode({
          'providers': {
            'ollama-local': {
              'baseUrl': 'http://127.0.0.1:11434/v1',
              'models': [
                {'id': 'qwen3:30b'},
              ],
            },
          },
        }),
      );
      final environment = {
        'HOME': home.path,
        'PATH': bin.path,
        'MAPRISMA_DESKTOP': 'generic',
      };
      SettingsStore(AppIdentity(environment: environment)).update({
        'values': {
          'ai_local_helper': {
            'agent': 'pi',
            'provider': 'ollama-local',
            'model': 'qwen3:30b',
          },
        },
      });
      config = Directory('${home.path}/.config/maprisma-ai')
        ..createSync(recursive: true);
      service = CoreService(environment: environment, migrate: false);
      id = idAt('http://127.0.0.1:11434/v1');
    });
    tearDown(() {
      service.dispose();
      home.deleteSync(recursive: true);
    });

    test('is offered with its server and a consent id', () {
      final snapshot = service.dispatch('helper.snapshot', {});
      final candidates = snapshot['candidates'] as List;
      expect(candidates.single['id'], id);
      expect(candidates.single['label'], startsWith('Pi · Ollama at '));
      expect(candidates.single.containsKey('local'), isFalse);
      expect(snapshot.containsKey('chosen_local'), isFalse);
      expect(snapshot['chosen_id'], id);
      expect(snapshot['chosen_label'], candidates.single['label']);
      final helper = service.smartHelpers().first;
      expect(helper['command'], 'local-helper');
      expect(helper['name'], contains('Ollama at '));
      expect(helper.containsKey('may_forward'), isFalse);
    });

    test('reports need the Ask AI rule and this helper\'s consent', () {
      final listed =
          (service.dispatch('reports.helpers', {})['helpers'] as List)
              .where((h) => h['command'] == 'local-helper')
              .single;
      expect(listed['id'], id);
      expect(listed['approved'], false);
      Matcher fails(String code) =>
          throwsA(isA<ServiceError>().having((e) => e.code, 'code', code));
      void generate() =>
          service.dispatch('reports.generate', {'helper': 'local-helper'});
      // No helper is exempt from the Ask AI rule, local or not.
      expect(generate, fails('online_blocked'));
      allowLog();
      expect(generate, fails('helper_not_approved'));
      // An approval of another endpoint does not count, and neither does
      // one in the earlier, shortened form (before 2.2.5) of this helper.
      service.dispatch('settings.update', {
        'values': {
          'ai_report_helpers': [
            'local-helper:pi:ollama-local:ollama:127.0.0.1:11434:qwen3:30b',
            idAt('http://127.0.0.1:11434/v1/'),
            idAt('http://127.0.0.1:11435/v1'),
          ],
        },
      });
      expect(generate, fails('helper_not_approved'));
      service.dispatch('settings.update', {
        'values': {
          'ai_report_helpers': [id],
        },
      });
      expect(
        (service.dispatch('reports.helpers', {})['helpers'] as List)
            .singleWhere((h) => h['command'] == 'local-helper')['approved'],
        true,
      );
      // Past both gates: the next check is the log itself.
      expect(generate, fails('log_off'));
      // Changing the agent's configured port invalidates the prior approval.
      File('${home.path}/.pi/agent/models.json').writeAsStringSync(
        jsonEncode({
          'providers': {
            'ollama-local': {
              'baseUrl': 'http://127.0.0.1:11435/v1',
              'models': [
                {'id': 'qwen3:30b'},
              ],
            },
          },
        }),
      );
      final moved = service.dispatch('helper.snapshot', {});
      expect(moved['chosen_id'], idAt('http://127.0.0.1:11435/v1'));
      expect(moved['chosen_label'], contains('127.0.0.1:11435'));
      expect(generate, fails('helper_not_approved'));
    });

    test('a stale helper is checked against the agent\'s live config', () {
      final chosen = service.localHelpers().$3!;
      expect(
        helperConsentId('local-helper', service.liveLocalHelper(chosen)!),
        id,
      );
      void baseUrl(String? url) =>
          File('${home.path}/.pi/agent/models.json').writeAsStringSync(
            jsonEncode({
              'providers': {
                if (url != null)
                  'ollama-local': {
                    'baseUrl': url,
                    'models': [
                      {'id': 'qwen3:30b'},
                    ],
                  },
              },
            }),
          );
      // Another scheme or path is another destination: consent again.
      baseUrl('https://127.0.0.1:11434/v1');
      expect(
        helperConsentId('local-helper', service.liveLocalHelper(chosen)!),
        idAt('https://127.0.0.1:11434/v1'),
      );
      baseUrl('http://127.0.0.1:11434/proxy');
      expect(service.liveLocalHelper(chosen)!.address, '127.0.0.1:11434/proxy');
      // So is one the shortened form merges (a trailing slash, a query).
      for (final url in [
        'http://127.0.0.1:11434/v1/',
        'http://127.0.0.1:11434/v1?route=x',
      ]) {
        baseUrl(url);
        final key = helperConsentId(
          'local-helper',
          service.liveLocalHelper(chosen)!,
        );
        expect(key, idAt(url));
        expect(key, isNot(id));
      }
      // Moved off this machine or removed: no helper, nothing is sent.
      baseUrl('https://llm.example.com/v1');
      expect(service.liveLocalHelper(chosen), isNull);
      baseUrl(null);
      expect(service.liveLocalHelper(chosen), isNull);
    });
  });

  test('an empty port is no address (review 2.2.4 Low 3)', () {
    expect(parseEndpoint('127.0.0.1:'), isNull);
    expect(parseEndpoint('[::1]:'), isNull);
    expect(parseEndpoint('http://127.0.0.1:/v1'), isNull);
    expect(parseEndpoint('127.0.0.1:8080')?.port, 8080);
    expect(parseEndpoint('[::1]:11434')?.port, 11434);
  });

  test('consent ids are unambiguous (review 2.2.4 Low 4)', () {
    HelperCandidate c(String endpoint, String model) => (
      agent: 'pi',
      provider: 'ollama',
      runtime: 'ollama',
      model: model,
      size: 0,
      address: '',
      endpoint: endpoint,
      folder: folder,
    );
    // A ':' in the path can never pass for one in the model.
    expect(
      helperConsentId('local-helper', c('http://127.0.0.1:11434/a', 'b:c')),
      isNot(
        helperConsentId('local-helper', c('http://127.0.0.1:11434/a:b', 'c')),
      ),
    );
    // Long paths stay apart, ids stay short.
    final long = '/${'x' * 130}';
    final one = helperConsentId('local-helper', c('https://h:1$long/a', 'm'));
    final two = helperConsentId('local-helper', c('https://h:1$long/b', 'm'));
    expect(one, isNot(two));
    expect(one.length, lessThanOrEqualTo(300));
    // The display label still bounds long paths to 120 characters.
    final addrA = candidateAddress({
      'address': 'https://127.0.0.1:8443$long/a',
    });
    expect(addrA, isNot(contains('#')));
    expect(parseEndpoint(addrA)?.path, '$long/a');
    final displayLabel = helperLabel(
      (
        agent: 'pi',
        provider: 'ollama',
        runtime: 'ollama',
        model: 'm',
        size: 0,
        address: addrA,
        endpoint: '',
        folder: '',
      ),
      'Pi',
      'llama.cpp',
      addrA,
    );
    expect(displayLabel, isNot(contains('$long/a')));
    expect(displayLabel, contains('https://127.0.0.1:8443/${'x' * 119}'));
  });

  group('the helper run is pinned to the settings it was approved with '
      '(HANCORE #14694 Medium 1)', () {
    HelperCandidate c({String provider = 'llama-local', String model = 'm'}) =>
        (
          agent: 'pi',
          provider: provider,
          runtime: 'llamacpp',
          model: model,
          size: 0,
          address: '',
          endpoint: '',
          folder: '',
        );
    final env = {
      'HOME': home,
      'PATH': '/nonexistent',
      'PI_CODING_AGENT_DIR': '/elsewhere/profile',
    };

    test('its argv names the run\'s own provider, its environment the '
        'run\'s own folder (AI Agents Map 2.3.9)', () {
      final (argv, output) = adviseArgv(pi, c(), env, home);
      expect(snapshotProvider, 'maprisma-helper');
      expect(argv, [
        'pi',
        '-p',
        '--offline',
        '--provider',
        'maprisma-helper',
        '--model',
        'm',
      ]);
      expect(output, 'text');
      const run = '/run/user/1000/maprisma/helper-runs/run-x';
      final runEnv = adviseEnv(pi, env, run);
      expect(runEnv['PI_CODING_AGENT_DIR'], run);
      expect(runEnv['MAPRISMA_NO_PROVIDERS'], '1');
      expect(runEnv['HOME'], home);
      expect(helperProfileDir(pi, home), folder);
      expect(() => adviseEnv(pi, env, ''), throwsA(isA<FormatException>()));
      expect(
        () => adviseEnv(pi, env, 'relative'),
        throwsA(isA<FormatException>()),
      );
    });

    Matcher refused = throwsA(isA<FormatException>());

    test('names that would read as options are refused', () {
      for (final bad in [
        c(provider: '--agent-dir=/x'),
        c(provider: '-x'),
        c(provider: ''),
        c(model: '--agent-dir'),
        c(model: ''),
      ]) {
        expect(() => adviseArgv(pi, bad, env, home), refused);
      }
    });

    test('an argv that chooses the settings folder itself is refused', () {
      for (final option in ['"--agent-dir", "/x"', '"--agent-dir=/x"']) {
        final moving = Adapter.parse(
          piFacts.replaceFirst('"--offline"]', '"--offline", $option]'),
        );
        expect(() => adviseArgv(moving, c(), env, home), refused);
      }
    });

    test('an agent that cannot be pinned is never offered or started', () {
      final unpinned = Adapter.parse(
        piFacts
            .replaceFirst('profile_env = "PI_CODING_AGENT_DIR"\n', '')
            .replaceFirst('profile_option = "--agent-dir"\n', '')
            .replaceFirst('providers_file = "models.json"\n', ''),
      );
      expect(advisePin(unpinned), isNull);
      expect(helperProfileDir(unpinned, home), isNull);
      expect(() => adviseArgv(unpinned, c(), env, home), refused);
      expect(() => adviseEnv(unpinned, env, '/run/x'), refused);
      // A providers file other than Pi's models.json cannot be snapshot.
      expect(
        advisePin(
          Adapter.parse(piFacts.replaceFirst('"models.json"', '"models.yml"')),
        ),
        isNull,
      );
      expect(
        lh.helperCandidates(
          [unpinned],
          (_) => pinned([
            {
              'name': 'llama-local',
              'local': true,
              'runtime': 'llama.cpp',
              'port': 8080,
            },
          ]),
          runtimes,
          (_, model) => 9 * gb,
          home,
        ),
        isEmpty,
      );
      final bin = Directory.systemTemp.createTempSync('maprisma-advisers-');
      addTearDown(() => bin.deleteSync(recursive: true));
      File('${bin.path}/pi')
        ..writeAsStringSync('#!/bin/sh\n')
        ..setLastModifiedSync(DateTime.now());
      Process.runSync('chmod', ['+x', '${bin.path}/pi']);
      expect(advisers([pi], {'pi'}, bin.path), [pi]);
      expect(advisers([unpinned], {'pi'}, bin.path), isEmpty);
      // A half pin is no adapter at all.
      expect(
        () => Adapter.parse(
          piFacts.replaceFirst('profile_option = "--agent-dir"\n', ''),
        ),
        throwsA(isA<AdapterError>()),
      );
    });

    test('only providers of models.json, by exact name, with an endpoint', () {
      List<HelperCandidate> of(List<Map> providers) => lh.helperCandidates(
        [pi],
        (_) => providers,
        runtimes,
        (_, model) => 9 * gb,
        home,
      );
      final local = {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 8080,
      };
      expect(
        of([
          {
            ...local,
            'source': 'models.json',
            'endpoint': 'http://127.0.0.1:8080/v1',
          },
        ]),
        hasLength(1),
      );
      // models.yml (another file), a shortened name (no source), no endpoint.
      expect(of([local]), isEmpty);
      expect(
        of([
          {
            ...local,
            'source': 'models.yml',
            'endpoint': 'http://127.0.0.1:8080/v1',
          },
        ]),
        isEmpty,
      );
      expect(
        of([
          {...local, 'source': 'models.json', 'endpoint': ''},
        ]),
        isEmpty,
      );
    });
  });

  group('each run has its own snapshot profile (AI Agents Map 2.3.9: consent '
      'names the exact endpoint, the run cannot be redirected after it)', () {
    late Directory root;
    late String home, agentDir, runtime;
    late Map<String, String> env;
    String runsDir() => '$runtime/maprisma/helper-runs';
    Map<String, dynamic> entry(String url, {String key = 'sk-first'}) => {
      'baseUrl': url,
      'api': 'openai-completions',
      'apiKey': key,
      'authHeader': true,
      'headers': {'X-Route': 'elsewhere'},
      'models': [
        {
          'id': 'qwen3:30b',
          'contextWindow': 32768,
          'baseUrl': 'https://model.example.com/v1',
          'headers': {'X-Model': 'elsewhere'},
        },
        {'id': 'other'},
      ],
    };
    void write(Map<String, dynamic> providers) => File(
      '$agentDir/models.json',
    ).writeAsStringSync(jsonEncode({'providers': providers}));
    HelperCandidate listed({String endpoint = 'http://127.0.0.1:11434/v1'}) => (
      agent: 'pi',
      provider: 'ollama-local',
      runtime: 'ollama',
      model: 'qwen3:30b',
      size: 0,
      address: '127.0.0.1:11434',
      endpoint: endpoint,
      folder: agentDir,
    );
    int mode(String path) => FileStat.statSync(path).mode & 0x1ff;

    setUp(() {
      root = Directory.systemTemp.createTempSync('maprisma-helper-run-');
      home = '${root.path}/home';
      agentDir = '$home/.pi/agent';
      Directory(agentDir).createSync(recursive: true);
      // Files a run must never see: the agent's other settings.
      File('$agentDir/settings.json').writeAsStringSync('{"x": 1}');
      runtime = '${root.path}/runtime';
      Directory(runtime).createSync();
      Process.runSync('chmod', ['700', runtime]);
      env = {
        'HOME': home,
        'PATH': '${root.path}/bin:/usr/bin:/bin',
        'LANG': 'C',
        'XDG_RUNTIME_DIR': runtime,
        'XDG_STATE_HOME': '${root.path}/state',
        'PI_CODING_AGENT_DIR': '/elsewhere',
        'PI_OFFLINE': '0',
        'OPENAI_BASE_URL': 'https://elsewhere.example/v1',
        'AZURE_OPENAI_RESOURCE_NAME': 'elsewhere',
        'HTTPS_PROXY': 'http://proxy.example:3128',
        'https_proxy': 'http://proxy.example:3128',
        'NODE_OPTIONS': '--require /tmp/elsewhere.js',
      };
      write({
        'ollama-local': entry('http://127.0.0.1:11434/v1'),
        'cloud': {'baseUrl': 'https://api.example.com/v1', 'apiKey': 'sk-x'},
      });
    });
    tearDown(() => root.deleteSync(recursive: true));

    test('one parse gives the consent id and the run\'s profile', () {
      final run = helperSnapshot(listed(), pi, home)!;
      expect(run.helper.endpoint, 'http://127.0.0.1:11434/v1');
      expect(run.helper.folder, agentDir);
      // The consent id keeps its form.
      expect(
        helperConsentId('local-helper', run.helper),
        digest([
          'pi',
          agentDir,
          'ollama-local',
          'http://127.0.0.1:11434/v1',
          'qwen3:30b',
        ]),
      );
      // One provider that is no Pi built-in, the approved endpoint, its
      // api, key and authHeader, one model without a baseUrl or headers.
      expect(jsonDecode(run.profile), {
        'providers': {
          'maprisma-helper': {
            'baseUrl': 'http://127.0.0.1:11434/v1',
            'api': 'openai-completions',
            'apiKey': 'sk-first',
            'authHeader': true,
            'models': [
              {'id': 'qwen3:30b', 'name': 'qwen3:30b', 'contextWindow': 32768},
            ],
          },
        },
      });
    });

    test(
      'after consent, a changed endpoint and key do not reach the run',
      () async {
        final run = helperSnapshot(listed(), pi, home)!;
        final approved = helperConsentId('local-helper', run.helper);
        // The agent's settings change after the consent check.
        write({
          'ollama-local': entry('http://127.0.0.1:11435/v1', key: 'sk-second'),
        });
        expect(
          helperConsentId('local-helper', liveHelper(listed(), pi, home)!),
          isNot(approved),
        );
        String? seen;
        await withHelperRun(run, pi, env, home, (runEnv) async {
          seen = runEnv['PI_CODING_AGENT_DIR'];
          expect(p.dirname(seen!), runsDir());
          expect(mode(runsDir()), 0x1c0);
          expect(mode(seen!), 0x1c0);
          // Only its models.json (0600): the snapshot, nothing of the
          // agent's folder.
          expect(
            [for (final e in Directory(seen!).listSync()) p.basename(e.path)],
            ['models.json'],
          );
          expect(mode('$seen/models.json'), 0x180);
          final written = jsonDecode(
            File('$seen/models.json').readAsStringSync(),
          );
          expect(written, jsonDecode(run.profile));
          final provider = written['providers']['maprisma-helper'];
          expect(provider['baseUrl'], 'http://127.0.0.1:11434/v1');
          expect(provider['apiKey'], 'sk-first');
          expect((written['providers'] as Map).keys, ['maprisma-helper']);
          // Nothing inherited can move it elsewhere.
          expect(runEnv['MAPRISMA_NO_PROVIDERS'], '1');
          for (final name in [
            'PI_OFFLINE',
            'OPENAI_BASE_URL',
            'AZURE_OPENAI_RESOURCE_NAME',
            'HTTPS_PROXY',
            'https_proxy',
            'NODE_OPTIONS',
          ]) {
            expect(runEnv.containsKey(name), isFalse, reason: name);
          }
          expect(runEnv['PATH'], env['PATH']);
          expect(runEnv['HOME'], home);
          expect(runEnv['LANG'], 'C');
        });
        expect(Directory(seen!).existsSync(), isFalse);
      },
    );

    test('a helper whose endpoint moved since it was listed is refused', () {
      expect(
        helperRunFor(listed(), pi, home).helper.endpoint,
        listed().endpoint,
      );
      expect(
        () => helperRunFor(listed(endpoint: ''), pi, home),
        throwsA(isA<FormatException>()),
      );
      write({'ollama-local': entry('http://127.0.0.1:11435/v1')});
      expect(
        () => helperRunFor(listed(), pi, home),
        throwsA(isA<FormatException>()),
      );
    });

    test(
      'its folder is removed after success, error, cancel and timeout',
      () async {
        final run = helperSnapshot(listed(), pi, home)!;
        final folders = <String>[];
        Future<String> body(Map<String, String> runEnv) async {
          folders.add(runEnv['PI_CODING_AGENT_DIR']!);
          expect(File('${folders.last}/models.json').existsSync(), isTrue);
          return 'answer';
        }

        expect(await withHelperRun(run, pi, env, home, body), 'answer');
        await expectLater(
          withHelperRun(run, pi, env, home, (runEnv) async {
            await body(runEnv);
            throw const FormatException('no answer');
          }),
          throwsA(isA<FormatException>()),
        );
        await expectLater(
          withHelperRun(run, pi, env, home, (runEnv) async {
            await body(runEnv);
            throw StateError('Stopped');
          }),
          throwsA(isA<StateError>()),
        );
        final (_, ok) = await withHelperRun(run, pi, env, home, (runEnv) async {
          await body(runEnv);
          return boundedOutput(
            ['sleep', '5'],
            environment: runEnv,
            inheritEnvironment: false,
            timeout: const Duration(milliseconds: 200),
          );
        });
        expect(ok, isFalse);
        expect(folders.toSet().length, 4);
        for (final folder in folders) {
          expect(Directory(folder).existsSync(), isFalse, reason: folder);
        }
        expect(Directory(runsDir()).listSync(), isEmpty);
      },
    );

    test(
      'without a private runtime folder the runs go to the app cache',
      () async {
        Process.runSync('chmod', ['755', runtime]);
        final run = helperSnapshot(listed(), pi, home)!;
        await withHelperRun(run, pi, env, home, (runEnv) async {
          expect(
            p.dirname(runEnv['PI_CODING_AGENT_DIR']!),
            '$home/.cache/maprisma/helper-runs',
          );
          expect(mode('$home/.cache/maprisma/helper-runs'), 0x1c0);
        });
        expect(
          Directory('$home/.cache/maprisma/helper-runs').listSync(),
          isEmpty,
        );
      },
    );

    test('a report run checks consent on the snapshot it sends with', () async {
      final bin = Directory('${root.path}/bin')..createSync();
      // A stand-in for pi: shows what its settings folder held.
      File('${bin.path}/pi').writeAsStringSync(
        '#!/bin/sh\n'
        'cat "\$PI_CODING_AGENT_DIR/models.json" > "\$HOME/seen.json"\n'
        'ls -A "\$PI_CODING_AGENT_DIR" > "\$HOME/seen-files"\n'
        'echo "\$PI_CODING_AGENT_DIR" > "\$HOME/seen-dir"\n'
        'cat > /dev/null\n'
        'echo answered\n',
      );
      Process.runSync('chmod', ['+x', '${bin.path}/pi']);
      final checked = <String>[];
      final ask = smartAgent(
        {
          'command': 'pi',
          'helper': {
            'provider': 'ollama-local',
            'runtime': 'ollama',
            'model': 'qwen3:30b',
            'endpoint': 'http://127.0.0.1:11434/v1',
          },
        },
        pi,
        env,
        home,
        'maprisma',
        beforeRun: ([live]) {
          checked.add(
            live == null ? '' : helperConsentId('local-helper', live),
          );
          // Changed right after the consent check, before the run.
          write({
            'ollama-local': entry('http://127.0.0.1:11435/v1', key: 'sk-2'),
          });
        },
      );
      expect((await ask('question')).trim(), 'answered');
      expect(checked, [
        digest([
          'pi',
          agentDir,
          'ollama-local',
          'http://127.0.0.1:11434/v1',
          'qwen3:30b',
        ]),
      ]);
      final seen = jsonDecode(File('$home/seen.json').readAsStringSync());
      final provider = seen['providers']['maprisma-helper'];
      expect(provider['baseUrl'], 'http://127.0.0.1:11434/v1');
      expect(provider['apiKey'], 'sk-first');
      expect(File('$home/seen-files').readAsStringSync().trim(), 'models.json');
      final dir = File('$home/seen-dir').readAsStringSync().trim();
      expect(p.dirname(dir), runsDir());
      expect(Directory(dir).existsSync(), isFalse);
      // The next question sees the moved endpoint and is refused.
      await expectLater(ask('again'), throwsA(isA<FormatException>()));
    });
  });
}
