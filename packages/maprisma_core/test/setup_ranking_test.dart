import 'package:maprisma_core/src/setup_ranking.dart';
import 'package:test/test.dart';

const candidates = <Map<String, dynamic>>[
  {
    'agent': 'hermes',
    'model': 'small',
    'key': 'llamacpp',
    'revision': 'rev-one',
  },
  {'agent': 'pi', 'model': 'other', 'key': 'ollama'},
];

List<Map<String, dynamic>> rounds(
  int index,
  String goal, {
  int agent = 100,
  int file = 200,
  int context = 4096,
  int parallel = 1,
  num power = 45,
}) => List.generate(
  3,
  (_) => <String, dynamic>{
    'agent': candidates[index]['agent'],
    'model': candidates[index]['model'],
    'goal': goal,
    'direct': <String, dynamic>{'correct': true, 'ms': 10},
    'agent_run': <String, dynamic>{'correct': true, 'ms': agent},
    'file_run': <String, dynamic>{'correct': true, 'ms': file, 'tool': true},
    'context': context,
    'parallel': parallel,
    'power_w': power,
  },
);

void main() {
  test(
    'a skipped round cannot shift the winner or expose private evidence',
    () {
      final inputs = [
        ...candidates,
        {...candidates[1], 'agent': 'openclaw', 'stamp': 'private'},
      ];
      final changed = rounds(0, 'fast', agent: 1)..last = {'changed': true};
      final best = rounds(1, 'fast', agent: 80);
      for (final trial in best) {
        trial['agent'] = 'openclaw';
        trial['private'] = 'not returned';
      }
      final result = rankSetups('fast', inputs, [
        changed,
        rounds(1, 'fast'),
        best,
      ]);
      expect(result['winner'], 2);
      expect(result['rows'][0]['reason'], 'changed');
      expect(result['rows'][0]['passed'], 2);
      expect(result['rows'][2], isNot(contains('stamp')));
      expect(result['rows'][2], isNot(contains('private')));
    },
  );

  test(
    'balanced compares paired medians and returns samples in input order',
    () {
      final a = rounds(0, 'balanced', agent: 300, file: 300);
      final b = rounds(1, 'balanced', agent: 100, file: 100);
      b[0]['agent_run']['ms'] = 800;
      b[1]['file_run']['ms'] = 800;
      b[2]['direct']['ms'] = 9999;
      b[2]['power_w'] = 99;
      // The median of B's totals is 900, despite two separate medians of 100.
      expect(rankSetups('balanced', candidates, [a, b]), {
        'goal': 'balanced',
        'rows': [
          {
            ...candidates[0],
            'passed': 3,
            'direct_ms': 10,
            'agent_ms': 300,
            'file_ms': 300,
            'combined_ms': 600,
            'context': 4096,
            'parallel': 1,
            'power_w': 45,
          },
          {
            ...candidates[1],
            'passed': 3,
            'direct_ms': 10,
            'agent_ms': 100,
            'file_ms': 100,
            'combined_ms': 900,
            'context': 4096,
            'parallel': 1,
            'power_w': 45,
          },
        ],
        'winner': 0,
      });
      expect(b.first['agent_run']['ms'], 800);
    },
  );

  test('each goal uses its own evidence, including narrow capacity leads', () {
    for (final entry in const {
      'fast': 1,
      'coding': 0,
      'quiet': 1,
      'long_context': 0,
      'several_agents': 1,
    }.entries) {
      final goal = entry.key;
      final a = rounds(
        0,
        goal,
        agent: 700,
        file: 20,
        context: 4097,
        parallel: 30,
        power: 50,
      );
      final b = rounds(
        1,
        goal,
        agent: 400,
        file: 500,
        context: 4096,
        parallel: 31,
        power: 40.5,
      );
      b[0]['agent_run']['ms'] = 9999;
      b[1]['file_run']['ms'] = 1;
      b[2]['power_w'] = 400;
      expect(
        rankSetups(goal, candidates, [a, b])['winner'],
        entry.value,
        reason: goal,
      );
    }
  });

  test('ties and timing or power leads up to five percent have no winner', () {
    for (final goal in [
      'balanced',
      'fast',
      'coding',
      'quiet',
      'long_context',
      'several_agents',
    ]) {
      final a = rounds(0, goal, agent: 105, file: 105, power: 105);
      final b = rounds(1, goal, agent: 100, file: 100, power: 100);
      expect(
        rankSetups(goal, candidates, [a, b]),
        isNot(contains('winner')),
        reason: goal,
      );
      if (goal != 'long_context' && goal != 'several_agents') {
        final c = rounds(0, goal, agent: 106, file: 106, power: 106);
        expect(rankSetups(goal, candidates, [c, b])['winner'], 1, reason: goal);
      }
    }
  });

  test(
    'failed rounds never win on speed, mistakes require proof and exact answers',
    () {
      void check(String why, void Function(Map<String, dynamic>) edit) {
        final a = rounds(0, 'fast', agent: 1);
        edit(a[1]);
        final result = rankSetups('fast', candidates, [a, rounds(1, 'fast')]);
        expect(result['winner'], 1);
        expect(result['rows'][0]['passed'], 2);
        expect(result['rows'][0]['reason'], why);
        if (why == 'failed') {
          expect(result['rows'][0], isNot(contains('agent_ms')));
        } else {
          expect(result['rows'][0]['agent_ms'], 1);
        }
      }

      for (final field in ['agent', 'model', 'key', 'goal']) {
        check('failed', (r) => r[field] = 'wrong');
      }
      for (final field in ['direct', 'agent_run', 'file_run']) {
        check('failed', (r) => r[field]['error'] = true);
        check('failed', (r) => r.remove(field));
        check('accuracy', (r) => r[field]['correct'] = false);
      }
      check('failed', (r) => r['refused'] = 'busy');
      check('failed', (r) => r['error'] = true);
      check('tools', (r) => r['file_run'].remove('tool'));
      check('tools', (r) => r['file_run']['tool'] = false);
    },
  );

  test(
    'missing or malformed goal evidence is unknown without losing passed counts',
    () {
      void check(String goal, void Function(Map<String, dynamic>) edit) {
        final a = rounds(0, goal), b = rounds(1, goal);
        edit(a.first);
        edit(b.last);
        final result = rankSetups(goal, candidates, [a, b]);
        expect(result, isNot(contains('winner')), reason: goal);
        for (final row in result['rows']) {
          expect(row['reason'], 'unknown');
          expect(row['passed'], 3);
        }
      }

      check('fast', (r) => r['agent_run'].remove('ms'));
      check('coding', (r) => r['file_run']['ms'] = -1);
      check('balanced', (r) => r['agent_run']['ms'] = '10');
      check('long_context', (r) => r.remove('context'));
      check('several_agents', (r) => r['parallel'] = 1.5);
      for (final power in [0, -1, double.infinity, double.nan, null]) {
        check('quiet', (r) => r['power_w'] = power);
      }
    },
  );

  test(
    'configuration changes invalidate unrelated goals and cannot create a tie',
    () {
      for (final field in ['changed', 'context', 'parallel']) {
        final a = rounds(0, 'fast');
        a[1][field] = field == 'changed' ? true : 3;
        final result = rankSetups('fast', candidates, [a, rounds(1, 'fast')]);
        expect(result['winner'], 1);
        expect(result['rows'][0]['reason'], 'changed');
        expect(result['rows'][0], isNot(contains(field)));
      }
    },
  );

  test(
    'missing rounds, refusal and absent candidates cannot produce a winner',
    () {
      final result = rankSetups('fast', candidates, [
        rounds(0, 'fast')..removeLast(),
        [
          {'refused': 'unavailable'},
        ],
      ]);
      expect(result, isNot(contains('winner')));
      expect(result['rows'][0]['passed'], 2);
      expect(result['rows'][1]['passed'], 0);
      expect(result['rows'][0]['reason'], 'failed');
      expect(result['rows'][1]['reason'], 'failed');
      expect(rankSetups('fast', candidates, []), isNot(contains('winner')));
    },
  );
}
