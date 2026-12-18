import 'dart:io';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/addon_store.dart';
import 'package:maprisma_core/src/addons.dart';
import 'package:test/test.dart';

/// Maprisma takes add-ons as data only: an add-on that brings code is
/// refused (it once was Asterism's Insights, signed for the GTK era), a data
/// add-on is not.
void main() {
  Addon addon(String id, String kind, Map<String, List<int>> files) =>
      Addon('/addons/$id')
        ..kind = kind
        ..files = files;

  test('code is refused, data is not', () {
    expect(
      AddonRegistry.dataOnlyRefusal(
        addon('insights', 'feature', {'addon.json': [], 'addon.py': []}),
      ),
      contains('takes add-ons as data only'),
    );
    expect(
      AddonRegistry.dataOnlyRefusal(
        addon('agent-x', 'agent', {'addon.json': [], 'hooks.py': []})
          ..provides = ['no-such-hook'],
      ),
      contains('takes add-ons as data only'),
    );
    expect(
      AddonRegistry.dataOnlyRefusal(
        addon('agent-claude', 'agent', {'addon.json': [], 'agent.toml': []}),
      ),
      isNull,
    );
    expect(
      AddonRegistry.dataOnlyRefusal(
        addon('llm-ollama', 'provider', {'addon.json': []})
          ..provides = ['ollama'],
      ),
      isNull,
    );
  });

  test('maprismaVersion matches pubspec and accepts 2.2.19 add-ons', () {
    final pubspec = File('../../flutter_app/pubspec.yaml').readAsStringSync();
    final match = RegExp(
      r'^version:\s*([0-9]+\.[0-9]+\.[0-9]+)',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(match, isNotNull);
    expect(maprismaVersion, match!.group(1));
    expect(AddonVerifier.needsRefusal('maprisma >= 2.2.19'), isNull);
    expect(
      AddonVerifier.needsRefusal('maprisma >= 99.0.0'),
      'made for Maprisma 99.0.0 or newer, this is $maprismaVersion',
    );
    final catalog = File('../../../maprisma-addons/catalog.json');
    final sig = File('../../../maprisma-addons/catalog.sig');
    if (catalog.existsSync() && sig.existsSync()) {
      final parsed = parseCatalog(
        catalog.readAsBytesSync(),
        sig.readAsBytesSync(),
      );
      expect(parsed, isNotNull);
      expect(parsed, isNotEmpty);
    }
  });

  test(
    'withNewerFacts upgrades legacy agy string settings and network capability',
    () {
      final ownAgy = builtinAdapters().firstWhere((a) => a.command == 'agy');
      final legacy = {
        'command': 'agy',
        'security': {
          'file': '~/.gemini/antigravity-cli/settings.json',
          'format': 'json',
          'settings': [
            {
              'key': 'enableTerminalSandbox',
              'default': 'off',
              'recommended': 'on',
              'choices': [
                {'value': 'on', 'label': 'On', 'explain': '', 'risk': 0},
                {'value': 'off', 'label': 'Off', 'explain': '', 'risk': 1},
              ],
            },
          ],
        },
        'project': {
          'plan': ['agy'],
          'capabilities': {
            'project-commands': {'edit': true, 'shell': true},
          },
        },
      };
      final upgraded = withNewerFacts(legacy, ownAgy.facts);
      final sandbox =
          ((upgraded['security'] as Map)['settings'] as List).single as Map;
      expect(sandbox['default'], isFalse);
      expect(sandbox['recommended'], isTrue);
      expect(
        ((upgraded['project'] as Map)['capabilities']
            as Map)['project-commands']['network'],
        isTrue,
      );
    },
  );
}
