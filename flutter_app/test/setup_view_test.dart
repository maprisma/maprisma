import 'dart:async';
import 'dart:io';
import 'package:material_ui/material_ui.dart';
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
  testWidgets('monitor labels skipped and partial measurements', (
    tester,
  ) async {
    for (final (code, label) in [
      ('skipped', 'Skipped'),
      ('partial', 'Partially completed'),
      ('done', 'Completed'),
    ]) {
      await tester.pumpWidget(
        page(
          HardwareReadings(
            tr: tr,
            monitor: {
              'state': code,
              'history': [
                {'cpu_c': 53},
              ],
            },
          ),
        ),
      );
      expect(find.text('Last measurement · $label'), findsOneWidget);
    }
  });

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
    String agent = 'pi',
  }) => page(
    SetupPanel(
      client: client,
      providerKey: 'llamacpp',
      tr: tr,
      compact: compact,
      setup: {
        'provider': 'llama.cpp',
        'paths': [
          {'agent': agent, 'model': 'Qwen', 'benchmark': eligible},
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
      final refusals = [
        thermal,
        'busy',
        'unavailable',
        'no_reply',
        'private error',
      ];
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
        'without a visible reply',
        'Could not verify',
      ]) {
        await tester.tap(
          find.text(refusals.length == 5 ? 'Run benchmark' : 'Test again'),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining(expected), findsOneWidget);
        expect(find.textContaining('private error'), findsNothing);
      }
    },
  );

  testWidgets(
    'single-turn agents offer benchmarks without follow-up sessions',
    (tester) async {
      for (final agent in ['opencode', 'dsh']) {
        final client = CoreClient.fromCall((method, params) async {
          fail('Opening the goal menu must not start a test');
        });
        await tester.pumpWidget(benchmark(client, agent: agent));
        await tester.tap(find.text('Benchmark'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Everyday use'));
        await tester.pumpAndSettle();
        expect(find.text('Large documents'), findsWidgets);
        expect(find.text('Follow-up replies'), findsNothing);
        await tester.tapAt(const Offset(2, 2));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Close'));
        await tester.pumpAndSettle();
      }
    },
  );

  const sessionResult = {
    'agent': 'pi',
    'model': 'Qwen',
    'goal': 'session',
    'turns': [
      {'ms': 310, 'startup_ms': 210, 'correct': true},
      {'ms': 95, 'correct': true},
      {'ms': 83, 'correct': true},
    ],
    'advice': 'keep',
  };
  testWidgets('supported agents offer follow-ups without filling a draft', (
    tester,
  ) async {
    for (final agent in ['hermes', 'openclaw', 'pi', 'omp']) {
      final client = CoreClient.fromCall((method, params) async {
        if (method == 'models.benchmark') {
          expect(params['goal'], 'session');
          expect(params['agent'], agent);
          return {'task': 'run'};
        }
        return {
          'state': 'done',
          'result': {...sessionResult, 'agent': agent},
        };
      });
      await tester.pumpWidget(benchmark(client, agent: agent));
      await tester.tap(find.text('Benchmark'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Test scores stay'), findsOneWidget);
      await tester.tap(find.text('Everyday use'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Follow-up replies').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('temporary session'), findsOneWidget);
      await tester.tap(find.text('Run benchmark'));
      await tester.pumpAndSettle();
      expect(find.text('First reply'), findsOneWidget);
      expect(find.textContaining('Agent startup 210 ms'), findsOneWidget);
      expect(find.text('Follow-up reply 2'), findsOneWidget);
      expect(
        find.textContaining('Both follow-ups were faster'),
        findsOneWidget,
      );
      expect(find.textContaining('83 ms'), findsOneWidget);
      expect(find.text('Use goal in draft'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'test history labels past setups and suggests only from current evidence',
    (tester) async {
      final calls = <String>[];
      final client = CoreClient.fromCall((method, params) async {
        calls.add(method);
        if (method == 'models.scenarios') {
          expect(params, {'agent': 'pi', 'key': 'llamacpp', 'model': 'Qwen'});
          return {'task': 'read'};
        }
        return {
          'state': 'done',
          'result': {
            'entries': [
              {
                'goal': 'session',
                'note': 'Avoid cold starts',
                'runs': [
                  {'at': 2000, 'current': true, 'result': sessionResult},
                  {
                    'at': 1000,
                    'current': false,
                    'result': {'advice': 'tools'},
                  },
                ],
              },
              {
                'goal': 'fast',
                'note': '',
                'runs': [
                  {
                    'at': 500,
                    'current': false,
                    'result': {'advice': 'accuracy'},
                  },
                ],
              },
            ],
          },
        };
      });
      await tester.pumpWidget(benchmark(client, compact: true));
      expect(calls, isEmpty);
      await tester.tap(find.text('Test history and notes · pi · Qwen'));
      await tester.pumpAndSettle();
      expect(calls, ['models.scenarios', 'tasks.status']);
      expect(find.text('Avoid cold starts'), findsOneWidget);
      expect(
        find.textContaining('Both follow-ups were faster'),
        findsOneWidget,
      );
      expect(find.text('Earlier setup'), findsOneWidget);
      expect(find.textContaining('file tools'), findsNothing);
      await tester.ensureVisible(find.text('Current setup'));
      await tester.tap(find.text('Current setup'));
      await tester.pumpAndSettle();
      expect(find.textContaining('310 ms'), findsOneWidget);
      await tester.ensureVisible(find.text('Follow-up replies'));
      await tester.tap(find.text('Follow-up replies'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quick replies').last);
      await tester.pumpAndSettle();
      expect(find.text('Avoid cold starts'), findsNothing);
      expect(find.text('Suggestions'), findsNothing);
      expect(find.text('Earlier setup'), findsOneWidget);
      expect(find.text('Use goal in draft'), findsNothing);
      expect(calls, hasLength(2));
    },
  );

  testWidgets(
    'history allows local notes without a live test, retains failed edits and deletes on save',
    (tester) async {
      final notes = <Map>[];
      final client = CoreClient.fromCall((method, params) async {
        if (method == 'models.scenarios') return {'task': 'read'};
        if (method == 'models.scenario_note') {
          notes.add(params);
          return {'saved': notes.length > 1};
        }
        return {
          'state': 'done',
          'result': {'entries': []},
        };
      });
      await tester.pumpWidget(benchmark(client, eligible: false));
      expect(find.text('Benchmark'), findsNothing);
      await tester.tap(find.text('Test history and notes'));
      await tester.pumpAndSettle();
      expect(find.text('No tests for this goal yet.'), findsOneWidget);
      final editor = find.byWidgetPredicate(
        (w) => w is TextField && w.maxLength == 500,
      );
      await tester.enterText(editor, 'Prioritize document size');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();
      expect(find.text('Could not save your note.'), findsOneWidget);
      expect(find.text('Prioritize document size'), findsOneWidget);
      await tester.tap(find.text('Save note'));
      await tester.pumpAndSettle();
      expect(notes.last, {
        'key': 'llamacpp',
        'agent': 'pi',
        'model': 'Qwen',
        'goal': 'balanced',
        'note': 'Prioritize document size',
      });
      await tester.enterText(editor, '');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete note'));
      await tester.pumpAndSettle();
      expect(notes.last['note'], '');
      expect(notes, hasLength(3));
      expect(find.text('Close'), findsOneWidget);
    },
  );

  for (final allGoals in [false, true]) {
    testWidgets(
      'confirm result deletion and reset history (all goals: $allGoals)',
      (tester) async {
        final requests = <Map>[];
        final client = CoreClient.fromCall((method, params) async {
          if (method == 'models.scenarios') return {'task': 'read'};
          if (method == 'models.scenario_delete') {
            requests.add(params);
            return {'deleted': requests.length > 1};
          }
          return {
            'state': 'done',
            'result': {
              'entries': [
                {
                  'goal': 'session',
                  'note': 'Avoid cold starts',
                  'runs': [
                    {
                      'id': 'new',
                      'at': 2000,
                      'current': true,
                      'result': sessionResult,
                    },
                    {
                      'id': 'old',
                      'at': 1000,
                      'current': false,
                      'result': sessionResult,
                    },
                  ],
                },
                {
                  'goal': 'fast',
                  'note': 'Keep this',
                  'runs': [
                    {
                      'id': 'other',
                      'at': 500,
                      'current': false,
                      'result': sessionResult,
                    },
                  ],
                },
              ],
            },
          };
        });
        Future<void> tap(String label) async {
          final target = find.text(label).last;
          await tester.ensureVisible(target);
          await tester.pumpAndSettle();
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await tester.pumpWidget(benchmark(client, compact: true));
        await tap('Test history and notes · pi · Qwen');
        await tap('Reset test history');
        await tap('Cancel');
        expect(requests, isEmpty);
        await tap('Earlier setup');
        await tap('Delete result');
        expect(find.text('All goals for this setup'), findsNothing);
        await tap('Delete result');
        expect(find.text('Could not reset test history.'), findsOneWidget);
        expect(find.text('Earlier setup'), findsOneWidget);
        await tap('Delete result');
        await tap('Delete result');
        expect(requests.last, {
          'agent': 'pi',
          'key': 'llamacpp',
          'model': 'Qwen',
          'ids': ['old'],
        });
        expect(find.text('Earlier setup'), findsNothing);
        expect(find.text('Current setup'), findsOneWidget);
        expect(find.text('Suggestions'), findsOneWidget);
        expect(find.text('Could not reset test history.'), findsNothing);
        await tap('Reset test history');
        if (allGoals) await tap('All goals for this setup');
        await tap('Reset');
        expect(requests, hasLength(3));
        expect(requests.last['ids'], ['new', if (allGoals) 'other']);
        expect(find.text('No tests for this goal yet.'), findsOneWidget);
        expect(find.text('Suggestions'), findsNothing);
        expect(find.text('Avoid cold starts'), findsOneWidget);
        expect(find.text('Reset test history'), findsNothing);
        await tap('Follow-up replies');
        await tap('Quick replies');
        expect(
          find.text('Earlier setup'),
          allGoals ? findsNothing : findsOneWidget,
        );
        expect(find.text('Keep this'), findsOneWidget);
      },
    );
  }

  testWidgets('closing test history cancels late task handles', (tester) async {
    final handle = Completer<Map<String, dynamic>>();
    final calls = <String>[];
    final client = CoreClient.fromCall((method, params) async {
      calls.add(method);
      if (method == 'models.scenarios') return handle.future;
      return {};
    });
    await tester.pumpWidget(benchmark(client));
    await tester.tap(find.text('Test history and notes'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    handle.complete({'task': 'read'});
    await tester.pump();
    expect(calls, ['models.scenarios', 'tasks.cancel']);
  });
}
