import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/comparison_review.dart';

void main() {
  const winner = {
    'key': 'llamacpp',
    'agent': 'pi',
    'model': 'tiny',
    'revision': 'fresh',
    'goal': 'coding',
  };
  const facts = {
    'key': 'llamacpp',
    'model': 'tiny',
    'profile': 'coding',
    'writable': true,
    'models': [
      {'name': 'tiny', 'size': 20},
      {'name': 'other', 'size': 100},
    ],
    'schema': [
      {'role': 'context', 'id': 'ctx', 'scope': 'per_model', 'verified': true},
      {'role': 'cache', 'id': 'kv', 'verified': false},
    ],
    'recommended': [
      {'id': 'ctx', 'recommended': 4096, 'source': 'measured'},
      {'id': 'kv', 'recommended': 'ignored'},
    ],
  };
  test('review requires one current connection and the same revision', () {
    bool current(List rows) => comparisonCurrent(winner, {'candidates': rows});
    expect(current([winner]), true);
    expect(current([winner, winner]), false);
    expect(
      current([
        {...winner, 'agent': 'other'},
      ]),
      false,
    );
    expect(
      current([
        {...winner, 'revision': 'old'},
      ]),
      false,
    );
    expect(current([]), false);
  });
  test('review protects existing drafts and uses verified estimates only', () {
    expect(
      hasSetupEdits({
        'values': {'ctx': 12},
      }),
      true,
    );
    expect(hasSetupEdits({'config_proposal': 'handle'}), true);
    expect(hasSetupEdits({'values': {}}), false);
    expect(comparisonValues(winner, facts), {'ctx': 4096});
    for (final change in <Map>[
      {'model': 'other'},
      {'key': 'ollama'},
      {'writable': false},
      {'profile': 'quiet'},
      {
        'recommended': [
          {'id': 'ctx', 'recommended': 100, 'source': 'default'},
        ],
      },
      {
        'model': '',
        'schema': [
          {'role': 'context', 'id': 'ctx', 'scope': 'global', 'verified': true},
        ],
      },
    ]) {
      expect(comparisonValues(winner, {...facts, ...change}), isNull);
    }
    expect(
      comparisonValues(
        {...winner, 'goal': 'several_agents'},
        {...facts, 'profile': 'several_agents'},
      ),
      isNull,
    );
  });
}
