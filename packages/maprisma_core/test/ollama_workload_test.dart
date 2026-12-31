import 'dart:async';
import 'dart:convert';

import 'package:maprisma_core/src/ollama_workload.dart';
import 'package:test/test.dart';

const _name = 'fixture:0.8b';
const _codes = ['12345', '54321', '65901'];
final _digest = 'ab' * 32;
const _refused = {'refused': 'probe'};

final class _Fixture {
  final calls = <(String, Map?)>[];
  final progress = <double>[];
  final edits = <int, Map>{};
  final psEdits = <int, Map>{};
  int? timeout;
  int tested = 2343;
  String get prompt => calls[2].$2!['prompt'] as String;

  Future<Map> run({
    int context = 4096,
    int smaller = 4096,
    List<String> codes = _codes,
    String? digest,
  }) => runOllamaWorkload(
    model: _name,
    context: context,
    smallerContext: smaller,
    codes: codes,
    digest: digest ?? _digest,
    progress: progress.add,
    request: (route, body) async {
      final i = calls.length;
      calls.add((route, body));
      if (timeout == i) throw TimeoutException('discard this message');
      if (route == '/api/ps') {
        return {
          'models': [
            {
              'name': _name,
              'model': _name,
              'digest': 'sha256:$_digest',
              'context_length': context,
              'size_vram': i == 1 ? 987 : 984,
              ...?psEdits[i],
            },
          ],
          ...?edits[i],
        };
      }
      final load = i == 0, retrieval = i == 2;
      return {
        'model': _name,
        'done': true,
        'done_reason': load
            ? 'load'
            : retrieval
            ? 'stop'
            : 'length',
        'response': load
            ? ''
            : retrieval
            ? '${_codes.join(' ')}\n'
            : 'Private generated answer.',
        if (!load) ...{
          'prompt_eval_count': retrieval ? tested : 28,
          'eval_count': retrieval ? 17 : 64,
          'eval_duration': retrieval
              ? 12500000
              : [320000000, 640000000, 160000000][i - 3],
        },
        ...?edits[i],
      };
    },
  );
}

void main() {
  test(
    'private preload, identity checks and identical text across both contexts',
    () async {
      final current = _Fixture(), draft = _Fixture();
      final a = await current.run(), b = await draft.run(context: 8192);
      for (final (server, report, target) in [
        (current, a, 4096),
        (draft, b, 8192),
      ]) {
        expect(server.calls.map((e) => e.$1), [
          '/api/generate',
          '/api/ps',
          '/api/generate',
          '/api/generate',
          '/api/generate',
          '/api/generate',
          '/api/ps',
        ]);
        expect(server.calls[1].$2, isNull);
        expect(server.calls[6].$2, isNull);
        final bodies = server.calls.map((e) => e.$2).whereType<Map>().toList();
        for (final entry in bodies) {
          expect(entry['model'], _name);
          expect(entry['stream'], false);
          expect(entry['think'], false);
          expect(entry['truncate'], false);
          expect(entry['options']['temperature'], 0);
          expect(entry['options']['seed'], 82);
          expect(entry['options']['num_ctx'], target);
        }
        expect(bodies.map((e) => e['options']['num_predict']), [
          1,
          48,
          64,
          64,
          64,
        ]);
        expect(bodies[0]['prompt'], '');
        expect(bodies.skip(2).map((e) => e['prompt']).toSet(), hasLength(1));
        expect(report, {
          'startup_ms': isNonNegative,
          'warm_ms': isPositive,
          'context': target,
          'tested_tokens': 2343,
          'retrieved': [true, true, true],
          'tokens_per_second': 200.0,
          'device': 'Ollama GPU',
          'rounds': 3,
          'complete': false,
          'gpu_bytes': 987,
        });
        expect(
          server.progress,
          orderedEquals(server.progress.toList()..sort()),
        );
        expect(server.progress.last, 1);
        expect(jsonEncode(report), isNot(contains('Private generated answer')));
        for (final code in _codes) {
          expect(jsonEncode(report), isNot(contains(code)));
          expect(code.allMatches(server.prompt), hasLength(1));
        }
      }
      expect(current.prompt, draft.prompt);
      expect('Day '.allMatches(current.prompt), hasLength(90));
    },
  );

  test(
    'survey scales with the smaller window, stays capped and reports observed tokens',
    () async {
      for (final (small, observed) in [
        (1024, 485),
        (4096, 2343),
        (33024, 20400),
        (262144, 20400),
      ]) {
        final fixture = _Fixture()..tested = observed;
        final report = await fixture.run(context: 262144, smaller: small);
        expect(report['tested_tokens'], observed);
        expect(report['complete'], false);
        for (final (i, code) in _codes.indexed) {
          expect(
            fixture.prompt.indexOf(code) / fixture.prompt.length,
            closeTo([.125, .5, .875][i], .11),
          );
        }
        if (small >= 33024) {
          expect('Day '.allMatches(fixture.prompt), hasLength(784));
        }
      }
    },
  );

  test(
    'retrieval errors are scored separately and no response is disclosed',
    () async {
      for (final (answer, checks) in [
        ('12345 00000 65901', [true, false, true]),
        ('54321 12345 65901', [false, false, true]),
        ('12345 54321 65901 plus commentary', [false, false, false]),
        ('12345 54321 65901 12345', [false, false, false]),
      ]) {
        final f = _Fixture()..edits[2] = {'response': answer};
        final row = await f.run();
        expect(row['retrieved'], checks);
        expect(row['rounds'], 3);
        expect(jsonEncode(row), isNot(contains(answer)));
      }
    },
  );

  test(
    'model identity, GPU residency and context must hold at both boundaries',
    () async {
      for (final index in [1, 6]) {
        for (final change in [
          {'digest': 'dc' * 32},
          {'digest': null},
          {'name': 'other'},
          {'model': 'other'},
          {'context_length': 2048},
          {'context_length': 4096.0},
          {'size_vram': 0},
          {'size_vram': null},
          {'remote_model': 'other'},
        ]) {
          final f = _Fixture()..psEdits[index] = change;
          expect(await f.run(), _refused);
          expect(f.calls, hasLength(index + 1));
        }
        for (final models in [
          null,
          [],
          [{}, {}],
        ]) {
          final f = _Fixture()..edits[index] = {'models': models};
          expect(await f.run(), _refused);
        }
      }
    },
  );

  test('mismatched and over-budget generations fail closed', () async {
    for (final update in [
      {'prompt_eval_count': null},
      {'prompt_eval_count': 1},
      {'prompt_eval_count': 3841},
      {'prompt_eval_count': 2343.5},
      {'truncated': true},
      {'done_reason': 'length'},
      {'eval_duration': 0},
      {'eval_count': 49},
      {'response': ''},
    ]) {
      final f = _Fixture()..edits[2] = update;
      expect(await f.run(context: 8192), _refused);
      expect(f.calls, hasLength(3));
    }
    for (final index in [0, 2, 3, 4, 5]) {
      for (final update in [
        {'model': 'other'},
        {'done': false},
        {'done_reason': 'invalid'},
        {'error': 'discard'},
        {'remote_host': 'example.invalid'},
        if (index > 2) ...[
          {'eval_count': 0},
          {'eval_duration': -1},
          {'eval_count': 65},
        ],
      ]) {
        final f = _Fixture()..edits[index] = update;
        expect(await f.run(), _refused);
        expect(f.calls, hasLength(index + 1));
      }
    }
  });

  test(
    'invalid inputs never launch requests and provider exceptions are private',
    () async {
      final f = _Fixture();
      expect(await f.run(context: 2048), _refused);
      expect(await f.run(smaller: 512), _refused);
      expect(await f.run(digest: 'bad'), _refused);
      expect(await f.run(codes: ['12345', '12345', '11111']), _refused);
      expect(await f.run(codes: ['12345', 'ABCDE', '11111']), _refused);
      expect(f.calls, isEmpty);
      for (var i = 0; i < 7; i++) {
        final error = _Fixture()..timeout = i;
        expect(await error.run(), _refused);
      }
    },
  );
}
