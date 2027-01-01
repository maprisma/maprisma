import 'package:maprisma/providers_view.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets(
    'Model load sends its provider key and known model, not a command',
    (tester) async {
      String? operation;
      Map<String, dynamic>? params;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ProvidersView(
              data: {
                'local': [
                  {
                    'key': 'fixture',
                    'name': 'Fixture provider',
                    'installed': true,
                    'running': true,
                    'server_off': false,
                    'address': '',
                    'models_dir': '',
                    'models': ['example-model'],
                    'can_control': false,
                    'can_load': true,
                    'download': '',
                    'can_import': false,
                  },
                ],
                'online': [],
              },
              busy: false,
              tr: (key) => key,
              onBack: () {},
              onOperation: (op, values, title) async {
                operation = op;
                params = values;
                return {'ok': true};
              },
            ),
          ),
        ),
      );
      await tester.tap(find.text('Models (1)'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('Load'));
      await tester.tap(find.byTooltip('Load'));
      expect(operation, 'model.load');
      expect(params, {'key': 'fixture', 'model': 'example-model'});
    },
  );

  testWidgets(
    'Model downloads preserve the selected file size for revalidation',
    (tester) async {
      Map<String, dynamic>? downloaded;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModelBrowser(
              onClose: () {},
              runtime: {
                'key': 'fixture',
                'name': 'Fixture',
                'download': 'file',
              },
              tr: (key) => key,
              onOperation: (op, params, title) async {
                if (op == 'models.search') {
                  return {
                    'repos': [
                      {'id': 'owner/repo'},
                    ],
                  };
                }
                if (op == 'models.files') {
                  return {
                    'files': [
                      {'name': 'model.gguf', 'quant': 'Q4', 'size': 123},
                    ],
                  };
                }
                downloaded = params;
                return {};
              },
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'example');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('owner/repo'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Download'));
      expect(downloaded, {
        'key': 'fixture',
        'repo': 'owner/repo',
        'file': 'model.gguf',
        'size': 123,
      });
    },
  );

  testWidgets('ProvidersView shows missing referenced models with Disconnect', (
    tester,
  ) async {
    (String, String)? disconnected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ProvidersView(
            data: {
              'local': [
                {
                  'key': 'ollama',
                  'name': 'Ollama',
                  'installed': true,
                  'running': false,
                  'server_off': false,
                  'address': '127.0.0.1:11434',
                  'models_dir': '~/.ollama/models',
                  'models': const <String>[],
                  'can_control': false,
                  'can_load': false,
                  'download': '',
                  'can_import': false,
                  'removable': 'api',
                },
              ],
              'online': const [],
            },
            busy: false,
            tr: (key) => key,
            onOperation: (op, params, title) async => {},
            onBack: () {},
            missingModels: const {
              'ollama': [
                {
                  'id': 'model:runtime:ollama:qwen:latest',
                  'label': 'qwen:latest',
                  'agents': ['Hermes'],
                },
              ],
            },
            onDisconnectMissing: (runtimeId, modelId) async {
              disconnected = (runtimeId, modelId);
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Models (0 · 1 missing)'), findsOneWidget);
    expect(find.text('qwen:latest'), findsOneWidget);
    await tester.tap(find.text('Disconnect'));
    await tester.pumpAndSettle();
    expect(disconnected, (
      'runtime:ollama',
      'model:runtime:ollama:qwen:latest',
    ));
  });

  testWidgets(
    'ModelBrowser shows target folder and Choose folder button for GGUF',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ModelBrowser(
              onClose: () {},
              runtime: const {
                'key': 'llamacpp',
                'name': 'llama.cpp',
                'download': 'file',
                'models_dir': '/mnt/Data/Ai/Models/llama.cpp-router',
              },
              tr: (key) => key,
              onOperation: (op, params, title) async => {},
            ),
          ),
        ),
      );
      expect(
        find.text('Model folder: /mnt/Data/Ai/Models/llama.cpp-router'),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('model-browser-folder')),
        findsOneWidget,
      );
    },
  );
}
