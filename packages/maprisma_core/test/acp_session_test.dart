import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/agent_benchmark.dart';
import 'package:test/test.dart';

void main() {
  test('OpenClaw metadata cannot replace or reorder a turn', () {
    const history = ['first', '12', 'second'];
    const context = {
      'role': 'user',
      'content': 'OpenClaw runtime context:\nThis turn only',
    };
    const header =
        '[Thu 2026-12-31 12:04 UTC] Conversation info: ⟦openclaw:ctx⟧\n```json\n{"sender":{"id":"gateway-owner"}}\n```\n\n';
    const first = {'role': 'user', 'content': '${header}first'};
    const reply = {'role': 'assistant', 'content': '12'};
    const second = {'role': 'user', 'content': '${header}second'};
    const valid = [context, first, reply, context, second];
    expect(
      openClawSessionMatches([
        {'role': 'system', 'content': 'agent'},
        ...valid,
      ], history),
      isTrue,
    );
    expect(sessionMatches(valid, history), isFalse);
    for (final messages in [
      [context, second],
      [context, second, reply, context, first],
      [
        context,
        first,
        {...reply, 'content': '21'},
        context,
        second,
      ],
      [
        context,
        first,
        reply,
        context,
        {...second, 'content': 'extra\nsecond'},
      ],
      [context, first, reply, reply, context, second],
      [first, first, reply, context, second],
      [...valid, reply],
    ]) {
      expect(openClawSessionMatches(messages, history), isFalse);
    }
  });

  const hello = {
    'jsonrpc': '2.0',
    'id': 1,
    'result': {'protocolVersion': 1},
  };
  const created = {
    'jsonrpc': '2.0',
    'id': 2,
    'result': {'sessionId': 'temp'},
  };
  Map chunk(
    String text, {
    String sid = 'temp',
    String kind = 'agent_message_chunk',
  }) => {
    'jsonrpc': '2.0',
    'method': 'session/update',
    'params': {
      'sessionId': sid,
      'update': {
        'sessionUpdate': kind,
        'content': {'type': 'text', 'text': text},
      },
    },
  };
  const end = {
    'jsonrpc': '2.0',
    'id': 3,
    'result': {'stopReason': 'end_turn'},
  };
  Future<List<String>> exercise(List events, {int count = 1}) async {
    final writes = <Map>[];
    final out = StreamController<List<int>>();
    out.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) => writes.add(jsonDecode(line) as Map));
    final sink = IOSink(out);
    final input = StreamIterator(Stream.fromIterable(events.map(jsonEncode)));
    final session = AcpSession(sink, input);
    try {
      final replies = <String>[];
      for (var i = 0; i < count; i++) {
        replies.add(await session.prompt('test$i'));
      }
      expect(writes.map((e) => e['method']), [
        'initialize',
        'session/new',
        for (var i = 0; i < count; i++) 'session/prompt',
      ]);
      expect(writes[1]['params'], {'cwd': '/project', 'mcpServers': []});
      expect(writes.last['params']['sessionId'], 'temp');
      return replies;
    } finally {
      await sink.close();
      await input.cancel();
    }
  }

  test(
    'one ACP handshake and session, split answers, optional metadata',
    () async {
      expect(
        await exercise([
          hello,
          created,
          chunk('', kind: 'usage_update'),
          chunk('1'),
          chunk('2'),
          end,
          chunk('23'),
          {...end, 'id': 4},
          chunk('34'),
          {...end, 'id': 5},
        ], count: 3),
        ['12', '23', '34'],
      );
    },
  );
  test(
    'a completed silent turn reports no reply without assigning a score',
    () async {
      await expectLater(
        exercise([hello, created, end]),
        throwsA(isA<NoSessionReply>()),
      );
      await expectLater(
        exercise([hello, created, chunk(' '), end]),
        throwsA(isA<NoSessionReply>()),
      );
    },
  );
  test(
    'reject invalid handshakes, server requests, tools, foreign and incomplete replies',
    () async {
      for (final events in [
        [
          {
            ...hello,
            'result': {'protocolVersion': 2},
          },
          created,
          chunk('1'),
          end,
        ],
        [
          hello,
          {
            ...created,
            'result': {'sessionId': ''},
          },
          chunk('1'),
          end,
        ],
        [hello, created, chunk('1', sid: 'other'), end],
        [hello, created, chunk('1'), chunk('', kind: 'tool_call'), end],
        [
          hello,
          created,
          chunk('1'),
          {...end, 'method': 'session/request_permission'},
        ],
        [
          hello,
          created,
          chunk('1'),
          {...end, 'error': {}},
        ],
        [
          hello,
          created,
          chunk('1'),
          {...end, 'id': 4},
        ],
        [
          hello,
          created,
          chunk('1'),
          {
            ...end,
            'result': {'stopReason': 'cancelled'},
          },
        ],
        [hello, created, chunk('1')],
      ]) {
        await expectLater(exercise(events), throwsFormatException);
      }
    },
  );
}
