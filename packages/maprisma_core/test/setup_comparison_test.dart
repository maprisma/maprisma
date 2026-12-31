import 'dart:io';
import 'package:maprisma_core/src/setup_comparison.dart';
import 'package:maprisma_core/src/action_rules.dart';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:test/test.dart';

void main() {
  const facts = {'stamp': 'stable', 'context': 65536, 'parallel': 1};
  Candidate row(String agent, String key, String model) {
    final id = {'agent': agent, 'key': key, 'model': model};
    return {...id, 'revision': comparisonRevision(id, facts)};
  }

  final a = row('pi', 'llamacpp', 'local');
  final b = row('hermes', 'ollama', 'q:tiny');
  final c = row('openclaw', 'llamacpp', 'other');
  final params = {
    'goal': 'fast',
    'candidates': [a, b, c],
  };
  test('verify every candidate and enforce agent and model permissions', () {
    expect(validComparison(params), true);
    expect(actionChecks('models.compare', params).map((c) => c.item), [
      'pi',
      'local',
      'hermes',
      'q:tiny',
      'openclaw',
      'other',
    ]);
    for (final rows in [
      [a],
      [a, b, a],
      [
        a,
        {...b, 'revision': ''},
      ],
      [
        a,
        {...b, 'key': 'remote'},
      ],
      [
        a,
        {...b, 'url': 'localhost'},
      ],
      [a, b, c, a, b, c, a],
    ]) {
      expect(validComparison({...params, 'candidates': rows}), false);
    }
    expect(validComparison({...params, 'goal': 'arbitrary'}), false);
    expect(validComparison({...params, '_relay': 'somewhere'}), false);
  });

  final order = <String>[];
  setUp(order.clear);
  Future<Candidate> ok(Candidate req, void Function(double) report) async {
    expect(req.containsKey('revision'), false);
    order.add(req['agent']);
    report(.5);
    return {
      ...req,
      'direct': {'correct': true, 'ms': 12},
      'agent_run': {'correct': true, 'ms': req['agent'] == 'pi' ? 50 : 300},
      'file_run': {'correct': true, 'tool': true, 'ms': 400},
    };
  }

  test('three interleaved rounds yield a validated recommendation', () async {
    var last = 0.0;
    final result = await runComparison(
      params,
      (v) {
        expect(v, greaterThanOrEqualTo(last));
        last = v;
      },
      evidence: (_) async => facts,
      trial: ok,
      pause: Duration.zero,
    );
    expect(order, [
      'pi',
      'hermes',
      'openclaw',
      'hermes',
      'openclaw',
      'pi',
      'openclaw',
      'pi',
      'hermes',
    ]);
    expect(last, 1);
    expect(result['winner'], 0);
    expect(result['rows'][0]['revision'], a['revision']);
    expect(result['rows'][0]['passed'], 3);
    expect(result['rows'][0]['combined_ms'], 450);
  });
  test('stale candidate refuses the entire run before inference', () async {
    final result = await runComparison(
      params,
      (_) {},
      evidence: (r) async => r['agent'] == 'openclaw' ? {} : facts,
      trial: ok,
      pause: Duration.zero,
    );
    expect(result['refused'], 'unavailable');
    expect(order, isEmpty);
  });
  test(
    'a change during a trial invalidates that candidate and stops retesting it',
    () async {
      final result = await runComparison(
        params,
        (_) {},
        evidence: (r) async => order.isNotEmpty && r['agent'] == 'pi'
            ? {...facts, 'stamp': 'restarted'}
            : facts,
        trial: ok,
        pause: Duration.zero,
      );
      expect(result['rows'][0]['reason'], 'changed');
      expect(order.where((v) => v == 'pi'), hasLength(1));
      expect(result.containsKey('winner'), false);
    },
  );
  test('a busy refusal stops the queue with no winner', () async {
    final result = await runComparison(
      params,
      (_) {},
      evidence: (_) async => facts,
      trial: (req, report) async {
        order.add(req['agent']);
        return {'refused': 'busy'};
      },
      pause: Duration.zero,
    );
    expect(result, {'refused': 'busy'});
    expect(order, ['pi']);
  });
  test('shared thermal preflight and lock prevent a second worker', () async {
    final hot = CoreTasks([], tooHot: () => true);
    final id = hot.start('models.compare', params)['task'] as String;
    expect(hot.status(id)['result']['refused'], contains('Temperature'));
    expect(hot.monitor('comparison')['state'], 'thermal');
    final owner = CoreTasks([
      '/bin/sh',
      '-c',
      'cat >/dev/null;exec sleep 20',
    ], tooHot: () => false);
    final task = owner.start('models.compare', params)['task'] as String;
    addTearDown(() => owner.cancel(task));
    final other = owner.start('models.benchmark', a)['task'] as String;
    expect(owner.status(other)['result']['refused'], contains('Another'));
    owner.cancel(task);
    await owner.items[task]!.completion;
    expect(owner.monitor('comparison')['state'], 'stopped');
  }, skip: !Platform.isLinux);
}
