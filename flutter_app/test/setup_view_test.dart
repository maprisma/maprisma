import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/setup_view.dart';
import 'package:maprisma/core_client.g.dart';

String tr(String s) => s;
Widget page(Widget child) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(child: SizedBox(width: 320, child: child)),
  ),
);

void main() {
  test('only actual local provider edges qualify, active first', () {
    final graph = {
      'edges': [
        for (final (target, kind) in [
          ('runtime:b', 'available'),
          ('runtime:a', 'uses'),
          ('runtime:a', 'available'),
          ('runtime:c', 'offer'),
          ('cloud:d', 'uses'),
          ('model:runtime:d:x', 'default'),
        ])
          {'source': 'agent:pi', 'target': target, 'kind': kind},
      ],
    };
    expect(setupProviders(graph, 'pi'), ['a', 'b']);
    expect(setupProviders(graph, 'other'), isEmpty);
  });
  testWidgets('agent details actions dispatch diagnostics and tuning', (
    tester,
  ) async {
    final calls = <String>[];
    await tester.pumpWidget(page(SetupActions(tr: tr, onChoose: calls.add)));
    await tester.tap(find.text('Diagnostics'));
    await tester.tap(find.text('Tuning'));
    expect(calls, ['diagnose', 'tune']);
  });
  testWidgets(
    'agent limits and shared consumers remain visible in a narrow card',
    (tester) async {
      await tester.pumpWidget(
        page(
          const SetupPanel(
            tr: tr,
            setup: {
              'provider': 'Ollama',
              'shared': ['pi', 'hermes'],
              'selectedAgent': 'pi',
              'paths': [
                {
                  'agent': 'pi',
                  'active': true,
                  'model': 'Qwen',
                  'agent_ctx': 4096,
                  'provider_ctx': 32768,
                  'usable_ctx': 4096,
                  'limiting': 'agent',
                  'tools': true,
                },
              ],
            },
          ),
        ),
      );
      expect(find.text('pi → Ollama → Qwen'), findsOneWidget);
      expect(find.textContaining('pi, hermes'), findsOneWidget);
      expect(find.text('4,096'), findsNWidgets(2));
      expect(find.text('Agent'), findsOneWidget);
      expect(find.text('not known'), findsNWidgets(2));
      await tester.tap(find.text('Connection details'));
      await tester.pumpAndSettle();
      expect(find.text('Yes'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'monitor distinguishes current readings, historical peaks and thermal stop',
    (tester) async {
      await tester.pumpWidget(
        page(
          const HardwareReadings(
            tr: tr,
            monitor: {
              'current': {'cpu_c': 47, 'gpu_busy_percent': 72},
              'history': [
                {'cpu_c': 70},
                {'cpu_c': 85, 'power_w': 100},
              ],
              'state': 'thermal',
              'model': 'Qwen',
            },
          ),
        ),
      );
      expect(find.textContaining('47.0 °C'), findsOneWidget);
      expect(find.textContaining('GPU load 72%'), findsOneWidget);
      expect(find.textContaining('85.0 °C'), findsOneWidget);
      expect(find.textContaining('Stopped due to temperature'), findsOneWidget);
      await tester.tap(find.text('History'));
      await tester.pumpAndSettle();
      expect(find.textContaining('70.0 °C'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        page(const HardwareReadings(tr: tr, monitor: {})),
      );
      expect(find.text('Hardware monitor'), findsNothing);
    },
  );
  if (!Platform.isLinux) return;
  Widget benchmark(
    CoreClient client, {
    bool compact = false,
    bool eligible = true,
  }) => page(
    SetupPanel(
      client: client,
      providerKey: 'llamacpp',
      tr: tr,
      compact: compact,
      setup: {
        'provider': 'llama.cpp',
        'paths': [
          {'agent': 'pi', 'model': 'Qwen', 'benchmark': eligible},
          {'agent': 'unused', 'model': 'Other'},
        ],
      },
    ),
  );

  testWidgets(
    'document sample shows provider input and keeps coverage partial',
    (tester) async {
      final client = CoreClient.fromCall((method, params) async {
        if (method == 'models.benchmark') {
          expect(params['goal'], 'long_context');
          return {'task': 'sample'};
        }
        return {
          'state': 'done',
          'result': {
            'documents': [
              {
                'direct': {'input': 1079, 'correct': true},
                'agent_run': {'input': 1442, 'correct': false},
              },
            ],
            'documents_passed': false,
            'advice': 'incomplete',
          },
        };
      });
      await tester.pumpWidget(benchmark(client));
      await tester.ensureVisible(find.text('Benchmark'));
      await tester.tap(find.text('Benchmark'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Everyday use'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Large documents').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('Check three codes'), findsOneWidget);
      await tester.tap(find.text('Run benchmark'));
      await tester.pumpAndSettle();
      expect(find.text('Document sample 1'), findsOneWidget);
      expect(find.textContaining('Tested input 1079'), findsOneWidget);
      expect(find.textContaining('Tested input 1442'), findsOneWidget);
      expect(find.textContaining('Incorrect answer'), findsOneWidget);
      expect(
        find.textContaining('full window remains unverified'),
        findsOneWidget,
      );
      expect(find.text('Use goal in draft'), findsNothing);
    },
  );

  testWidgets(
    'only eligible paths offer a benchmark, with explicit start and goal',
    (tester) async {
      final calls = <String>[];
      Map? params;
      final client = CoreClient.fromCall((method, data) async {
        calls.add(method);
        if (method == 'models.benchmark') {
          params = data;
          return {'task': 'sample'};
        }
        return {
          'state': 'done',
          'result': {
            'direct': {'ms': 481, 'correct': true, 'first_ms': 99, 'tg': 42.55},
            'agent_run': {'ms': 992, 'correct': false},
            'file_run': {'ms': 1260, 'correct': true, 'tool': true},
            'advice': 'parallel',
          },
        };
      });
      await tester.pumpWidget(benchmark(client, eligible: false));
      expect(find.textContaining('Benchmark'), findsNothing);
      await tester.pumpWidget(benchmark(client));
      await tester.ensureVisible(find.text('Benchmark'));
      await tester.tap(find.text('Benchmark'));
      await tester.pumpAndSettle();
      expect(find.textContaining('temperature limit'), findsOneWidget);
      expect(calls, isEmpty);
      await tester.tap(find.text('Everyday use'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Multiple agents').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Run benchmark'));
      await tester.pumpAndSettle();
      expect(calls, ['models.benchmark', 'tasks.status']);
      expect(params, {
        'goal': 'several_agents',
        'key': 'llamacpp',
        'agent': 'pi',
        'model': 'Qwen',
      });
      expect(find.textContaining('First token 99 ms'), findsOneWidget);
      expect(find.textContaining('tokens/s'), findsOneWidget);
      expect(find.textContaining('Incorrect answer · 992 ms'), findsOneWidget);
      expect(find.textContaining('1260 ms · File tool used'), findsOneWidget);
      expect(find.textContaining('parallel request'), findsOneWidget);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(calls, isNot(contains('tasks.cancel')));
    },
  );

  testWidgets(
    'compact provider summary shows the exact path and cancels while running',
    (tester) async {
      final cancelled = <Object?>[];
      final client = CoreClient.fromCall((method, data) async {
        if (method == 'models.benchmark') return {'task': 'ongoing'};
        if (method == 'models.monitor') {
          return {
            'current': {'gpu_busy_percent': 46},
          };
        }
        if (method == 'tasks.cancel') cancelled.add(data['task']);
        return {'state': 'running'};
      });
      await tester.pumpWidget(benchmark(client, compact: true));
      await tester.tap(find.text('Benchmark · pi · Qwen'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Run benchmark'));
      await tester.pump();
      expect(find.textContaining('GPU load 46%'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(cancelled, ['ongoing']);
    },
  );

  testWidgets('dismissing the benchmark cancels a late handle exactly once', (
    tester,
  ) async {
    final start = Completer<Map<String, dynamic>>();
    final calls = <String>[];
    final client = CoreClient.fromCall((method, data) async {
      calls.add(method);
      if (method == 'models.benchmark') return start.future;
      return {};
    });
    await tester.pumpWidget(benchmark(client, compact: true));
    await tester.tap(find.textContaining('Benchmark'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run benchmark'));
    await tester.pump();
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    start.complete({'task': 'late'});
    await tester.pump();
    expect(calls, ['models.benchmark', 'tasks.cancel']);
  });

  testWidgets(
    'reports a thermal stop and safe refusals without raw server text',
    (tester) async {
      const thermal =
          'Temperature limit reached. Let the PC cool down before retrying.';
      final refusals = [thermal, 'busy', 'unavailable', 'private error'];
      final client = CoreClient.fromCall((method, data) async {
        if (method == 'models.benchmark') return {'task': 'task'};
        return {
          'state': 'done',
          'result': {'refused': refusals.removeAt(0)},
        };
      });
      await tester.pumpWidget(benchmark(client, compact: true));
      await tester.tap(find.textContaining('Benchmark'));
      await tester.pumpAndSettle();
      for (final expected in [
        thermal,
        'provider is busy',
        'active connection',
        'Could not verify',
      ]) {
        await tester.tap(
          find.text(refusals.length == 4 ? 'Run benchmark' : 'Test again'),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(expected), findsOneWidget);
        expect(find.textContaining('private error'), findsNothing);
      }
    },
  );
}
