// Task 073: the instance lock the release installer waits for, and the launch record for Control.
import 'dart:convert';
import 'dart:io';
import 'support/test_link.dart';

import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:test/test.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('presence-'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('instance lock', () {
    final handles = <RandomAccessFile>[];
    InstanceLockState acquire() =>
        takeInstanceLock(dir.path, windowsLocks: handles);
    tearDown(() {
      for (final handle in handles) {
        handle.closeSync();
      }
      handles.clear();
    });
    test('no lock file: nothing to coordinate', () {
      expect(acquire(), InstanceLockState.none);
    });

    test(
      'shared with other Maprismas, refused while an install holds it exclusively',
      () {
        File('${dir.path}/data/instance.lock').createSync(recursive: true);
        final px = Posix();
        expect(acquire(), InstanceLockState.held);
        expect(acquire(), InstanceLockState.held); // a second user's Maprisma
        // the installer: exclusive is refused while a Maprisma runs
        if (Platform.isWindows) {
          final lock = File('${dir.path}/data/instance.lock').openSync();
          try {
            expect(
              () => lock.lockSync(FileLock.exclusive, 0, 1),
              throwsA(isA<FileSystemException>()),
            );
          } finally {
            lock.closeSync();
          }
          return;
        }
        final installer = px.openAt(-100, '${dir.path}/data/instance.lock', 0);
        expect(px.tryFlock(installer, shared: false), isFalse);
        px.close(installer);
      },
    );

    test('a Maprisma started during an install is busy', () {
      File('${dir.path}/data/instance.lock').createSync(recursive: true);
      if (Platform.isWindows) {
        final lock = File('${dir.path}/data/instance.lock').openSync();
        try {
          lock.lockSync(FileLock.exclusive, 0, 1);
          expect(acquire(), InstanceLockState.busy);
        } finally {
          lock.closeSync();
        }
        return;
      }
      final px = Posix();
      final installer = px.openAt(-100, '${dir.path}/data/instance.lock', 0);
      expect(px.tryFlock(installer, shared: false), isTrue);
      expect(acquire(), InstanceLockState.busy);
      px.close(installer);
    });

    test('works on a read-only lock file (a root-owned /opt install)', () {
      final f = File('${dir.path}/data/instance.lock')
        ..createSync(recursive: true);
      if (Platform.isWindows) {
        expect(
          Process.runSync('attrib.exe', [
            '+R',
            f.absolute.path.replaceAll('/', r'\'),
          ]).exitCode,
          0,
        );
        addTearDown(
          () => Process.runSync('attrib.exe', [
            '-R',
            f.absolute.path.replaceAll('/', r'\'),
          ]),
        );
      } else {
        Process.runSync('chmod', ['0444', f.path]);
      }
      expect(acquire(), InstanceLockState.held);
    });
  });

  group('launch record', () {
    test('bundle, AppImage and AppImage extracted', () {
      expect(launchRecordFor({}, '/opt/maprisma/maprisma'), (
        exec: '/opt/maprisma/maprisma',
        mode: 'bundle',
      ));
      expect(launchRecordFor({}, 'maprisma'), isNull);
      final image = File('${dir.path}/Maprisma.AppImage')
        ..writeAsStringSync('x');
      expect(
        launchRecordFor({
          'APPIMAGE': image.path,
        }, '/tmp/.mount_x/usr/lib/maprisma/maprisma'),
        (exec: image.path, mode: 'appimage'),
      );
      expect(
        launchRecordFor({
          'APPIMAGE': image.path,
          'APPIMAGE_EXTRACT_AND_RUN': '1',
        }, '/x'),
        (exec: image.path, mode: 'appimage-extract'),
      );
      expect(
        launchRecordFor({
          'APPIMAGE': image.path,
          'APPDIR': '/tmp/appimage_extracted_ab12',
        }, '/x'),
        (exec: image.path, mode: 'appimage-extract'),
      );
      // an APPIMAGE that is no file (or relative) is not trusted
      expect(
        launchRecordFor({
          'APPIMAGE': '${dir.path}/gone',
        }, '/opt/m/maprisma')!.mode,
        'bundle',
      );
      expect(
        launchRecordFor({'APPIMAGE': 'rel/x'}, '/opt/m/maprisma')!.mode,
        'bundle',
      );
    });

    test('private XDG record with Linux timestamp preservation', () {
      final env = {'HOME': dir.path, 'XDG_STATE_HOME': '${dir.path}/state'};
      writeLaunchRecord(env, '/opt/maprisma/maprisma');
      final f = File('${dir.path}/state/maprisma/launch.json');
      expect(jsonDecode(f.readAsStringSync()), {
        'exec': '/opt/maprisma/maprisma',
        'mode': 'bundle',
      });
      if (Platform.isWindows) {
        final config = ConfigFiles(Posix(), dir.path);
        expect(config.read(f.path), f.readAsStringSync());
        writeLaunchRecord({
          'USERPROFILE': dir.path,
          'LOCALAPPDATA': '${dir.path}/local',
        }, r'C:\Apps\Maprisma.exe');
        expect(
          jsonDecode(
            config.read('${dir.path}/local/maprisma/launch.json'),
          )['exec'],
          r'C:\Apps\Maprisma.exe',
        );
      } else {
        expect(f.statSync().mode & 0x1ff, 0x180);
        expect(
          Directory('${dir.path}/state/maprisma').statSync().mode & 0x1ff,
          0x1c0,
        );
        final before = f.statSync().modified;
        writeLaunchRecord(env, '/opt/maprisma/maprisma');
        expect(f.statSync().modified, before);
      }
      writeLaunchRecord({
        'HOME': dir.path,
      }, '/home/u/.local/lib/maprisma/maprisma');
      expect(
        File('${dir.path}/.local/state/maprisma/launch.json').existsSync(),
        isTrue,
      );
      expect(
        dir
            .listSync(recursive: true)
            .where((e) => e.path.contains('.launch.json.')),
        isEmpty,
      );
    });

    test('loose modes are made private; a linked folder is never written', () {
      final env = {'HOME': dir.path, 'XDG_STATE_HOME': '${dir.path}/state'};
      writeLaunchRecord(env, '/opt/m/maprisma');
      final f = File('${dir.path}/state/maprisma/launch.json');
      if (Platform.isWindows) {
        final path = f.path.replaceAll('/', r'\');
        String permissions() {
          final acl = Process.runSync('icacls.exe', [path]);
          expect(acl.exitCode, 0, reason: acl.stderr.toString());
          return acl.stdout.toString();
        }

        final original = permissions();
        expect(
          Process.runSync('icacls.exe', [
            path,
            '/grant',
            '*S-1-1-0:(R)',
          ]).exitCode,
          0,
        );
        expect(permissions(), isNot(original));
        writeLaunchRecord(env, '/opt/m/maprisma');
        expect(permissions(), original);
      } else {
        Process.runSync('chmod', ['0666', f.path]);
        Process.runSync('chmod', ['0777', '${dir.path}/state/maprisma']);
        writeLaunchRecord(
          env,
          '/opt/m/maprisma',
        ); // same text: still made private
        expect(f.statSync().mode & 0x1ff, 0x180);
        expect(
          Directory('${dir.path}/state/maprisma').statSync().mode & 0x1ff,
          0x1c0,
        );
      }
      final elsewhere = Directory('${dir.path}/elsewhere')..createSync();
      Directory('${dir.path}/state2').createSync();
      createTestLink('${dir.path}/state2/maprisma', elsewhere.path);
      writeLaunchRecord({
        'HOME': dir.path,
        'XDG_STATE_HOME': '${dir.path}/state2',
      }, '/opt/m/maprisma');
      expect(elsewhere.listSync(), isEmpty);
    });

    test('a linked launch record is never written through', () {
      final target = File('${dir.path}/elsewhere')..writeAsStringSync('keep');
      Directory('${dir.path}/state/maprisma').createSync(recursive: true);
      final link = Link('${dir.path}/state/maprisma/launch.json');
      if (Platform.isWindows) {
        final result = Process.runSync('fsutil.exe', [
          'hardlink',
          'create',
          link.path.replaceAll('/', r'\'),
          target.path.replaceAll('/', r'\'),
        ]);
        expect(result.exitCode, 0, reason: result.stderr.toString());
      } else {
        link.createSync(target.path);
      }
      writeLaunchRecord({
        'HOME': dir.path,
        'XDG_STATE_HOME': '${dir.path}/state',
      }, '/opt/m/maprisma');
      expect(target.readAsStringSync(), 'keep');
      expect(
        jsonDecode(File(link.path).readAsStringSync())['exec'],
        '/opt/m/maprisma',
      );
      expect(
        FileSystemEntity.isLinkSync('${dir.path}/state/maprisma/launch.json'),
        isFalse,
      );
    });
  });
}
