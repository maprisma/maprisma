import 'dart:async';
import 'dart:convert';

import 'package:maprisma_core/src/agent_benchmark.dart';
import 'package:test/test.dart';

void main() {
  test('only the initial Oh My Pi sandbox reminder may decorate history', () {
    const reminder =
        "<system-reminder>\nToday: 2026-12-31; current working directory: "
        "'/project'. Do not repeat this information in your reply.\n</system-reminder>";
    const history = ['first', '12345', 'second'];
    Map user(String prefix, String text) => {
      'role': 'user',
      'content': [
        {'type': 'text', 'text': prefix},
        {'type': 'text', 'text': text},
      ],
    };
    final first = user(reminder, 'first');
    const answer = {'role': 'assistant', 'content': '12345'};
    const next = {'role': 'user', 'content': 'second'};
    final messages = [first, answer, next];
    expect(ompSessionMatches(messages, history), true);
    expect(sessionMatches(messages, history), false);
    for (final invalid in [
      [user('other', 'first'), answer, next],
      [user(reminder, 'mismatch'), answer, next],
      [first, answer, user(reminder, 'second')],
      [
        first,
        {...answer, 'content': 'other'},
        next,
      ],
      [next],
    ]) {
      expect(ompSessionMatches(invalid, history), false);
    }
  });

  test(
    'Oh My Pi must finish the same request and settle before the next',
    () async {
      const ack = {
        'type': 'response',
        'id': '0',
        'command': 'prompt',
        'success': true,
      };
      const question = {
        'type': 'message_end',
        'message': {'role': 'user', 'content': 'question'},
      };
      const answer = {
        'type': 'message_end',
        'message': {
          'role': 'assistant',
          'model': 'local',
          'stopReason': 'stop',
          'content': '12345',
        },
      };
      const terminal = {'type': 'agent_end', 'isTerminal': true};
      const complete = {
        'type': 'prompt_result',
        'id': '0',
        'agentInvoked': true,
        'status': 'completed',
        'sessionSettled': true,
      };
      const settled = {'type': 'session_settled'};
      const start = [ack, question, answer];
      Future<String> parse(List<Map> events) => piReply(
        StreamIterator(Stream.fromIterable(events.map(jsonEncode))),
        '0',
        'question',
        'local',
        omp: true,
      );
      expect(await parse([...start, terminal, complete, settled]), '12345');
      for (final invalid in <List<Map>>[
        [...start, terminal, complete],
        [...start, terminal, settled],
        [...start, complete, terminal, settled],
        [
          ...start,
          terminal,
          complete,
          {...settled, 'aborted': true},
        ],
        [
          ...start,
          {...terminal, 'isTerminal': false},
          complete,
          settled,
        ],
        [
          ...start,
          terminal,
          complete,
          {'type': 'agent_settled', 'aborted': false},
        ],
        for (final change in [
          {'id': '1'},
          {'agentInvoked': false},
          {'status': 'aborted'},
          {'sessionSettled': false},
        ])
          [
            ...start,
            terminal,
            {...complete, ...change},
            settled,
          ],
      ]) {
        await expectLater(parse(invalid), throwsFormatException);
      }
    },
  );
}
