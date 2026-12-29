// HANCORE review of AI Agents Map 2.4.5 (#17434), carried over: model
// downloads bound to the repo's commit and each file's SHA-256; a same-named
// file of another model is never kept, resumed or replaced.
import 'dart:convert';
import 'dart:io';
import 'support/test_link.dart';
import 'package:path/path.dart' as p;
import 'package:crypto/crypto.dart' as crypto;
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/model_downloads.dart';
import 'package:maprisma_core/src/model_hub.dart';
import 'package:test/test.dart';

const rev = '0123456789abcdef0123456789abcdef01234567';

void main() {
  late Directory dir;
  final good = utf8.encode('GGUF-the-right-model');
  final sha = crypto.sha256.convert(good).toString();
  final entry = <String, dynamic>{
    'name': 'm',
    'paths': ['sub/m.gguf'],
    'size': good.length,
  };
  var urls = <String>[];

  ModelFiles files({dynamic revision = rev, Map? lfs}) => ModelFiles(
    Posix(),
    hub: ModelHub(
      base: 'https://hf.example',
      jsonObject: (url) async {
        urls.add(url);
        return {'sha': revision};
      },
      jsonList: (url) async {
        urls.add(url);
        return [
          {
            'type': 'file',
            'path': 'sub/m.gguf',
            'lfs': lfs ?? {'oid': sha, 'size': good.length},
          },
        ];
      },
    ),
  );

  setUp(() {
    dir =
        (Platform.isWindows
                ? Directory(Platform.environment['LOCALAPPDATA']!)
                : Directory.systemTemp)
            .createTempSync('maprisma-pin-');
    urls = [];
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<String?> run(ModelFiles f) => f.downloadGguf(
    'lmstudio',
    '',
    'owner/repo',
    entry,
    (_, _) {},
    into: dir.path,
  );

  test('pinned to the commit; the tree is read at that commit', () async {
    final (revision, parts) = await files().pinnedParts('owner/repo', entry);
    expect(revision, rev);
    expect(parts, [('sub/m.gguf', good.length, sha)]);
    expect(urls, [
      'https://hf.example/api/models/owner/repo',
      'https://hf.example/api/models/owner/repo/tree/$rev?recursive=1',
    ]);
  });

  test('no revision or no checksum: nothing is downloaded', () async {
    await expectLater(
      files(revision: 'main').pinnedParts('owner/repo', entry),
      throwsStateError,
    );
    await expectLater(
      files(lfs: {'size': good.length}).pinnedParts('owner/repo', entry),
      throwsStateError,
    );
  });

  test('the same file already there is kept without downloading', () async {
    File('${dir.path}/m.gguf').writeAsBytesSync(good);
    expect(await run(files()), p.join(dir.path, 'm.gguf'));
    expect(File('${dir.path}/m.gguf').readAsBytesSync(), good);
  });

  test(
    'a same-named file of the same size but other bytes is refused and left',
    () async {
      final other = utf8.encode('GGUF-another-model!!');
      expect(other.length, good.length);
      File('${dir.path}/m.gguf').writeAsBytesSync(other);
      await expectLater(run(files()), throwsA(isA<TargetExists>()));
      expect(File('${dir.path}/m.gguf').readAsBytesSync(), other);
    },
  );

  test('a same-named file of another size is never replaced', () async {
    File(
      '${dir.path}/m.gguf',
    ).writeAsStringSync('a much larger different model file');
    await expectLater(run(files()), throwsA(isA<TargetExists>()));
    expect(
      File('${dir.path}/m.gguf').readAsStringSync(),
      'a much larger different model file',
    );
  });

  test('a link at the name is refused, not followed', () async {
    File('${dir.path}/real.gguf').writeAsBytesSync(good);
    createTestLink('${dir.path}/m.gguf', '${dir.path}/real.gguf', file: true);
    await expectLater(run(files()), throwsA(isA<TargetExists>()));
    expect(File('${dir.path}/real.gguf').readAsBytesSync(), good);
  });

  test(
    'Windows staging holds an exclusive handle and discards bad bytes',
    () async {
      final f = files();
      final target = p.join(dir.path, 'm.gguf');
      final partial = ModelFiles.stagingPath(target, sha);
      final fd = f.openStaging(partial);
      try {
        f.posix.write(fd, good);
        f.posix.sync(fd);
        expect(f.digestOfFd(fd), sha);
        expect(() => files().openStaging(partial), throwsStateError);
        f.posix.truncate(fd, 0);
        f.posix.write(fd, List<int>.filled(good.length, 1));
      } finally {
        f.posix.close(fd);
      }
      await expectLater(
        f.download(
          'https://invalid.invalid/never-fetched',
          target,
          good.length,
          (_, _) {},
          sha256: sha,
          replace: false,
        ),
        throwsStateError,
      );
      expect(File(target).existsSync(), isFalse);
      expect(File(partial).existsSync(), isFalse);
    },
    skip: !Platform.isWindows,
  );

  test('the staging name carries the checksum', () {
    expect(ModelFiles.stagingPath('/x/m.gguf'), '/x/m.gguf.part');
    expect(
      ModelFiles.stagingPath('/x/m.gguf', sha),
      p.join('/x', 'm.gguf.${sha.substring(0, 16)}.part'),
    );
    final long = 'a' * 250;
    expect(
      ModelFiles.stagingPath('/x/$long', sha),
      p.join('/x', '.download-${sha.substring(0, 40)}.part'),
    );
  });

  test('placeNew never replaces a file that appeared', () {
    final f = ModelFiles(Posix());
    final partial = '${dir.path}/x.gguf.part', target = '${dir.path}/x.gguf';
    File(partial).writeAsStringSync('new');
    File(target).writeAsStringSync('old');
    final id = f.posix.lstatOwn(partial)!.identity;
    expect(() => f.placeNew(partial, target, id), throwsA(isA<TargetExists>()));
    expect(File(target).readAsStringSync(), 'old');
    expect(File(partial).existsSync(), isFalse);
    File(partial).writeAsStringSync('new');
    File(target).deleteSync();
    f.placeNew(partial, target, f.posix.lstatOwn(partial)!.identity);
    expect(File(target).readAsStringSync(), 'new');
    expect(File(partial).existsSync(), isFalse);
  });

  test('without hard links: renameat2 never replaces, else it stops', () {
    final posix = ModelFiles(Posix()).posix;
    final partial = '${dir.path}/y.gguf.part', target = '${dir.path}/y.gguf';
    File(partial).writeAsStringSync('new');
    File(target).writeAsStringSync('old');
    expect(posix.renameNoReplace(partial, target), 17);
    expect(File(target).readAsStringSync(), 'old');
    File(target).deleteSync();
    expect(posix.renameNoReplace(partial, target), 0);
    expect(File(target).readAsStringSync(), 'new');
    expect(File(partial).existsSync(), isFalse);
  });

  test('a complete staging file is checked, not asked for again', () async {
    final target = '${dir.path}/m.gguf';
    File(ModelFiles.stagingPath(target, sha)).writeAsBytesSync(good);
    await files().download(
      'https://invalid.invalid/never-fetched',
      target,
      good.length,
      (_, _) {},
      sha256: sha,
      replace: false,
    );
    expect(File(target).readAsBytesSync(), good);
    expect(dir.listSync().map((e) => p.basename(e.path)), ['m.gguf']);
  });

  test('download folders must be trusted; a link leaf is refused', () {
    final f = ModelFiles(Posix());
    f.ensureTrustedDir('${dir.path}/new/sub');
    expect(Directory('${dir.path}/new/sub').existsSync(), isTrue);
    if (Platform.isWindows) {
      createTestLink('${dir.path}/leaf', '${dir.path}/new');
      expect(() => f.ensureTrustedDir('${dir.path}/leaf'), throwsStateError);
      expect(() => f.ensureTrustedDir('${dir.path}/a/../b'), throwsStateError);
      return;
    }
    final shared = Directory('${dir.path}/shared')..createSync();
    Process.runSync('chmod', ['0777', shared.path]);
    expect(() => f.ensureTrustedDir(shared.path), throwsStateError);
    Link('${dir.path}/leaf').createSync('${dir.path}/new');
    expect(() => f.ensureTrustedDir('${dir.path}/leaf'), throwsStateError);
    expect(() => f.ensureTrustedDir('${dir.path}/a/../b'), throwsStateError);
  });

  test('linkInto replaces only an own dangling link', () {
    final f = ModelFiles(Posix());
    final links = Directory('${dir.path}/router')..createSync();
    File('${dir.path}/m.gguf').writeAsStringSync('x');
    if (Platform.isWindows) {
      f.linkInto(links.path, 'm.gguf', '${dir.path}/m.gguf');
      expect(File('${links.path}/m.gguf').readAsStringSync(), 'x');
      File('${links.path}/m.gguf').writeAsStringSync('keep');
      f.linkInto(links.path, 'm.gguf', '${dir.path}/m.gguf');
      expect(File('${links.path}/m.gguf').readAsStringSync(), 'keep');
      return;
    }
    Link('${links.path}/m.gguf').createSync('${dir.path}/deleted.gguf');
    f.linkInto(links.path, 'm.gguf', '${dir.path}/m.gguf');
    expect(Link('${links.path}/m.gguf').targetSync(), '${dir.path}/m.gguf');
    File('${dir.path}/other.gguf').writeAsStringSync('y');
    Link('${links.path}/o.gguf').createSync('${dir.path}/other.gguf');
    f.linkInto(links.path, 'o.gguf', '${dir.path}/m.gguf');
    expect(Link('${links.path}/o.gguf').targetSync(), '${dir.path}/other.gguf');
    File('${links.path}/plain.gguf').writeAsStringSync('z');
    f.linkInto(links.path, 'plain.gguf', '${dir.path}/m.gguf');
    expect(File('${links.path}/plain.gguf').readAsStringSync(), 'z');
    expect(links.listSync().where((e) => e.path.endsWith('.tmp')), isEmpty);
  });

  test('a trailing /. is checked as the folder itself', () {
    final f = ModelFiles(Posix());
    expect(() => f.ensureTrustedDir('/tmp/.'), throwsStateError);
    createTestLink(
      '${dir.path}/to-tmp',
      Platform.isWindows ? dir.parent.path : '/tmp',
    );
    expect(() => f.ensureTrustedDir('${dir.path}/to-tmp/.'), throwsStateError);
  });

  test('missing folders are made one at a time, not writable by others', () {
    final f = ModelFiles(Posix());
    f.ensureTrustedDir('${dir.path}/x/y/z');
    for (final part in ['x', 'x/y', 'x/y/z']) {
      final info = f.posix.lstatOwn('${dir.path}/$part')!;
      expect(info.mode & 0xf000, 0x4000);
      expect(info.mode & 0x12, 0);
    }
    // An own link on the way (~/Models -> another disk) is fine.
    Directory('${dir.path}/elsewhere').createSync();
    createTestLink('${dir.path}/models', '${dir.path}/elsewhere');
    if (Platform.isWindows) {
      expect(
        () => f.ensureTrustedDir('${dir.path}/models/sub'),
        throwsStateError,
      );
      return;
    }
    f.ensureTrustedDir('${dir.path}/models/sub');
    expect(Directory('${dir.path}/elsewhere/sub').existsSync(), isTrue);
  });

  test(
    'a repo whose files changed since they were offered is not downloaded',
    () async {
      final changed = {...entry, 'size': good.length + 1};
      await expectLater(
        files().downloadGguf(
          'lmstudio',
          '',
          'owner/repo',
          changed,
          (_, _) {},
          into: dir.path,
        ),
        throwsStateError,
      );
      expect(dir.listSync(), isEmpty);
    },
  );

  test('part paths are checked: no dot names, no duplicates, no ..', () async {
    for (final paths in [
      <String>[],
      ['sub/.gguf'],
      ['a/m.gguf', 'b/m.gguf'],
      ['../m.gguf'],
    ]) {
      await expectLater(
        files().pinnedParts('owner/repo', {'paths': paths, 'size': 1}),
        throwsFormatException,
        reason: '$paths',
      );
    }
  });
}
