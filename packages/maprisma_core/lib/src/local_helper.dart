import 'dart:convert' show JsonEncoder, jsonEncode, utf8;
import 'dart:io';

import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;

import 'adapters.dart';
import 'agent_details.dart' show providerFact;
import 'desktop.dart' show whichIn;
import 'identity.dart';
import 'posix_ffi.dart';
import 'prompt_input.dart'
    show pinPromptDir, promptFilesDir, writePrivateFileAt;
import 'provider_scans.dart'
    show addressPort, formatEndpoint, localHosts, parseEndpoint;
import 'scan_files.dart';
import 'system_help.dart' show guardBackground;

/// local_helper: an agent connected to a local LLM server that answers AI
/// help questions with one of that server's models, without the web and
/// without tools. Any agent whose adapter has an advise fact (one question,
/// no tools, the model given by options) and what closes it in can be it;
/// which agent, provider and model is the user's choice (Settings › AI help),
/// and the app suggests one: the largest chat model the graphics card holds.
///
/// Nothing promises that a question stays on this PC: a listener on a
/// loopback port is no proof of inference here (a proxy, or Ollama's cloud
/// models, can pass it on). Every send names the helper and its server's
/// address, with the warning that it may pass the question on; private data
/// needs the user's consent for that one helper (helperConsentId). Its run
/// never reads the agent's live settings (2.2.7): one parse of the agent's
/// providers file gives both the endpoint the consent id keys on and the
/// run's own profile (helperSnapshot), written into a new private folder for
/// that one run and removed after it (withHelperRun), so the provider,
/// endpoint and model the run uses are the ones resolved and approved. The order
/// is a preference only: llama.cpp and LM Studio first; Ollama, vLLM, Jan,
/// KoboldCpp and Strata after them.

/// Model names that are not chat models: speech, embeddings, rerankers,
/// tokenizers, vision parts.
final notChat = RegExp(
  r'tts|whisper|embed|rerank|tokenizer|mmproj|clip|vae|diffusion|flux|sdxl|'
  r'stable-?diffusion|speech|asr|vision-encoder',
  caseSensitive: false,
);
const gpuShare = 0.85;

/// Local LLM servers offered after llama.cpp and LM Studio (see above),
/// with their usual port.
const lastRuntimes = {
  'ollama': 11434,
  'vllm': 8000,
  'jan': 6767,
  'koboldcpp': 5001,
  'strata': 8080,
};
const _firstPorts = {'llamacpp': 8080, 'lmstudio': 1234};

bool _runtimeOnPort(Map rt, Object? port) {
  if (port is! int) return false;
  final at = addressPort('${rt['address'] ?? ''}');
  if (at != null) return at == port;
  return (lastRuntimes[rt['key']] ?? _firstPorts[rt['key']]) == port;
}

const minBytes = 2 * 1024 * 1024 * 1024;

/// address: the provider's endpoint shortened for display (labels);
/// endpoint: that endpoint exactly as the agent's file has it (what the run
/// sends to; consent keys on it); folder: the agent's settings folder the
/// provider was read from (part of the consent id; the run never uses it:
/// it gets withHelperRun's folder).
typedef HelperCandidate = ({
  String agent,
  String provider,
  String runtime,
  String model,
  int size,
  String address,
  String endpoint,
  String folder,
});

/// The local helper's run never reads the agent's live settings (2.2.7, as
/// AI Agents Map 2.3.9). helperSnapshot parses the agent's providers file
/// once; the consent id (helperConsentId, unchanged) and the run's own
/// profile both come from that one parse: a new private folder per run
/// (withHelperRun: 0700, under `$XDG_RUNTIME_DIR/maprisma/helper-runs` or
/// `~/.cache/maprisma/helper-runs`, removed afterwards) holding only a
/// models.json we write with one provider ([snapshotProvider]), the approved
/// endpoint, the chosen model and the key that parse read. The variable that
/// moves the agent's settings folder points there for the run (adviseEnv),
/// an argv with the option that would move it is refused (adviseArgv), and
/// inherited variables that could point the run elsewhere are not passed on
/// ([_steering]). Only a provider of the file the agent itself reads them
/// from (exact name, exact endpoint) can be the helper. advisePin: (variable,
/// option that move the folder, file of its providers) from the adapter's
/// [advise] table (profile_env, profile_option, providers_file; for an
/// add-on signed before them, from the app's own adapter:
/// addons.withNewerFacts), or null: such an agent, or one whose providers
/// file is not Pi's models.json (the only form a snapshot is written in), is
/// never offered (advisers) and never started (adviseArgv, withHelperRun).
({String env, String option, String file})? advisePin(Adapter adapter) {
  final advise = adapter.table('advise'), details = adapter.table('details');
  final env = advise['profile_env'],
      option = advise['profile_option'],
      file = advise['providers_file'];
  if (env is! String ||
      option is! String ||
      file is! String ||
      !RegExp(r'^[A-Z_][A-Z0-9_]{0,63}$').hasMatch(env) ||
      !RegExp(r'^--[a-z0-9-]{1,40}$').hasMatch(option) ||
      !RegExp(r'^[A-Za-z0-9_.-]{1,64}$').hasMatch(file) ||
      file == '.' ||
      file == '..' ||
      file != snapshotFile ||
      '${details['reader'] ?? ''}'.isEmpty) {
    return null;
  }
  return (env: env, option: option, file: file);
}

/// Pi's providers file: the only form a run's snapshot is written in.
const snapshotFile = 'models.json';

/// The run's one provider: not a built-in Pi id, so no built-in models,
/// stored logins or base-URL variables of Pi apply to it.
const snapshotProvider = 'maprisma-helper';

/// What a snapshot keeps of the chosen model's entry: never a baseUrl or
/// headers of its own.
const _snapshotModelKeys = [
  'input',
  'reasoning',
  'compat',
  'contextWindow',
  'maxTokens',
];

/// Inherited variables that could move the run's settings or its requests:
/// Pi's own (PI_*), base-URL overrides of built-in providers, proxies, and
/// Node options (the run's code).
final _steering = RegExp(
  r'^(PI_.*|.*_BASE_URL|.*_RESOURCE_NAME|.*_PROXY|NODE_OPTIONS)$',
  caseSensitive: false,
);

/// The settings folder the agent's providers are read from ([details].dir,
/// `~` expanded as ScanFiles.expand does), or null when the agent cannot be
/// pinned. Its helper runs never use it: they get withHelperRun's folder.
String? helperProfileDir(Adapter adapter, String home) {
  if (advisePin(adapter) == null || home.isEmpty) return null;
  final dir = adapter.table('details')['dir'];
  if (dir is! String || dir.isEmpty) return null;
  final path = dir == '~'
      ? home
      : dir.startsWith('~/')
      ? p.join(home, dir.substring(2))
      : dir;
  return p.isAbsolute(path) ? path : null;
}

/// A provider the pinned run uses exactly: local, from the file the agent
/// reads its providers from (exact name), with an endpoint.
bool _pinnedProvider(
  ({String env, String option, String file}) pin,
  Map provider,
) =>
    provider['local'] == true &&
    provider['source'] == pin.file &&
    provider['endpoint'] is String &&
    (provider['endpoint'] as String).isNotEmpty;

/// The usual port of a local LLM server, by its key (llm_engine ports[0]).
int? helperDefaultPort(String runtime) =>
    lastRuntimes[runtime] ?? _firstPorts[runtime];

/// Normalizes a local LLM endpoint to `host:port`, plus `https://` and a path
/// other than `/v1` when set (formatEndpoint), for both labels and consent
/// ids; "" when it is no usable address. [defaultPort] applies only to
/// schemeless host-only addresses (`OLLAMA_HOST=127.0.0.1`).
String normalizeHelperAddress(String raw, [int? defaultPort, int? maxPath]) {
  final endpoint = parseEndpoint(raw, defaultPort);
  return endpoint == null ? '' : formatEndpoint(endpoint, maxPath: maxPath);
}

/// candidate_address: the endpoint the agent will contact for this provider,
/// always from the provider's own configured address or port first; the
/// detected server's address ([rt], else [fallback]) only when the provider
/// names neither.
String candidateAddress(
  Map provider, [
  Map? rt,
  String fallback = '',
  String runtimeKey = '',
]) {
  final defaultPort = helperDefaultPort(
    runtimeKey.isNotEmpty ? runtimeKey : '${rt?['key'] ?? ''}',
  );
  final rtAddr = normalizeHelperAddress(
    rt != null ? '${rt['address'] ?? ''}' : fallback,
    defaultPort,
  );
  final rawProvAddr = '${provider['address'] ?? ''}'.trim();
  final rawPort = provider['port'];
  final provPort = rawPort is int && rawPort > 0 && rawPort <= 65535
      ? rawPort
      : null;
  if (rawProvAddr.isNotEmpty) {
    return normalizeHelperAddress(rawProvAddr, provPort ?? defaultPort);
  }
  if (provPort != null) {
    final parsed = parseEndpoint(rtAddr);
    if (parsed != null && parsed.port == provPort) return rtAddr;
    final host = parsed != null && localHosts.contains(parsed.host)
        ? (parsed.host.contains(':') ? '[${parsed.host}]' : parsed.host)
        : '127.0.0.1';
    return '$host:$provPort';
  }
  return rtAddr;
}

/// One local-helper run's values: the helper as the agent's providers file
/// has it (its exact endpoint, for the consent id) and the run's own
/// providers file (models.json text), both from one parse of that file.
typedef HelperRun = ({HelperCandidate helper, String profile});

/// The run's models.json: [snapshotProvider] with the approved [endpoint],
/// the provider's api and key (and authHeader) as [entry] has them, and one
/// model (its id, and only [_snapshotModelKeys] of its entry: never a
/// baseUrl or headers of its own). No other provider, setting or file.
String helperProfileText(Map entry, String endpoint, String model) {
  final models = entry['models'] is List ? entry['models'] as List : const [];
  final Map own =
      models.whereType<Map>().where((m) => m['id'] == model).firstOrNull ??
      const {};
  final api =
      [
        entry['api'],
        own['api'],
      ].whereType<String>().where((a) => a.isNotEmpty).firstOrNull ??
      'openai-completions';
  return const JsonEncoder.withIndent('  ').convert({
    'providers': {
      snapshotProvider: {
        'baseUrl': endpoint,
        'api': api,
        if (entry['apiKey'] is String) 'apiKey': entry['apiKey'],
        if (entry['authHeader'] is bool) 'authHeader': entry['authHeader'],
        'models': [
          {
            'id': model,
            'name': model,
            for (final k in _snapshotModelKeys)
              if (own.containsKey(k)) k: own[k],
          },
        ],
      },
    },
  });
}

/// resolve_candidate: the helper as the agent's providers file in its
/// settings folder has it now, from one parse of that file ([readJson],
/// ScanFiles.json by default): its provider's exact endpoint (and shortened
/// for display) and the run's profile (helperProfileText) from the same
/// entry. Null when [adapter] cannot be pinned, or that provider is gone, no
/// longer local or not one the pinned run would use exactly. Every consent
/// check and every run goes through it, so a provider moved to another
/// endpoint asks for consent again, and a run sends only to the endpoint its
/// consent was checked for.
HelperRun? helperSnapshot(
  HelperCandidate c,
  Adapter? adapter,
  String home, [
  Map<String, dynamic> Function(String path)? readJson,
]) {
  final pin = adapter == null ? null : advisePin(adapter);
  final folder = adapter == null ? null : helperProfileDir(adapter, home);
  if (pin == null || folder == null) return null;
  final Object? entry;
  try {
    final read =
        readJson ?? ScanFiles(AppIdentity(environment: {'HOME': home})).json;
    final providers = read(p.join(folder, pin.file))['providers'];
    entry = providers is Map ? providers[c.provider] : null;
  } on Object {
    return null;
  }
  if (entry is! Map) return null;
  final provider = providerFact(c.provider, entry['baseUrl'], source: pin.file);
  if (!_pinnedProvider(pin, provider)) return null;
  final endpoint = provider['endpoint'] as String;
  return (
    helper: (
      agent: c.agent,
      provider: c.provider,
      runtime: c.runtime,
      model: c.model,
      size: c.size,
      address: candidateAddress(provider, null, c.address, c.runtime),
      endpoint: endpoint,
      folder: folder,
    ),
    profile: helperProfileText(entry, endpoint, c.model),
  );
}

/// The helper of helperSnapshot alone (labels, consent ids shown).
HelperCandidate? liveHelper(
  HelperCandidate c,
  Adapter? adapter,
  String home, [
  Map<String, dynamic> Function(String path)? readJson,
]) => helperSnapshot(c, adapter, home, readJson)?.helper;

/// local_helper.snapshot for a helper listed earlier (its exact endpoint
/// given): one parse now, refused (FormatException, nothing started) when
/// it cannot be pinned or its endpoint has moved since it was listed.
HelperRun helperRunFor(
  HelperCandidate listed,
  Adapter adapter,
  String home, [
  Map<String, dynamic> Function(String path)? readJson,
]) {
  final run = helperSnapshot(listed, adapter, home, readJson);
  if (run == null ||
      listed.endpoint.isEmpty ||
      run.helper.endpoint != listed.endpoint) {
    throw const FormatException('This helper is not ready');
  }
  return run;
}

/// The local helper as the core listed it for a worker (`helper`: its
/// provider, runtime, model and exact endpoint), or null for an agent.
HelperCandidate? listedHelper(Map data, Adapter adapter, String home) {
  final helper = data['helper'];
  if (helper is! Map) return null;
  return (
    agent: data['command'] as String,
    provider: '${helper['provider']}',
    runtime: '${helper['runtime']}',
    model: '${helper['model']}',
    size: 0,
    address: '${helper['address'] ?? ''}',
    endpoint: helper['endpoint'] is String ? helper['endpoint'] as String : '',
    folder: helperProfileDir(adapter, home) ?? '',
  );
}

/// Where the helper runs' own folders are made:
/// `$XDG_RUNTIME_DIR/maprisma/helper-runs` when that runtime folder is a
/// real 0700 folder of this account (promptFilesDir), else
/// `~/.cache/maprisma/helper-runs`.
String helperRunsDir(Map<String, String> env, String home, {Posix? posix}) =>
    promptFilesDir(
      env,
      p.join(home, '.cache', 'maprisma', 'helper-runs'),
      posix: posix,
      folder: 'helper-runs',
    );

/// One helper run in a settings folder of its own: new (0700) in
/// helperRunsDir, pinned like the private prompt folders (pinPromptDir: this
/// account's, never a link), holding only [run]'s profile as models.json
/// (0600). [body] gets the run's environment (adviseEnv). The folder is
/// removed when [body] ends: after the run, and also when it failed, timed
/// out or was cancelled (boundedOutput and runLookUp have ended its process
/// group by then).
Future<T> withHelperRun<T>(
  HelperRun run,
  Adapter adapter,
  Map<String, String> env,
  String home,
  Future<T> Function(Map<String, String> runEnv) body, {
  Posix? posix,
}) async {
  final pin = advisePin(adapter);
  if (pin == null || run.profile.isEmpty) {
    throw const FormatException('This helper is not ready');
  }
  final io = posix ?? Posix();
  final base = helperRunsDir(env, home, posix: io);
  io.close(pinPromptDir(base, io));
  final folder = Directory(base).createTempSync('run-');
  try {
    final fd = io.openAt(-100, folder.path, Posix.directory | Posix.noFollow);
    try {
      final st = io.statFull(fd);
      if (st.mode & 0xf000 != 0x4000 || st.uid != io.uid) {
        throw FileSystemException('Unsafe helper folder', folder.path);
      }
      io.chmod(fd, 0x1c0);
      writePrivateFileAt(io, fd, pin.file, utf8.encode(run.profile));
    } finally {
      io.close(fd);
    }
    return await body(adviseEnv(adapter, env, folder.path));
  } finally {
    try {
      folder.deleteSync(recursive: true);
    } on FileSystemException {
      // gone already
    }
  }
}

/// advise_env: the environment of one helper run in withHelperRun's
/// [folder]: [env] without [_steering] variables, the provider watch kept
/// from starting LLMs for it, and the agent's settings folder variable set
/// to [folder]. Refused (FormatException) when the agent cannot be pinned.
Map<String, String> adviseEnv(
  Adapter adapter,
  Map<String, String> env,
  String folder,
) {
  final pin = advisePin(adapter);
  if (pin == null || folder.isEmpty || !p.isAbsolute(folder)) {
    throw const FormatException('This helper is not ready');
  }
  return {
    for (final e in env.entries)
      if (!_steering.hasMatch(e.key)) e.key: e.value,
    'MAPRISMA_NO_PROVIDERS': '1',
    pin.env: folder,
  };
}

Map<String, String> helperKey(HelperCandidate c) => {
  'agent': c.agent,
  'provider': c.provider,
  'model': c.model,
};

/// advisers: installed agents that can be the helper (an advise fact, what
/// closes them in, a settings folder its run can be pinned to, the program on
/// PATH).
List<Adapter> advisers(
  List<Adapter> adapters,
  Set<String> installed,
  String? path,
) => [
  for (final a in adapters)
    if (a.facts.containsKey('advise') &&
        a.facts.containsKey('closed') &&
        advisePin(a) != null &&
        installed.contains(a.command) &&
        whichIn(a.command, path) != null)
      a,
];

/// candidates: every (agent, local LLM it is connected to, chat model of
/// that LLM), for agents whose run can be pinned (helperProfileDir under
/// [home]) and providers of the file that folder's agent reads them from
/// (_pinnedProvider). providersOf: the agent's providers (name, local,
/// runtime, endpoint, source);
/// runtimes: (key, name, installed, models); sizeOf: a model's file size.
/// Those on servers in [lastRuntimes] (Ollama, vLLM, Jan, KoboldCpp, Strata)
/// come after llama.cpp and LM Studio. A provider is matched to the installed
/// server detected on its configured port first (its own runtime when two
/// share it, as localRuntime); else a provider on a port an installed
/// [lastRuntimes] server listens on (its usual one when its address names none)
/// is matched to that server unless the provider's own runtime is already on
/// that port (e.g. llama.cpp and Strata both default to 8080).
List<HelperCandidate> helperCandidates(
  List<Adapter> agents,
  List<Map> Function(Adapter) providersOf,
  List<Map> runtimes,
  int Function(Map runtime, String model) sizeOf,
  String home,
) {
  final found = <HelperCandidate>[];
  final lastPorts = <Object?, String>{
    for (final r in runtimes)
      if (r['installed'] == true && lastRuntimes.containsKey(r['key'])) ...{
        lastRuntimes[r['key']]: '${r['key']}',
        ?addressPort('${r['address'] ?? ''}'): '${r['key']}',
      },
  };
  for (final agent in agents) {
    final pin = advisePin(agent), folder = helperProfileDir(agent, home);
    if (pin == null || folder == null) continue;
    List<Map> providers;
    try {
      providers = providersOf(agent);
    } on Object {
      continue;
    }
    for (final provider in providers) {
      if (!_pinnedProvider(pin, provider)) continue;
      final usual = runtimes
          .where(
            (r) =>
                r['installed'] == true &&
                (provider['runtime'] == r['name'] ||
                    provider['runtime'] == r['key']),
          )
          .firstOrNull;
      final port = provider['port'];
      // The server detected on the configured port is the one asked.
      final here = [
        for (final r in runtimes)
          if (r['installed'] == true &&
              port is int &&
              addressPort('${r['address'] ?? ''}') == port)
            r,
      ];
      var rt = here.isNotEmpty
          ? (here.contains(usual) ? usual : here.first)
          : usual;
      if (rt == null) continue;
      // Another name on a demoted server's port (unless its own runtime is
      // already on that port, e.g. llama.cpp and Strata sharing 8080).
      final last = lastPorts[port];
      if (here.isEmpty &&
          last != null &&
          last != rt['key'] &&
          !_runtimeOnPort(rt, port)) {
        rt =
            runtimes
                .where((r) => r['installed'] == true && r['key'] == last)
                .firstOrNull ??
            rt;
      }
      final address = candidateAddress(provider, rt);
      for (final model in rt['models'] as List? ?? const []) {
        final name = '$model';
        if (notChat.hasMatch(name)) continue;
        int size;
        try {
          size = sizeOf(rt, name);
        } on Object {
          size = 0;
        }
        found.add((
          agent: agent.command,
          provider: '${provider['name']}',
          runtime: '${rt['key']}',
          model: name,
          size: size,
          address: address,
          endpoint: provider['endpoint'] as String,
          folder: folder,
        ));
      }
    }
  }
  return [...found.where((c) => !helperLast(c)), ...found.where(helperLast)];
}

/// last: a helper on a server offered after llama.cpp and LM Studio (Ollama,
/// vLLM, Jan, KoboldCpp, Strata). A preference only, no promise about where a
/// question goes.
bool helperLast(HelperCandidate c) => lastRuntimes.containsKey(c.runtime);

/// Earlier forms (`local-helper:…`, keyed on a shortened, normalized
/// endpoint) never match: those approvals are asked again.
const localConsentPrefix = 'local-helper-v2:';

/// consentId: the helper as the user approves it for private data (the
/// activity log): an agent by its command; the local helper by a digest of
/// its agent, the settings folder its run is pinned to, provider, exact
/// configured endpoint (as the agent's file has it: never shortened or
/// normalized) and model, so that any other destination asks again. A local
/// helper without an exact endpoint or pinned folder has no id ("") and is
/// never approved.
String helperConsentId(String command, [HelperCandidate? c]) {
  if (c == null) return command;
  if (c.endpoint.isEmpty || c.folder.isEmpty) return '';
  final exact = jsonEncode([
    c.agent,
    c.folder,
    c.provider,
    c.endpoint,
    c.model,
  ]);
  return '$localConsentPrefix${sha256.convert(utf8.encode(exact))}';
}

/// suggest: the largest chat model that fits the card (with room for its
/// context); without sizes or a card the first one.
HelperCandidate? suggestHelper(List<HelperCandidate> found, int vram) {
  if (found.isEmpty) return null;
  final limit = vram != 0 ? vram * gpuShare : 0;
  final sized = [
    for (final c in found)
      if (c.size >= minBytes && (limit == 0 || c.size <= limit)) c,
  ];
  if (sized.isNotEmpty) {
    var best = sized.first;
    for (final c in sized) {
      if (c.size > best.size) best = c;
    }
    return best;
  }
  return found.any((c) => c.size != 0) ? null : found.first;
}

/// chosen: the helper confirmed in Settings, while it is still there.
HelperCandidate? chosenHelper(List<HelperCandidate> found, dynamic setting) {
  if (setting is! Map) return null;
  return found
      .where(
        (c) =>
            c.agent == setting['agent'] &&
            c.provider == setting['provider'] &&
            c.model == setting['model'],
      )
      .firstOrNull;
}

/// advise_argv: (argv, output format) for one question to the helper; the
/// prompt goes on stdin. Its provider is [snapshotProvider]: run it in
/// withHelperRun (its environment is adviseEnv's). Refused
/// (FormatException, nothing started): an agent that cannot be pinned, a
/// provider or model that is empty or starts with "-", and an argv that
/// would choose the agent's settings folder itself.
(List<String>, String) adviseArgv(
  Adapter adapter,
  HelperCandidate c,
  Map<String, String> env,
  String home,
) {
  final pin = advisePin(adapter), folder = helperProfileDir(adapter, home);
  if (pin == null || folder == null) {
    throw const FormatException('This helper is not ready');
  }
  if ([c.model, c.provider].any((v) => v.isEmpty || v.startsWith('-'))) {
    throw const FormatException('This helper is not ready');
  }
  final advise = adapter.table('advise');
  final argv = [for (final a in advise['argv'] as List) '$a'];
  final model = [for (final a in advise['model'] as List) '$a'];
  final fill = {'{model}': c.model, '{provider}': snapshotProvider};
  final full = [
    whichIn(c.agent, env['PATH']) ?? c.agent,
    ...argv.skip(1),
    for (final a in model) fill[a] ?? a,
  ];
  final closed = guardBackground(adapter, c.agent, full, env, home);
  if (closed
      .skip(1)
      .any((a) => a == pin.option || a.startsWith('${pin.option}='))) {
    throw const FormatException('This helper is not ready');
  }
  return (closed, '${advise['output'] ?? 'text'}');
}

/// label: "Pi · llama.cpp at 127.0.0.1:8080 · gemma-4-26B": the helper
/// with the server its question goes to.
String helperLabel(
  HelperCandidate c,
  String agentName,
  String runtimeName, [
  String address = '',
]) {
  final server = runtimeName.isNotEmpty ? runtimeName : c.provider;
  final raw = address.trim().isNotEmpty ? address.trim() : c.address.trim();
  final normalized = normalizeHelperAddress(
    raw,
    helperDefaultPort(c.runtime),
    120,
  );
  final at = normalized.isNotEmpty ? normalized : raw;
  return [
    agentName,
    at.isEmpty ? server : '$server at $at',
    c.model,
  ].where((s) => s.isNotEmpty).join(' · ');
}
