import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/model_guide.dart';
import 'package:maprisma/providers_view.dart';

void main() {
  const link = 'https://huggingface.co/owner/repo/tree/main?view=files';
  final calls = <(String, Map<String, dynamic>)>[];
  setUp(calls.clear);

  Future<void> showBrowser(
    WidgetTester tester, {
    List<Map> repos = const [],
    List<Map> files = const [],
    Map<String, dynamic>? hardware,
    bool pull = false,
    double scale = 1,
    Size size = const Size(760, 620),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Scaffold(
            body: ModelBrowser(
              hosted: true,
              onClose: () {},
              runtime: {
                'key': 'fixture',
                'name': 'Fixture',
                'download': pull ? 'pull' : 'file',
              },
              tr: (key) => key,
              onOperation: (op, params, title) async {
                calls.add((op, params));
                return {'repos': repos, 'files': files, 'hardware': hardware};
              },
            ),
          ),
        ),
      ),
    );
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(
      find.byKey(const PageStorageKey('model-search')),
      query,
    );
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
  }

  testWidgets('Unrelated URLs stay local', (tester) async {
    await showBrowser(tester);
    await search(tester, 'https://other.invalid/owner/model?view=files');
    expect(calls, isEmpty);
  });

  testWidgets('Ollama accepts an explicit model tag without a search', (
    tester,
  ) async {
    await showBrowser(tester, pull: true);
    final title = find.text('Download by name');
    await tester.ensureVisible(title);
    await tester.tap(title);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const PageStorageKey('model-pull-name')),
      'qwen3:8b',
    );
    await tester.ensureVisible(title.last);
    await tester.pumpAndSettle();
    await tester.tap(title.last);
    expect(calls.single.$1, 'models.pull');
    expect(calls.single.$2, {'key': 'fixture', 'name': 'qwen3:8b'});
  });

  testWidgets(
    'A model link opens grouped precisions and preserves the exact download',
    (tester) async {
      await showBrowser(
        tester,
        hardware: {'ram_available': 8 << 30},
        files: [
          {'name': 'Base-7B-IQ1_M', 'quant': 'IQ1_M', 'size': 2 << 30},
          {'name': 'Chat-7B-Q4_K_M', 'quant': 'Q4_K_M', 'size': 4 << 30},
          {'name': 'Chat-7B-Q8_0', 'quant': 'Q8_0', 'size': 7 << 30},
        ],
      );
      await search(tester, link);
      expect(calls.single.$1, 'models.files');
      expect(calls.single.$2, {'repo': 'owner/repo'});
      expect(find.text('Chat-7B'), findsOneWidget);
      expect(find.textContaining('Recommended'), findsOneWidget);
      expect(find.text('Likely fits in available RAM'), findsNWidgets(2));
      expect(find.text('Little headroom or too large'), findsOneWidget);
      await tester.tap(find.byTooltip('Download').first);
      expect(calls.last.$1, 'models.download');
      expect(calls.last.$2, {
        'key': 'fixture',
        'repo': 'owner/repo',
        'file': 'Chat-7B-Q4_K_M',
        'size': 4 << 30,
      });
    },
  );

  testWidgets(
    'Changing purpose ranks grouped releases without searching again',
    (tester) async {
      await showBrowser(
        tester,
        size: const Size(1320, 900),
        repos: [
          {'id': 'owner/Other'},
          {'id': 'owner/Example-4B-Instruct-GGUF'},
          {'id': 'owner/Example-8B-Coder-GGUF'},
        ],
      );
      await search(tester, 'chat');
      expect(find.text('Example'), findsOneWidget);
      tester.widget<ModelGuide>(find.byType(ModelGuide)).onChanged('coding');
      await tester.pumpAndSettle();
      expect(calls.single.$1, 'models.search');
      expect(find.textContaining('Possible match'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('owner/Example-8B-Coder-GGUF')).dy,
        lessThan(tester.getTopLeft(find.text('owner/Other')).dy),
      );
    },
  );

  testWidgets(
    'Ambiguous, incomplete and unsupported pull files stay disabled',
    (tester) async {
      await showBrowser(
        tester,
        pull: true,
        size: const Size(1350, 1100),
        hardware: {'vram_total': 8 << 30},
        files: [
          {
            'name': 'model-Q4',
            'quant': 'Q4',
            'size': 100,
            'download_issue': 'ambiguous',
          },
          {
            'name': 'model-Q5',
            'quant': 'Q5',
            'size': 125,
            'download_issue': 'incomplete',
          },
          {
            'name': 'model-Q6',
            'quant': 'Q6',
            'size': 150,
            'paths': ['one.gguf', 'two.gguf'],
          },
          {
            'name': 'model-Q8',
            'quant': 'Q8',
            'size': 200,
            'paths': ['model.gguf'],
          },
        ],
      );
      await search(tester, link);
      expect(find.textContaining('Recommended'), findsOneWidget);
      expect(find.textContaining('Several files share'), findsOneWidget);
      expect(find.textContaining('missing one or more parts'), findsOneWidget);
      expect(find.textContaining('Ollama needs'), findsOneWidget);
      final buttons = tester
          .widgetList<IconButton>(find.byType(IconButton))
          .where((b) => b.tooltip == 'Download');
      expect(buttons.map((b) => b.onPressed != null), [
        true,
        false,
        false,
        false,
      ]);
      await tester.tap(find.byTooltip('Download').first);
      expect(calls.last.$1, 'models.download');
      expect(calls.last.$2['file'], 'model-Q8');
    },
  );

  testWidgets('Small screens keep unknown fit and precision scrollable', (
    tester,
  ) async {
    await showBrowser(
      tester,
      size: const Size(390, 340),
      scale: 2,
      files: [
        {'name': 'Example', 'size': 100},
      ],
    );
    await search(tester, link);
    await tester.scrollUntilVisible(
      find.text('Memory fit unknown'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.textContaining('Precision unknown'), findsOneWidget);
    expect(find.textContaining('Recommended'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
