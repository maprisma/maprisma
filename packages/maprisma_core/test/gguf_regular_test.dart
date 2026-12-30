import 'dart:io';
import 'package:path/path.dart' as p;

import 'package:maprisma_core/src/connect_apply.dart' show ConfigFiles;
import 'package:maprisma_core/src/context.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  late ScanFiles files;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('maprisma-gguf-');
    files = ScanFiles(
      AppIdentity(environment: {'HOME': dir.path, 'PATH': '/usr/bin'}),
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a FIFO named .gguf returns at once and is no model', () {
    final fifo = '${dir.path}/blocked.gguf';
    Process.runSync('mkfifo', [fifo]);
    final watch = Stopwatch()..start();
    expect(() => readGguf(fifo), throwsFormatException);
    expect(watch.elapsedMilliseconds, lessThan(1000));
    expect(ProviderScans(files).ggufFiles(dir.path), isEmpty);
    final context = ContextReader(files, ConfigFiles(files.posix, dir.path));
    expect(context.llamaModelFile(dir.path, 'blocked'), isNull);
  }, testOn: 'linux');

  test(
    'read a context length after skipping a string and reject truncation',
    () {
      final model = File(p.join(dir.path, 'header.gguf'));
      List<int> u64(int n) => [n, ...List.filled(7, 0)];
      List<int> text(String s) => [...u64(s.length), ...s.codeUnits];
      final header = [
        ...'GGUF'.codeUnits,
        3,
        0,
        0,
        0,
        ...u64(0),
        ...u64(2),
        ...text('general.name'),
        8,
        0,
        0,
        0,
        ...text('example'),
        ...text('example.context_length'),
        4,
        0,
        0,
        0,
        0,
        32,
        0,
        0,
      ];
      model.writeAsBytesSync(header);
      expect(readGguf(model.path), {'example.context_length': 8192});
      model.writeAsBytesSync(header.sublist(0, header.length - 1));
      expect(() => readGguf(model.path), throwsFormatException);
    },
  );

  test('device and network names are refused before opening', () {
    for (final path in [
      r'\\.\pipe\model.gguf',
      r'\\host\share\m.gguf',
      r'C:\NUL.gguf',
      r'C:\m.gguf:stream',
    ]) {
      expect(() => readGguf(path), throwsFormatException);
    }
  }, testOn: 'windows');

  void writeModel() {
    File('${dir.path}/m.gguf').writeAsBytesSync([
      ...'GGUF'.codeUnits,
      3,
      0,
      0,
      0,
      ...List.filled(16, 0),
    ]);
  }

  test('a regular model can be read, scanned and located', () {
    writeModel();
    expect(readGguf('${dir.path}/m.gguf'), isEmpty);
    expect(ProviderScans(files).ggufFiles(dir.path).map(p.basename), [
      'm.gguf',
    ]);
    final context = ContextReader(files, ConfigFiles(files.posix, dir.path));
    expect(
      context.llamaModelFile(dir.path, 'm'),
      File('${dir.path}/m.gguf').resolveSymbolicLinksSync(),
    );
  });

  test('Linux follows local model links and Windows rejects reparse points', () {
    writeModel();
    try {
      Link('${dir.path}/l.gguf').createSync('${dir.path}/m.gguf');
    } on FileSystemException catch (error) {
      if (!Platform.isWindows || error.osError?.errorCode != 1314) rethrow;
      markTestSkipped(
        'Creating file links requires Windows Developer Mode or the symlink privilege.',
      );
      return;
    }
    if (Platform.isWindows) {
      expect(() => readGguf('${dir.path}/l.gguf'), throwsFormatException);
    } else {
      expect(readGguf('${dir.path}/l.gguf'), isEmpty);
      expect(
        ProviderScans(files).ggufFiles(dir.path).map(p.basename).toList()
          ..sort(),
        ['l.gguf', 'm.gguf'],
      );
    }
  });
}
