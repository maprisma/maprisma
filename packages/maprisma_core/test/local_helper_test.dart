import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/local_helper.dart';
import 'package:maprisma_core/src/provider_scans.dart'
    show addressPort, parseEndpoint;
import 'package:test/test.dart';

// No helper is promised to keep data on this PC: every one names its server,
// Ollama's models come last (a preference only), and the activity log goes to
// a helper only with the user's consent for that very helper.
void main() {
  final pi = Adapter.parse('command = "pi"\nname = "Pi"\n');
  const gb = 1024 * 1024 * 1024;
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

  test('the consent id names agent, provider, server, address and model', () {
    final c = found([
      {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 8080,
      },
    ]).single;
    expect(
      helperConsentId('local-helper', c),
      'local-helper:pi:llama-local:llamacpp:127.0.0.1:8080:gemma-4-26B',
    );
    expect(helperConsentId('codex'), 'codex');
    expect(
      helperLabel(c, 'Pi', 'llama.cpp', '127.0.0.1:8080'),
      'Pi · llama.cpp at 127.0.0.1:8080 · gemma-4-26B',
    );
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
        'local-helper:pi:llama-local:llamacpp:127.0.0.1:9999:gemma-4-26B',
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
    // The consent id normalizes whatever address a candidate carries.
    final raw = (
      agent: 'pi',
      provider: 'llama-local',
      runtime: 'llamacpp',
      model: 'gemma-4-26B',
      size: 0,
      address: 'http://user:pw@127.0.0.1:8080/v1/?x=1',
    );
    expect(
      helperConsentId('local-helper', raw),
      'local-helper:pi:llama-local:llamacpp:127.0.0.1:8080:gemma-4-26B',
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
    var providers = <Map>[
      {
        'name': 'llama-local',
        'local': true,
        'runtime': 'llama.cpp',
        'port': 9090,
        'address': '127.0.0.1:9090',
      },
    ];
    final moved = liveHelper(picked, (_) => providers)!;
    expect(moved.address, '127.0.0.1:9090');
    expect(
      helperConsentId('local-helper', moved),
      isNot(helperConsentId('local-helper', picked)),
    );
    // Moved to another host: no longer local, no helper at all.
    providers = [
      {
        'name': 'llama-local',
        'local': false,
        'runtime': '',
        'port': null,
        'address': 'https://llm.example.com:443',
      },
    ];
    expect(liveHelper(picked, (_) => providers), isNull);
    expect(liveHelper(picked, (_) => const []), isNull);
    expect(
      liveHelper(picked, (_) => throw const FileSystemException()),
      isNull,
    );
  });

  group('a confirmed helper on Ollama', () {
    late Directory home;
    late CoreService service;
    late Directory config;
    const id = 'local-helper:pi:ollama-local:ollama:127.0.0.1:11434:qwen3:30b';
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
      // An approval of another model, server or port does not count.
      service.dispatch('settings.update', {
        'values': {
          'ai_report_helpers': [
            'local-helper:pi:ollama-local:llamacpp:127.0.0.1:11434:qwen3:30b',
            'local-helper:pi:ollama-local:ollama:127.0.0.1:11435:qwen3:30b',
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
      expect(
        moved['chosen_id'],
        'local-helper:pi:ollama-local:ollama:127.0.0.1:11435:qwen3:30b',
      );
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
        'local-helper:pi:ollama-local:ollama:https://127.0.0.1:11434:qwen3:30b',
      );
      baseUrl('http://127.0.0.1:11434/proxy');
      expect(service.liveLocalHelper(chosen)!.address, '127.0.0.1:11434/proxy');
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

  test('consent ids are unambiguous; ordinary ones stay as they were '
      '(review 2.2.4 Low 4)', () {
    HelperCandidate c(String address, String model) => (
      agent: 'pi',
      provider: 'ollama',
      runtime: 'ollama',
      model: model,
      size: 0,
      address: address,
    );
    // Unchanged: host:port, IPv6, https, an Ollama name:tag model.
    expect(
      helperConsentId('local-helper', c('127.0.0.1:11434', 'qwen3:30b')),
      'local-helper:pi:ollama:ollama:127.0.0.1:11434:qwen3:30b',
    );
    expect(
      helperConsentId('local-helper', c('[::1]:11434', 'm')),
      'local-helper:pi:ollama:ollama:[::1]:11434:m',
    );
    expect(
      helperConsentId('local-helper', c('https://h:8443/api', 'm')),
      'local-helper:pi:ollama:ollama:https://h:8443/api:m',
    );
    // A ':' in the path can no longer pass for one in the model.
    expect(
      helperConsentId('local-helper', c('127.0.0.1:11434/a', 'b:c')),
      isNot(helperConsentId('local-helper', c('127.0.0.1:11434/a:b', 'c'))),
    );
    // Paths sharing their first 120 characters stay apart, ids stay short.
    final long = '/${'x' * 130}';
    final one = helperConsentId('local-helper', c('h:1$long/a', 'm'));
    final two = helperConsentId('local-helper', c('h:1$long/b', 'm'));
    expect(one, isNot(two));
    expect(one.length, lessThanOrEqualTo(300));

    // Also when normalized through formatEndpoint / candidateAddress (no premature
    // 120-char truncation and no '#' inside formatEndpoint, which parseEndpoint strips).
    final addrA = candidateAddress({
      'address': 'https://127.0.0.1:8443$long/a',
    });
    final addrB = candidateAddress({
      'address': 'https://127.0.0.1:8443$long/b',
    });
    expect(addrA, isNot(addrB));
    expect(addrA, isNot(contains('#')));
    expect(parseEndpoint(addrA)?.path, '$long/a');
    expect(
      helperConsentId('local-helper', c(addrA, 'm')),
      isNot(helperConsentId('local-helper', c(addrB, 'm'))),
    );
    // Display label still bounds long paths to 120 chars.
    final displayLabel = helperLabel(c(addrA, 'm'), 'Pi', 'llama.cpp', addrA);
    expect(displayLabel, isNot(contains('$long/a')));
    expect(displayLabel, contains('https://127.0.0.1:8443/${'x' * 119}'));
  });
}
