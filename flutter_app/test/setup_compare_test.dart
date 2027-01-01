import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/core_client.g.dart';
import 'package:maprisma/setup_view.dart';

void main() {
  if (!Platform.isLinux) return;
  const first = {
    'agent': 'pi',
    'key': 'llamacpp',
    'model': 'qwen',
    'revision': 'unique-id',
  };
  const second = {'agent': 'hermes', 'key': 'ollama', 'model': 'qwen'};
  late List<Map> candidates;
  late Map<String, dynamic> result;
  Map<String, dynamic>? review;
  final calls = <(String, Map)>[];
  Completer<Map<String, dynamic>>? delayed;
  bool running = false;

  setUp(() {
    calls.clear();
    candidates = [first, second];
    result = {
      'goal': 'balanced',
      'rows': [
        {
          ...first,
          'passed': 3,
          'agent_ms': 100,
          'file_ms': 90,
          'direct_ms': 34,
          'combined_ms': 200,
          'power_w': 78,
          'parallel': 2,
          'context': 8192,
        },
        {...second, 'passed': 1, 'reason': 'tools'},
      ],
      'winner': 0,
    };
    review = null;
    delayed = null;
    running = false;
  });

  Future<void> open(WidgetTester tester, {String? initialPrompt}) async {
    final client = CoreClient.fromCall((method, params) async {
      calls.add((method, params));
      switch (method) {
        case 'models.candidates':
          return {'task': 'scan'};
        case 'models.compare':
          if (delayed != null) return delayed!.future;
          return {'task': 'compare'};
        case 'tasks.status':
          if (params['task'] == 'scan') {
            return {
              'state': 'done',
              'result': {'candidates': candidates},
            };
          }
          if (running) return {'state': 'running', 'fraction': 0.42};
          return {'state': 'done', 'result': result};
        case 'models.monitor':
          return {
            'current': {'gpu_busy_percent': 61},
          };
        case 'tasks.cancel':
          return {};
        default:
          throw StateError(method);
      }
    });
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                review = await compareSetups(
                  context,
                  client,
                  (s) => s,
                  initialPrompt: initialPrompt,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> click(WidgetTester t, String label) async {
    await t.ensureVisible(find.text(label).last);
    await t.tap(find.text(label).last);
    await t.pumpAndSettle();
  }

  bool canRun(WidgetTester tester) =>
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Run comparison'),
          )
          .onPressed !=
      null;

  testWidgets(
    'review replay text, compare answers, estimate GPU cost and keep preference local',
    (t) async {
      result = {
        'goal': 'balanced',
        'rows': [
          {
            ...first,
            'replay_answer': 'Answer A',
            'direct_ms': 3600,
            'power_w': 100,
          },
          {
            ...second,
            'replay_answer': 'Answer B',
            'direct_ms': 2400,
            'truncated': true,
          },
        ],
      };
      await open(t);
      await click(t, 'Everyday use');
      await click(t, 'Replay a task');
      expect(canRun(t), isFalse);
      final prompt = find.byKey(const ValueKey('replay-prompt'));
      await t.enterText(prompt, 'a' * 4097);
      await t.pumpAndSettle();
      expect(canRun(t), isFalse);
      await t.enterText(prompt, 'My reviewed task');
      await t.pumpAndSettle();
      expect(canRun(t), isTrue);
      expect(calls.where((e) => e.$1 == 'models.compare'), isEmpty);
      await click(t, 'Run comparison');
      expect(calls.singleWhere((e) => e.$1 == 'models.compare').$2, {
        'goal': 'balanced',
        'candidates': [first, second],
        'replay': 'My reviewed task',
      });
      expect(find.text('Answer A'), findsOneWidget);
      expect(find.text('Answer B'), findsOneWidget);
      expect(find.text('Reply cut short'), findsOneWidget);
      expect(find.text('Estimated GPU energy 0.100 Wh'), findsOneWidget);
      expect(find.text('Estimated GPU energy —'), findsOneWidget);
      expect(find.text('Review in Tuning'), findsNothing);
      await t.enterText(find.byKey(const ValueKey('replay-price')), '0,35');
      await t.pumpAndSettle();
      expect(find.text('≈ 0.000035 USD'), findsOneWidget);
      await click(t, 'Preferred answer');
      expect(
        t.widget<FilterChip>(find.byType(FilterChip).last).selected,
        isTrue,
      );
      await click(t, 'Back');
      expect(t.widget<TextField>(prompt).controller!.text, 'My reviewed task');
      await click(t, 'Close');
      expect(review, isNull);
      expect(calls, hasLength(4));
    },
  );

  testWidgets(
    'a previous task stays editable on a narrow screen and stale replies are discarded',
    (t) async {
      t.view.physicalSize = const Size(600, 820);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await open(t, initialPrompt: 'Original');
      expect(find.text('Original'), findsOneWidget);
      expect(calls, hasLength(2));
      await t.enterText(
        find.byKey(const ValueKey('replay-prompt')),
        'New task',
      );
      await t.pumpAndSettle();
      result = {
        'goal': 'balanced',
        'rows': [
          {...first, 'replay_answer': 'Answer A', 'direct_ms': 25},
          {
            ...second,
            'replay_answer': 'Answer B',
            'direct_ms': 25,
            'revision': 'changed',
          },
        ],
      };
      await click(t, 'Run comparison');
      expect(
        calls.singleWhere((e) => e.$1 == 'models.compare').$2['replay'],
        'New task',
      );
      expect(find.text('Answer A'), findsNothing);
      expect(find.text('Could not verify a local result'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('two agents using the same model cannot repeat a replay', (
    t,
  ) async {
    candidates = [
      first,
      {...first, 'agent': 'hermes'},
    ];
    await open(t, initialPrompt: 'Original');
    expect(canRun(t), isFalse);
    await click(t, 'Replay a task');
    await click(t, 'Everyday use');
    expect(canRun(t), isTrue);
    await click(t, 'Run comparison');
    expect(
      calls
          .singleWhere((e) => e.$1 == 'models.compare')
          .$2
          .containsKey('replay'),
      isFalse,
    );
  });

  testWidgets(
    'discovery deduplicates paths, then compares explicitly and returns only a verified review',
    (t) async {
      candidates.add({...first, 'unexpected': 'drop'});
      await open(t);
      expect(calls.map((c) => c.$1), ['models.candidates', 'tasks.status']);
      expect(find.byType(CheckboxListTile), findsNWidgets(2));
      expect(find.textContaining('three rounds'), findsOneWidget);
      expect(find.textContaining('unique-id'), findsNothing);
      await click(t, 'Run comparison');
      expect(calls.singleWhere((c) => c.$1 == 'models.compare').$2, {
        'candidates': [first, second],
        'goal': 'balanced',
      });
      expect(find.text('Direct request 34 ms'), findsOneWidget);
      expect(find.text('Agent request + file test 200 ms'), findsOneWidget);
      expect(find.text('GPU power 78 W'), findsOneWidget);
      expect(find.text('Parallel requests 2'), findsOneWidget);
      expect(find.text('Usable context 8192'), findsOneWidget);
      expect(find.text('File test failed'), findsOneWidget);
      expect(find.text('Passed 1/3'), findsOneWidget);
      expect(find.text('Best match'), findsOneWidget);
      await click(t, 'Review in Tuning');
      expect(review, {...first, 'goal': 'balanced'});
      expect(calls.map((c) => c.$1), [
        'models.candidates',
        'tasks.status',
        'models.compare',
        'tasks.status',
      ]);
    },
  );

  testWidgets(
    'at least two and at most six selections, with an explicit goal',
    (t) async {
      candidates = [
        for (int i = 1; i <= 7; i++) {...second, 'model': 'm$i'},
      ];
      await open(t);
      bool enabled() =>
          t
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, 'Run comparison'),
              )
              .onPressed !=
          null;
      expect(enabled(), isFalse);
      await click(t, 'Everyday use');
      await click(t, 'Cool and quiet');
      for (int i = 1; i <= 6; i++) {
        await click(t, 'hermes → ollama → m$i');
        expect(enabled(), i >= 2);
      }
      expect(
        t
            .widget<CheckboxListTile>(find.byType(CheckboxListTile).last)
            .onChanged,
        isNull,
      );
      result = {'refused': 'busy'};
      await click(t, 'Run comparison');
      final params = calls.singleWhere((c) => c.$1 == 'models.compare').$2;
      expect(params['goal'], 'quiet');
      expect(params['candidates'], hasLength(6));
      expect(find.textContaining('provider is busy'), findsOneWidget);
      expect(find.text('Review in Tuning'), findsNothing);
    },
  );

  testWidgets('conflicting revisions are not distinct selectable setups', (
    t,
  ) async {
    candidates.add({...first, 'revision': 'different'});
    await open(t);
    expect(find.text('Run comparison'), findsNothing);
    expect(find.textContaining('At least two'), findsOneWidget);
  });

  for (final flaw in [
    'tie',
    'revision',
    'unknown',
    'replaced',
    'partial',
    'duplicate',
    'wrong goal',
    'index',
  ]) {
    testWidgets('no tuning handoff for $flaw', (t) async {
      final rows = result['rows'] as List;
      switch (flaw) {
        case 'tie':
          result.remove('winner');
        case 'revision':
          rows.first['revision'] = 'changed';
        case 'unknown':
          rows.first['reason'] = 'unknown';
        case 'replaced':
          rows.first['agent'] = 'other';
        case 'partial':
          rows.first['passed'] = 2;
        case 'duplicate':
          rows.last = rows.first;
        case 'wrong goal':
          result['goal'] = 'coding';
        case 'index':
          result['winner'] = 3;
      }
      await open(t);
      await click(t, 'Run comparison');
      expect(find.text('Review in Tuning'), findsNothing);
      if (flaw == 'tie') expect(find.text('No clear winner'), findsOneWidget);
      await click(t, 'Close');
      expect(review, isNull);
    });
  }

  testWidgets('close cancels running work with progress and live hardware', (
    t,
  ) async {
    running = true;
    await open(t);
    await t.tap(find.text('Run comparison'));
    await t.pump();
    expect(find.text('42%'), findsOneWidget);
    expect(find.textContaining('GPU load 61%'), findsOneWidget);
    expect(calls.singleWhere((c) => c.$1 == 'models.monitor').$2, {
      'key': 'comparison',
    });
    await click(t, 'Cancel');
    expect(calls.singleWhere((c) => c.$1 == 'tasks.cancel').$2, {
      'task': 'compare',
    });
  });

  testWidgets('a thermal refusal after polling never opens tuning', (t) async {
    running = true;
    await open(t);
    await t.tap(find.text('Run comparison'));
    await t.pump();
    running = false;
    result = {
      'refused':
          'Temperature limit reached. Let the PC cool down before retrying.',
    };
    await t.pump(const Duration(milliseconds: 450));
    await t.pumpAndSettle();
    expect(find.textContaining('Temperature limit reached'), findsOneWidget);
    expect(find.text('Review in Tuning'), findsNothing);
    expect(calls.where((c) => c.$1 == 'tasks.cancel'), isEmpty);
  });

  testWidgets('dismissal cancels a late task before polling', (t) async {
    delayed = Completer<Map<String, dynamic>>();
    await open(t);
    await t.tap(find.text('Run comparison'));
    await t.pump();
    await t.tapAt(const Offset(2, 2));
    await t.pumpAndSettle();
    delayed!.complete({'task': 'late'});
    await t.pump();
    expect(calls.singleWhere((c) => c.$1 == 'tasks.cancel').$2, {
      'task': 'late',
    });
    expect(calls.last.$1, 'tasks.cancel');
  });
}
