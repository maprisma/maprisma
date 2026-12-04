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
/// is a preference only: llama.cpp, LM Studio and the others first, Ollama
/// last.

/// Model names that are not chat models: speech, embeddings, rerankers,
/// tokenizers, vision parts.
final notChat = RegExp(
  r'tts|whisper|embed|rerank|tokenizer|mmproj|clip|vae|diffusion|flux|sdxl|'
  r'stable-?diffusion|speech|asr|vision-encoder',
  caseSensitive: false,
);
const gpuShare = 0.85;

/// Local LLM servers offered last (see above), with their usual port.
const lastRuntimes = {'ollama': 11434};
const minBytes = 2 * 1024 * 1024 * 1024;

typedef HelperCandidate = ({
  String agent,
  String provider,
  String runtime,
  String model,
  int size,
});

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
/// Those on Ollama come last. A provider on the port an installed Ollama
/// listens on (its usual one when its address names none) is Ollama,
/// whatever its name.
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
      // Another name on Ollama's port: it is Ollama's, offered as such.
      final last = lastPorts[provider['port']];
      if (last != null && last != rt['key']) {
        rt =
            runtimes
                .where((r) => r['installed'] == true && r['key'] == last)
                .firstOrNull ??
            rt;
      }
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
        ));
      }
    }
  }
  return [...found.where((c) => !helperLast(c)), ...found.where(helperLast)];
}

/// last: a helper on a server offered last (Ollama). A preference only, no
/// promise about where a question goes.
bool helperLast(HelperCandidate c) => lastRuntimes.containsKey(c.runtime);

/// consentId: the helper as the user approves it for private data (the
/// activity log): an agent by its command, the local helper by agent,
/// provider, server and model, so another model or server is asked again.
String helperConsentId(String command, [HelperCandidate? c]) => c == null
    ? command
    : 'local-helper:${c.agent}:${c.provider}:${c.runtime}:${c.model}';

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
  var at = address.trim();
  if (at.isNotEmpty &&
      addressPort(at) == null &&
      lastRuntimes[c.runtime] != null) {
    at = '${at.replaceFirst(RegExp(r'/+$'), '')}:${lastRuntimes[c.runtime]}';
  }
  return [
    agentName,
    at.isEmpty ? server : '$server at $at',
    c.model,
  ].where((s) => s.isNotEmpty).join(' · ');
}
