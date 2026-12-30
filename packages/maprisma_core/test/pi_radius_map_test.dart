import 'support/private_fixture.dart';
import 'dart:convert';
import 'dart:io';

import 'package:maprisma_core/maprisma_core.dart';
import 'package:test/test.dart';

void main() {
  test(
    'Pi Radius models-store.json renders Radius online provider and capped models on AI Map',
    () async {
      final home = Directory.systemTemp.createTempSync('maprisma_pi_radius_');
      addTearDown(() => home.deleteSync(recursive: true));

      final bin = Directory('${home.path}/bin')..createSync();
      final piBin = File('${bin.path}/pi')
        ..writeAsStringSync('#!/bin/sh\necho 1.9.0\n');
      if (!Platform.isWindows) Process.runSync('chmod', ['+x', piBin.path]);

      final piDir = Directory('${home.path}/.pi/agent')
        ..createSync(recursive: true);
      writePrivateFixture(
        '${piDir.path}/settings.json',
        jsonEncode({
          'defaultProvider': 'llama-local',
          'defaultModel': 'Qwen4-35B',
        }),
      );
      writePrivateFixture(
        '${piDir.path}/models.json',
        jsonEncode({
          'providers': {
            'llama-local': {
              'baseUrl': 'http://127.0.0.1:8080/v1',
              'models': [
                {'id': 'Qwen4-35B'},
              ],
            },
          },
        }),
      );
      writePrivateFixture(
        '${piDir.path}/models-store.json',
        jsonEncode({
          'radius': {
            'models': [
              for (var i = 1; i <= 12; i++) {'id': 'gpt-6.$i-sol'},
            ],
          },
          'google-ai-ultra': {
            'models': [
              {'id': 'gemini-4-neon'},
            ],
          },
        }),
      );

      final core = CoreService(
        environment: {
          'HOME': home.path,
          'PATH': bin.path,
          'MAPRISMA_SCAN_PROC': '${home.path}/proc',
          'MAPRISMA_SCAN_SYSTEM_ROOT': home.path,
        },
      );
      addTearDown(core.dispose);
      var graph = core.dispatch('map.snapshot', {'force': true});
      for (var i = 0; i < 100 && graph['pending'] == true; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        graph = core.dispatch('map.snapshot', {'poll': true});
      }
      final nodes = (graph['nodes'] as List).cast<Map>();
      final edges = (graph['edges'] as List).cast<Map>();

      final radiusNode = nodes
          .where((n) => n['id'] == 'cloud:radius')
          .firstOrNull;
      expect(radiusNode, isNotNull);
      expect(radiusNode!['label'], 'Radius');
      expect(radiusNode['kind'], 'cloud');

      expect(
        edges.any(
          (e) =>
              e['source'] == 'agent:pi' &&
              e['target'] == 'cloud:radius' &&
              e['kind'] == 'offer',
        ),
        isTrue,
      );

      final radiusModels = nodes
          .where(
            (n) =>
                n['kind'] == 'model' &&
                (n['id'] as String).startsWith('model:cloud:radius:'),
          )
          .toList();
      expect(radiusModels.length, 10);

      final moreNode = nodes
          .where((n) => n['id'] == 'more:cloud:radius')
          .firstOrNull;
      expect(moreNode, isNotNull);
      expect(moreNode!['label'], '+2 more');

      // google-ai-ultra appears under Google and OnlineModels.target resolves it cleanly.
      final googleNode = nodes
          .where((n) => n['id'] == 'cloud:google')
          .firstOrNull;
      expect(googleNode, isNotNull);
      expect(
        edges.any(
          (e) =>
              e['source'] == 'agent:pi' &&
              e['target'] == 'cloud:google' &&
              e['kind'] == 'offer',
        ),
        isTrue,
      );
      final preview = core.dispatch('models.attach_preview', {
        'provider': 'cloud:google',
        'model': 'model:cloud:google:gemini-4-neon',
        'agents': ['pi'],
      });
      expect(preview['empty'], isFalse);

      // Corrupt models-store.json must not drop valid models.json choices.
      writePrivateFixture('${piDir.path}/models-store.json', '{not-json');
      final graphCorrupt = core.dispatch('map.snapshot', {'force': true});
      expect(graphCorrupt['error'], isNull);
    },
  );
}
