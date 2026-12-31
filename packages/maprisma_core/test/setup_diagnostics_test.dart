import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/agent_details.dart'
    show AgentInfo, providerFact;
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/setup_diagnostics.dart';
import 'package:test/test.dart';
import 'support/private_fixture.dart';
import 'support/provider_config_fixture.dart';
import 'model_choice_test.dart' show llamaSetup, finish;

void main() {
  test(
    'OpenCode recognizes an explicit local adapter and bounds only the disposable profile when unset',
    () {
      final (:home, :core) = llamaSetup('qwen');
      addTearDown(core.dispose);
      const endpoint = 'http://localhost:8080/v1';
      Map row({
        String adapter = '@ai-sdk/openai-compatible',
        Object? context,
        String model = 'local/qwen',
      }) {
        writePrivateFixture(
          '${home.path}/.config/opencode/opencode.json',
          jsonEncode({
            'model': model,
            'provider': {
              'local': {
                'npm': adapter,
                'options': {'baseURL': endpoint, 'apiKey': 'hidden'},
                'models': {
                  'qwen': {
                    'limit': {'context': ?context},
                  },
                },
              },
            },
          }),
        );
        return setupBinding(
          core.reads.files,
          core.reads.catalog.adapter('opencode')!,
          providerFact('local', endpoint),
          AgentInfo(),
        );
      }

      final binding = row();
      expect(binding['model'], 'qwen');
      expect(binding['compatible'], true);
      expect(binding, isNot(contains('agent_ctx')));
      expect(jsonEncode(binding), isNot(contains('hidden')));
      expect(benchmarkContext(binding), isNull);
      expect(
        benchmarkContext({
          ...binding,
          'provider_ctx': 8192,
          'trained_ctx': 4096,
        }),
        4096,
      );
      expect(row(context: 8192)['agent_ctx'], 8192);
      expect(row(model: 'other/qwen')['active'], false);
      expect(row(model: 'local/unknown'), isNot(contains('api')));
      expect(row(context: 'unknown'), isNot(contains('api')));
      expect(row(adapter: '@ai-sdk/anthropic'), isNot(contains('api')));
    },
  );

  test(
    'DeepSeek Harness reads the exact selected model from a local patch',
    () {
      final (:home, :core) = llamaSetup('qwen');
      addTearDown(core.dispose);
      const endpoint = 'http://localhost:8080/v1';
      writePrivateFixture('${home.path}/.dsh/profiles/web/cordis.patch.yml', '''
- id: llm-pi-ai
  config:
    providers:
      local:
        baseURL: $endpoint
        api: openai-completions
        headers:
          Authorization: hidden
        models:
        - id: other
          contextWindow: 8192
        - id: qwen
          contextWindow: 4096
- id: agent-default-model
  config:
    provider: local
    model: qwen
''');
      final binding = setupBinding(
        core.reads.files,
        core.reads.catalog.adapter('dsh')!,
        providerFact('local', endpoint),
        AgentInfo(),
      );
      expect(binding['model'], 'qwen');
      expect(binding['active'], true);
      expect(binding['compatible'], true);
      expect(binding['agent_ctx'], 4096);
      expect(jsonEncode(binding), isNot(contains('hidden')));
    },
  );

  test(
    'private worker binds the agent to its own model and per-request slot',
    () async {
      final (:home, :core) = llamaSetup('qwen', chosen: 'gemma');
      addTearDown(core.dispose);
      final root = home.path;
      const endpoint = 'http://user:secret@127.0.0.1:8080/v1?token=hidden';
      final config = writePrivateFixture(
        '$root/.pi/agent/models.json',
        jsonEncode({
          'providers': {
            'llama-local': {
              'baseUrl': endpoint,
              'api': 'openai-completions',
              'apiKey': 'secret',
              'models': [
                {'id': 'gemma', 'contextWindow': 4096},
                {'id': 'qwen', 'contextWindow': 16384},
              ],
            },
          },
        }),
      );
      writePrivateFixture(
        '$root/.pi/agent/settings.json',
        jsonEncode({
          'defaultProvider': 'llama-local',
          'defaultModel': 'qwen',
          'defaultTools': ['read'],
          'defaultThinkingLevel': 'medium',
          'compaction': {'enabled': true},
        }),
      );
      writePrivateFixture(
        '$root/.config/llama.cpp/models.ini',
        'version = 1\n[*]\nparallel = 2\nctx-size = 65536\n[qwen]\n[gemma]\n',
      );
      writePrivateFixture(
        '$root/.config/systemd/user/llama-server.service',
        '[Service]\nExecStart=$root/bin/llama-server\nEnvironment=LLAMA_ARG_MODELS_DIR=$root/.cache/llama.cpp\n',
      );
      File(
        '$root/.cache/llama.cpp/qwen.gguf',
      ).writeAsBytesSync(configGguf(131072));
      if (Platform.isLinux) {
        writePrivateFixture(
          '$root/bin/hermes',
          '#!/bin/sh\n# /hermes-agent/\nexit 0\n',
        );
        Process.runSync('chmod', ['+x', '$root/bin/hermes']);
        writePrivateFixture(
          '$root/.hermes/config.yaml',
          'model:\n  provider: llama-local\n  default: gemma\nproviders:\n  llama-local:\n    api: http://127.0.0.1:8080/v1\n',
        );
      }
      final before = config.readAsStringSync();
      final result = await finish(
        core,
        core.dispatch('models.setup', {'key': 'llamacpp', 'agent': 'pi'}),
      );
      expect(jsonEncode(result), isNot(contains('secret')));
      expect(jsonEncode(result), isNot(contains('hidden')));
      expect(result['shared'], [if (Platform.isLinux) 'hermes', 'pi']);
      final row = (result['paths'] as List).single as Map;
      expect(row['agent'], 'pi');
      expect(row['active'], true);
      expect(row['model'], 'qwen');
      expect(row['endpoint'], '127.0.0.1:8080');
      expect(row['compatible'], true);
      expect(row['available'], true);
      expect(row['loaded'], false);
      expect(row['agent_ctx'], 16384);
      expect(row['provider_ctx'], 32768);
      expect(row['trained_ctx'], 131072);
      expect(row['usable_ctx'], 16384);
      expect(row['limiting'], 'agent');
      expect(row['tools'], true);
      expect(row['compression'], true);
      expect(row['reasoning'], 'medium');
      expect(config.readAsStringSync(), before);
    },
    timeout: const Timeout(Duration(seconds: 90)),
  );

  test('Hermes uses model-specific context and omits untrusted text', () {
    final (:home, :core) = llamaSetup('qwen');
    addTearDown(core.dispose);
    final root = home.path;
    const endpoint = 'http://localhost:8080/v1';
    writePrivateFixture('$root/.hermes/config.yaml', '''
model:
  provider: local
  default: coder.3
providers:
  local:
    api: $endpoint
    api_mode: chat_completions
    api_key: hidden
    default_model: backup
    request_timeout_seconds: 45
    models:
      coder.3:
        context_length: 24576
agent:
  reasoning_effort: hidden
compression:
  enabled: false
platform_toolsets:
  cli: [files]
''');
    final row = setupBinding(
      core.reads.files,
      core.reads.catalog.adapter('hermes')!,
      providerFact('local', endpoint),
      AgentInfo(),
    );
    expect(row['model'], 'coder.3');
    expect(row['agent_ctx'], 24576);
    expect(row['timeout_s'], 45);
    expect(row['compression'], false);
    expect(row['tools'], true);
    expect(row['compatible'], true);
    expect(jsonEncode(row), isNot(contains('hidden')));
  });

  test('Hermes minimum requires the installed guard and one literal', () async {
    if (!Platform.isLinux) return;
    final (:home, :core) = llamaSetup('qwen');
    addTearDown(core.dispose);
    final root = home.path;
    final install = '$root/.hermes/hermes-agent';
    final entry = '$install/.hermes/bin/hermes';
    final program = writePrivateFixture(
      '$root/bin/hermes',
      '#!/bin/sh\nexec $entry "\$@"\n',
    );
    writePrivateFixture(entry, '#!/bin/sh\nexit 1\n');
    Process.runSync('chmod', ['+x', program.path, entry]);
    writePrivateFixture('$install/agent/agent_init.py', '''
    _ctx = max(_ctx or 0, agent._ollama_num_ctx)
    if _ctx and _ctx < MINIMUM_CONTEXT_LENGTH and not _allow_lmstudio_explicit_below_floor:
        raise ValueError()
''');
    const literal = 'MINIMUM_CONTEXT_LENGTH = 48_000\n';
    final metadata = writePrivateFixture(
      '$install/agent/model_metadata.py',
      literal,
    );
    Future<Map> inspect({String id = 'llama-local', String extra = ''}) async {
      writePrivateFixture('$root/.hermes/config.yaml', '''
model:
  provider: $id
  default: qwen
  context_length: 4096
  $extra
providers:
  $id:
    api: http://127.0.0.1:8080/v1
''');
      final reply = await diagnoseSetup(core.reads, {
        'key': 'llamacpp',
        'agent': 'hermes',
      });
      return (reply['paths'] as List).single as Map;
    }

    final small = await inspect();
    expect(small['agent_ctx'], 4096);
    expect(small['agent_min_ctx'], 48000);
    expect(small['below_minimum'], true);
    expect(small, isNot(contains('usable_ctx')));
    expect(
      await inspect(extra: 'ollama_num_ctx: 48000'),
      isNot(contains('below_minimum')),
    );
    expect(await inspect(id: 'lmstudio'), isNot(contains('below_minimum')));
    metadata.writeAsStringSync('MINIMUM_CONTEXT_LENGTH = 4 * 12000\n');
    expect(await inspect(), isNot(contains('agent_min_ctx')));
    metadata.writeAsStringSync(literal + literal);
    expect(await inspect(), isNot(contains('agent_min_ctx')));
    metadata.writeAsStringSync(literal);
    program.writeAsStringSync('#!/bin/sh\n# $entry\nexit 1\n');
    expect(await inspect(), isNot(contains('agent_min_ctx')));
  });

  test('OpenClaw chooses the active model and respects the agent limit', () {
    final (:home, :core) = llamaSetup('qwen');
    addTearDown(core.dispose);
    final root = home.path;
    final path = '$root/.openclaw/openclaw.json';
    const endpoint = 'http://localhost:11434/v1';
    final adapter = core.reads.catalog.adapter('openclaw')!;
    Map inspect() {
      final info = core.reads.details.read(adapter);
      final active = info.providers.singleWhere((p) => p['active'] == true);
      return setupBinding(core.reads.files, adapter, active, info);
    }

    writePrivateFixture(
      path,
      jsonEncode({
        'agents': {
          'defaults': {
            'model': {'primary': 'ollama-local/group/coder:small'},
            'contextTokens': 8192,
            'timeoutSeconds': 90,
          },
        },
        'models': {
          'providers': {
            'fallback': {'baseUrl': 'http://localhost:8080/v1'},
            'ollama-local': {
              'baseUrl': endpoint,
              'api': 'openai-completions',
              'models': [
                {'id': 'other', 'contextWindow': 4096},
                {'id': 'group/coder:small', 'contextWindow': 32768},
              ],
            },
          },
        },
      }),
    );
    final explicit = inspect();
    expect(explicit['model'], 'group/coder:small');
    expect(explicit['agent_ctx'], 8192);
    expect(explicit['timeout_s'], 90);
    expect(explicit['active'], true);
    expect(explicit['compatible'], true);
    writePrivateFixture(
      path,
      jsonEncode({
        'agents': {
          'defaults': {'model': 'ollama/local', 'contextTokens': 16384},
        },
      }),
    );
    final implicit = inspect();
    expect(implicit['model'], 'local');
    expect(implicit['endpoint'], '127.0.0.1:11434');
    expect(implicit['agent_ctx'], 16384);
    expect(implicit, isNot(contains('compatible')));
  });

  test('Pi ignores duplicate model metadata and an inactive alias', () {
    final (:home, :core) = llamaSetup('qwen');
    addTearDown(core.dispose);
    final root = home.path;
    final path = '$root/.pi/agent/models.json';
    const endpoint = 'http://127.0.0.1:8080/api';
    writePrivateFixture(
      path,
      jsonEncode({
        'providers': {
          'llama-local': {
            'baseUrl': endpoint,
            'api': 'openai-completions',
            'models': [
              {'id': 'qwen', 'contextWindow': 8192},
              {'id': 'qwen', 'contextWindow': 1024},
            ],
          },
          'other': {
            'baseUrl': endpoint,
            'models': [
              {'id': 'qwen', 'contextWindow': 512},
            ],
          },
        },
      }),
    );
    final adapter = core.reads.catalog.adapter('pi')!;
    final info = core.reads.details.read(adapter);
    final rows = [
      for (final p in info.providers)
        setupBinding(core.reads.files, adapter, p, info),
    ];
    final main = rows.singleWhere((row) => row['active'] == true);
    expect(main['model'], 'qwen');
    expect(main, isNot(contains('agent_ctx')));
    expect(main['compatible'], false);
    final alias = rows.singleWhere((row) => row['active'] == false);
    expect(alias['model'], '');
    expect(alias, isNot(contains('agent_ctx')));
  });

  test('Ollama per-slot context, missing model, and trained limits', () {
    final facts = configFixture(key: 'ollama', trained: 8192)
      ..['settings'] = {
        '*': {'OLLAMA_CONTEXT_LENGTH': 16384, 'OLLAMA_NUM_PARALLEL': 4},
      }
      ..['configured'] = {
        '*': ['OLLAMA_CONTEXT_LENGTH', 'OLLAMA_NUM_PARALLEL'],
      };
    final rt = RuntimeRecord('ollama', 'Ollama')
      ..models = ['model:latest']
      ..running = true;
    facts['models'].first['name'] = 'model:latest';
    final row = <String, dynamic>{'model': 'model', 'agent_ctx': 32768};
    addSetupLimits(row, rt, facts, {'model:latest': 'loaded'});
    expect(row['model'], 'model:latest');
    expect(row['loaded'], true);
    expect(row['provider_ctx'], 16384);
    expect(row['usable_ctx'], 8192);
    expect(row['limiting'], 'model');
    final blocked = <String, dynamic>{
      'model': 'model',
      'agent_ctx': 32768,
      'agent_min_ctx': 24576,
    };
    addSetupLimits(blocked, rt, facts, {});
    expect(blocked['below_minimum'], true);
    expect(blocked, isNot(contains('usable_ctx')));
    final gone = <String, dynamic>{'model': 'other'};
    addSetupLimits(gone, rt, facts, {});
    expect(gone, {'model': 'other', 'available': false});
  });

  test(
    'test results cannot stand in for unknown slots or apply a new capacity',
    () {
      final facts = configFixture()
        ..['settings'] = {
          'model': {'ctx-size': 8192},
        }
        ..['configured'] = {
          'model': ['ctx-size'],
        }
        ..['measurements'] = {
          'model': {'ctx': 16384, 'ubatch': 512, 'mark': 'build-1'},
        };
      final rt = RuntimeRecord('llamacpp', 'llama.cpp')
        ..models = ['model']
        ..running = true;
      final row = <String, dynamic>{'model': 'model', 'agent_ctx': 32768};
      addSetupLimits(row, rt, facts, {'model': 'sleeping'});
      expect(row['loaded'], false);
      expect(row['measured_ctx'], 16384);
      expect(row, isNot(contains('usable_ctx')));
      facts['build_mark'] = 'newer';
      facts['settings']['model']['parallel'] = 1;
      facts['configured']['model'].add('parallel');
      final next = <String, dynamic>{'model': 'model', 'agent_ctx': 32768};
      addSetupLimits(next, rt, facts, {});
      expect(next, isNot(contains('measured_ctx')));
      expect(next['usable_ctx'], 8192);
      expect(next['limiting'], 'provider');
    },
  );

  test('reject disconnected, remote and caller-selected endpoints', () async {
    final (:home, :core) = llamaSetup('qwen');
    addTearDown(core.dispose);
    writePrivateFixture(
      '${home.path}/.pi/agent/models.json',
      '{"providers":{"llama-local":{"baseUrl":"https://example.invalid:8080/v1"}}}',
    );
    for (final params in [
      {'key': 'llamacpp', 'agent': 'pi'},
      {'key': 'llamacpp', 'agent': 'absent'},
      {'key': 'llamacpp', 'agent': 'pi', 'url': 'http://localhost'},
      {'key': 'unknown'},
    ]) {
      await expectLater(
        diagnoseSetup(core.reads, params),
        throwsFormatException,
      );
    }
  });
}
