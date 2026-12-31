import 'package:maprisma_core/src/mcp_catalog.dart';
import 'package:test/test.dart';

void main() {
  Future<Map<String, dynamic>> filesystem(String version) async => resolvePick(
    catalogPicks.singleWhere((p) => p['key'] == 'filesystem'),
    '',
    ask: (_, _) async => version,
  );

  test(
    'the checked Filesystem version defaults to confined read-only tools',
    () async {
      var count = 0;
      final handles = McpOptions(() => 'option-${count++}');
      final shown = handles.server(await filesystem('2.6.0'));
      final options = shown['options'] as List;
      expect(options, hasLength(2));
      expect(options[0]['option'], isNot(options[1]['option']));
      for (final (index, option) in options.indexed) {
        final folder = (option['needs'] as List).single['name'] as String;
        const path = '~/Test folder';
        final entry = handles.entryFor(option['option'], {
          folder: path,
        }, '/home');
        expect(entry['args'], [
          '-y',
          '@modelcontextprotocol/server-filesystem@2.6.0',
          if (index == 0) '--read-only',
          '--confine-roots',
          '--',
          '/home/Test folder',
        ]);
        expect(
          () => handles.entryFor(option['option'], {folder: ''}, '/home'),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'unverified or unresolved versions retain one ordinary option',
    () async {
      for (final version in ['', '2.5.0', '2.7.0']) {
        final single = ((await filesystem(version))['options'] as List).single;
        expect(single['entry']['args'], isNot(contains('--read-only')));
      }
    },
  );
}
