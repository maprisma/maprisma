import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/action_rules.dart';
import 'package:maprisma_core/src/agent_benchmark.dart';
import 'package:maprisma_core/src/document_benchmark.dart';
import 'package:maprisma_core/src/core_tasks.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/setup_diagnostics.dart';
import 'package:test/test.dart';

void main() {
  const request = {
    'key': 'llamacpp',
    'agent': 'pi',
    'model': 'local',
    'goal': 'coding',
  };
  test('only benchmark identifiers and supported goals are accepted', () {
    expect(validBenchmarkRequest(request), isTrue);
    for (final extra in [
      {'key': 'remote'},
      {'agent': 'custom'},
      {'model': '../local'},
      {'model': 'qwen:cloud'},
      {'goal': 'run'},
      {'url': 'http://localhost'},
      {'_relay': '/tmp'},
    ]) {
      expect(validBenchmarkRequest({...request, ...extra}), isFalse);
    }
    expect(
      actionChecks(
        'models.benchmark',
        request,
      ).map((c) => (c.action, c.category, c.item)),
      [('start', 'agents', 'pi'), ('start', 'models', 'local')],
    );
  });

  test('requires a current active matching local path', () {
    final rt = RuntimeRecord('llamacpp', 'server')
      ..running = true
      ..address = '127.0.0.1:8080';
    const path = {
      ...request,
      'active': true,
      'available': true,
      'loaded': true,
      'endpoint': 'localhost:8080',
      'agent_ctx': 65536,
    };
    expect(benchmarkPath(path, rt), isTrue);
    for (final agent in ['omp', 'opencode', 'dsh']) {
      final row = {
        ...path,
        'agent': agent,
        'api': 'openai-completions',
        'compatible': true,
      };
      expect(benchmarkPath(row, rt), isTrue);
      expect(benchmarkPath({...row, 'compatible': null}, rt), isFalse);
      expect(benchmarkPath({...row, 'api': 'responses'}, rt), isFalse);
      expect(benchmarkPath({...row, 'provider_ctx': 1024}, rt), isFalse);
      expect(benchmarkPath({...row, 'active': false}, rt), isFalse);
      expect(validBenchmarkRequest({...request, 'agent': agent}), isTrue);
      expect(
        validBenchmarkRequest({...request, 'agent': agent, 'goal': 'session'}),
        agent == 'omp',
      );
      final fallback = {...row, 'provider_ctx': 8192}..remove('agent_ctx');
      expect(benchmarkPath(fallback, rt), agent == 'opencode');
    }
    for (final extra in <Map<String, dynamic>>[
      {'loaded': false},
      {'active': false},
      {'agent_ctx': null},
      {'below_minimum': true},
      {'endpoint': 'localhost:8081'},
      {'api': 'responses'},
    ]) {
      expect(benchmarkPath({...path, ...extra}, rt), isFalse);
    }
  });

  test('advice distinguishes CLI, tool and answer problems before speed', () {
    const correct = {'correct': true, 'ms': 40, 'tool': true};
    const slow = {'correct': true, 'ms': 2050, 'tool': true};
    String advice(String goal, Map file) =>
        benchmarkAdvice(goal, {'parallel': 1}, correct, slow, file);
    expect(advice('fast', correct), 'agent');
    expect(advice('several_agents', correct), 'parallel');
    expect(advice('quiet', correct), 'cool');
    expect(advice('fast', {...correct, 'correct': false}), 'accuracy');
    expect(advice('fast', {...correct, 'tool': false}), 'tools');
    expect(advice('fast', {...correct, 'error': true}), 'incomplete');
    expect(agentAnswer('openclaw', 'log\n{"ok":true,"final":"12"}'), '12');
    expect(agentAnswer('hermes', '12\n\nsession_id: test'), '12');
  });

  group('local benchmark', () {
    test(
      'thermal guard and lock cover agent tasks and clean up on stop',
      () async {
        final owner = CoreTasks([
          '/bin/sh',
          '-c',
          'cat >/dev/null;exec sleep 20',
        ], tooHot: () => false);
        final id = owner.start('models.benchmark', request)['task'] as String;
        addTearDown(() => owner.cancel(id));
        final busy = owner.start('models.measure', request)['task'] as String;
        expect(owner.status(busy)['result']['refused'], contains('Another'));
        await Future<void>.delayed(const Duration(milliseconds: 80));
        owner.cancel(id);
        await owner.items[id]!.completion;
        expect(owner.monitor('llamacpp')['state'], 'stopped');
        final hot = CoreTasks([], tooHot: () => true);
        final refused =
            hot.start('models.benchmark', request)['task'] as String;
        expect(
          hot.status(refused)['result']['refused'],
          contains('Temperature'),
        );
      },
    );

    test(
      'standalone server must report a live slot for the exact ID',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final rt = RuntimeRecord('llamacpp', 'server')
          ..address = '127.0.0.1:${server.port}'
          ..models = ['local'];
        var sleeping = true;
        server.listen((req) async {
          req.response.write(
            jsonEncode(
              req.uri.path == '/models'
                  ? {
                      'data': [
                        {'id': 'local'},
                      ],
                    }
                  : {
                      'total_slots': 1,
                      'is_sleeping': sleeping,
                      'default_generation_settings': {},
                    },
            ),
          );
          await req.response.close();
        });
        expect(await standaloneModel(rt, Posix().uid), isNull);
        sleeping = false;
        expect(await standaloneModel(rt, Posix().uid), 'local');
        rt.models = ['another'];
        expect(await standaloneModel(rt, Posix().uid), isNull);
      },
    );

    test(
      'relay fixes options and needs both a read call and a tool result',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        final run = BenchmarkRun(
          server.port,
          Posix().uid,
          'local',
          marker: '581429',
          ollama: true,
        );
        addTearDown(run.close);
        final calls = <Map>[];
        server.listen((req) async {
          expect(req.uri.path, '/v1/chat/completions');
          calls.add(jsonDecode(await utf8.decoder.bind(req).join()));
          final delta = calls.length == 1
              ? {
                  'tool_calls': [
                    {
                      'function': {'name': 'read'},
                    },
                  ],
                }
              : {'content': '581429'};
          req.response.write(
            'data: ${jsonEncode({
              'choices': [
                {'delta': delta},
              ],
              'timings': {'predicted_per_second': 52},
            })}\n\ndata: [DONE]\n\n',
          );
          await req.response.close();
        });
        const question =
            'Read /project/proof.txt once using your file reading tool. Reply with the six digits inside the file only. Omit line numbers.';
        final messages = [
          {'role': 'user', 'content': question},
        ];
        final input = {
          'model': 'local',
          'stream': true,
          'messages': messages,
          'max_tokens': 99999,
          'options': {'num_ctx': 99999},
          'tools': [
            for (final n in ['read', 'exec'])
              {
                'type': 'function',
                'function': {'name': n},
              },
          ],
        };
        await expectLater(
          run.complete({...input, 'model': 'other'}),
          throwsFormatException,
        );
        await expectLater(
          run.complete({
            ...input,
            'messages': [
              ...messages,
              {
                'role': 'user',
                'content': [
                  {'type': 'image_url'},
                ],
              },
            ],
          }),
          throwsFormatException,
        );
        await run.complete(input);
        expect(run.score('581429')['tool'], false);
        expect(calls.single['max_tokens'], 128);
        expect(calls.single['reasoning_effort'], 'none');
        expect(calls.single.containsKey('options'), false);
        expect(calls.single['tools'], hasLength(1));
        messages.add({'role': 'tool', 'content': '581429'});
        await run.complete(input);
        expect(calls.last.containsKey('tools'), false);
        final score = run.score('581429');
        expect(score['correct'], isTrue);
        expect(score['tool'], isTrue);
        expect(score['tg'], 52);
        expect(jsonEncode(score), isNot(contains('581429')));
        expect(run.score('line 1: 581429')['correct'], false);
      },
    );
    test(
      'direct document errors keep earlier pairs and prevent promotion',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        var mode = 'http';
        server.listen((req) async {
          await req.drain<void>();
          if (mode == 'http') {
            req.response.statusCode = 400;
          } else if (mode == 'error') {
            req.response.write('data: {"error":"limit"}\n\n');
          } else {
            req.response.write(
              'data: {"choices":[{"delta":{"content":"12345"}}]}\n\n',
            );
          }
          await req.response.close();
        });
        for (final m in ['http', 'error', 'truncated']) {
          mode = m;
          var calls = 0;
          final result = await runDocuments(
            context: 32768,
            cooldown: Duration.zero,
            progress: (_) {},
            measure: (sample, agent) async {
              if (++calls < 4) return {'input': calls * 1000, 'correct': true};
              expect(agent, isFalse);
              return BenchmarkRun(
                server.port,
                Posix().uid,
                'local',
                document: sample,
              ).runDirect();
            },
          );
          expect(result['documents_passed'], isFalse);
          expect(result['documents'], hasLength(2));
          expect(result['documents'][0]['direct']['correct'], isTrue);
          expect(result['documents'][1]['direct']['error'], isTrue);
          expect(result['advice'], 'incomplete');
          expect(calls, 4);
        }
      },
    );
    test('a streaming CLI can finish on DONE before provider EOF', () async {
      final upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final relay = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final run = BenchmarkRun(upstream.port, Posix().uid, 'local');
      final client = HttpClient()..findProxy = (_) => 'DIRECT';
      final release = Completer<void>();
      addTearDown(() async {
        release.complete();
        run.close();
        client.close(force: true);
        await relay.close(force: true);
        await upstream.close(force: true);
      });
      upstream.listen((req) async {
        await req.drain<void>();
        req.response.bufferOutput = false;
        req.response.write(
          'data: {"choices":[{"delta":{"content":"12"}}]}\n\ndata: [DONE]\n\n',
        );
        await req.response.flush();
        await release.future;
        try {
          await req.response.close();
        } on Object {
          /* Relay already left. */
        }
      });
      relay.listen(run.handle);
      final request = await client.post(
        '127.0.0.1',
        relay.port,
        '/v1/chat/completions',
      );
      request.write(
        jsonEncode({
          'model': 'local',
          'stream': true,
          'messages': [
            {
              'role': 'user',
              'content': 'What is 7 plus 5? Reply only with the number.',
            },
          ],
        }),
      );
      final response = await request.close().timeout(
        const Duration(seconds: 5),
      );
      final lines = response
          .transform(utf8.decoder)
          .transform(const LineSplitter());
      await lines
          .firstWhere((line) => line == 'data: [DONE]')
          .timeout(const Duration(seconds: 5));
      expect(run.score(run.answer)['correct'], true);
    });
  }, skip: !Platform.isLinux);
}
