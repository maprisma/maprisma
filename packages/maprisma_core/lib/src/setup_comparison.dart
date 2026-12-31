import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

import 'agent_benchmark.dart';
import 'comparison_evidence.dart';
import 'provider_scans.dart';
import 'read_service.dart';
import 'setup_diagnostics.dart';
import 'setup_ranking.dart';
import 'tuning_temperature.dart';

typedef Candidate = Map<String, dynamic>;
typedef Evidence = Future<Candidate> Function(Candidate);
typedef Trial = Future<Candidate> Function(Candidate, void Function(double));

bool validComparison(Map params) {
  final rows = params['candidates'];
  if (params['goal'] == 'session' ||
      params.length != 2 ||
      rows is! List ||
      rows.length < 2 ||
      rows.length > 6) {
    return false;
  }
  final seen = <(String, String, String)>{};
  for (final row in rows) {
    if (row is! Map ||
        row.length != 4 ||
        row['revision'] is! String ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(row['revision']) ||
        !validBenchmarkRequest({
          'agent': row['agent'],
          'key': row['key'],
          'model': row['model'],
          'goal': params['goal'],
        }) ||
        !seen.add((row['key'], row['agent'], row['model']))) {
      return false;
    }
  }
  return true;
}

// The client needs to recognize the same setup, never executable paths,
// process IDs, or inventory details used to recognize it.
String? comparisonRevision(Map row, Map facts) {
  if (facts['stamp'] is! String || facts['stamp'].isEmpty) return null;
  final data = [
    row['key'],
    row['agent'],
    row['model'],
    facts['stamp'],
    facts['context'],
    facts['parallel'],
  ];
  return sha256.convert(utf8.encode(jsonEncode(data))).toString();
}

Future<Candidate> setupCandidates(ReadService reads) async {
  final rows = <Candidate>[];
  if (!Platform.isLinux) return {'candidates': rows};
  final runtimes = ProviderScans(reads.files).scan();
  for (final rt in runtimes.where(
    (r) => r.installed && r.running && benchmarkProviders.contains(r.key),
  )) {
    try {
      final setup = await diagnoseSetup(reads, {'key': rt.key});
      for (final path in (setup['paths'] as List).whereType<Map>()) {
        if (path['benchmark'] != true) continue;
        final row = <String, dynamic>{
          'key': rt.key,
          'agent': path['agent'],
          'model': path['model'],
        };
        final facts = await comparisonEvidence(reads, row);
        final revision = comparisonRevision(row, facts);
        if (revision != null) rows.add({...row, 'revision': revision});
      }
    } on Object {
      // A provider can disappear while another remains eligible.
    }
  }
  return {'candidates': rows};
}

Future<Candidate> compareSetups(
  ReadService reads,
  Map params,
  String relay,
  void Function(double) progress,
) async {
  if (!Platform.isLinux ||
      !RegExp(r'^/tmp/maprisma-check-[A-Za-z0-9]+$').hasMatch(relay)) {
    throw const FormatException('Invalid comparison');
  }
  return runComparison(
    params,
    progress,
    evidence: (row) =>
        comparisonEvidence(reads, Map.of(row)..remove('revision')),
    trial: (request, report) async {
      final power = <double>[];
      void sample() {
        final w = readTuningSensors().readings['power_w'];
        if (w is num && w.isFinite && w > 0) power.add(w.toDouble());
      }

      // Only the quiet goal needs additional samples on short runs.
      // CoreTasks owns the independent thermal stop throughout the job.
      final timer = request['goal'] == 'quiet'
          ? Timer.periodic(const Duration(milliseconds: 250), (_) => sample())
          : null;
      try {
        final result = await benchmarkAgent(
          reads,
          request,
          relay,
          report,
          comparison: true,
        );
        return {
          ...result,
          if (power.length >= 3)
            'power_w': power.reduce((a, b) => a + b) / power.length,
        };
      } finally {
        timer?.cancel();
        // Reuse only the parent-owned private directory, not old listeners.
        for (final name in ['math', 'file']) {
          final socket = '$relay/$name';
          if (FileSystemEntity.typeSync(socket, followLinks: false) ==
              FileSystemEntityType.unixDomainSock) {
            File(socket).deleteSync();
          }
        }
      }
    },
  );
}

/// Three rounds, rotating the first setup to avoid always giving one CLI
/// the first request. No concurrent inference and no loading between trials.
Future<Candidate> runComparison(
  Map params,
  void Function(double) progress, {
  required Evidence evidence,
  required Trial trial,
  Duration pause = const Duration(seconds: 2),
}) async {
  if (!validComparison(params)) {
    throw const FormatException('Invalid comparison');
  }
  final goal = params['goal'] as String;
  final rows = [
    for (final c in params['candidates'] as List) Candidate.from(c),
  ];
  final results = [for (final _ in rows) <Candidate>[]];
  final changed = <int>{};
  Future<Candidate?> current(int i) async {
    final row = rows[i];
    try {
      final facts = await evidence(row);
      if (row['revision'] == comparisonRevision(row, facts)) return facts;
    } on Object {
      // An unreadable binding cannot authorize inference or a recommendation.
    }
    changed.add(i);
    return null;
  }

  // Reject stale input before sending a prompt to any provider.
  for (var i = 0; i < rows.length; i++) {
    if (await current(i) == null) return {'refused': 'unavailable'};
  }
  final total = rows.length * 3;
  for (var step = 0; step < total; step++) {
    final i = (step + step ~/ rows.length) % rows.length;
    final row = rows[i];
    if (step > 0) await Future<void>.delayed(pause);
    final facts = changed.contains(i) ? null : await current(i);
    if (facts == null) {
      results[i].add({'changed': true});
    } else {
      final request = {...row, 'goal': goal}..remove('revision');
      final result = await trial(request, (f) => progress((step + f) / total));
      // Never skip past a lock, a busy GPU or a safety refusal.
      if (result['refused'] != null) return {'refused': result['refused']};
      results[i].add({
        ...result,
        'context': ?facts['context'],
        'parallel': ?facts['parallel'],
        if (await current(i) == null) 'changed': true,
      });
    }
    progress((step + 1) / total);
  }
  for (var i = 0; i < rows.length; i++) {
    if (await current(i) == null || changed.contains(i)) {
      results[i].last['changed'] = true;
    }
  }
  return rankSetups(goal, rows, results);
}
