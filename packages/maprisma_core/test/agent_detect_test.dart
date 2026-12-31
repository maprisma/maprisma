import 'dart:io';
import 'support/test_link.dart';

import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/addons.dart';
import 'package:maprisma_core/src/agent_catalog.dart';
import 'package:maprisma_core/src/desktop.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory home;
  late String system;

  void program(String folder, String name, [String text = '']) {
    final file = File(p.join(folder, name))
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    if (!Platform.isWindows) Process.runSync('chmod', ['+x', file.path]);
  }

  (bool, String, String) detect(String path) {
    final identity = AppIdentity(
      environment: {'HOME': home.path, 'PATH': path},
    );
    return AgentCatalog(
      ScanFiles(identity),
      GenericDesktop(identity.environment),
    ).detect('claude', null);
  }

  setUp(() {
    home = Directory.systemTemp.createTempSync('maprisma-detect-');
    system = p.join(home.path, 'usr/bin');
    Directory(system).createSync(recursive: true);
  });
  tearDown(() => home.deleteSync(recursive: true));

  test('an agent of a distribution package is found on PATH', () {
    expect(detect(system), (false, '', ''));
    program(system, 'claude');
    expect(detect(system), (true, '', 'system'));
  });

  test('mise shims and wrappers are no installs', () {
    final mise = p.join(home.path, '.local/share/mise');
    final shims = p.join(mise, 'shims');
    final wrappers = p.join(mise, 'command-wrappers/bin');
    program(shims, 'claude');
    program(wrappers, 'claude');
    expect(detect('$shims:$wrappers:$system'), (false, '', ''));
  });

  test(
    'global mise installs in shared folders resolve the selected CLI, including npm and nested bundles',
    () {
      final identity = AppIdentity(
        environment: {'HOME': home.path, 'PATH': system},
      );
      final catalog = AgentCatalog(
        ScanFiles(identity),
        GenericDesktop(identity.environment),
      );
      final config = File(p.join(home.path, '.config/mise/config.toml'))
        ..createSync(recursive: true);
      final root = p.join(home.path, 'shared path', 'mise-installs');
      for (final (cmd, spec, folder, sub) in [
        ('pi', 'pi', 'pi', 'pi'),
        ('cursor-agent', 'cursor-agent', 'cursor-agent', '.mise-bins'),
        ('crush', 'crush', 'crush', 'crush_1.2.3_Linux_x86_64'),
        (
          'grok',
          'npm:@xai-official/grok',
          'npm-xai-official-grok',
          'node_modules/.bin',
        ),
        ('goose', 'github:aaif-goose/goose', 'github-aaif-goose-goose', ''),
      ]) {
        final adapter = Adapter({'command': cmd, 'name': cmd, 'spec': spec});
        final dir = p.join(root, folder, '1.2.3', sub);
        final settings =
            '[settings]\nshared_install_dirs = ["relative", "$root"]\n[tools]\n';
        config.writeAsStringSync('$settings"$spec" = "latest"\n');
        program(dir, 'other');
        expect(catalog.detect(cmd, adapter).$1, isFalse);
        program(dir, cmd);
        expect(catalog.detect(cmd, adapter), (true, '1.2.3', 'mise'));
        expect(catalog.resolveProgram(adapter), p.join(dir, cmd));
        expect(catalog.realProgram(cmd, specs: [spec]), p.join(dir, cmd));
        config.writeAsStringSync(
          '[settings]\nshared_install_dirs = ["$root:$root"]\n[tools]\n"$spec" = "latest"\n',
        );
        expect(catalog.detect(cmd, adapter).$1, isFalse);
        config.writeAsStringSync(settings);
        expect(catalog.detect(cmd, adapter).$1, isFalse);
        expect(catalog.resolveProgram(adapter), isNull);
      }
    },
    skip: !Platform.isLinux,
  );

  test('an agent with an own installer is also found in mise', () {
    final version = Directory(
      p.join(home.path, '.local/share/mise/installs/antigravity-cli/1.4.11'),
    )..createSync(recursive: true);
    createTestLink(
      p.join(version.parent.path, 'latest'),
      Platform.isWindows ? version.path : './1.4.11',
    );
    final identity = AppIdentity(
      environment: {'HOME': home.path, 'PATH': system},
    );
    final adapter = Adapter({
      'command': 'agy',
      'name': 'Antigravity CLI',
      'installer': 'agy',
      'spec': 'antigravity-cli',
    });
    expect(
      AgentCatalog(
        ScanFiles(identity),
        GenericDesktop(identity.environment),
        adapters: [adapter],
      ).detect('agy', adapter),
      // A Linux version directory alone cannot launch a Windows agent.
      Platform.isWindows ? (false, '', '') : (true, '1.4.11', 'mise'),
    );
  });

  test('Omarchy 4.6: agents as pacman packages show their version', () {
    // Omarchy 4.6 installs the agents as packages and removes the mise copies;
    // Omarchy 4.5's mise install keeps being found as before.
    final root = p.join(home.path, 'root');
    final db = p.join(root, 'var/lib/pacman/local');
    final version = Directory(
      p.join(home.path, '.local/share/mise/installs/antigravity-cli/1.4.11'),
    )..createSync(recursive: true);
    createTestLink(
      p.join(version.parent.path, 'latest'),
      Platform.isWindows ? version.path : './1.4.11',
    );
    final identity = AppIdentity(
      environment: {
        'HOME': home.path,
        'PATH': system,
        'MAPRISMA_SCAN_SYSTEM_ROOT': root,
      },
    );
    final agy = Adapter({
      'command': 'agy',
      'name': 'Antigravity CLI',
      'installer': 'agy',
      'spec': 'antigravity-cli',
      'package': 'antigravity-cli',
    });
    final claude = Adapter({
      'command': 'claude',
      'name': 'Claude Code',
      'package': 'claude-code',
    });
    AgentCatalog catalog() => AgentCatalog(
      ScanFiles(identity),
      GenericDesktop(identity.environment),
      adapters: [agy, claude],
    );
    expect(
      catalog().detect('agy', agy),
      Platform.isWindows ? (false, '', '') : (true, '1.4.11', 'mise'),
    );
    Directory(
      p.join(db, 'antigravity-cli-1.5.18-1'),
    ).createSync(recursive: true);
    Directory(p.join(db, 'claude-code-2.1.332-1')).createSync(recursive: true);
    if (Platform.isWindows) {
      // Neither a pacman record nor a mise folder is a Windows executable.
      expect(catalog().detect('agy', agy), (false, '', ''));
      expect(catalog().detect('claude', claude), (false, '', ''));
      return;
    }
    expect(catalog().detect('agy', agy), (true, '1.5.18', 'package'));
    expect(catalog().detect('claude', claude), (true, '2.1.332', 'package'));
  });

  for (final (command, package) in [
    ('hermes', 'hermes-desktop'),
    ('openclaw', 'openclaw'),
  ]) {
    test('$command needs its CLI in addition to an Omarchy seed package', () {
      final identity = AppIdentity(
        environment: {
          'HOME': home.path,
          'PATH': system,
          'MAPRISMA_SCAN_SYSTEM_ROOT': home.path,
        },
      );
      final catalog = AgentCatalog(
        ScanFiles(identity),
        GenericDesktop(identity.environment),
      );
      final adapter = catalog.adapter(command)!;
      (bool, String, String) status() => catalog.detect(command, adapter);
      final manifest =
          File(
              p.join(
                home.path,
                'var/lib/pacman/local',
                '$package-1:1.2.3-1',
                'files',
              ),
            )
            ..createSync(recursive: true)
            ..writeAsStringSync(
              '%FILES%\nusr/share/$package/install.sh\nusr/bin/$command-desktop\n',
            );
      expect(catalog.packageVersion(package), '1.2.3');
      expect(status(), (false, '', ''));
      program(system, command, '#!/bin/sh\n'); // Unrelated namesake.
      expect(status(), (false, '', ''));
      final entries = 'usr/share/$package/extra\n' * 22000;
      manifest.writeAsStringSync('%FILES%\n${entries}usr/bin/$command\n');
      expect(status(), (true, '1.2.3', 'package'));
      program(system, command, '#!/bin/sh\nexec mise x tool -- $command\n');
      expect(status(), (false, '', ''));
      File(p.join(system, command)).deleteSync();
      expect(status(), (false, '', ''));
      program(
        system,
        command,
        '#!/bin/sh\nexec "${home.path}/.$command/bin/$command"\n',
      );
      manifest.writeAsStringSync('%FILES%\nusr/share/$package/install.sh\n');
      expect(status(), (true, '', 'system'));
      program(
        p.join(home.path, '.local/bin'),
        command,
        '#!/bin/sh\nexec "${home.path}/.$command/bin/$command"\n',
      );
      expect(status(), (true, '', 'own'));
    }, skip: !Platform.isLinux);
  }

  test('OpenClaw and Hermes outside their packages count when proven', () {
    // npm, upstream's installers, pipx or a wrapper of the user's count when
    // the program is proven the agent's (install_marks); another program by
    // the name, or Omarchy's old stub that runs mise, does not.
    final bin = p.join(home.path, '.local/bin');
    Directory(bin).createSync(recursive: true);
    String made(String path, [String text = '#!/bin/sh\n']) {
      program(p.dirname(path), p.basename(path), text);
      return path;
    }

    (bool, String, String) of(String command) {
      final identity = AppIdentity(
        // An empty pacman database of the test's own (this PC's real one may hold openclaw).
        environment: {
          'HOME': home.path,
          'PATH': system,
          'MAPRISMA_SCAN_SYSTEM_ROOT': p.join(home.path, 'root'),
        },
      );
      final catalog = AgentCatalog(
        ScanFiles(identity),
        GenericDesktop(identity.environment),
      );
      return catalog.detect(command, catalog.adapter(command));
    }

    made(p.join(system, 'openclaw')); // someone else's openclaw
    made(p.join(system, 'hermes')); // the Hermes JavaScript engine
    expect(of('openclaw'), (false, '', ''));
    expect(of('hermes'), (false, '', ''));
    if (Platform.isWindows) {
      // npm and pipx launchers use backslashes. No script is executed.
      made(
        p.join(system, 'openclaw.cmd'),
        r'@node "%~dp0\node_modules\openclaw\openclaw.mjs" %*',
      );
      expect(of('openclaw'), (true, '', 'system'));
      made(p.join(system, 'hermes.cmd'), r'@mise x hermes-agent -- hermes %*');
      expect(of('hermes'), (false, '', ''));
      made(
        p.join(system, 'hermes.cmd'),
        r'@"C:\tools\hermes-agent\Scripts\hermes.exe" %*',
      );
      expect(of('hermes'), (true, '', 'system'));
      return;
    }
    File(p.join(system, 'openclaw')).deleteSync(); // npm -g: a link into it
    Link(p.join(system, 'openclaw')).createSync(
      made(p.join(home.path, 'npm/lib/node_modules/openclaw/openclaw.mjs')),
    );
    expect(of('openclaw'), (true, '', 'system'));
    Link(p.join(system, 'openclaw')).deleteSync(); // upstream's install-cli.sh
    Link(
      p.join(bin, 'openclaw'),
    ).createSync(made(p.join(home.path, '.openclaw/bin/openclaw')));
    expect(of('openclaw'), (true, '', 'own'));
    made(
      p.join(bin, 'hermes'),
      '#!/bin/bash\n\n# Written by omarchy-install-hermes-cli.\n\n'
      'if ! [[ -d "\$(mise where \'pipx:hermes-agent[extras=all]\')'
      '/hermes-agent/lib" ]]; then\n'
      "  mise use -g --quiet --force 'pipx:hermes-agent[extras=all]' || exit 1\n"
      'fi\n\n'
      "exec mise x 'pipx:hermes-agent[extras=all]' -- hermes \"\$@\"\n",
    );
    expect(of('hermes'), (false, '', ''));
    made(
      p.join(bin, 'hermes'),
      '#!/bin/bash\nexec "${home.path}/.hermes/hermes-agent/venv/bin/hermes" '
      '"\$@"\n',
    );
    expect(of('hermes'), (true, '', 'own')); // upstream's installer
    for (final home in [r'$HOME', r'${HOME}', '~']) {
      made(
        p.join(bin, 'hermes'),
        '#!/bin/sh\nexec "$home/.hermes/bin/hermes" "\$@"\n',
      );
      expect(of('hermes'), (true, '', 'own'), reason: home); // hand-made
    }
    made(
      p.join(bin, 'hermes'),
      '#!/bin/sh\nexec "\$HOMEX/.hermes/bin/hermes"\n',
    );
    expect(of('hermes'), (false, '', '')); // another variable's folder
    File(p.join(bin, 'hermes')).deleteSync(); // pipx
    Link(p.join(bin, 'hermes')).createSync(
      made(
        p.join(home.path, '.local/share/pipx/venvs/hermes-agent/bin/hermes'),
      ),
    );
    expect(of('hermes'), (true, '', 'own'));
  });

  test(
    'an agent add-on signed before [project] keeps the app\'s project profile',
    () {
      // AddonRegistry.reload loads an agent add-on as
      // Adapter(withNewerFacts(its facts, the built-in adapter's facts)): one
      // signed before the AI Project Center's [project] table must not leave
      // its agent "not available" on the Projects board (AI Agents Map 2.1.0
      // had this bug).
      final own = builtinAdapters().firstWhere((a) => a.command == 'claude');
      final source = File(
        p.join('..', '..', 'adapters', 'claude.toml'),
      ).readAsStringSync().replaceAll('\r\n', '\n');
      final before = source.substring(0, source.indexOf('\n[project]\n') + 1);
      final old = Adapter.parse(before);
      expect(old.table('project'), isEmpty);
      final project = Adapter(
        withNewerFacts(old.facts, own.facts),
      ).table('project');
      expect(project, isNotEmpty);
      for (final key in ['plan', 'run', 'setup', 'permissions']) {
        expect(project[key], own.table('project')[key], reason: key);
      }
      // An add-on's own [project] table stays its own.
      final theirs = Adapter.parse(
        '$before\n[project]\nstdin = true\nplan = ["claude", "-p", "theirs"]\n'
        'run = ["claude", "-p", "theirs"]\n'
        'permissions = "Theirs."\n',
      );
      final kept = Adapter(
        withNewerFacts(theirs.facts, own.facts),
      ).table('project');
      expect(kept['plan'], ['claude', '-p', 'theirs']);
      expect(kept['permissions'], 'Theirs.');
      expect(kept['setup'], isNull);
    },
  );

  test('[advise] is retired: accepted in a signed add-on, never filled in '
      'from the app or read (2.2.8)', () {
    final own = builtinAdapters().firstWhere((a) => a.command == 'pi');
    expect(own.facts.containsKey('advise'), isFalse);
    // An add-on signed before 2.2.8 still has its [advise] table: it loads,
    // and nothing of the app's own is merged into it.
    final signed = {
      ...own.facts,
      'advise': {
        'argv': ['pi', '-p', '--offline'],
        'model': ['--provider', '{provider}', '--model', '{model}'],
        'profile_env': 'PI_CODING_AGENT_DIR',
      },
    };
    final merged = Adapter(withNewerFacts(signed, own.facts));
    expect(merged.table('advise'), signed['advise']);
    // Without it, none is added.
    final none = Adapter(withNewerFacts({...own.facts}, own.facts));
    expect(none.facts.containsKey('advise'), isFalse);
  });

  test('an add-on signed before install_marks gets the app\'s', () {
    final own = builtinAdapters().firstWhere((a) => a.command == 'openclaw');
    final merged = withNewerFacts({
      'command': 'openclaw',
      'name': 'OpenClaw',
      'package': 'openclaw',
      'package_only': true,
    }, own.facts);
    expect(merged['install_marks'], own.facts['install_marks']);
    expect(merged['install_marks'], isNotEmpty);
  });

  test('R3 #13: an add-on with only rpc and argv gets home_env and store', () {
    final own = builtinAdapters().firstWhere((a) => a.command == 'codex');
    final mine = own.facts['plan_limits'] as Map;
    final merged = withNewerFacts({
      'command': 'codex',
      'name': 'Codex',
      'plan_limits': {
        'rpc': 'codex-app-server',
        'argv': ['codex', 'app-server'],
      },
    }, own.facts);
    final limits = merged['plan_limits'] as Map;
    expect(limits['argv'], ['codex', 'app-server']); // the add-on's own
    expect(limits['home_env'], 'CODEX_HOME');
    expect(limits['store'], mine['store']);
    expect((limits['store'] as Map)['key'], 'cli_auth_credentials_store');
    // What the add-on names itself stays.
    final kept = withNewerFacts({
      'command': 'codex',
      'plan_limits': {
        'rpc': 'codex-app-server',
        'argv': ['codex', 'app-server'],
        'home_env': 'OTHER_HOME',
      },
    }, own.facts);
    expect((kept['plan_limits'] as Map)['home_env'], 'OTHER_HOME');
  });

  test('xdg-terminal-exec without a terminal entry is passed over', () {
    program(
      system,
      Platform.isWindows ? 'xdg-terminal-exec.cmd' : 'xdg-terminal-exec',
      Platform.isWindows ? '@exit /b 1' : '#!/bin/sh\nexit 1\n',
    );
    program(system, 'cosmic-term');
    expect(GenericDesktop({'PATH': system}).terminal(), [
      p.join(system, 'cosmic-term'),
      '--',
    ]);
  });

  test('a working xdg-terminal-exec comes first', () {
    final launcher = Platform.isWindows
        ? 'xdg-terminal-exec.cmd'
        : 'xdg-terminal-exec';
    program(
      system,
      launcher,
      Platform.isWindows ? '@exit /b 0' : '#!/bin/sh\nexit 0\n',
    );
    program(system, 'cosmic-term');
    expect(GenericDesktop({'PATH': system}).terminal(), [
      p.join(system, launcher),
    ]);
  });
}
