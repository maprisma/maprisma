import 'adapters.dart';
import 'desktop.dart' show whichIn;
import 'provider_scans.dart' show addressPort;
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
/// needs the user's consent for that one helper (helperConsentId). The order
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

typedef HelperCandidate = ({
  String agent,
  String provider,
  String runtime,
  String model,
  int size,
  String address,
});

/// Normalizes a local LLM server address to `host:port` (or `host` when no
/// port or default port applies) for both labels and consent ids.
String normalizeHelperAddress(String raw, [int? defaultPort]) {
  final cleaned = raw.trim().replaceFirst(RegExp(r'/+$'), '');
  if (cleaned.isEmpty) return '';
  final hasScheme = cleaned.contains('://');
  final candidate = hasScheme
      ? cleaned
      : 'http://${cleaned == '::1' ? '[::1]' : cleaned}';
  final uri = Uri.tryParse(candidate);
  if (uri != null && uri.host.isNotEmpty) {
    final host = uri.host.contains(':') ? '[${uri.host}]' : uri.host;
    final port = uri.hasPort && uri.port > 0 && uri.port <= 65535
        ? uri.port
        : defaultPort;
    return port != null ? '$host:$port' : host;
  }
  if (defaultPort != null && addressPort(cleaned) == null) {
    return '$cleaned:$defaultPort';
  }
  return cleaned;
}

String _candidateAddress(Map provider, Map rt) {
  final defaultPort = lastRuntimes[rt['key']];
  final rtAddr = normalizeHelperAddress('${rt['address'] ?? ''}', defaultPort);
  final rawProvAddr = '${provider['address'] ?? ''}'.trim();
  final rawPort = provider['port'];
  final provPort = rawPort is int && rawPort > 0 && rawPort <= 65535
      ? rawPort
      : null;
  if (rawProvAddr.isNotEmpty) {
    return normalizeHelperAddress(rawProvAddr, provPort ?? defaultPort);
  }
  if (provPort != null) {
    if (rtAddr.isNotEmpty && addressPort(rtAddr) == provPort) {
      return rtAddr;
    }
    final parsed = rtAddr.isNotEmpty ? Uri.tryParse('http://$rtAddr') : null;
    final host = parsed != null &&
            const {'127.0.0.1', 'localhost', '::1', '0.0.0.0'}
                .contains(parsed.host)
        ? (parsed.host.contains(':') ? '[${parsed.host}]' : parsed.host)
        : '127.0.0.1';
    return '$host:$provPort';
  }
  return rtAddr;
}

Map<String, String> helperKey(HelperCandidate c) => {
  'agent': c.agent,
  'provider': c.provider,
  'model': c.model,
};

/// advisers: installed agents that can be the helper (an advise fact and
/// what closes them in, the program on PATH).
List<Adapter> advisers(
  List<Adapter> adapters,
  Set<String> installed,
  String? path,
) => [
  for (final a in adapters)
    if (a.facts.containsKey('advise') &&
        a.facts.containsKey('closed') &&
        installed.contains(a.command) &&
        whichIn(a.command, path) != null)
      a,
];

/// candidates: every (agent, local LLM it is connected to, chat model of
/// that LLM). providersOf: the agent's providers (name, local, runtime);
/// runtimes: (key, name, installed, models); sizeOf: a model's file size.
/// Those on servers in [lastRuntimes] (Ollama, vLLM, Jan, KoboldCpp, Strata)
/// come after llama.cpp and LM Studio. A provider on a port an installed
/// [lastRuntimes] server listens on (its usual one when its address names none)
/// is matched to that server unless the provider's own runtime is already on
/// that port (e.g. llama.cpp and Strata both default to 8080).
List<HelperCandidate> helperCandidates(
  List<Adapter> agents,
  List<Map> Function(Adapter) providersOf,
  List<Map> runtimes,
  int Function(Map runtime, String model) sizeOf,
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
    List<Map> providers;
    try {
      providers = providersOf(agent);
    } on Object {
      continue;
    }
    for (final provider in providers) {
      if (provider['local'] != true) continue;
      var rt = runtimes
          .where(
            (r) =>
                r['installed'] == true &&
                (provider['runtime'] == r['name'] ||
                    provider['runtime'] == r['key']),
          )
          .firstOrNull;
      if (rt == null) continue;
      // Another name on a demoted server's port (unless its own runtime is
      // already on that port, e.g. llama.cpp and Strata sharing 8080).
      final last = lastPorts[provider['port']];
      if (last != null &&
          last != rt['key'] &&
          !_runtimeOnPort(rt, provider['port'])) {
        rt =
            runtimes
                .where((r) => r['installed'] == true && r['key'] == last)
                .firstOrNull ??
            rt;
      }
      final address = _candidateAddress(provider, rt);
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

/// consentId: the helper as the user approves it for private data (the
/// activity log): an agent by its command, the local helper by agent,
/// provider, server, normalized address (host:port) and model, so changing
/// the model, server or port asks again.
String helperConsentId(String command, [HelperCandidate? c]) => c == null
    ? command
    : 'local-helper:${c.agent}:${c.provider}:${c.runtime}:${c.address}:${c.model}';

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
/// prompt goes on stdin.
(List<String>, String) adviseArgv(
  Adapter adapter,
  HelperCandidate c,
  Map<String, String> env,
  String home,
) {
  final advise = adapter.table('advise');
  final argv = [for (final a in advise['argv'] as List) '$a'];
  final model = [for (final a in advise['model'] as List) '$a'];
  final fill = {'{model}': c.model, '{provider}': c.provider};
  final full = [
    whichIn(c.agent, env['PATH']) ?? c.agent,
    ...argv.skip(1),
    for (final a in model) fill[a] ?? a,
  ];
  return (
    guardBackground(adapter, c.agent, full, env, home),
    '${advise['output'] ?? 'text'}',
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
  final raw = address.trim().isNotEmpty ? address.trim() : c.address;
  final at = normalizeHelperAddress(raw, lastRuntimes[c.runtime]);
  return [
    agentName,
    at.isEmpty ? server : '$server at $at',
    c.model,
  ].where((s) => s.isNotEmpty).join(' · ');
}
