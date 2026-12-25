import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/adapters.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  test('Windows scan keeps installed agents with activity timestamps', () {
    final home = Directory.systemTemp.createTempSync('map-scan-');
    addTearDown(() => home.deleteSync(recursive: true));
    final bin = p.join(home.path, 'bin');
    final core = CoreService(
      migrate: false,
      environment: {
        'HOME': home.path,
        'USERPROFILE': home.path,
        'APPDATA': home.path,
        'LOCALAPPDATA': home.path,
        'PATH': bin,
        'MAPRISMA_DESKTOP': 'generic',
      },
    );
    addTearDown(core.dispose);
    final activity = File(p.join(home.path, 'activity'))..createSync();
    core.reads.catalog.adapters = [
      for (final name in ['agy', 'codex'])
        Adapter({
          'command': name,
          'name': name,
          'activity': ['~/activity'],
        }),
    ];
    for (final name in ['agy', 'codex']) {
      File(p.join(bin, '$name.exe')).createSync(recursive: true);
    }
    expect(core.reads.details.newestMtime([activity.path]), isNotNull);
    final graph = core.reads.buildMap();
    final ids = (graph['nodes'] as List).cast<Map>().map((n) => n['id']);
    expect(ids, containsAll(['agent:agy', 'agent:codex']));
  }, skip: !Platform.isWindows);
}
