import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maprisma/settings_view.dart';
import 'package:maprisma_core_kit/testing.dart';
import 'package:maprisma_ui/update.dart';

void main() {
  testWidgets(
    'SettingsView renders Updates section with UpdateSettingsSection',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 820);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final tmp = Directory.systemTemp.createTempSync('maprisma-updater-test-');
      addTearDown(() => tmp.deleteSync(recursive: true));

      final paths = UpdatePaths(
        configFile: '${tmp.path}/updates.json',
        cacheDir: '${tmp.path}/cache',
      );
      Directory(paths.cacheDir).createSync(recursive: true);
      File(paths.appCacheFile('maprisma')).writeAsStringSync(
        jsonEncode({
          'schema': 1,
          'checked_at': DateTime.now().toUtc().toIso8601String(),
          'latest': {
            'version': '2.3.0',
            'tag': 'v2.3.0',
            'release_url':
                'https://github.com/maprisma/maprisma/releases/tag/v2.3.0',
            'source': 'api',
          },
          'compat': {
            'state': 'ok',
            'hits': <Object>[],
            'missing_libs': <Object>[],
          },
        }),
      );

      final updater = Updater(
        UpdateApp(
          id: 'maprisma',
          repo: 'maprisma/maprisma',
          assetPrefix: 'Maprisma',
          version: '2.2.10',
        ),
        paths: paths,
        environment: const {'XDG_CURRENT_DESKTOP': 'COSMIC'},
        processRunner: FakeProcessRunner(),
      );
      addTearDown(updater.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SettingsView(
              settings: const {
                'language': 'en',
                'look': 'adwaita',
                'map_layers': ['agents'],
                'flutter_map_layout': <String, dynamic>{},
              },
              busy: false,
              tr: (s) => s,
              onUpdate: (_) async {},
              onBack: () {},
              section: 'updates',
              updater: updater,
              language: 'en',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('maprisma-update-settings-section')),
        findsOneWidget,
      );
      expect(find.textContaining('2.2.10'), findsOneWidget);
    },
  );
}
