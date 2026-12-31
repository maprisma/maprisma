/// Compare three rounds per setup. Keep the input order for display and
/// rank only complete, consistent results with evidence for this goal.
Map<String, dynamic> rankSetups(
  String goal,
  List<Map<String, dynamic>> candidates,
  List<List<Map<String, dynamic>>> trials,
) {
  final rows = <Map<String, dynamic>>[];
  final scores = <({int index, num score})>[];
  for (var i = 0; i < candidates.length; i++) {
    final (row, score) = _summarize(
      goal,
      candidates[i],
      i < trials.length ? trials[i] : const [],
    );
    rows.add(row);
    if (score != null) scores.add((index: i, score: score));
  }

  final maximize = goal == 'long_context' || goal == 'several_agents';
  scores.sort(
    (a, b) =>
        maximize ? b.score.compareTo(a.score) : a.score.compareTo(b.score),
  );
  final result = <String, dynamic>{'goal': goal, 'rows': rows};
  if (scores.isEmpty) return result;
  final best = scores.first;
  if (scores.length > 1) {
    final next = scores[1].score;
    // A small timing or power difference can be measurement noise.
    if (maximize ? next == best.score : next <= best.score * 1.05) {
      return result;
    }
  }
  result['winner'] = best.index;
  return result;
}

num? _median(List<num> values) {
  if (values.length != 3) return null;
  values.sort();
  return values[1];
}

int? _elapsed(Map run) {
  final value = run['ms'];
  return value is int && value >= 0 ? value : null;
}

bool _hasError(Map run) => run.containsKey('error') && run['error'] != false;

(Map<String, dynamic>, num?) _summarize(
  String goal,
  Map<String, dynamic> candidate,
  List<Map<String, dynamic>> rounds,
) {
  final direct = <num>[], agent = <num>[], file = <num>[], total = <num>[];
  final power = <num>[], contexts = <int>[], slots = <int>[];
  var passed = 0;
  final issues = <String>{if (rounds.length != 3) 'failed'};
  for (final round in rounds.take(3)) {
    if (round['changed'] == true) issues.add('changed');
    final context = round['context'], parallel = round['parallel'];
    if (context is int && context > 0) contexts.add(context);
    if (parallel is int && parallel > 0) slots.add(parallel);

    final baseline = round['direct'];
    final math = round['agent_run'];
    final read = round['file_run'];
    if (round.containsKey('refused') ||
        round['agent'] != candidate['agent'] ||
        round['model'] != candidate['model'] ||
        round['goal'] != goal ||
        round.containsKey('key') && round['key'] != candidate['key'] ||
        baseline is! Map ||
        math is! Map ||
        read is! Map ||
        [round, baseline, math, read].any(_hasError)) {
      issues.add('failed');
      continue;
    }
    // Report completed timings even for a wrong answer. Only a fully
    // correct setup can be ranked.
    final baseMs = _elapsed(baseline),
        agentMs = _elapsed(math),
        fileMs = _elapsed(read);
    if (baseMs != null) direct.add(baseMs);
    if (agentMs != null) agent.add(agentMs);
    if (fileMs != null) file.add(fileMs);
    // Keep each pair together. Adding two separate medians can give a
    // different answer when the slowest requests occur in different rounds.
    if (agentMs != null && fileMs != null) {
      total.add(agentMs.toDouble() + fileMs);
    }
    final watts = round['power_w'];
    if (watts is num && watts.isFinite && watts > 0) power.add(watts);
    if (baseline['correct'] != true || math['correct'] != true) {
      issues.add('accuracy');
      continue;
    }
    if (read['tool'] != true) {
      issues.add('tools');
      continue;
    }
    if (read['correct'] != true) {
      issues.add('accuracy');
      continue;
    }

    passed++;
  }
  final contextChanged = contexts.toSet().length > 1;
  final parallelChanged = slots.toSet().length > 1;
  if (contextChanged || parallelChanged) {
    issues.add('changed');
  }
  final row = <String, dynamic>{
    'key': candidate['key'],
    'agent': candidate['agent'],
    'model': candidate['model'],
    if (candidate['revision'] is String) 'revision': candidate['revision'],
    'passed': passed,
    'direct_ms': ?_median(direct),
    'agent_ms': ?_median(agent),
    'file_ms': ?_median(file),
    'combined_ms': ?_median(total),
    'power_w': ?_median(power),
    if (contexts.length == 3 && !contextChanged) 'context': contexts.first,
    if (slots.length == 3 && !parallelChanged) 'parallel': slots.first,
  };
  final num? score = switch (goal) {
    'balanced' => _median(total),
    'fast' => row['agent_ms'],
    'coding' => row['file_ms'],
    'quiet' => row['power_w'],
    'long_context' => row['context'],
    'several_agents' => row['parallel'],
    _ => null,
  };
  if (score == null) issues.add('unknown');
  // Give the same explanation regardless of the order of the rounds.
  for (final reason in const [
    'changed',
    'failed',
    'tools',
    'accuracy',
    'unknown',
  ]) {
    if (issues.contains(reason)) {
      row['reason'] = reason;
      return (row, null);
    }
  }
  return (row, score);
}
