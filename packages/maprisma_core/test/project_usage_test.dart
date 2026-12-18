import 'dart:convert';

import 'package:maprisma_core/src/features/project_usage.dart';
import 'package:test/test.dart';

void main() {
  test('parseAssignmentUsage reads Claude JSON result with exact cost', () {
    final stdout = [
      jsonEncode({'type': 'system', 'subtype': 'init'}),
      jsonEncode({
        'type': 'result',
        'subtype': 'success',
        'result': 'Done',
        'total_cost_usd': 0.425,
        'model': 'claude-sonnet-4-6',
        'usage': {
          'input_tokens': 1200,
          'cache_read_input_tokens': 800,
          'cache_creation_input_tokens': 100,
          'output_tokens': 350,
        },
      }),
    ].join('\n');
    final used = parseAssignmentUsage(stdout)!;
    expect(used.input, 1200);
    expect(used.cached, 800);
    expect(used.cacheWrite, 100);
    expect(used.output, 350);
    expect(used.costUsd, closeTo(0.425, 1e-9));
    expect(used.estimated, isFalse);
    expect(used.model, 'claude-sonnet-4-6');
  });

  test(
    'parseAssignmentUsage sums multi-turn Codex JSONL and estimates priced model cost',
    () {
      const turnCompleted = 'turn\u002ecompleted';
      final stdout = [
        jsonEncode({
          'type': turnCompleted,
          'usage': {
            'input_tokens': 1000,
            'cached_input_tokens': 400,
            'output_tokens': 200,
          },
        }),
        jsonEncode({
          'type': turnCompleted,
          'usage': {
            'input_tokens': 2000,
            'cached_input_tokens': 500,
            'output_tokens': 300,
          },
        }),
      ].join('\n');
      final used = parseAssignmentUsage(stdout, fallbackModel: 'gpt-5')!;
      // Normalizes Codex cached_input_tokens out of raw input_tokens.
      expect(used.input, 2100);
      expect(used.cached, 900);
      expect(used.output, 500);
      expect(used.model, 'gpt-5');
      expect(used.costUsd, isNotNull);
      expect(used.costUsd!, greaterThan(0));
      expect(used.estimated, isTrue);
    },
  );

  test('diffSessionUsage calculates token and cost deltas cleanly', () {
    final before = <String, ({double cost, Map<String, List<int>> tokens})>{
      's1': (
        cost: 0.10,
        tokens: {
          'claude-sonnet-4-6': [100, 50, 20, 0],
        },
      ),
    };
    final after = <String, ({double cost, Map<String, List<int>> tokens})>{
      's1': (
        cost: 0.35,
        tokens: {
          'claude-sonnet-4-6': [300, 150, 40, 10],
        },
      ),
      's2': (
        cost: 0.0,
        tokens: {
          'gpt-5': [1000, 500, 0, 0],
        },
      ),
    };
    final delta = diffSessionUsage(before, after)!;
    expect(delta.input, 1200);
    expect(delta.output, 600);
    expect(delta.cached, 20);
    expect(delta.cacheWrite, 10);
    expect(delta.costUsd!, greaterThan(0.25));
    expect(delta.estimated, isFalse);
  });
}
