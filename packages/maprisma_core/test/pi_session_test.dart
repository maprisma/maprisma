import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/agent_benchmark.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/setup_comparison.dart';
import 'package:test/test.dart';

void main() {
  test('session requires one eligible single setup', () {
    const req = {
      'goal': 'session',
      'key': 'llamacpp',
      'agent': 'pi',
      'model': 'local',
    };
    expect(validBenchmarkRequest(req), true);
    for (final name in ['hermes', 'openclaw', 'omp']) {
      expect(validBenchmarkRequest({...req, 'agent': name}), true);
    }
    expect(
      validComparison({
        'goal': 'session',
        'candidates': [
          for (final model in ['a', 'b'])
            {
              'key': 'llamacpp',
              'agent': 'pi',
              'model': model,
              'revision': 'a' * 64,
            },
        ],
      }),
      false,
    );
  });
  test('the relay requires exact previous prompts and replies in order', () {
    const history = ['first', 'one', 'second'];
    const user = {'role': 'user', 'content': 'first'};
    const reply = {'role': 'assistant', 'content': 'one'};
    const next = {
      'role': 'user',
      'content': [
        {'type': 'text', 'text': 'second'},
      ],
    };
    expect(sessionMatches([user, reply, next], history), true);
    expect(
      sessionMatches([
        {'role': 'system', 'content': 'test'},
        user,
        reply,
        next,
      ], history),
      true,
    );
    for (final messages in [
      [next],
      [reply, user, next],
      [next, reply, user],
      [user, reply, reply, next],
      [
        user,
        {...reply, 'content': 'other'},
        next,
      ],
      [
        user,
        {...reply, 'role': 'user'},
        next,
      ],
      [
        user,
        reply,
        {...next, 'content': 'second extra'},
      ],
    ]) {
      expect(sessionMatches(messages, history), false);
    }
  });
  test(
    'RPC acceptance alone is insufficient and interrupted turns cannot pass',
    () async {
      const ack = {
        'type': 'response',
        'id': '0',
        'command': 'prompt',
        'success': true,
        'data': {'disposition': 'started'},
      };
      const ask = {
        'type': 'message_end',
        'message': {'role': 'user', 'content': 'question'},
      };
      const msg = {
        'role': 'assistant',
        'model': 'local',
        'content': [
          {'type': 'text', 'text': '12345'},
        ],
        'stopReason': 'stop',
      };
      const reply = {'type': 'message_end', 'message': msg};
      const end = {'type': 'agent_end', 'willRetry': false};
      const settled = {'type': 'agent_settled', 'aborted': false};
      Future<String> parse(List<Map> events) => piReply(
        StreamIterator(Stream.fromIterable(events.map(jsonEncode))),
        '0',
        'question',
        'local',
      );
      expect(await parse([ack, ask, reply, end, settled]), '12345');
      for (final events in <List<Map>>[
        [ack],
        [ack, ask, reply, end],
        [ack, ask, reply, settled],
        [ack, ask, reply, reply, end, settled],
        [
          ack,
          ask,
          {'type': 'tool_execution_start'},
          reply,
          end,
          settled,
        ],
        [
          {...ack, 'id': '1'},
          ask,
          reply,
          end,
          settled,
        ],
        [
          ack,
          ask,
          reply,
          {...end, 'willRetry': true},
          settled,
        ],
        [
          ack,
          ask,
          reply,
          end,
          {...settled, 'aborted': true},
        ],
        for (final key in ['stopReason', 'model', 'role'])
          [
            ack,
            ask,
            {
              ...reply,
              'message': {...msg, key: 'other'},
            },
            end,
            settled,
          ],
      ]) {
        await expectLater(parse(events), throwsFormatException);
      }
    },
  );

  test('an early child exit refuses the trial and closes the stream', () async {
    final temp = Directory.systemTemp.createTempSync('pi-exit-');
    addTearDown(() => temp.delete(recursive: true));
    final cli = Link('${temp.path}/pi')..createSync('/usr/bin/false');
    final result = await runBenchmarkSession(
      agent: 'pi',
      program: cli.path,
      home: temp.path,
      socket: '${temp.path}/relay',
      model: 'local',
      context: 65536,
      port: 8080,
      uid: Posix().uid,
      ollama: false,
      ready: () async => true,
      progress: (_) {},
    );
    expect(result, {'refused': 'failed'});
  }, skip: !Platform.isLinux);
  if (!Platform.isLinux) return;
  for (final agent in ['pi', 'omp']) {
    final path = Platform.environment['BENCH_${agent.toUpperCase()}'];
    if (path != null) _installedSession(agent, path);
  }
}

void _installedSession(String agent, String path) {
  test(
    'one installed $agent completes three measured turns on a synthetic server',
    () async {
      final temp = Directory.systemTemp.createTempSync('pi-rpc-');
      addTearDown(() => temp.delete(recursive: true));
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final answers = <String>[];
      server.listen((request) async {
        final payload =
            jsonDecode(await utf8.decoder.bind(request).join()) as Map;
        expect(payload['stream'], true);
        expect(payload.containsKey('tools'), false);
        final messages = payload['messages'] as List;
        final prompt =
            (messages.last['content'] as List).last['text'] as String;
        final code = RegExp('[0-9]{5}').firstMatch(prompt)![0]!;
        expect(answers, isNot(contains(code)));
        answers.add(code);
        final chunk = {
          'id': 'chatcmpl-test',
          'model': 'local',
          'created': 1720000000,
          'object': 'chat.completion.chunk',
          'choices': [
            {
              'index': 0,
              'delta': {'role': 'assistant', 'content': code},
              'finish_reason': 'stop',
            },
          ],
          'usage': {
            'prompt_tokens': messages.length,
            'completion_tokens': 2,
            'total_tokens': messages.length + 2,
          },
        };
        request.response.headers.contentType = ContentType(
          'text',
          'event-stream',
        );
        request.response.write(
          'data: ${jsonEncode(chunk)}\n\ndata: [DONE]\n\n',
        );
        await request.response.close();
      });
      final result = await runBenchmarkSession(
        agent: agent,
        program: path,
        home: temp.path,
        socket: '${temp.path}/relay',
        model: 'local',
        context: 65536,
        port: server.port,
        uid: Posix().uid,
        ollama: false,
        ready: () async => true,
        progress: (_) {},
      );
      expect(result['advice'], 'keep', reason: result.toString());
      expect(answers, hasLength(3));
      final turns = result['turns'] as List;
      expect(turns.map((t) => t.containsKey('startup_ms')), [
        true,
        false,
        false,
      ]);
      expect(turns.map((t) => t['input']), [2, 4, 6]);
      for (final t in turns) {
        expect(t['correct'], isTrue);
        expect(t['first_ms'], lessThanOrEqualTo(t['ms']));
        expect(
          t.keys,
          everyElement(
            isIn(['correct', 'ms', 'startup_ms', 'first_ms', 'input', 'tg']),
          ),
        );
      }
    },
  );
}
