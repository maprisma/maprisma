part of 'core.dart';

/// What an adapter declares it can do per access level (task 104), every fact
/// present: a level or fact it does not declare is false; the push level
/// exists only with `run_commands_push` and falls back to project-commands.
Map<String, Map<String, bool>> projectCapabilities(Map project) {
  final declared = project['capabilities'] as Map? ?? const {};
  Map<String, bool> level(String name, [String? fallback]) {
    final facts =
        declared[name] as Map? ??
        (fallback == null ? null : declared[fallback] as Map?) ??
        const {};
    return {
      for (final fact in Adapter.projectCapabilities) fact: facts[fact] == true,
    };
  }

  return {
    'read-only': level('read-only'),
    'project-edit': level('project-edit'),
    if (project['run_commands'] != null)
      'project-commands': level('project-commands'),
    if (project['run_commands'] != null)
      'project-autonomous': level('project-autonomous', 'project-commands'),
    if (project['run_commands_push'] != null)
      'project-commands-push': level(
        'project-commands-push',
        'project-commands',
      ),
    'full-unrestricted': {
      for (final fact in Adapter.projectCapabilities) fact: true,
    },
  };
}

Map<String, Map<String, bool>> acpProjectCapabilities() {
  Map<String, bool> caps({
    bool edit = false,
    bool shell = false,
    bool gitCommit = false,
    bool gitPush = false,
  }) => {
    'edit': edit,
    'shell': shell,
    'network': false,
    'outside_project': false,
    'git_commit': gitCommit,
    'git_push': gitPush,
  };
  return {
    'read-only': caps(),
    'project-edit': caps(edit: true),
    'project-commands': caps(edit: true, shell: true, gitCommit: true),
    'project-autonomous': caps(edit: true, shell: true, gitCommit: true),
    'project-commands-push': caps(
      edit: true,
      shell: true,
      gitCommit: true,
      gitPush: true,
    ),
    'full-unrestricted': {
      'edit': true,
      'shell': true,
      'network': true,
      'outside_project': true,
      'git_commit': true,
      'git_push': true,
    },
  };
}

extension FeatureRoutes on CoreService {
  static List<String>? _withMcpOff(Object? raw, List<String> off) {
    if (raw is! List) return null;
    final words = [for (final w in raw) '$w'];
    if (off.isEmpty || words.isEmpty) return words;
    return [words.first, ...off, ...words.skip(1)];
  }

  List<Map<String, dynamic>> projectAgentProfiles() {
    addons.reload(enabledAddons());
    reads.catalog.adapters = addons.adapters;
    return [
      for (final agent in reads.catalog.scan())
        (() {
          final acp = detectAgentAcp(
            agent.adapter,
            installed: agent.installed,
            environment: identity.environment,
          );
          final acpReady = acp['ready'] == true;
          final acpSupported = acp['supported'] == true;
          final acpProjectReady = acpReady && acp['project_enforced'] == true;
          final acpVersion = acp['protocol_version'] as int?;
          final project = agent.adapter.table('project');
          final localProviders = agent.installed
              ? [
                  for (final provider
                      in reads.details.read(agent.adapter).providers)
                    if (provider['local'] == true)
                      '${provider['id'] ?? provider['name']}',
                ]
              : <String>[];
          final models = agent.installed
              ? edits.online
                    .choices(agent.adapter)
                    .where(
                      (model) => !localProviders.any(
                        (provider) => model.startsWith('$provider/'),
                      ),
                    )
                    .toList()
              : <String>[];
          if (project.isEmpty) {
            if (!acpProjectReady) {
              // Known, without CLI project config or policy-enforced ACP adapter:
              // never a candidate, yet a request naming it returns an explained exclusion.
              return <String, dynamic>{
                'id': agent.command,
                'name': agent.name,
                'aliases': [agent.adapter.label],
                'installed': agent.installed,
                'project_supported': false,
                'acp_supported': acpSupported,
                'acp_ready': acpReady,
                'acp_project_ready': false,
                'acp_protocol_version': ?acpVersion,
                if (acp['argv'] != null) 'acp_argv': acp['argv'],
                if (acp['companion'] != null) 'acp_companion': acp['companion'],
                if (acp['capabilities'] != null)
                  'acp_capabilities': acp['capabilities'],
              };
            }
            final binary = whichIn(
              agent.command,
              identity.environment['PATH'] ?? '',
            );
            return <String, dynamic>{
              'id': agent.command,
              'name': agent.name,
              'aliases': [agent.adapter.label],
              'installed': agent.installed,
              'project_supported': true,
              'acp_only': true,
              'acp_supported': true,
              'acp_ready': true,
              'acp_project_ready': true,
              'acp_protocol_version': ?acpVersion,
              'acp_argv': acp['argv'],
              if (acp['companion'] != null) 'acp_companion': acp['companion'],
              'acp_capabilities': acp['capabilities'],
              if (binary != null && binary.isNotEmpty) 'binary': binary,
              if (agent.version.isNotEmpty) 'version': agent.version,
              'access_env': [
                for (final name
                    in agent.adapter.table('access')['env'] as List? ??
                        const [])
                  if (name is String && name.isNotEmpty) name,
              ],
              'capabilities': acpProjectCapabilities(),
              'access_modes': const [
                'read-only',
                'project-edit',
                'project-commands',
                'project-autonomous',
                'full-unrestricted',
              ],
              'models': models,
              'local_providers': localProviders,
              'permissions':
                  'Live ACP permission brokering: read-only blocks writes and commands; Edit project files allows in-project edits; Edit + commands gates shell execution and git push.',
              'native_subagents': false,
              'subagent_definitions': const <String, dynamic>{},
            };
          }
          final List<String> mcpOff;
          try {
            mcpOff = projectMcpOff(
              agent.adapter,
              identity.environment,
              identity.home,
            );
          } on Refused {
            return <String, dynamic>{
              'id': agent.command,
              'name': agent.name,
              'aliases': [agent.adapter.label],
              'installed': agent.installed,
              'project_supported': false,
              'acp_supported': acpSupported,
              'acp_ready': acpReady,
              'acp_project_ready': false,
              'acp_protocol_version': ?acpVersion,
            };
          }
          final hasMcpOff =
              (agent.adapter.table('closed')['mcp_off'] as List? ?? const [])
                  .isNotEmpty;
          final binary = agent.installed
              ? whichIn(agent.command, identity.environment['PATH'] ?? '')
              : null;
          return <String, dynamic>{
            'id': agent.command,
            'name': agent.name,
            'aliases': [agent.adapter.label],
            'installed': agent.installed,
            'acp_supported': acpSupported,
            'acp_ready': acpReady,
            'acp_project_ready': acpProjectReady,
            'acp_protocol_version': ?acpVersion,
            if (acp['argv'] != null) 'acp_argv': acp['argv'],
            if (acp['companion'] != null) 'acp_companion': acp['companion'],
            if (acp['capabilities'] != null)
              'acp_capabilities': acp['capabilities'],
            if (hasMcpOff) 'has_mcp_off': true,
            if (binary != null && binary.isNotEmpty) 'binary': binary,
            if (agent.version.isNotEmpty) 'version': agent.version,
            'access_env': [
              for (final name
                  in agent.adapter.table('access')['env'] as List? ?? const [])
                if (name is String && name.isNotEmpty) name,
            ],
            // How the prompt goes in (2.2.4): on stdin (true or
            // "agy-stream-json"), else a private file named in argv.
            if (project['stdin'] != null) 'stdin': project['stdin'],
            'plan_argv': _withMcpOff(project['plan'], mcpOff),
            'run_argv': _withMcpOff(project['run'], mcpOff),
            'setup_argv': _withMcpOff(project['setup'], mcpOff),
            // Edit + commands (task 104); push only with Allow push.
            'run_commands_argv': _withMcpOff(project['run_commands'], mcpOff),
            'run_commands_push_argv': _withMcpOff(
              project['run_commands_push'],
              mcpOff,
            ),
            if (fullAccessArgvFor(agent.command) != null)
              'run_full_argv': fullAccessArgvFor(agent.command),
            'capabilities': projectCapabilities(project),
            'denied_marker': project['denied_marker'],
            // Fixed variables per phase (goose's GOOSE_MODE): validated
            // with the adapter, checked again at every dispatch.
            for (final phase in Adapter.projectPhases)
              if (((project['env'] as Map?)?[phase] as Map?)?.isNotEmpty ==
                  true)
                '${phase}_env': Map<String, dynamic>.from(
                  (project['env'] as Map)[phase] as Map,
                ),
            'access_modes':
                project['access_modes'] ??
                [
                  'read-only',
                  'project-edit',
                  if (project['run_commands'] != null) 'project-commands',
                  if (project['run_commands'] != null) 'project-autonomous',
                  if (fullAccessArgvFor(agent.command) != null)
                    'full-unrestricted',
                ],
            'models': models,
            'local_providers': localProviders,
            'permissions': project['permissions'],
            'native_subagents': project['native_subagents'] == true,
            'model_option': project['model_option'],
            if (project['budget_option'] is String)
              'budget_option': project['budget_option'],
            if (project['timeout_option'] is String)
              'timeout_option': project['timeout_option'],
            'provider_option': project['provider_option'],
            'subagent_option': project['subagent_option'],
            'subagent_definitions': project['subagent_definitions'] ?? {},
          };
        })(),
    ];
  }

  /// Reuse the map's detected connections and model catalog. No endpoint or
  /// credential data crosses the feature boundary, and no defaults are written.
  List<Map<String, dynamic>> projectRuntimeProfiles() {
    addons.reload(enabledAddons());
    reads.catalog.adapters = addons.adapters;
    final runtimes = reads.inventory.providers.scan();
    final agents = <Map<String, dynamic>>[];
    for (final agent in reads.catalog.scan()) {
      if (!agent.installed ||
          agent.adapter.table('project')['provider_option'] is! String) {
        continue;
      }
      agents.add({
        'id': agent.command,
        'models': edits.online.choices(agent.adapter),
        'providers': reads.details.read(agent.adapter).providers,
      });
    }
    return projectRuntimeFacts(runtimes, agents);
  }

  Future<Map<String, dynamic>> featureCall(Map<String, dynamic> params) async {
    final refresh = params['refresh'];
    if (params.length != (params.containsKey('refresh') ? 4 : 3) ||
        params['plugin'] is! String ||
        params['operation'] is! String ||
        params['params'] is! Map<String, dynamic> ||
        (params.containsKey('refresh') && refresh is! bool)) {
      throw const FormatException('Invalid feature request');
    }

    final id = params['plugin'] as String;
    final operation = params['operation'] as String;
    final arguments = params['params'] as Map<String, dynamic>;
    if (!featureIds.contains(id)) throw ServiceError('feature_unknown');
    final method = switch (id) {
      'reports'
          when const {
            'helpers',
            'generate',
            'save',
            'list',
            'get',
            'update',
            'delete',
            'move_aside',
          }.contains(operation) =>
        'reports.$operation',
      'ask-ai'
          when const {
            'helpers',
            'ask',
            'review',
            'run',
            'connect',
            'plan',
            'setup_next',
          }.contains(operation) =>
        'map.smart_$operation',
      'ai-project-center'
          when const {
            'profiles',
            'setup',
            'setup_apply',
            'summary',
            'list',
            'get',
            'save',
            'move',
            'prompts_list',
            'prompts_save',
            'prompts_delete',
            'set_importance',
            'set_schedule',
            'delete',
            'plan',
            'review',
            'run',
            'pause',
            'continue',
            'message',
            'message_drop',
            'accept',
            'rework',
            'git_diff',
            'git_commit',
            'git_push',
            'git_discard',
            'git_merge',
            'permission_reply',
            'logs',
          }.contains(operation) =>
        operation,
      _ => throw ServiceError('feature_operation_unknown'),
    };
    // Consumed here, never forwarded (and only for a valid call): the user
    // asked for fresh data, so the call carries the grown generation.
    if (refresh == true) growDiscovery();
    final result = await featurePlugins.call(
      id,
      method,
      arguments,
      () {
        if (id == 'ai-project-center') {
          return projectCenterCall(method, arguments);
        }
        return dispatch(method, arguments);
      },
      context: id == 'ask-ai'
          ? askAiHostContext
          : id == 'ai-project-center'
          ? projectCenterHostContext
          : null,
    );
    // An Ask AI action that changes the map's facts (run directly).
    if (id == 'ask-ai' && CoreService.discoveryRoutes.contains(method)) {
      growDiscovery();
    }
    // The first answer the Projects tab reads says which backend it is.
    return id == 'ai-project-center' && method == 'list'
        ? {...result, ..._projectCenterMeta()}
        : result;
  }

  Future<Map<String, dynamic>> projectCenterCall(
    String operation,
    Map<String, dynamic> params, {
    bool headless = false,
  }) {
    projectCenter.discoveryGeneration = discoveryGeneration;
    return projectCenter.call(operation, params, headless: headless);
  }

  /// What the Project Center backend needs from the host with each request.
  Map<String, dynamic> projectCenterHostContext() => {
    'generation': discoveryGeneration,
  };

  /// The negotiated API and capabilities of the Project Center backend,
  /// added by the host (an api-1 backend sends neither).
  Map<String, dynamic> _projectCenterMeta() => {
    'api': featurePlugins.negotiatedApi('ai-project-center'),
    'capabilities': featurePlugins.capabilities('ai-project-center'),
  };

  /// The indicator's counts. While the AI Project Center has stored nothing
  /// yet and is not running, there is nothing to count: its backend is not
  /// started just for the 2-second poll.
  Future<Map<String, dynamic>> featureSummary() async {
    if (_projectCenter == null &&
        !featurePlugins.closing &&
        !featurePlugins.tracked('ai-project-center') &&
        FileSystemEntity.typeSync(
              p.join(identity.dataDir, 'ai-project-center', 'projects.json'),
              followLinks: false,
            ) ==
            FileSystemEntityType.notFound) {
      return Future.value({
        'running': 0,
        'pausing': 0,
        'waiting': 0,
        'attention': 0,
        'attention_projects': 0,
        'needs_you': 0,
        'ready': 0,
        'drafts': 0,
        'finished': 0,
        'total': 0,
        'by_agent': <String, int>{},
        'connected': true,
        'api': null,
        'capabilities': null,
      });
    }
    final summary = await featurePlugins.call(
      'ai-project-center',
      '@summary',
      {},
      () {
        projectCenter.discoveryGeneration = discoveryGeneration;
        return {...projectCenter.summary(), 'connected': true};
      },
      context: projectCenterHostContext,
    );
    return {...summary, ..._projectCenterMeta()};
  }

  /// Grows the discovery generation: features rebuild their cached profile
  /// and runtime snapshots on their next request.
  void growDiscovery() => discoveryGeneration++;

  Future<void> shutdownFeatures() async {
    final center = _projectCenter;
    if (center != null) {
      await center.shutdown();
      // Released: should closing be aborted later, the next call reopens it.
      if (_projectCenter == center) _projectCenter = null;
    }
    await featurePlugins.shutdown();
  }
}
