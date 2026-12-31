import 'dart:async';
import 'dart:convert';

import 'package:maprisma_core/src/strata_workload.dart';
import 'package:test/test.dart';

const _model = 'fixture';
const _codes = ['12345', '54321', '65901'];
const _refused = {'refused': 'probe'};
const _chat = '/v1/chat/completions';

final class _Fixture {
  final calls = <(String, Map?)>[];
  final progress = <double>[];
  String answer = _codes.join(' ');
  void Function(int, Map)? edit;

  Future<Map> run({int context = 65536, List<String> codes = _codes}) =>
      runStrataWorkload(
        model: _model,
        context: context,
        resident: 32768,
        kv: 'int8',
        codes: codes,
        progress: progress.add,
        request: (route, body) async {
          final index = calls.length;
          calls.add((route, body));
          final reply = switch (route) {
            '/health' => <String, dynamic>{
              'service': 'strata',
              'loaded': true,
              'model': _model,
              'max_context': context,
            },
            '/metrics' => <String, dynamic>{
              'engine': <String, dynamic>{
                'context': context,
                'max_context': context,
                'gen': 1,
                'kv': 'int8',
                'kv_resident': 32768,
                'expert_cache_mib': 13805,
                'vram_free_mib': 2968,
              },
            },
            '/tokenize' => <String, dynamic>{'count': 1079},
            _chat => completion(index - 3),
            _ => throw StateError('Unexpected request'),
          };
          edit?.call(index, reply);
          return reply;
        },
      );

  Map<String, dynamic> completion(int round) {
    final warm = round > 0;
    final cached = round > 1 ? 24 : 0;
    final input = warm ? 31 : 1079;
    final output = warm ? 32 : 18;
    return {
      'model': _model,
      'choices': [
        <String, dynamic>{
          'finish_reason': warm ? 'length' : 'stop',
          'message': {'content': warm ? 'Private warm output' : answer},
        },
      ],
      'usage': <String, dynamic>{
        'prompt_tokens': input,
        'completion_tokens': output,
        'total_tokens': input + output,
      },
      'timings': <String, dynamic>{
        'cache_n': cached,
        'prompt_n': input - cached,
        'prompt_ms': [880.8, 728.6, 53.1, 51.9][round],
        'predicted_n': output,
        'predicted_ms': [586.7, 865.3, 406.1, 518.1][round],
        'predicted_per_second': [30.7, 37.0, 78.8, 61.8][round],
      },
    };
  }
}

void main() {
  test(
    'uses the same bounded survey for both contexts and reports medians',
    () async {
      final f = _Fixture();
      final result = await f.run();
      expect(result, {
        'context': 65536,
        'tested_tokens': 1079,
        'device': 'Strata GPU',
        'startup_ms': 0,
        'warm_ms': isPositive,
        'tokens_per_second': 61.8,
        'rounds': 3,
        'complete': false,
        'retrieved': [true, true, true],
      });
      expect(f.progress.last, 1);
      expect(f.progress, orderedEquals([...f.progress]..sort()));
      expect(f.calls.map((c) => c.$1), [
        '/health',
        '/metrics',
        '/tokenize',
        _chat,
        _chat,
        _chat,
        _chat,
        '/health',
        '/metrics',
      ]);
      for (final i in [0, 1, 7, 8]) {
        expect(f.calls[i].$2, isNull);
      }
      final survey = f.calls[2].$2!;
      expect(survey, f.calls[3].$2);
      final prompt = survey['messages'].single['content'] as String;
      expect(RegExp(r'Day \d+:').allMatches(prompt), hasLength(40));
      for (final (station, code, day) in [
        ('ALPHA', '12345', 5),
        ('BRAVO', '54321', 20),
        ('CHARLIE', '65901', 35),
      ]) {
        expect(prompt, contains('\n$station station code: $code\n\nDay $day:'));
        expect(code.allMatches(prompt), hasLength(1));
        expect(jsonEncode(result), isNot(contains(code)));
      }
      for (var i = 2; i <= 6; i++) {
        expect(f.calls[i].$2, {
          'model': _model,
          'messages': [
            {
              'role': 'user',
              'content': i <= 3
                  ? prompt
                  : 'Write a practical field guide for students measuring water quality. Include equipment, sampling technique and safety.',
            },
          ],
          'max_tokens': 32,
          'temperature': 0,
          'stream': false,
          'reasoning_effort': 'none',
        });
      }
      final other = _Fixture();
      expect((await other.run(context: 131072))['tested_tokens'], 1079);
      expect(other.calls[2].$2, survey);
    },
  );

  test(
    'scores only three exact ordered codes without exposing the answer',
    () async {
      for (final (answer, flags) in [
        ('54321 12345 65901', [false, false, true]),
        ('12345 00000 65901', [true, false, true]),
        ('Codes: 12345 54321 65901', [false, false, false]),
        ('12345 54321 65901 00000', [false, false, false]),
        ('12345 54321 65901.', [false, false, false]),
      ]) {
        final f = _Fixture()..answer = answer;
        final result = await f.run();
        expect(result['retrieved'], flags);
        expect(jsonEncode(result), isNot(contains(answer)));
      }
    },
  );

  test(
    'zero resident means all in VRAM only for a matching full window',
    () async {
      final full = _Fixture()
        ..edit = (i, r) {
          if (i == 1 || i == 8) r['engine']['kv_resident'] = 0;
        };
      expect((await full.run(context: 32768))['retrieved'], [true, true, true]);
      for (final index in [1, 8]) {
        final streamed = _Fixture()
          ..edit = (i, r) {
            if (i == index) r['engine']['kv_resident'] = 0;
          };
        expect(await streamed.run(), _refused);
        final missing = _Fixture()
          ..edit = (i, r) {
            if (i == index) r['engine'].remove('kv_resident');
          };
        expect(await missing.run(context: 32768), _refused);
      }
    },
  );

  test(
    'requires matching health and engine readings before and after generation',
    () async {
      for (final i in [0, 7]) {
        for (final change in {
          'loaded': false,
          'model': 'other',
          'max_context': 4096,
          'service': 'other',
        }.entries) {
          final f = _Fixture()
            ..edit = (index, r) {
              if (index == i) r[change.key] = change.value;
            };
          expect(await f.run(), _refused, reason: 'health $i $change');
        }
      }
      for (final i in [1, 8]) {
        for (final change in {
          'context': 4096,
          'max_context': 4096,
          'gen': 0,
          'kv': 'fp16',
          'kv_resident': 1,
          'expert_cache_mib': 0,
          'vram_free_mib': 0,
        }.entries) {
          final f = _Fixture()
            ..edit = (index, r) {
              if (index == i) r['engine'][change.key] = change.value;
            };
          expect(await f.run(), _refused, reason: 'engine $i $change');
        }
      }
      final reset = _Fixture()
        ..edit = (i, r) {
          if (i == 8) r['engine']['gen'] = 2;
        };
      expect(await reset.run(), _refused);
    },
  );

  test(
    'refuses malformed inputs and oversized or mismatched token counts',
    () async {
      final invalid = _Fixture();
      expect(await invalid.run(codes: ['12345', '12345', '54321']), _refused);
      expect(await invalid.run(codes: ['12345', '54321', '12a45']), _refused);
      expect(invalid.calls, isEmpty);
      for (final n in [0, 1078, 2049]) {
        final f = _Fixture()
          ..edit = (i, r) {
            if (i == 2) r['count'] = n;
          };
        expect(await f.run(), _refused);
        if (n != 1078) expect(f.calls, hasLength(3));
      }
      final small = _Fixture();
      expect(await small.run(context: 1100), _refused);
      expect(small.calls, hasLength(3));
    },
  );

  test(
    'refuses interrupted, truncated or inconsistent completions on every round',
    () async {
      final invalid = <void Function(Map)>[
        (r) => throw TimeoutException('private data'),
        (r) => r['error'] = 'private data',
        (r) => r['model'] = 'other',
        (r) => r['truncated'] = true,
        (r) => r['choices'] = [],
        (r) => r['choices'].single['finish_reason'] = 'error',
        (r) => r['choices'].single['message']['content'] = ' ',
        (r) => r['usage']['prompt_tokens'] = 0,
        (r) => r['usage']['completion_tokens'] = 33,
        (r) => r['usage']['total_tokens'] = 1,
        (r) => r['timings']['prompt_n'] = 0,
        (r) => r['timings']['cache_n'] = 1,
        (r) => r['timings']['predicted_n'] = 1,
        (r) => r['timings']['prompt_ms'] = 0,
        (r) => r['timings']['predicted_ms'] = -1,
        (r) => r['timings']['predicted_per_second'] = double.nan,
      ];
      for (var i = 3; i <= 6; i++) {
        for (final (j, change) in invalid.indexed) {
          final f = _Fixture()
            ..edit = (index, r) {
              if (index == i) change(r);
            };
          expect(await f.run(), _refused, reason: 'request $i change $j');
          expect(f.calls, hasLength(i + 1));
        }
      }
      final clipped = _Fixture()
        ..edit = (i, r) {
          if (i == 3) r['choices'].single['finish_reason'] = 'length';
        };
      expect(await clipped.run(), _refused);
      final shortened = _Fixture()
        ..edit = (i, r) {
          if (i == 6) {
            r['usage']['prompt_tokens'] = 30;
            r['usage']['total_tokens'] = 62;
            r['timings']['prompt_n'] = 6;
          }
        };
      expect(await shortened.run(), _refused);
    },
  );
}
