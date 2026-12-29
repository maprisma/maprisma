import 'dart:io';

import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/action_rules.dart';
import 'package:maprisma_core/src/smart_card.dart';
import 'package:test/test.dart';

Map<String, dynamic> _agent({
  String key = 'hermes',
  String name = 'Hermes',
  String? addon = 'agent-hermes',
  String addonState = 'disabled',
  bool? installed = false,
  bool? installable = true,
  bool? login = true,
  bool? localLlm = true,
  String? ownCloud,
}) => {
  'key': key,
  'name': name,
  'addon': addon,
  'addon_state': addonState,
  'installed': installed,
  'installable': installable,
  'login': login,
  'local_llm': localLlm,
  'own_cloud': ownCloud,
};

Map<String, dynamic> _provider({
  String key = 'ollama',
  String name = 'Ollama',
  String kind = 'runtime',
  String? addon = 'llm-ollama',
  String addonState = 'enabled',
  bool? installed = true,
  bool? installable = false,
  bool? hasChatModel = true,
  List<String> models = const ['qwen3:8b'],
}) => {
  'key': key,
  'name': name,
  'kind': kind,
  'addon': addon,
  'addon_state': addonState,
  'installed': installed,
  'installable': installable,
  'has_chat_model': hasChatModel,
  'models': models,
};

void main() {
  group('Ask AI setup_connect planner and validation', () {
    test(
      'disabled verified agent not installed + enabled installed provider emits addon_enable, agent_install, and connect_provider',
      () {
        final result = smartSetupConnect(
          {'action': 'setup_connect', 'agent': 'hermes', 'provider': 'ollama'},
          {
            'setup_agents': [_agent()],
            'setup_providers': [_provider()],
            'map_edges': const [],
          },
        );
        expect(result['status'], 'proposal');
        final candidate = (result['candidates'] as List).single as Map;
        expect(candidate['kind'], 'setup_connect');
        final steps = (candidate['steps'] as List).cast<Map>();
        expect(steps.map((s) => s['kind']), [
          'addon_enable',
          'agent_install',
          'connect_provider',
        ]);
        expect(steps.first['addon'], 'agent-hermes');
        expect(steps.first['status'], 'next');
        expect(steps[1]['enable_addon'], isNull);
        expect(steps.last['command'], 'hermes');
        expect(steps.last['item'], 'ollama');
        expect(steps.last['model'], 'qwen3:8b');
        expect(steps.last['use_now'], isTrue);
      },
    );

    test(
      'disabled verified agent already installed skips agent_install and enables add-on only',
      () {
        final result = smartSetupConnect(
          {'action': 'setup_connect', 'agent': 'Hermes', 'provider': 'Ollama'},
          {
            'setup_agents': [_agent(installed: true, installable: false)],
            'setup_providers': [_provider()],
            'map_edges': const [],
          },
        );
        final candidate = (result['candidates'] as List).single as Map;
        final steps = (candidate['steps'] as List).cast<Map>();
        expect(steps.map((s) => s['kind']), [
          'addon_enable',
          'connect_provider',
        ]);
        expect(steps.first['addon'], 'agent-hermes');
      },
    );

    test(
      'disabled verified provider not installed emits addon_enable then provider_install',
      () {
        final result = smartSetupConnect(
          {'action': 'setup_connect', 'agent': 'hermes', 'provider': 'ollama'},
          {
            'setup_agents': [
              _agent(
                addonState: 'enabled',
                installed: true,
                installable: false,
              ),
            ],
            'setup_providers': [
              _provider(
                addonState: 'disabled',
                installed: false,
                installable: true,
                hasChatModel: false,
                models: const [],
              ),
            ],
            'map_edges': const [],
          },
        );
        final candidate = (result['candidates'] as List).single as Map;
        final steps = (candidate['steps'] as List).cast<Map>();
        expect(steps.map((s) => s['kind']), [
          'addon_enable',
          'provider_install',
          'connect_provider',
        ]);
        expect(steps.first['addon'], 'llm-ollama');
        expect(steps[1]['enable_addon'], isNull);
        expect(steps.last['model'], '');
        expect(steps.last['use_now'], isFalse);
      },
    );

    test(
      'catalog-only add-on emits addon_install with enable_after before install',
      () {
        final result = smartSetupConnect(
          {'action': 'setup_connect', 'agent': 'hermes', 'provider': 'ollama'},
          {
            'setup_agents': [
              _agent(
                addonState: 'catalog',
                installed: null,
                installable: null,
                localLlm: null,
              ),
            ],
            'setup_providers': [_provider()],
            'map_edges': const [],
          },
        );
        final candidate = (result['candidates'] as List).single as Map;
        final steps = (candidate['steps'] as List).cast<Map>();
        expect(steps.map((s) => s['kind']), [
          'addon_install',
          'agent_install',
          'connect_provider',
        ]);
        expect(steps.first['enable_after'], isTrue);
        expect(steps.first['addon'], 'agent-hermes');
      },
    );

    test(
      'rejects incompatible agent without local_llm support before proposing any install',
      () {
        final result = smartSetupConnect(
          {'action': 'setup_connect', 'agent': 'claude', 'provider': 'ollama'},
          {
            'setup_agents': [
              _agent(
                key: 'claude',
                name: 'Claude Code',
                addon: 'agent-claude',
                addonState: 'enabled',
                installed: false,
                installable: true,
                localLlm: false,
              ),
            ],
            'setup_providers': [_provider()],
            'map_edges': const [],
          },
        );
        expect(result['status'], 'redirect');
        expect((result['instead'] as Map)['hint'], smartNoLocalLlm);
      },
    );

    test('fails closed on action checks for empty or unknown step kinds', () {
      expect(
        () => smartSetupChecks({'kind': 'setup_connect', 'steps': []}),
        throwsFormatException,
      );
      expect(
        () => smartSetupChecks({
          'kind': 'setup_connect',
          'steps': [
            {'kind': 'shell_exec'},
          ],
        }),
        throwsFormatException,
      );
      final checks = smartCandidateChecks({
        'kind': 'setup_connect',
        'action': {
          'kind': 'setup_connect',
          'steps': [
            {
              'kind': 'agent_install',
              'command': 'hermes',
              'enable_addon': 'agent-hermes',
            },
            {
              'kind': 'provider_install',
              'key': 'ollama',
              'enable_addon': 'llm-ollama',
            },
            {
              'kind': 'connect_provider',
              'command': 'hermes',
              'item': 'ollama',
              'model': 'qwen3:8b',
            },
          ],
        },
      });
      expect(
        checks.map((c) => '${c.action}:${c.category}:${c.item}'),
        containsAll([
          'install:agents:hermes',
          'install:providers:ollama',
          'connect:providers:ollama',
        ]),
      );
      expect(checks.every((c) => ruleAllows(defaultActionRules, c)), isTrue);
      expect(
        ruleAllows([
          {
            'effect': 'deny',
            'action': 'install',
            'category': 'agents',
            'item': 'hermes',
          },
        ], checks.firstWhere((c) => c.action == 'install')),
        isFalse,
      );
    });

    test('smartReconcileSetup advances step-by-step until done', () {
      final step1 = smartReconcileSetup(
        agentKey: 'hermes',
        providerKey: 'ollama',
        setupAgents: [_agent(installed: false, addonState: 'disabled')],
        setupProviders: [_provider()],
        edges: const [],
      );
      expect(step1['done'], isFalse);
      expect((step1['next'] as Map)['kind'], 'addon_enable');

      final step2 = smartReconcileSetup(
        agentKey: 'hermes',
        providerKey: 'ollama',
        setupAgents: [_agent(installed: false, addonState: 'enabled')],
        setupProviders: [_provider()],
        edges: const [],
      );
      expect(step2['done'], isFalse);
      expect((step2['next'] as Map)['kind'], 'agent_install');

      final step3 = smartReconcileSetup(
        agentKey: 'hermes',
        providerKey: 'ollama',
        setupAgents: [_agent(installed: true, addonState: 'enabled')],
        setupProviders: [_provider()],
        edges: const [],
      );
      expect(step3['done'], isFalse);
      expect((step3['next'] as Map)['kind'], 'connect_provider');

      final done = smartReconcileSetup(
        agentKey: 'hermes',
        providerKey: 'ollama',
        setupAgents: [_agent(installed: true, addonState: 'enabled')],
        setupProviders: [_provider()],
        edges: const [
          {
            'source': 'agent:hermes',
            'target': 'runtime:ollama',
            'kind': 'uses',
          },
        ],
      );
      expect(done['done'], isTrue);
      expect(done['next'], isNull);
      expect(done['steps'], isEmpty);
    });

    test(
      'map.smart_setup_next rejects missing or forbidden proposals and respects action rules',
      () {
        final home = Directory.systemTemp.createTempSync('smart-setup-core-');
        addTearDown(() => home.deleteSync(recursive: true));
        final core = CoreService(
          migrate: false,
          environment: {
            'HOME': home.path,
            'PATH': '/usr/bin:/bin',
            'MAPRISMA_DESKTOP': 'generic',
          },
        );
        addTearDown(core.dispose);
        expect(
          () => core.dispatch('map.smart_setup_next', {
            'proposal': 'missing',
            'candidate': 'c1',
          }),
          throwsFormatException,
        );
        core.catalogRows = [
          {
            'id': 'agent-synthetic-setup',
            'name': 'Synthetic Agent',
            'kind': 'agent',
            'action': 'install',
            'preview': 'host',
            'commands': ['synthetic-setup-agent'],
          },
          {
            'id': 'llm-synthetic-setup',
            'name': 'Synthetic Provider',
            'kind': 'provider',
            'action': 'install',
            'preview': 'host',
            'commands': ['synthetic-setup-provider'],
          },
        ];
        final kept = core.smartProposals.keep({
          'status': 'proposal',
          'candidates': [
            {
              'id': 'c1',
              'kind': 'setup_connect',
              'title': 'Synthetic Agent → Synthetic Provider',
              'steps': [
                {
                  'id': 'agent_addon_install',
                  'kind': 'addon_install',
                  'addon': 'agent-synthetic-setup',
                  'enable_after': true,
                  'title': 'Install and enable Synthetic Agent add-on',
                  'status': 'next',
                },
              ],
              'next': {
                'id': 'agent_addon_install',
                'kind': 'addon_install',
                'addon': 'agent-synthetic-setup',
                'enable_after': true,
                'title': 'Install and enable Synthetic Agent add-on',
                'status': 'next',
              },
              'action': {
                'kind': 'setup_connect',
                'agent': 'synthetic-setup-agent',
                'provider': 'synthetic-setup',
                'model': null,
                'steps': [
                  {
                    'id': 'agent_addon_install',
                    'kind': 'addon_install',
                    'addon': 'agent-synthetic-setup',
                    'enable_after': true,
                    'title': 'Install and enable Synthetic Agent add-on',
                    'status': 'next',
                  },
                ],
              },
            },
          ],
        });
        core.dispatch('settings.update', {
          'values': {
            'addons_online': true,
            'action_rules': [
              {
                'effect': 'deny',
                'action': '*',
                'category': '*',
                'item': '*',
                'agent': '*',
              },
            ],
          },
        });
        expect(
          () => core.dispatch('map.smart_setup_next', {
            'proposal': kept['proposal'],
            'candidate': 'c1',
          }),
          throwsA(isA<RuleRefused>()),
        );
      },
    );

    test(
      'reconciling a requested model requires the matching default model edge',
      () {
        final providerOnly = smartReconcileSetup(
          agentKey: 'hermes',
          providerKey: 'ollama',
          requestedModel: 'qwen3:8b',
          setupAgents: [_agent(installed: true, addonState: 'enabled')],
          setupProviders: [
            _provider(models: const ['qwen3:8b']),
          ],
          edges: const [
            {
              'source': 'agent:hermes',
              'target': 'runtime:ollama',
              'kind': 'uses',
            },
          ],
        );
        expect(providerOnly['done'], isFalse);
        expect((providerOnly['next'] as Map)['kind'], 'connect_provider');
        expect((providerOnly['next'] as Map)['model'], 'qwen3:8b');

        final withModel = smartReconcileSetup(
          agentKey: 'hermes',
          providerKey: 'ollama',
          requestedModel: 'qwen3:8b',
          setupAgents: [_agent(installed: true, addonState: 'enabled')],
          setupProviders: [
            _provider(models: const ['qwen3:8b']),
          ],
          edges: const [
            {
              'source': 'agent:hermes',
              'target': 'runtime:ollama',
              'kind': 'uses',
            },
            {
              'source': 'agent:hermes',
              'target': 'model:runtime:ollama:qwen3:8b',
              'kind': 'default',
            },
          ],
        );
        expect(withModel['done'], isTrue);
        expect(withModel['next'], isNull);
      },
    );

    test(
      'rejects unavailable requested model on an installed runtime instead of blanking it',
      () {
        expect(
          () => smartSetupConnect(
            {
              'action': 'setup_connect',
              'agent': 'hermes',
              'provider': 'ollama',
              'model': 'missing-chat-model',
            },
            {
              'setup_agents': [_agent(installed: true, addonState: 'enabled')],
              'setup_providers': [
                _provider(models: const ['qwen3:8b']),
              ],
              'map_edges': const [],
            },
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              smartMapChatModel,
            ),
          ),
        );
        expect(
          () => smartReconcileSetup(
            agentKey: 'hermes',
            providerKey: 'ollama',
            requestedModel: 'missing-chat-model',
            setupAgents: [_agent(installed: true, addonState: 'enabled')],
            setupProviders: [
              _provider(models: const ['qwen3:8b']),
            ],
            edges: const [],
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              smartMapChatModel,
            ),
          ),
        );
      },
    );

    test(
      'available edge counts as connected only for inactive local runtime connections, never cloud',
      () {
        final localDone = smartReconcileSetup(
          agentKey: 'hermes',
          providerKey: 'ollama',
          setupAgents: [_agent(installed: true, addonState: 'enabled')],
          setupProviders: [_provider(hasChatModel: false, models: const [])],
          edges: const [
            {
              'source': 'agent:hermes',
              'target': 'runtime:ollama',
              'kind': 'available',
            },
          ],
        );
        expect(localDone['done'], isTrue);

        final cloudUnsigned = smartReconcileSetup(
          agentKey: 'copilot',
          providerKey: 'cloud:github copilot',
          setupAgents: [
            _agent(
              key: 'copilot',
              name: 'GitHub Copilot',
              addon: null,
              addonState: 'enabled',
              installed: true,
              installable: false,
              login: true,
              ownCloud: 'cloud:github copilot',
            ),
          ],
          setupProviders: [
            _provider(
              key: 'cloud:github copilot',
              name: 'GitHub Copilot',
              kind: 'cloud',
              addon: null,
              addonState: 'enabled',
              installed: null,
              installable: null,
              hasChatModel: null,
              models: const [],
            ),
          ],
          edges: const [
            {
              'source': 'agent:copilot',
              'target': 'cloud:github copilot',
              'kind': 'available',
            },
          ],
        );
        expect(cloudUnsigned['done'], isFalse);
        expect((cloudUnsigned['next'] as Map)['kind'], 'connect_cloud');
      },
    );

    test(
      'cloud setup requires matching own_cloud and supported login capability',
      () {
        final cloudProvider = _provider(
          key: 'cloud:github copilot',
          name: 'GitHub Copilot',
          kind: 'cloud',
          addon: null,
          addonState: 'enabled',
          installed: null,
          installable: null,
          hasChatModel: null,
          models: const [],
        );
        expect(
          () => smartSetupConnect(
            {
              'action': 'setup_connect',
              'agent': 'hermes',
              'provider': 'cloud:github copilot',
            },
            {
              'setup_agents': [
                _agent(
                  installed: true,
                  addonState: 'enabled',
                  ownCloud: null,
                  login: true,
                ),
              ],
              'setup_providers': [cloudProvider],
              'map_edges': const [],
            },
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              smartCloudForeign,
            ),
          ),
        );
        expect(
          () => smartSetupConnect(
            {
              'action': 'setup_connect',
              'agent': 'copilot',
              'provider': 'cloud:github copilot',
            },
            {
              'setup_agents': [
                _agent(
                  key: 'copilot',
                  name: 'GitHub Copilot',
                  addon: null,
                  installed: true,
                  addonState: 'enabled',
                  ownCloud: 'cloud:github copilot',
                  login: false,
                ),
              ],
              'setup_providers': [cloudProvider],
              'map_edges': const [],
            },
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              smartCloudNoLogin,
            ),
          ),
        );
        final allowed = smartSetupConnect(
          {
            'action': 'setup_connect',
            'agent': 'copilot',
            'provider': 'cloud:github copilot',
          },
          {
            'setup_agents': [
              _agent(
                key: 'copilot',
                name: 'GitHub Copilot',
                addon: null,
                installed: true,
                addonState: 'enabled',
                ownCloud: 'cloud:github copilot',
                login: true,
              ),
            ],
            'setup_providers': [cloudProvider],
            'map_edges': const [],
          },
        );
        expect(allowed['status'], 'proposal');
        expect(
          () => smartSetupConnect(
            {
              'action': 'setup_connect',
              'agent': 'copilot',
              'provider': 'cloud:github copilot',
              'model': 'gpt-5',
            },
            {
              'setup_agents': [
                _agent(
                  key: 'copilot',
                  name: 'GitHub Copilot',
                  addon: null,
                  installed: true,
                  addonState: 'enabled',
                  ownCloud: 'cloud:github copilot',
                  login: true,
                ),
              ],
              'setup_providers': [cloudProvider],
              'map_edges': const [],
            },
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              smartMapChatModel,
            ),
          ),
        );
        // Uninstalled agents whose adapter declares login commands can propose
        // install + cloud login in one checklist.
        final uninstalledCloud = smartSetupConnect(
          {
            'action': 'setup_connect',
            'agent': 'copilot',
            'provider': 'cloud:github copilot',
          },
          {
            'setup_agents': [
              _agent(
                key: 'copilot',
                name: 'GitHub Copilot',
                addon: null,
                installed: false,
                installable: true,
                addonState: 'enabled',
                ownCloud: 'cloud:github copilot',
                login: true,
              ),
            ],
            'setup_providers': [cloudProvider],
            'map_edges': const [],
          },
        );
        final uSteps =
            ((uninstalledCloud['candidates'] as List).single as Map)['steps']
                as List;
        expect(uSteps.cast<Map>().map((s) => s['kind']), [
          'agent_install',
          'connect_cloud',
        ]);
      },
    );

    test(
      'addon_install with enable_after checks addons.set_enabled and passes defaultActionRules',
      () {
        final checks = smartSetupChecks({
          'kind': 'setup_connect',
          'steps': [
            {
              'kind': 'addon_install',
              'addon': 'agent-hermes',
              'enable_after': true,
            },
          ],
        });
        expect(checks.map((c) => '${c.action}:${c.category}:${c.item}'), [
          'install:agents:hermes',
          'install:agents:hermes',
        ]);
        expect(checks.every((c) => ruleAllows(defaultActionRules, c)), isTrue);
      },
    );

    test(
      'smartWorded and smartReconcileSetup localize step titles, subtitle, and summary',
      () {
        const table = {
          'Enable {0} add-on': 'Add-on {0} aktivieren',
          'Install {0}': '{0} installieren',
          'Connect {0} to {1}': '{0} mit {1} verbinden',
          'Set up {0} and connect it to {1}.':
              '{0} einrichten und mit {1} verbinden.',
          '{0} is connected to {1}.': '{0} ist mit {1} verbunden.',
          'Next: {0}': 'Weiter: {0}',
          '{0} steps': '{0} Schritte',
        };
        String tr(String s) => table[s] ?? s;

        final raw = smartSetupConnect(
          {'action': 'setup_connect', 'agent': 'hermes', 'provider': 'ollama'},
          {
            'setup_agents': [_agent()],
            'setup_providers': [_provider()],
            'map_edges': const [],
          },
        );
        final worded = smartWorded(raw, tr);
        expect(
          worded['summary'],
          'Hermes einrichten und mit Ollama verbinden.',
        );
        final candidate = (worded['candidates'] as List).single as Map;
        expect(candidate['subtitle'], '3 Schritte');
        expect(
          (candidate['steps'] as List).cast<Map>().map((s) => s['title']),
          [
            'Add-on Hermes aktivieren',
            'Hermes installieren',
            'Hermes mit Ollama verbinden',
          ],
        );

        final reconciled = smartReconcileSetup(
          agentKey: 'hermes',
          providerKey: 'ollama',
          setupAgents: [_agent(installed: true, addonState: 'enabled')],
          setupProviders: [_provider()],
          edges: const [],
          tr: tr,
        );
        expect(reconciled['summary'], 'Weiter: Hermes mit Ollama verbinden');
        expect(
          (reconciled['next'] as Map)['title'],
          'Hermes mit Ollama verbinden',
        );

        final done = smartReconcileSetup(
          agentKey: 'hermes',
          providerKey: 'ollama',
          setupAgents: [_agent(installed: true, addonState: 'enabled')],
          setupProviders: [_provider()],
          edges: const [
            {
              'source': 'agent:hermes',
              'target': 'runtime:ollama',
              'kind': 'uses',
            },
          ],
          tr: tr,
        );
        expect(done['summary'], 'Hermes ist mit Ollama verbunden.');
      },
    );

    test(
      'implicit model selection skips invalid modelKey names and falls back safely',
      () {
        final picksValid = smartSetupConnect(
          {'action': 'setup_connect', 'agent': 'hermes', 'provider': 'ollama'},
          {
            'setup_agents': [
              _agent(
                installed: true,
                installable: false,
                addonState: 'enabled',
              ),
            ],
            'setup_providers': [
              _provider(models: const ['My Model.gguf', 'qwen3:8b']),
            ],
            'map_edges': const [],
          },
        );
        final step =
            (((picksValid['candidates'] as List).single as Map)['steps']
                        as List)
                    .single
                as Map;
        expect(step['model'], 'qwen3:8b');
        expect(step['use_now'], isTrue);

        final noValid = smartSetupConnect(
          {'action': 'setup_connect', 'agent': 'hermes', 'provider': 'ollama'},
          {
            'setup_agents': [
              _agent(
                installed: true,
                installable: false,
                addonState: 'enabled',
              ),
            ],
            'setup_providers': [
              _provider(models: const ['My Model.gguf', 'Bad Name']),
            ],
            'map_edges': const [],
          },
        );
        final fallbackStep =
            (((noValid['candidates'] as List).single as Map)['steps'] as List)
                    .single
                as Map;
        expect(fallbackStep['model'], '');
        expect(fallbackStep['use_now'], isFalse);
      },
    );

    test(
      'rejects missing requested model before installing an absent runtime',
      () {
        expect(
          () => smartSetupConnect(
            {
              'action': 'setup_connect',
              'agent': 'hermes',
              'provider': 'ollama',
              'model': 'qwen3:8b',
            },
            {
              'setup_agents': [_agent(installed: true, addonState: 'enabled')],
              'setup_providers': [
                _provider(
                  installed: false,
                  installable: true,
                  hasChatModel: false,
                  models: const [],
                ),
              ],
              'map_edges': const [],
            },
          ),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              smartMapChatModel,
            ),
          ),
        );
      },
    );

    test(
      'features.call exposes ask-ai setup_next against a plugin-owned proposal',
      () async {
        final home = Directory.systemTemp.createTempSync('smart-setup-plugin-');
        addTearDown(() => home.deleteSync(recursive: true));
        final core = CoreService(
          migrate: false,
          environment: {
            'HOME': home.path,
            'PATH': '/usr/bin:/bin',
            'MAPRISMA_DESKTOP': 'generic',
          },
        );
        addTearDown(core.dispose);
        core.catalogRows = [
          {
            'id': 'agent-synthetic-plugin',
            'name': 'Synthetic Agent',
            'kind': 'agent',
            'action': 'install',
            'preview': 'host',
            'commands': ['synthetic-plugin-agent'],
          },
          {
            'id': 'llm-synthetic-plugin',
            'name': 'Synthetic Provider',
            'kind': 'provider',
            'action': 'install',
            'preview': 'host',
            'commands': ['synthetic-plugin-provider'],
          },
        ];
        final kept = core.smartProposals.keep({
          'status': 'proposal',
          'candidates': [
            {
              'id': 'c1',
              'kind': 'setup_connect',
              'title': 'Synthetic Agent → Synthetic Provider',
              'steps': [
                {
                  'id': 'agent_addon_install',
                  'kind': 'addon_install',
                  'addon': 'agent-synthetic-plugin',
                  'enable_after': true,
                  'title': 'Install and enable Synthetic Agent add-on',
                  'status': 'next',
                },
              ],
              'next': {
                'id': 'agent_addon_install',
                'kind': 'addon_install',
                'addon': 'agent-synthetic-plugin',
                'enable_after': true,
                'title': 'Install and enable Synthetic Agent add-on',
                'status': 'next',
              },
              'action': {
                'kind': 'setup_connect',
                'agent': 'synthetic-plugin-agent',
                'provider': 'synthetic-plugin',
                'model': null,
                'steps': [
                  {
                    'id': 'agent_addon_install',
                    'kind': 'addon_install',
                    'addon': 'agent-synthetic-plugin',
                    'enable_after': true,
                    'title': 'Install and enable Synthetic Agent add-on',
                    'status': 'next',
                  },
                ],
              },
            },
          ],
        });
        core.dispatch('settings.update', {
          'values': {'addons_online': true, 'action_rules': defaultActionRules},
        });
        final result = await core.dispatchAsync('features.call', {
          'plugin': 'ask-ai',
          'operation': 'setup_next',
          'params': {'proposal': kept['proposal'], 'candidate': 'c1'},
        });
        expect(result['done'], isFalse);
        expect(result['agent'], 'synthetic-plugin-agent');
        expect((result['next'] as Map)['kind'], 'addon_install');

        // When online add-on access is disabled, cached catalog entries are not
        // offered for setup reconciliation.
        core.dispatch('settings.update', {
          'values': {'addons_online': false},
        });
        expect(
          () => core.dispatchAsync('features.call', {
            'plugin': 'ask-ai',
            'operation': 'setup_next',
            'params': {'proposal': kept['proposal'], 'candidate': 'c1'},
          }),
          throwsA(anything),
        );
      },
    );

    test(
      'connect_provider enforces model-specific connect permission when activating a model',
      () {
        final checks = smartSetupChecks({
          'kind': 'setup_connect',
          'steps': [
            {
              'kind': 'connect_provider',
              'command': 'hermes',
              'item': 'ollama',
              'model': 'qwen3:8b',
              'use_now': true,
            },
          ],
        });
        expect(
          checks.map((c) => '${c.action}:${c.category}:${c.item}:${c.agent}'),
          ['connect:providers:ollama:hermes', 'connect:models:qwen3:8b:hermes'],
        );
        expect(
          ruleAllows([
            {
              'effect': 'allow',
              'action': 'connect',
              'category': 'providers',
              'item': 'ollama',
              'agent': 'hermes',
            },
            {
              'effect': 'deny',
              'action': 'connect',
              'category': 'models',
              'item': 'qwen3:8b',
              'agent': 'hermes',
            },
          ], checks.last),
          isFalse,
        );
      },
    );

    test(
      'smartReconcileSetup requires exact stored keys and never falls back to display names',
      () {
        expect(
          () => smartReconcileSetup(
            agentKey: 'hermes',
            providerKey: 'ollama',
            setupAgents: [
              _agent(
                key: 'other-agent',
                name: 'hermes',
                addonState: 'enabled',
                installed: true,
              ),
            ],
            setupProviders: [_provider()],
            edges: const [],
          ),
          throwsFormatException,
        );
        expect(
          () => smartReconcileSetup(
            agentKey: 'hermes',
            providerKey: 'ollama',
            setupAgents: [_agent(installed: true, addonState: 'enabled')],
            setupProviders: [_provider(key: 'other-provider', name: 'ollama')],
            edges: const [],
          ),
          throwsFormatException,
        );
      },
    );
  });
}
