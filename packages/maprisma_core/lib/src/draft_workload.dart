import 'dart:async';
import 'dart:math' as math;

typedef ProbeRequest = Future<Map?> Function(String path, [Map? body]);

const _reserve = 256;
const _maxInput = 32768;
const _warmRounds = 3;
const _refused = {'refused': 'probe'};

// Use different observations across the entire window. A short sequence
// repeated thousands of times can hide attention and prompt-cache problems.
String _observations(int first) {
  const sites = [
    'Mill Creek',
    'Pine Ridge',
    'South Fork',
    'Willow Bay',
    'East Bank',
  ];
  const notes = [
    'The water was clear after light rain. No maintenance was needed.',
    'Leaves partially covered the inlet. The crew cleared it before sampling.',
    'The backup gauge confirmed the reading within two millimetres.',
    'A brief rise followed the morning storm. Inspect the footbridge tomorrow.',
    'The solar panel was shaded at noon. Check the battery on the next visit.',
    'A fallen branch was removed from the channel downstream.',
    'The team replaced the worn scale and photographed the reference mark.',
  ];
  final text = StringBuffer();
  if (first == 0) {
    text.writeln(
      'Field survey: stream gauges and maintenance notes. Measurements are in metric units.',
    );
  }
  for (var i = first; i < first + 128; i++) {
    text.writeln(
      'Day ${1 + i ~/ 5}, ${sites[i % sites.length]} — '
      'depth ${65 + (i * 47) % 141} cm, temperature ${7 + (i * 13) % 17}.${i % 10} C. '
      '${notes[(i * 3 + i ~/ 5) % notes.length]}',
    );
  }
  return text.toString();
}

Future<List<int>> _tokens(
  ProbeRequest request,
  String text, {
  bool first = false,
}) async {
  final response = await request('/tokenize', {
    'content': text,
    'add_special': first,
  }).timeout(const Duration(seconds: 10));
  final ids = response?['tokens'];
  if (ids is! List ||
      ids.isEmpty ||
      ids.length > 65536 ||
      !ids.every((id) => id is int && id >= 0 && id <= 0x7fffffff)) {
    throw const FormatException('Invalid tokenization');
  }
  return ids.cast<int>();
}

// Reject blank, punctuation-only and degenerate single-character output
// without requiring an English response or storing any generated text.
bool _substantive(String text) {
  final letters = RegExp(r'[\p{L}\p{N}]', unicode: true).allMatches(text);
  final first = letters.firstOrNull?[0];
  return first != null && letters.any((match) => match[0] != first);
}

Future<double> _generate(
  ProbeRequest request,
  List<int> prompt,
  int count,
  Duration timeout,
) async {
  final response = await request('/completion', {
    'prompt': prompt,
    'n_predict': count,
    'ignore_eos': true,
    'temperature': 0,
    'cache_prompt': false,
    'stream': false,
  }).timeout(timeout);
  final timings = response?['timings'];
  final content = response?['content'];
  if (response?['truncated'] != false ||
      response?['tokens_evaluated'] is! int ||
      response?['tokens_evaluated'] != prompt.length ||
      response?['tokens_predicted'] is! int ||
      response?['tokens_predicted'] != count ||
      timings is! Map ||
      timings['predicted_n'] is! int ||
      timings['predicted_n'] != count ||
      content is! String ||
      !_substantive(content)) {
    throw const FormatException('Incomplete generation');
  }
  final speed = timings['predicted_per_second'];
  if (speed is! num || !speed.isFinite || speed <= 0) {
    throw const FormatException('Missing generation rate');
  }
  return speed.toDouble();
}

/// Exercise the requested window once, then measure three identical short
/// generations with prompt caching disabled. Never return tokens or text.
Future<Map<String, dynamic>> runDraftWorkload(
  ProbeRequest request,
  int context,
  int startupMs,
  void Function(double) progress, {
  int Function()? clockMs,
}) async {
  if (context <= _reserve || startupMs < 0) return _refused;
  try {
    progress(.2);
    final target = math.min(context - _reserve, _maxInput);
    final ending = await _tokens(
      request,
      '\n\nSummarize recurring maintenance problems in the survey and recommend next steps.\nSummary:',
    );
    if (ending.length >= target) return _refused;
    final prompt = <int>[];
    final bodyLength = target - ending.length;
    for (var block = 0; block < 16 && prompt.length < bodyLength; block++) {
      final ids = await _tokens(
        request,
        _observations(block * 128),
        first: block == 0,
      );
      prompt.addAll(ids.take(bodyLength - prompt.length));
    }
    if (prompt.length != bodyLength) return _refused;
    prompt.addAll(ending);
    final warm = await _tokens(
      request,
      'Write a detailed field guide for students measuring water quality. '
      'Include equipment, sampling technique and safety.\nField guide\n1. Equipment\n',
      first: true,
    );
    if (warm.length + 64 > context) return _refused;
    progress(.3);
    await _generate(request, prompt, 24, const Duration(minutes: 5));
    progress(.7);
    final elapsed = <int>[];
    final speeds = <double>[];
    final watch = Stopwatch()..start();
    int now() => clockMs?.call() ?? watch.elapsedMilliseconds;
    for (var i = 0; i < _warmRounds; i++) {
      final start = now();
      speeds.add(
        await _generate(request, warm, 64, const Duration(minutes: 2)),
      );
      elapsed.add(math.max(1, now() - start));
      progress(.7 + .3 * (i + 1) / _warmRounds);
    }
    elapsed.sort();
    speeds.sort();
    return {
      'context': context,
      'tested_tokens': prompt.length,
      'startup_ms': startupMs,
      'warm_ms': elapsed[_warmRounds ~/ 2],
      'tokens_per_second': speeds[_warmRounds ~/ 2],
      'rounds': _warmRounds,
      'complete': prompt.length == context - _reserve,
    };
  } on Object {
    return _refused;
  }
}
