import 'dart:io';

import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/core.dart';
import 'package:maprisma_core/src/installers.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_config_files.dart';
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
          '[Unit]\nDescription=llama.cpp (installed by $owner)\nStartLimitIntervalSec=120\n\n'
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
        expect(text, contains('StartLimitIntervalSec=120'));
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
}
