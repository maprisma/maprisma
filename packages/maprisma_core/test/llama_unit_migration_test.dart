import 'dart:io';

import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/core.dart';
import 'package:maprisma_core/src/installers.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_config_files.dart';
import 'package:maprisma_core/src/provider_ops.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:test/test.dart';

void main() {
  late Directory home;
  late String unitsDir;
  late String unitPath;

  setUp(() {
    home = Directory.systemTemp.createTempSync('maprisma-llama-unit-');
    unitsDir = '${home.path}/.config/systemd/user';
    Directory(unitsDir).createSync(recursive: true);
    unitPath = '$unitsDir/llama-server.service';
  });

  tearDown(() => home.deleteSync(recursive: true));

  test(
    'unitText includes StartLimit and models-dir ExecStartPre and is idempotent',
    () {
      final installer = LlamaCppInstaller(InstallHost(home.path, Posix()));
      final text = installer.unitText('${home.path}/Models');
      expect(LlamaCppInstaller.startLimitInterval, 'StartLimitIntervalSec=120');
      expect(text, contains(LlamaCppInstaller.startLimitInterval));
      expect(text, contains(LlamaCppInstaller.startLimitBurst));
      expect(text, contains(LlamaCppInstaller.execStartPre));
      expect(
        text.indexOf(LlamaCppInstaller.execStartPre),
        lessThan(text.indexOf('ExecStart=')),
      );
      expect(patchLlamaUnitText(text), text);
    },
  );

  test(
    'migrateLlamaUnit adds missing lines once, preserves other lines and drop-in',
    () async {
      const old = '''[Unit]
Description=llama.cpp model router (installed by AI Agents Map)
After=network.target

[Service]
Type=exec
EnvironmentFile=%h/.config/llama.cpp/server.env
ExecStart=%h/.local/bin/llama-server --models-preset %h/.config/llama.cpp/models.ini --gpu-layers all --flash-attn on
Restart=on-failure
RestartSec=3
KillMode=control-group

[Install]
WantedBy=default.target
''';
      File(unitPath).writeAsStringSync(old);
      final dropin = File('$unitsDir/llama-server.service.d/shared-ai.conf')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          '[Service]\nEnvironment=LLAMA_ARG_MODELS_DIR=/mnt/Data/Ai/models\n',
        );

      final host = InstallHost(home.path, Posix());
      var reloads = 0;
      final changed = await migrateLlamaUnit(
        host,
        daemonReload: () async => reloads++,
      );
      expect(changed, isTrue);
      expect(reloads, 1);

      final after = File(unitPath).readAsStringSync();
      expect(after, contains(LlamaCppInstaller.startLimitInterval));
      expect(after, contains(LlamaCppInstaller.startLimitBurst));
      expect(after, contains(LlamaCppInstaller.execStartPre));
      expect(
        after,
        contains(
          'ExecStart=%h/.local/bin/llama-server --models-preset %h/.config/llama.cpp/models.ini --gpu-layers all --flash-attn on',
        ),
      );
      expect(
        after.indexOf(LlamaCppInstaller.execStartPre),
        lessThan(after.indexOf('ExecStart=')),
      );
      expect(
        dropin.readAsStringSync(),
        '[Service]\nEnvironment=LLAMA_ARG_MODELS_DIR=/mnt/Data/Ai/models\n',
      );

      // Second run is a no-op (no write, no daemon-reload).
      final changedAgain = await migrateLlamaUnit(
        host,
        daemonReload: () async => reloads++,
      );
      expect(changedAgain, isFalse);
      expect(reloads, 1);
      expect(File(unitPath).readAsStringSync(), after);
    },
  );

  test(
    'migrateLlamaUnit supports Maprisma and Asterism units and keeps existing StartLimit',
    () async {
      final host = InstallHost(home.path, Posix());
      for (final owner in ['Maprisma', 'Asterism']) {
        File(unitPath).writeAsStringSync(
          '[Unit]\nDescription=llama.cpp (installed by $owner)\nStartLimitIntervalSec=300\n\n'
          '[Service]\nExecStart=/usr/local/bin/llama-server\n',
        );
        var reloads = 0;
        expect(
          await migrateLlamaUnit(host, daemonReload: () async => reloads++),
          isTrue,
        );
        expect(reloads, 1);
        final text = File(unitPath).readAsStringSync();
        expect('StartLimitInterval'.allMatches(text).length, 1);
        expect(text, contains('StartLimitIntervalSec=300'));
        expect(text, contains(LlamaCppInstaller.startLimitBurst));
        expect(text, contains(LlamaCppInstaller.execStartPre));
      }
    },
  );

  test('foreign unit and symlink stay untouched', () async {
    const foreign = '''[Unit]
Description=My custom llama-server

[Service]
ExecStart=/usr/local/bin/llama-server --port 8080
''';
    File(unitPath).writeAsStringSync(foreign);
    final host = InstallHost(home.path, Posix());
    var reloads = 0;
    expect(
      await migrateLlamaUnit(host, daemonReload: () async => reloads++),
      isFalse,
    );
    expect(reloads, 0);
    expect(File(unitPath).readAsStringSync(), foreign);

    // Symlink to an owned unit must never be followed.
    final real = File('${home.path}/real.service')
      ..writeAsStringSync(
        '[Unit]\nDescription=llama.cpp (installed by Maprisma)\n\n[Service]\nExecStart=/bin/true\n',
      );
    File(unitPath).deleteSync();
    Link(unitPath).createSync(real.path);
    expect(
      await migrateLlamaUnit(host, daemonReload: () async => reloads++),
      isFalse,
    );
    expect(reloads, 0);
    expect(real.readAsStringSync(), isNot(contains('StartLimitBurst')));
  });

  test(
    'ProviderConfigFiles.changes patches missing lines on owned llama unit only',
    () {
      final identity = AppIdentity(environment: {'HOME': home.path});
      final store = ProviderConfigFiles(
        ScanFiles(identity),
        ConfigFiles(Posix(), home.path),
      );
      final rt = RuntimeRecord('llamacpp', 'llama.cpp')
        ..installed = true
        ..service = 'llama-server';

      File('${home.path}/.config/llama.cpp/models.ini')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('version = 1\n[*]\nctx-size = 8192\n');
      File(unitPath).writeAsStringSync(
        '[Unit]\nDescription=llama.cpp (installed by AI Agents Map)\nAfter=network.target\n\n'
        '[Service]\nExecStart=/usr/local/bin/llama-server --host 127.0.0.1\n',
      );
      final changes = store.changes(rt, '*', {'ctx-size': 16384});
      expect(changes.length, 2);
      final unitChange = changes.last;
      expect(unitChange.path, unitPath);
      expect(unitChange.next, contains(LlamaCppInstaller.startLimitInterval));
      expect(unitChange.next, contains(LlamaCppInstaller.startLimitBurst));
      expect(unitChange.next, contains(LlamaCppInstaller.execStartPre));
      expect(unitChange.next, contains('--host 127.0.0.1'));

      // Foreign unit is untouched by ProviderConfigFiles.changes too.
      File(unitPath).writeAsStringSync(
        '[Unit]\nDescription=My custom llama\n\n[Service]\nExecStart=/usr/local/bin/llama-server\n',
      );
      final foreignChanges = store.changes(rt, '*', {'ctx-size': 16384});
      expect(foreignChanges.length, 1);
      expect(foreignChanges.single.path, endsWith('models.ini'));
    },
  );

  test('CoreService startup migrates owned llama unit once and reloads', () {
    File(unitPath).writeAsStringSync(
      '[Unit]\nDescription=llama.cpp model router (installed by Maprisma)\nAfter=network.target\n\n'
      '[Service]\nExecStart=/usr/local/bin/llama-server --models-preset x\n',
    );
    var reloads = 0;
    final first = CoreService(
      environment: {'HOME': home.path},
      daemonReload: () => reloads++,
      projectSchedules: false,
    );
    first.dispose();
    expect(reloads, 1);
    final patched = File(unitPath).readAsStringSync();
    expect(patched, contains(LlamaCppInstaller.startLimitInterval));
    expect(patched, contains(LlamaCppInstaller.startLimitBurst));
    expect(patched, contains(LlamaCppInstaller.execStartPre));

    // Second startup is a no-op (no extra daemon-reload).
    final second = CoreService(
      environment: {'HOME': home.path},
      daemonReload: () => reloads++,
      projectSchedules: false,
    );
    second.dispose();
    expect(reloads, 1);
    expect(File(unitPath).readAsStringSync(), patched);
  });

  test('StartLimit keys anywhere in file and with arbitrary spacing count', () {
    const src =
        '[Unit]\nDescription=llama.cpp (installed by Maprisma)\nAfter=network.target\n\n'
        '[Service]\n  StartLimitInterval = 90\nExecStart=/usr/local/bin/llama-server\n\n'
        '[Install]\n  StartLimitBurst = 3\nWantedBy=default.target\n';
    final out = patchLlamaUnitText(src);
    expect('StartLimitInterval'.allMatches(out).length, 1);
    expect('StartLimitBurst'.allMatches(out).length, 1);
    expect(out, isNot(contains('StartLimitIntervalSec=120')));
    expect(out, isNot(contains('StartLimitBurst=5')));
    expect(out, contains(LlamaCppInstaller.execStartPre));
    expect(patchLlamaUnitText(out), out);

    // Commented-out lines do not count as present.
    const commented =
        '[Unit]\nDescription=llama.cpp (installed by Maprisma)\n'
        '# StartLimitIntervalSec=90\n; StartLimitBurst=3\n\n'
        '[Service]\nExecStart=/usr/local/bin/llama-server\n';
    final patched = patchLlamaUnitText(commented);
    expect(patched, contains('StartLimitIntervalSec=120'));
    expect(patched, contains('StartLimitBurst=5'));
  });

  test('missing [Unit] inserts [Unit] and limits after leading comments', () {
    const src =
        '# Owner header comment\n'
        '; Second comment\n\n'
        '[Service]\n'
        'Description=llama.cpp model router (installed by Maprisma)\n'
        'ExecStart=/usr/local/bin/llama-server\n';
    final out = patchLlamaUnitText(src);
    const expected =
        '# Owner header comment\n'
        '; Second comment\n\n'
        '[Unit]\n'
        'StartLimitIntervalSec=120\n'
        'StartLimitBurst=5\n'
        '\n'
        '[Service]\n'
        'Description=llama.cpp model router (installed by Maprisma)\n'
        '${LlamaCppInstaller.execStartPre}\n'
        'ExecStart=/usr/local/bin/llama-server\n';
    expect(out, expected);
    expect(patchLlamaUnitText(out), out);

    // If both limits already exist in [Service], do not add an empty [Unit].
    const already =
        '# Header\n'
        '[Service]\n'
        'Description=AI Agents Map connected local AI: llama.cpp\n'
        'StartLimitInterval=60\n'
        'StartLimitBurst=5\n'
        'ExecStart=%h/.local/bin/llama-server\n';
    final out2 = patchLlamaUnitText(already);
    expect(out2, isNot(contains('[Unit]')));
    expect(out2, contains(LlamaCppInstaller.execStartPre));
  });

  test('ownership rule matches exact Description lines only', () {
    const ownedCases = [
      '[Unit]\nDescription=llama.cpp model router (installed by Maprisma)\n',
      '[Unit]\nDescription=llama.cpp (installed by Asterism)\n',
      '[Unit]\nDescription=llama.cpp (installed by AI Agents Map)\n',
      '[Unit]\nDescription=AI Agents Map connected local AI: llama.cpp\n',
      '[Unit]\r\nDescription=AI Agents Map connected local AI: llama.cpp\r\n',
    ];
    for (final text in ownedCases) {
      expect(isOwnedUnit(text), isTrue, reason: text);
    }

    const foreignCases = [
      '[Unit]\nDescription=llama.cpp installed by Maprisma)\n',
      '[Unit]\nDescription=llama.cpp (installed by Maprisma\n',
      '[Unit]\nDescription=AI Agents Map connected local AI: llama.cpp extra\n',
      '[Unit]\n  Description=llama.cpp (installed by Maprisma)\n',
      '# Description=llama.cpp (installed by Maprisma)\n[Unit]\nDescription=custom\n',
      '# Written by Maprisma\n[Unit]\nDescription=custom\n',
      '[Unit]\nDescription=llama.cpp (installed by Someone Else)\n',
    ];
    for (final text in foreignCases) {
      expect(isOwnedUnit(text), isFalse, reason: text);
      expect(patchLlamaUnitText(text), text, reason: text);
    }
  });

  test('preserves CRLF line endings for inserted lines', () {
    const src =
        '# Header comment\r\n\r\n'
        '[Unit]\r\n'
        'Description=AI Agents Map connected local AI: llama.cpp\r\n'
        'After=network.target\r\n\r\n'
        '[Service]\r\n'
        'ExecStart=%h/.local/bin/llama-server\r\n';
    final out = patchLlamaUnitText(src);
    expect(out, contains('StartLimitIntervalSec=120\r\n'));
    expect(out, contains('StartLimitBurst=5\r\n'));
    expect(out, contains('${LlamaCppInstaller.execStartPre}\r\n'));
    expect(out.replaceAll('\r\n', ''), isNot(contains('\n')));
    expect(patchLlamaUnitText(out), out);

    // CRLF without trailing newline and inserting at EOF.
    const noEol =
        '[Unit]\r\n'
        'Description=llama.cpp (installed by Maprisma)\r\n'
        '[Service]\r\n'
        'Type=exec';
    final outNoEol = patchLlamaUnitText(noEol);
    expect(outNoEol.replaceAll('\r\n', ''), isNot(contains('\n')));
    expect(
      outNoEol,
      endsWith('Type=exec\r\n${LlamaCppInstaller.execStartPre}'),
    );
    expect(patchLlamaUnitText(outNoEol), outNoEol);
  });

  test(
    'ProviderOps.start logs and continues when llama unit migration fails',
    () async {
      final identity = AppIdentity(environment: {'HOME': home.path});
      final files = ScanFiles(identity);
      final rt = RuntimeRecord('llamacpp', 'llama.cpp')
        ..installed = true
        ..service = 'llama-server';

      // Case 1: injected migration throws.
      final calls = <List<String>>[];
      final logs = <String>[];
      final ops = ProviderOps(
        files,
        ProviderScans(files),
        runner: (argv) async {
          calls.add(argv);
          return (true, '');
        },
        migrateLlama: (host, {unitPath}) async =>
            throw const FileSystemException('read-only fs'),
        log: logs.add,
      );
      final (ok, msg) = await ops.start(rt);
      expect(ok, isTrue);
      expect(msg, isEmpty);
      expect(calls, [
        ['systemctl', '--user', 'start', 'llama-server.service'],
      ]);
      expect(logs, hasLength(1));
      expect(logs.single, contains('read-only fs'));

      // Case 2: real migrateLlamaUnit fails on a read-only unit directory.
      File(unitPath).writeAsStringSync(
        '[Unit]\nDescription=llama.cpp (installed by Maprisma)\n\n'
        '[Service]\nExecStart=/usr/local/bin/llama-server\n',
      );
      final calls2 = <List<String>>[];
      final logs2 = <String>[];
      final ops2 = ProviderOps(
        files,
        ProviderScans(files),
        runner: (argv) async {
          calls2.add(argv);
          return (true, '');
        },
        log: logs2.add,
      );
      Process.runSync('chmod', ['500', unitsDir]);
      try {
        final (ok2, _) = await ops2.start(rt);
        expect(ok2, isTrue);
        expect(calls2, [
          ['systemctl', '--user', 'start', 'llama-server.service'],
        ]);
        expect(logs2, hasLength(1));
      } finally {
        Process.runSync('chmod', ['700', unitsDir]);
      }
    },
  );
}
