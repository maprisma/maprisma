import 'package:maprisma_core/src/windows_terminal.dart'
    show windowsSystemDirectory;
import 'package:path/path.dart' as p;
import 'support/test_link.dart';
import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:test/test.dart';

void main() {
  late Directory temp;
  setUp(() => temp = Directory.systemTemp.createTempSync('maprisma-help-'));
  tearDown(() => temp.deleteSync(recursive: true));

  CoreService core(String language) {
    final env = {
      'HOME': temp.path,
      'MAPRISMA_DESKTOP': 'generic',
      'MAPRISMA_DATA_DIR': p.join(temp.path, 'data'),
      'PATH': '${temp.path}/bin',
      'LANG': '$language.UTF-8',
    };
    return CoreService(environment: env);
  }

  test('the manual in the interface language, else English, else none', () {
    final data = Directory(p.join(temp.path, 'data'))..createSync();
    expect(core('de_DE').dispatch('help.snapshot', {}), {'manual': false});
    expect(
      () => core('de_DE').dispatch('help.open_manual', {}),
      throwsFormatException,
    );
    File(p.join(data.path, 'user-manual.pdf')).writeAsStringSync('%PDF en');
    final german = core('de_DE');
    expect(german.manualPath(), p.join(data.path, 'user-manual.pdf'));
    File(p.join(data.path, 'user-manual.de.pdf')).writeAsStringSync('%PDF de');
    expect(german.manualPath(), p.join(data.path, 'user-manual.de.pdf'));
    expect(core('fr_FR').manualPath(), p.join(data.path, 'user-manual.pdf'));

    expect(
      () => german.dispatch('help.snapshot', {'x': 1}),
      throwsFormatException,
    );
  });

  test('a linked manual is ignored in favor of a regular file', () {
    final data = Directory(p.join(temp.path, 'data'))..createSync();
    final manual = File(p.join(data.path, 'user-manual.pdf'))
      ..writeAsStringSync('%PDF en');
    if (!createTestFileSymlink(
      p.join(data.path, 'user-manual.de.pdf'),
      manual.path,
    )) {
      markTestSkipped('Windows symbolic-link privilege unavailable');
      return;
    }
    expect(core('de_DE').manualPath(), manual.path);
  });

  test(
    'manual opener uses the platform viewer and tolerates missing xdg-open',
    () {
      Directory(p.join(temp.path, 'data')).createSync();
      File('${temp.path}/data/user-manual.pdf').writeAsStringSync('%PDF');
      if (Platform.isWindows) {
        final path = core('en_US').manualPath()!;
        expect(documentCommand(path, ''), [
          p.join(windowsSystemDirectory, 'rundll32.exe'),
          'url.dll,FileProtocolHandler',
          path,
        ]);
        return;
      }
      expect(core('en_US').dispatch('help.open_manual', {}), {'opened': false});
    },
  );
}
