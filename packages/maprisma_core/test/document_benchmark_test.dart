import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/agent_benchmark.dart';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:maprisma_core/src/document_benchmark.dart';
import 'package:test/test.dart';

void main() {
  test(
    'steps up paired documents, alternates order and keeps no text',
    () async {
      final calls = <(DocumentTask, bool)>[];
      final progress = <double>[];
      final result = await runDocuments(
        context: 32768,
        measure: (task, agent) async {
          calls.add((task, agent));
          return {'input': task.prompt.length ~/ 3, 'correct': true};
        },
        cooldown: Duration.zero,
        progress: progress.add,
      );
      expect(result['documents_passed'], isTrue);
      expect(calls.map((r) => r.$2), [false, true, true, false, false, true]);
      expect(progress, orderedEquals([...progress]..sort()));
      expect(progress.last, 1);
      for (final i in [0, 2, 4]) {
        final task = calls[i].$1;
        expect(task, calls[i + 1].$1);
        expect(task.prompt.split('Day ').length - 1, [40, 120, 240][i ~/ 2]);
        final codes = task.expected.split(' ');
        expect(codes.toSet().length, 3);
        for (final code in codes) {
          expect(code.allMatches(task.prompt), hasLength(1));
        }
        expect(jsonEncode(result), isNot(contains('station')));
        final run = BenchmarkRun(0, 0, 'fixture', document: task);
        expect(run.matchesDocument(codes.join('\n')), isTrue);
        expect(run.matchesDocument(codes.reversed.join(' ')), isFalse);
        expect(run.matchesDocument('${task.expected} extra'), isFalse);
      }
    },
  );

  test('basic failures take priority over document advice', () {
    const ok = {'correct': true, 'tool': true, 'ms': 1};
    String advice(Map math, Map file, String reason) => benchmarkAdvice(
      'long_context',
      {},
      ok,
      math,
      file,
      documentAdvice: reason,
    );
    expect(advice({'error': true}, ok, 'accuracy'), 'incomplete');
    expect(advice(ok, {'tool': false}, 'context'), 'tools');
    expect(advice(ok, {'tool': false}, 'accuracy'), 'tools');
    expect(advice(ok, {'tool': true, 'correct': false}, 'context'), 'accuracy');
    expect(advice(ok, {'tool': false}, 'incomplete'), 'incomplete');
    expect(advice(ok, ok, 'context'), 'context');
  });

  test('a context overflow outranks a miss in either pair order', () async {
    for (final first in [true, false]) {
      final result = await runDocuments(
        context: 32768,
        cooldown: Duration.zero,
        progress: (_) {},
        measure: (task, agent) async => {
          'input': agent == first ? 32768 : 1024,
          'correct': false,
        },
      );
      expect(result['advice'], 'context');
    }
  });

  test('never promotes a partial window or a failed pair', () async {
    for (final (context, bad, expected) in <(int, Map<String, dynamic>, int)>[
      (4096, {}, 0),
      (8192, {}, 1),
      (16384, {}, 2),
      (32768, {'error': true}, 1),
      (32768, {'correct': false}, 1),
      (32768, {'input': null}, 1),
      (32768, {'input': 32760}, 1),
      (32768, {'input': 100}, 2),
    ]) {
      var called = 0;
      final r = await runDocuments(
        context: context,
        measure: (task, agent) async {
          called++;
          return {
            'input': task.prompt.length ~/ 4,
            'correct': true,
            if (agent) ...bad,
          };
        },
        progress: (_) {},
        cooldown: Duration.zero,
      );
      expect(r['documents_passed'], isFalse);
      expect(r['documents'], hasLength(expected));
      expect(called, 2 * expected);
      expect(
        r['advice'],
        bad.isEmpty || bad['input'] == 32760
            ? 'context'
            : bad['correct'] == false
            ? 'accuracy'
            : 'incomplete',
      );
    }
  });

  test(
    'document benchmark stops on lost readings and refuses a blind start',
    () async {
      var visible = true;
      final tasks = CoreTasks(
        ['/bin/sh', '-c', 'cat >/dev/null;exec sleep 20'],
        sample: () =>
            (hot: false, readings: {'cpu_c': 54, if (visible) 'hotspot_c': 52}),
      );
      String start() =>
          tasks.start('models.benchmark', {
                'key': 'llamacpp',
                'goal': 'long_context',
              })['task']
              as String;
      final id = start();
      addTearDown(() => tasks.cancel(id));
      visible = false;
      await tasks.items[id]!.completion!.timeout(const Duration(seconds: 6));
      expect(tasks.status(id)['result']['refused'], 'sensors');
      final refused = start();
      expect(tasks.status(refused)['result']['refused'], 'sensors');
      expect(tasks.items[refused]!.process, isNull);
    },
    skip: !Platform.isLinux,
  );
}
