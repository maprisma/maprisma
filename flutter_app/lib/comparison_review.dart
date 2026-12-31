import 'package:maprisma_core/maprisma_core.dart' show configModel;

/// Fresh discovery must identify exactly the same active CLI, model, provider
/// instance and limits. A restarted server needs a new comparison.
bool comparisonCurrent(Map winner, Map response) {
  final rows = response['candidates'];
  if (rows is! List ||
      winner['revision'] is! String ||
      winner['revision'].isEmpty) {
    return false;
  }
  final matches = rows.whereType<Map>().where(
    (row) => const [
      'key',
      'agent',
      'model',
    ].every((k) => winner[k] is String && winner[k] == row[k]),
  );
  return matches.length == 1 &&
      matches.single['revision'] == winner['revision'];
}

bool hasSetupEdits(Map? draft) =>
    draft != null &&
    (draft['config_proposal'] != null ||
        draft['values'] is Map && (draft['values'] as Map).isNotEmpty);

/// Always use a new draft for comparison, never overwrite another review.
/// Global settings may estimate against a different, larger model. In that
/// case do not represent the estimates as specific to the winning model.
Map<String, dynamic>? comparisonValues(Map winner, Map facts) {
  final selected = facts['model'];
  final schema = (facts['schema'] as List? ?? const []).whereType<Map>();
  if (facts['key'] != winner['key'] ||
      facts['profile'] != winner['goal'] ||
      facts['writable'] != true ||
      schema.isEmpty ||
      selected is! String ||
      (schema.first['scope'] == 'global'
          ? selected != ''
          : selected != winner['model']) ||
      configModel(facts, selected)['name'] != winner['model']) {
    return null;
  }
  final verified = {
    for (final f in schema)
      if (f['verified'] == true && f['id'] is String) f['id']: f['role'],
  };
  if (winner['goal'] == 'several_agents' &&
      !verified.containsValue('parallel')) {
    return null;
  }
  final recommendations = (facts['recommended'] as List? ?? const [])
      .whereType<Map>();
  if (!recommendations.any(
    (r) =>
        verified[r['id']] == 'context' &&
        r['source'] != 'default' &&
        r['recommended'] is int,
  )) {
    return null;
  }
  return {
    for (final r in recommendations)
      if (verified.containsKey(r['id'])) r['id'] as String: r['recommended'],
  };
}
