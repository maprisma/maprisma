import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/performance_view.dart';
import 'package:maprisma/providers_view.dart';

void main() {
  const snapshot = <String, dynamic>{
    'key': 'llamacpp',
    'build': 'cuda',
    'gpu': 'Test GPU',
    'vram': 8 << 30,
    'models': [
      {'name': 'big', 'context': 32768, 'best': 8192},
    ],
    'provider': {
      'installed': true,
      'running': false,
      'models': ['big', 'small'],
    },
    'measurements': [
      {'name': 'big', 'pp': 420, 'tg': 29, 'date': '2026-03-01'},
    ],
    'measuredBuild': 'cuda',
  };

  Widget page(
    Map<String, dynamic> facts, {
    double scale = 1,
    TargetPlatform platform = TargetPlatform.linux,
  }) => MaterialApp(
    theme: ThemeData(platform: platform),
    home: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: SingleChildScrollView(
          child: ProviderDiagnosticsView(
            facts: facts,
            tr: (s) => s,
            onRefresh: () {},
          ),
        ),
      ),
    ),
  );

  testWidgets('diagnostics is read only and keeps results tied to model', (
    tester,
  ) async {
    await tester.pumpWidget(page(snapshot));
    expect(find.text('Stopped'), findsOneWidget);
    expect(find.text('8.0 GiB'), findsOneWidget);
    expect(find.textContaining('spill into RAM'), findsOneWidget);
    expect(find.textContaining('2026'), findsOneWidget);
    expect(find.text('420'), findsOneWidget);
    expect(find.text('29'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('small').last);
    await tester.pumpAndSettle();
    expect(find.text('420'), findsNothing);
    expect(find.text('29'), findsNothing);
    for (final label in ['Measure and tune', 'Test all models']) {
      expect(find.text(label), findsNothing);
    }
  });

  testWidgets('agent diagnostics use only the bound model', (tester) async {
    for (final name in ['small', 'absent', null]) {
      await tester.pumpWidget(
        page({...snapshot, 'agentBound': true, 'selectedModel': name}),
      );
      expect(
        find.textContaining('To tune this agent'),
        name == 'small' ? findsNothing : findsOneWidget,
      );
      expect(find.byType(DropdownButton<String>), findsNothing);
      expect(find.text('420'), findsNothing);
      expect(
        find.text('small'),
        name == 'small' ? findsOneWidget : findsNothing,
      );
    }
  });

  testWidgets('never reports stale results or makes up memory readings', (
    tester,
  ) async {
    await tester.pumpWidget(
      page({
        ...snapshot,
        'vram': 0,
        'build': 'vulkan',
        'refused': 'GPU in use',
      }),
    );
    expect(find.text('GPU in use'), findsOneWidget);
    expect(find.textContaining('build changed'), findsOneWidget);
    expect(find.text('420'), findsNothing);
    expect(find.text('not known'), findsOneWidget);
    await tester.pumpWidget(
      page({
        ...snapshot,
        'measurements': [],
        'skipped': [
          {'name': 'big', 'reason': 'No benchmark'},
        ],
      }),
    );
    expect(find.textContaining('No benchmark'), findsOneWidget);
  });

  testWidgets(
    'Ollama and read-only builds receive guidance without a benchmark',
    (tester) async {
      await tester.pumpWidget(page({...snapshot, 'key': 'ollama'}));
      expect(find.textContaining('ollama ps'), findsOneWidget);
      expect(find.text('Measure and tune'), findsNothing);
      await tester.pumpWidget(page(snapshot, platform: TargetPlatform.windows));
      await tester.pumpAndSettle();
      expect(find.textContaining('unavailable'), findsOneWidget);
      expect(find.text('Test all models'), findsNothing);
    },
  );

  testWidgets('missing provider and empty library cannot request a test', (
    tester,
  ) async {
    await tester.pumpWidget(
      page({
        ...snapshot,
        'provider': {'installed': false},
      }),
    );
    expect(find.text('Not installed'), findsOneWidget);
    expect(find.text('Measure and tune'), findsNothing);
    await tester.pumpWidget(page({'key': 'llamacpp'}));
    expect(find.textContaining('Add a local model'), findsOneWidget);
    expect(find.text('Measure and tune'), findsNothing);
  });

  testWidgets('large text and a long model name fit a narrow card', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(290, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      page({
        ...snapshot,
        'measurements': [],
        'models': [
          {'name': 'a-long-name-for-a-local-model-in-a-folder-Q4_K_M.gguf'},
        ],
      }, scale: 2),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Windows diagnostics omit the Linux Strata command', (
    tester,
  ) async {
    await tester.pumpWidget(
      page({
        'key': 'strata',
        'provider': {
          'installed': true,
          'models': ['fixture'],
        },
      }, platform: TargetPlatform.windows),
    );
    expect(find.textContaining('strata launch'), findsNothing);
    expect(find.textContaining('unavailable'), findsOneWidget);
  });

  testWidgets('Strata directs users to launch even without a saved model', (
    tester,
  ) async {
    await tester.pumpWidget(
      page({
        'key': 'strata',
        'provider': {'installed': true},
      }),
    );
    expect(find.textContaining('strata launch'), findsOneWidget);
    expect(find.text('Measure and tune'), findsNothing);
    await tester.pumpWidget(
      page({
        'key': 'strata',
        'provider': {
          'installed': true,
          'models': ['my-llm'],
        },
        'loaded': ['my-llm'],
        'providerVram': 3 << 30,
      }),
    );
    expect(find.textContaining('strata launch'), findsOneWidget);
    expect(find.text('Loaded models · my-llm'), findsOneWidget);
    expect(find.text('3.0 GiB'), findsOneWidget);
    expect(find.text('Measure and tune'), findsNothing);
  });
  testWidgets(
    'installed providers expose diagnostics independently of tuning',
    (tester) async {
      String? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProvidersView(
              data: {
                'local': [
                  for (final key in ['strata', 'missing'])
                    <String, dynamic>{
                      'key': key,
                      'name': key,
                      'installed': key == 'strata',
                      'address': '',
                      'models_dir': '',
                      'download': '',
                      'models': <String>[],
                    },
                ],
              },
              busy: false,
              tr: (s) => s,
              onOperation: (op, params, title) async => null,
              onBack: () {},
              onDiagnostics: (runtime) => opened = runtime['key'],
            ),
          ),
        ),
      );
      expect(find.text('Diagnostics'), findsOneWidget);
      await tester.tap(find.text('Diagnostics'));
      expect(opened, 'strata');
    },
  );
}
