import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/setup_view.dart';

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
  testWidgets('menu actions are direct, with agent and provider labels', (
    tester,
  ) async {
    final calls = <String>[];
    for (final agent in [true, false]) {
      await tester.pumpWidget(
        page(SetupActions(agent: agent, tr: tr, onChoose: calls.add)),
      );
      await tester.tap(
        find.text(agent ? 'Diagnose setup' : 'Diagnose provider'),
      );
      await tester.tap(find.text('Tune for this PC'));
    }
    expect(calls, ['diagnose', 'tune', 'diagnose', 'tune']);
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
              'current': {'cpu_c': 47},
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
}
