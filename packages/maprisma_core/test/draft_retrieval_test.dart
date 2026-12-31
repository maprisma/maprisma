import 'dart:convert';

import 'package:maprisma_core/src/draft_workload.dart';
import 'package:test/test.dart';

final class _Server {
  _Server({this.answer, this.update = const {}});
  final String Function(List<String>)? answer;
  final Map update;
  var tokenizations = 0, ms = 0;
  final calls = <Map>[];
  final inputs = <List<int>>[];
  final codes = <String>[];
  String get prompt => String.fromCharCodes(inputs.first);

  Future<Map?> request(String path, [Map? body]) async {
    if (path == '/tokenize') {
      tokenizations++;
      return {'tokens': (body!['content'] as String).codeUnits};
    }
    if (path != '/completion' || body == null) throw StateError('Bad request');
    final n = inputs.length;
    calls.add(body);
    inputs.add(body['prompt'] as List<int>);
    ms += [5000, 40, 20, 10][n];
    if (n == 0) {
      codes.addAll(
        RegExp(
          r'station code: ([0-9]{5})',
        ).allMatches(prompt).map((m) => m[1]!),
      );
    }
    final predicted = n == 0 ? 18 : 64;
    return {
      'content': n == 0
          ? (answer?.call(codes) ?? codes.join(' '))
          : 'Warm output',
      'truncated': false,
      'stop_type': n == 0 ? 'eos' : 'limit',
      'tokens_evaluated': inputs.last.length,
      'tokens_predicted': predicted,
      'timings': {
        'predicted_n': predicted,
        'predicted_per_second': [1000, 10, 30, 20][n],
      },
      if (n == 0) ...update,
    };
  }

  Future<Map> run(DraftChallenge challenge, {int context = 8192}) =>
      runDraftWorkload(
        request,
        context,
        123,
        (_) {},
        clockMs: () => ms,
        challenge: challenge,
      );
}

void main() {
  const refused = {'refused': 'probe'};

  test(
    'both passes use identical immutable prompts and report only scores and measurements',
    () async {
      final challenge = DraftChallenge(7936);
      final first = _Server();
      final second = _Server(answer: (codes) => codes.reversed.join(' '));
      final current = await first.run(challenge);
      final draft = await second.run(challenge, context: 16384);
      expect(current, {
        'context': 8192,
        'tested_tokens': 7936,
        'complete': true,
        'retrieved': [true, true, true],
        'rounds': 3,
        'startup_ms': 123,
        'warm_ms': 20,
        'tokens_per_second': 20,
      });
      expect(draft, {
        ...current,
        'context': 16384,
        'complete': false,
        'retrieved': [false, true, false],
      });
      expect(first.inputs, hasLength(4));
      expect(first.inputs.first, hasLength(7936));
      expect(first.inputs.first.toSet().length, greaterThan(32));
      expect(() => first.inputs.first[0] = 0, throwsUnsupportedError);
      expect(second.inputs, first.inputs);
      expect(second.tokenizations, 0);
      expect(first.codes.toSet(), hasLength(3));
      final grammar = first.calls.first['grammar'] as String;
      for (final code in first.codes) {
        expect(grammar, isNot(contains(code)));
        expect(jsonEncode([current, draft]), isNot(contains(jsonEncode(code))));
      }
      for (final call in first.calls) {
        expect(call['temperature'], 0);
        expect(call['cache_prompt'], false);
        expect(call['stream'], false);
      }
      expect(first.calls.first['ignore_eos'], false);
      expect(
        first.calls
            .skip(1)
            .every((c) => c['ignore_eos'] == true && !c.containsKey('grammar')),
        isTrue,
      );
    },
  );

  test(
    'early, middle and late markers appear only once at every supported size',
    () async {
      for (final target in [768, 3840, 32768]) {
        final server = _Server();
        final result = await server.run(
          DraftChallenge(target),
          context: target + 256,
        );
        expect(result['retrieved'], [true, true, true]);
        final text = server.prompt;
        expect(text.length, target);
        final end = text.indexOf('\n\nEnd of survey.');
        expect(end, greaterThan(0));
        for (final (i, label) in ['ALPHA', 'BRAVO', 'CHARLIE'].indexed) {
          final code = server.codes[i];
          expect(code.allMatches(text), hasLength(1));
          final marker = '$label station code: $code';
          expect(
            text.indexOf(marker) + marker.length ~/ 2,
            closeTo(end * (1 + 3 * i) / 8, 2),
          );
        }
        expect(text, endsWith('Station codes: '));
      }
    },
  );

  test(
    'score individual mistakes, extra fields or prose do not pass',
    () async {
      final challenge = DraftChallenge(7936);
      final missed = _Server(
        answer: (codes) => [codes[0], '00000', codes[2]].join(' '),
      );
      expect((await missed.run(challenge))['retrieved'], [true, false, true]);
      for (final extra in [' extra', ' 99999', '\n', ' ']) {
        final server = _Server(answer: (codes) => codes.join(' ') + extra);
        final result = await server.run(challenge);
        expect(result['retrieved'], [false, false, false]);
        expect(result['rounds'], 3);
      }
    },
  );

  test(
    'incomplete or inconsistent generation is refused, not scored',
    () async {
      final challenge = DraftChallenge(7936);
      for (final update in [
        {'tokens_evaluated': 7935},
        {'tokens_predicted': 0},
        {
          'tokens_predicted': 48,
          'timings': {'predicted_n': 48, 'predicted_per_second': 1},
        },
        {'tokens_predicted': 17},
        {'truncated': true},
        {'stop_type': 'limit'},
        {'stop_type': null},
        {'content': null},
        {'content': ''},
        {
          'timings': {'predicted_n': 18, 'predicted_per_second': double.nan},
        },
      ]) {
        final server = _Server(update: update);
        expect(await server.run(challenge), refused);
        expect(server.calls, hasLength(1));
      }
    },
  );

  test(
    'challenge must fit both contexts, reserve and cap even for cached tokens',
    () async {
      final challenge = DraftChallenge(32768);
      final first = await _Server().run(challenge, context: 262144);
      expect(first['tested_tokens'], 32768);
      expect(first['complete'], false);
      for (final item in [
        challenge,
        DraftChallenge(767),
        DraftChallenge(32769),
      ]) {
        final second = _Server();
        expect(
          await second.run(item, context: item == challenge ? 32768 : 262144),
          refused,
        );
        expect(second.tokenizations, 0);
        expect(second.inputs, isEmpty);
      }
    },
  );
}
