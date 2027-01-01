import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/agent_benchmark.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/protocol_recording.dart';
import 'package:maprisma_core/src/setup_comparison.dart';
import 'package:test/test.dart';

void main() {
  const prompt = 'Reproduce my invoice totals\nA: 120\tB: 140';
  const facts = {'stamp': 'same'};
  Candidate row(String agent, String key, String model) {
    final id = {'agent': agent, 'key': key, 'model': model};
    return {...id, 'revision': comparisonRevision(id, facts)};
  }

  final a = row('pi', 'llamacpp', 'local');
  final b = row('hermes', 'ollama', 'other');
  final params = {
    'goal': 'balanced',
    'candidates': [a, b],
    'replay': prompt,
  };

  test('replay requires bounded text and distinct local model targets', () {
    expect(validComparison(params), isTrue);
    expect(validComparison({...params, 'replay': 'a' * 4096}), isTrue);
    for (final value in [null, 1, [], '  ', 'a' * 4097, 'a\x00b', 'a\x1fb']) {
      expect(validComparison({...params, 'replay': value}), isFalse);
    }
    expect(validComparison({...params, 'goal': 'fast'}), isFalse);
    expect(
      validComparison({
        ...params,
        'candidates': [a, row('hermes', 'llamacpp', 'local')],
      }),
      isFalse,
    );
    expect(validComparison({...params, 'tools': []}), isFalse);
    expect(
      validComparison({
        ...params,
        'candidates': [
          a,
          {...b, 'url': 'remote'},
        ],
      }),
      isFalse,
    );
  });
  test(
    'one reviewed request per model, no automatic winner, recordings stay private',
    () async {
      final calls = <String>[];
      final result = await runComparison(
        params,
        (_) {},
        pause: Duration.zero,
        evidence: (_) async => facts,
        trial: (req, _) async {
          expect(req['replay'], prompt);
          calls.add(req['model']);
          return {
            'direct_ms': 1000,
            'replay_answer': 'Private answer',
            'power_w': 30,
          };
        },
      );
      expect(calls, ['local', 'other']);
      expect(result.containsKey('winner'), isFalse);
      expect(result['rows'][0], {
        ...a,
        'replay_answer': 'Private answer',
        'power_w': 30,
        'direct_ms': 1000,
      });
      expect(
        jsonEncode(redactForRecord('models.compare', params)),
        isNot(contains('invoice')),
      );
      for (final method in ['tasks.status', 'tasks.cancel']) {
        expect(
          jsonEncode(redactForRecord(method, {'result': result})),
          isNot(contains('Private answer')),
        );
      }
    },
  );
  for (final mode in ['initial', 'during', 'busy']) {
    test('stale or busy target stops replay ($mode)', () async {
      var calls = 0;
      final result = await runComparison(
        params,
        (_) {},
        pause: Duration.zero,
        evidence: (row) async =>
            mode == 'initial' && row['model'] == 'other' ||
                mode == 'during' && calls > 0
            ? {}
            : facts,
        trial: (req, _) async {
          calls++;
          return mode == 'busy'
              ? {'refused': 'busy'}
              : {'replay_answer': 'reply'};
        },
      );
      expect(calls, mode == 'initial' ? 0 : 1);
      expect(result, {'refused': mode == 'busy' ? 'busy' : 'unavailable'});
    });
  }

  test(
    'replay sends only text to the verified loopback server and requires a complete bounded stream',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var mode = 'ok';
      var calls = 0;
      server.listen((request) async {
        calls++;
        final payload = jsonDecode(await utf8.decoder.bind(request).join());
        expect(payload['messages'], [
          {'role': 'user', 'content': prompt},
        ]);
        expect(payload['model'], 'local');
        expect(payload['max_tokens'], 512);
        expect(payload.containsKey('tools'), isFalse);
        final event = {
          'choices': [
            {
              'delta': {
                'content': switch (mode) {
                  'too big' => 'a' * 8193,
                  'limit' => 'b' * 8192,
                  _ => '260',
                },
              },
              'finish_reason': mode == 'short' ? 'length' : 'stop',
            },
          ],
        };
        request.response.write('data: ${jsonEncode(event)}\n\n');
        if (mode != 'incomplete') request.response.write('data: [DONE]\n\n');
        await request.response.close();
      });
      Future<Map> run() => BenchmarkRun(
        server.port,
        Posix().uid,
        'local',
        ready: () async => mode != 'stale',
      ).runDirect(replay: prompt);
      expect((await run())['replay_answer'], '260');
      mode = 'short';
      expect((await run())['truncated'], isTrue);
      mode = 'limit';
      expect((await run())['replay_answer'], 'b' * 8192);
      // A server ignoring the response limit is a protocol failure. Only a
      // complete, bounded reply ending in finish_reason=length is truncated.
      mode = 'too big';
      await expectLater(run(), throwsA(isA<HttpException>()));
      for (final bad in ['incomplete', 'stale']) {
        mode = bad;
        await expectLater(run(), throwsA(anything));
      }
      expect(calls, 5);
    },
    skip: !Platform.isLinux,
  );
}
