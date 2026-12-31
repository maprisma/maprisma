import 'dart:io';
import 'package:maprisma_core/src/draft_validation.dart';
import 'package:maprisma_core/src/draft_workload.dart';
import 'package:test/test.dart';

void main() {
  const current = (args: ['current'], context: 65536);
  const draft = (args: ['draft'], context: 8192);
  test('comparison is optional and accepts no caller-supplied workload', () {
    const base = {
      'key': 'llamacpp',
      'model': 'small',
      'values': {'ctx-size': 8192},
    };
    for (final flag in [true, false]) {
      expect(validDraftRequest({...base, 'compare': flag}), Platform.isLinux);
    }
    for (final extra in [
      {'compare': null},
      {'compare': 1},
      {'compare': 'true'},
      {'inputTokens': 32768},
      {'compare': true, 'prompt': 'custom'},
      {'compare': true, 'current': {}},
    ]) {
      expect(validDraftRequest({...base, ...extra}), isFalse);
    }
  });

  final challenges = <DraftChallenge>[];
  final launched = <String>[];
  final progress = <double>[];
  var running = false;
  setUp(() {
    challenges.clear();
    launched.clear();
    progress.clear();
  });
  Future<Map<String, dynamic>> run(
    DraftOptions options,
    DraftChallenge challenge,
    void Function(double) report,
  ) async {
    expect(running, isFalse);
    running = true;
    challenges.add(challenge);
    launched.add(options.args.single);
    report(.2);
    await Future<void>.delayed(Duration.zero);
    report(1);
    running = false;
    return {
      'context': options.context,
      'tested_tokens': challenge.inputTokens,
      'complete': challenge.inputTokens == options.context - 256,
      'rounds': 3,
      'retrieved': [true, options.args.single == 'current', true],
      'device': 'Vulkan0',
    };
  }

  Future<Map<String, dynamic>> pair({
    DraftOptions saved = current,
    DraftOptions proposed = draft,
    DraftRun? probe,
    bool Function()? unchanged,
    String? Function()? preflight,
  }) => compareDrafts(
    current: saved,
    draft: proposed,
    run: probe ?? run,
    progress: progress.add,
    preflight: preflight ?? () => null,
    unchanged: unchanged ?? () => true,
    cooldown: Duration.zero,
  );

  test(
    'two serial runs share a challenge, progress and input; misses are results',
    () async {
      final result = await pair();
      expect(launched, ['current', 'draft']);
      expect(challenges.first, same(challenges.last));
      expect(challenges.first.inputTokens, 7936);
      expect(progress, [.1, .5, .6, 1]);
      expect(result['current']['complete'], isFalse);
      expect(result['draft']['complete'], isTrue);
      expect(result['current']['retrieved'], [true, true, true]);
      expect(result['draft']['retrieved'], [true, false, true]);
    },
  );
  test(
    'input follows the smaller window in either order and is capped',
    () async {
      final reverse = await pair(saved: draft, proposed: current);
      expect(reverse['current']['tested_tokens'], 7936);
      expect(reverse['draft']['tested_tokens'], 7936);
      final capped = await pair(proposed: (args: ['big'], context: 262144));
      expect(capped['current']['tested_tokens'], 32768);
      expect(capped['draft']['complete'], isFalse);
      expect(challenges.first, isNot(same(challenges.last)));
    },
  );
  test(
    'resource checks run before each server; a refusal discards the pair',
    () async {
      final answer = await pair(
        preflight: () => launched.isEmpty ? null : 'thermal',
      );
      expect(answer, {'refused': 'thermal'});
      expect(launched, ['current']);
      launched.clear();
      expect(await pair(preflight: () => 'capacity'), {'refused': 'capacity'});
      expect(launched, isEmpty);
    },
  );
  test('binding must survive both runs and the cooldown', () async {
    for (final stopAt in [1, 2, 3, 4]) {
      launched.clear();
      var calls = 0;
      final answer = await pair(unchanged: () => ++calls != stopAt);
      expect(answer, {'refused': 'changed'});
      expect(launched.length, stopAt ~/ 2);
    }
  });
  test(
    'truncation, mismatched coverage or invalid scores never produce a pair',
    () async {
      for (final corrupt in [
        {'tested_tokens': 7935},
        {'context': 8192},
        {'complete': true},
        {
          'retrieved': [true, true],
        },
        {
          'retrieved': [1, true, false],
        },
        {'rounds': 2},
      ]) {
        launched.clear();
        final answer = await pair(
          probe: (o, c, p) async => {...await run(o, c, p), ...corrupt},
        );
        expect(answer, {'refused': 'probe'});
        expect(launched, ['current']);
      }
      expect(await pair(probe: (o, c, p) async => {'refused': 'unsupported'}), {
        'refused': 'unsupported',
      });
    },
  );
}
