import 'dart:io';

import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/agent_catalog.dart';
import 'package:maprisma_core/src/agent_start.dart';
import 'package:maprisma_core/src/desktop.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:maprisma_core/src/settings.dart';
import 'package:test/test.dart';

class _Terminal implements Desktop {
  @override
  String get name => 'generic';
  late List<String> argv;
  @override
  bool openTerminal(List<String> args, String cwd) {
    argv = args;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  if (!Platform.isLinux) return;
  late String home, shims, installed;
  late _Terminal desktop;

  void program(String dir, String body, [String command = 'pi']) {
    final f = File('$dir/$command')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\n$body\n');
    expect(Process.runSync('chmod', ['+x', f.path]).exitCode, 0);
  }

  setUp(() {
    home = Directory.systemTemp.createTempSync('pi-launch-').path;
    addTearDown(() => Directory(home).deleteSync(recursive: true));
    shims = '$home/.local/share/mise/shims';
    installed = '$home/.local/share/mise/installs/pi/1.9.1/pi';
    desktop = _Terminal();
  });

  AgentStart launcher(String path) {
    final identity = AppIdentity(environment: {'HOME': home, 'PATH': path});
    final catalog = AgentCatalog(
      ScanFiles(identity),
      desktop,
      adapters: [
        Adapter({'command': 'pi', 'name': 'Pi'}),
        Adapter({'command': 'codex', 'name': 'Codex'}),
      ],
    );
    return AgentStart(identity, SettingsStore(identity), catalog, desktop);
  }

  Map<String, dynamic> request(bool outside) => {
    'command': 'pi',
    'path': home,
    'outside': outside,
  };

  for (final command in ['pi', 'codex']) {
    test(
      'embedded $command uses environment.d before a failing mise shim',
      () async {
        program(shims, ': > "$home/shim-ran"; exit 1', command);
        program(installed, 'echo older');
        program('$home/shared', 'command -v $command', command);
        File('$home/.config/environment.d/90-ai.conf')
          ..createSync(recursive: true)
          ..writeAsStringSync('PATH=$home/shared:\$PATH\n');
        final agent = launcher(shims);
        final id =
            agent.start({...request(false), 'command': command})['session']
                as String;
        addTearDown(() => agent.sessions.stop(id));
        final output = StringBuffer();
        for (var i = 0; i < 200; i++) {
          final result = agent.sessions.read(id);
          output.write(result['text']);
          if (result['ended'] == true) break;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        expect(File('$home/shim-ran').existsSync(), isFalse);
        expect(output.toString().trim(), '$home/shared/$command');
      },
    );
  }

  test(
    'outside terminal can start the installed Pi without an active shim',
    () {
      program(shims, 'exit 1');
      program(installed, 'echo installed');
      // Supply env without exposing this test to a host-installed /usr/bin/pi.
      Link('$home/bin/env').createSync('/usr/bin/env', recursive: true);
      launcher('$shims:$home/bin').start(request(true));
      expect(desktop.argv.last, '$installed/pi');
      expect(desktop.argv, contains('PATH=$installed:$shims:$home/bin'));
    },
  );

  test('direct executable keeps precedence over a later shim', () {
    program('$home/bin', 'echo direct');
    program(shims, 'exit 1');
    launcher('$home/bin:$shims:/usr/bin').start(request(true));
    expect(desktop.argv.last, '$home/bin/pi');
  });

  test('desktop without any pi on PATH finds the configured directory', () {
    program('$home/shared', 'echo standalone');
    Link('$home/bin/env').createSync('/usr/bin/env', recursive: true);
    File('$home/.config/environment.d/90-ai.conf')
      ..createSync(recursive: true)
      ..writeAsStringSync('PATH=$home/shared:\$PATH\n');
    launcher('$home/bin').start(request(true));
    expect(desktop.argv.last, '$home/shared/pi');
    expect(desktop.argv, contains('PATH=$home/shared:$home/bin'));
  });

  test('other agents also prefer an installed executable over a shim', () {
    for (final dir in [shims, '$home/bin']) {
      Link('$dir/codex').createSync('/usr/bin/true', recursive: true);
    }
    launcher(
      '$shims:$home/bin:/usr/bin',
    ).start({...request(true), 'command': 'codex'});
    expect(desktop.argv.last, '$home/bin/codex');
  });
}
