import 'dart:convert' show jsonEncode, utf8;

import 'package:crypto/crypto.dart' show sha256;
import 'package:path/path.dart' as p;

import 'adapters.dart';
import 'desktop.dart' show whichIn;
import 'provider_scans.dart'
    show addressPort, formatEndpoint, localHosts, parseEndpoint;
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
/// needs the user's consent for that one helper (helperConsentId). Its run is
/// pinned to the agent's own settings folder its provider was read from
/// (advisePin, helperProfileDir, adviseArgv), so the provider, endpoint and
/// model the run uses are the ones resolved and approved. The order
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
/// provider was read from and the run is pinned to.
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

/// The local helper's run is pinned to the agent's own settings folder (its
/// "profile"): the variable that would move that folder is set, for the run,
/// to the folder its [details] reader read the provider from, and only a
/// provider of the file the agent itself reads it from (exact name, exact
/// endpoint) can be the helper. advisePin: (variable, option that move the
/// folder, file of its providers) from the adapter's [advise] table
/// (profile_env, profile_option, providers_file; for an add-on signed before
/// them, from the app's own adapter: addons.withNewerFacts), or null: such an
/// agent is never offered (advisers) and never started (adviseArgv).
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
      '${details['reader'] ?? ''}'.isEmpty) {
    return null;
  }
  return (env: env, option: option, file: file);
}

/// The settings folder the agent's providers are read from ([details].dir,
/// `~` expanded as ScanFiles.expand does) and its helper run is pinned to,
/// or null when the agent cannot be pinned.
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

/// resolve_candidate: the helper with its provider's endpoint as the agent's
/// config in its pinned settings folder names it now ([providersOf] reads it
/// again), or null when [adapter] cannot be pinned, or that provider is gone,
/// no longer local or not one the pinned run would use exactly. Every
/// consent check and every send of the activity log goes through it, so a
/// provider moved to another endpoint asks for consent again, even with a
/// helper picked before.
HelperCandidate? liveHelper(
  HelperCandidate c,
  Adapter? adapter,
  String home,
  List<Map> Function(Adapter adapter) providersOf,
) {
  final pin = adapter == null ? null : advisePin(adapter);
  final folder = adapter == null ? null : helperProfileDir(adapter, home);
  if (adapter == null || pin == null || folder == null) return null;
  final List<Map> providers;
  try {
    providers = providersOf(adapter);
  } on Object {
    return null;
  }
  final provider = providers
      .where((p) => '${p['name']}' == c.provider)
      .firstOrNull;
  if (provider == null || !_pinnedProvider(pin, provider)) return null;
  return (
    agent: c.agent,
    provider: c.provider,
    runtime: c.runtime,
    model: c.model,
    size: c.size,
    address: candidateAddress(provider, null, c.address, c.runtime),
    endpoint: provider['endpoint'] as String,
    folder: folder,
  );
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

/// advise_argv: (argv, output format, environment) for one question to the
/// helper; the prompt goes on stdin. The environment is [env] with the agent
/// pinned to its settings folder (advisePin's variable set to
/// helperProfileDir) and the provider watch kept from starting LLMs for it.
/// Refused (FormatException, nothing started): an agent that cannot be
/// pinned, a provider or model that is empty or starts with "-", and an argv
/// that would choose the agent's settings folder itself.
(List<String>, String, Map<String, String>) adviseArgv(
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
  final fill = {'{model}': c.model, '{provider}': c.provider};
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
  return (
    closed,
    '${advise['output'] ?? 'text'}',
    {...env, 'MAPRISMA_NO_PROVIDERS': '1', pin.env: folder},
  );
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
