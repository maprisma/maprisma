import 'dart:io';

import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/agent_actions.dart' show Recipes;
import 'package:maprisma_core/src/agent_updates.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  late Directory temp;
  late String home, bin, shared, local;
  late CoreService core;
  void file(String path, [String text = '#!/bin/sh\nexit 1\n']) {
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    Posix().chmodPath(path, 0x1c0);
  }

  void config([String request = 'latest']) {
    file(
      '$home/.config/mise/config.toml',
      '[settings]\nshared_install_dirs=["$shared"]\n[tools]\npi="$request"\n"github:can1357/oh-my-pi"="latest"\n',
    );
  }

  Map preview(String action, [String command = 'pi']) => core.dispatch(
    'agents.action_preview',
    {'command': command, 'action': action},
  );
  setUp(() {
    temp = Directory.systemTemp.createTempSync('agent-maintenance-');
    home = temp.path;
    bin = '$home/bin';
    shared = '$home/Shared Data/mise-installs';
    local = '$home/.local/share/mise/installs';
    file('$bin/mise');
    config();
    core = CoreService(
      environment: {
        'HOME': home,
        'MAPRISMA_DESKTOP': 'generic',
        'PATH': bin,
        'MAPRISMA_SCAN_PROC': '$home/proc',
        'MAPRISMA_SCAN_SYSTEM_ROOT': home,
      },
      migrate: false,
      projectSchedules: false,
    );
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('a Pacman agent preview needs a package in the local index', () {
    file('$bin/pacman');
    final recipes = Recipes(bin);
    const ways = [
      {
        'kind': 'command',
        'argv': ['desktop-helper'],
      },
      {
        'kind': 'package',
        'packages': [
          ['pacman', 'sample'],
        ],
      },
    ];
    const site = 'https://example.org';
    final found = recipes.agentInstall(
      ways,
      site,
      available: (name) => name == 'sample',
    )!;
    expect(found.commands, ['sudo pacman -S --needed sample']);
    final absent = recipes.agentInstall(ways, site, available: (_) => false)!;
    expect(absent.url, site);
    expect(absent.run, isNull);
    expect(absent.commands, isEmpty);
    expect(recipes.choose(ways, 'uninstall', 'package')!.commands, [
      'sudo pacman -R sample',
    ]);
    file('$bin/desktop-helper');
    expect(
      recipes
          .agentInstall(ways, site, available: (_) => fail('unexpected probe'))!
          .kind,
      'command',
    );
  });

  test('a broken shared install requires the selected version link', () {
    Directory('$shared/pi/1.2.3').createSync(recursive: true);
    final catalog = core.reads.catalog;
    expect(catalog.detect('pi', catalog.adapter('pi')).$1, false);
    Link('$shared/pi/latest').createSync('./1.2.3');
    expect(preview('repair')['commands'], [
      "mise --yes install --force --shared '$shared' pi@1.2.3",
    ]);
    expect(preview('update')['runnable'], false);
    expect(catalog.resolveProgram(catalog.adapter('pi')!), isNull);
  });

  test(
    'repair preserves the exact shared version and update stays in that root',
    () {
      file('$shared/pi/1.2.3/pi');
      final plan = preview('repair');
      expect(plan['commands'], [
        "mise --yes install --force --shared '$shared' pi@1.2.3",
      ]);
      expect(preview('update')['commands'], [
        "env MISE_USE_VERSIONS_HOST=0 mise --yes install --shared '$shared' pi@latest",
      ]);
      expect(
        core.actions.reviewedUpdate('pi', ['mise', 'upgrade', 'pi'])!.single,
        contains(shared),
      );
      expect(
        core.actions.reviewedUpdate('pi', ['mise', 'upgrade', 'other']),
        isNull,
      );
      expect(() => preview('install'), throwsFormatException);
      file('$local/pi/1.2.3/pi');
      expect(preview('repair')['runnable'], false);
      expect(
        () =>
            core.dispatch('agents.action_apply', {'preview': plan['preview']}),
        throwsFormatException,
      );
    },
  );

  test(
    'default repair can restore a missing binary without changing the pin',
    () {
      Directory('$local/pi/1.2.3').createSync(recursive: true);
      config('1.2.3');
      expect(preview('repair')['commands'], [
        'mise --yes install --force pi@1.2.3',
      ]);
      expect(preview('update')['runnable'], false);
      file('$local/pi/1.2.3/pi');
      config();
      expect(preview('update')['commands'], [
        'env MISE_USE_VERSIONS_HOST=0 mise --yes upgrade --global pi',
      ]);
      file('$bin/pi');
      expect(preview('repair')['runnable'], false);
    },
  );

  test(
    'an unmanaged npm binary receives guidance and no replacement command',
    () {
      file('$home/.npm-global/bin/pi');
      for (final action in ['repair', 'update']) {
        final plan = preview(action);
        expect(plan['note'], isNotEmpty);
        expect(plan['commands'], isEmpty);
        expect(plan['preview'], isNull);
      }
      expect(() => preview('install'), throwsFormatException);
    },
  );

  test('only the versioned native installer gets its own absolute updater', () {
    final own = '$home/.local/bin/claude';
    final version = '$home/.local/share/claude/versions/1.2.3';
    file(version);
    Link(own).createSync(version, recursive: true);
    expect(preview('update', 'claude')['commands'], ['$own update']);
    file('$bin/claude');
    expect(preview('update', 'claude')['runnable'], false);
  });

  test(
    'mise check matches a scoped spec, rejecting an unrelated basename',
    () async {
      const spec = 'github:can1357/oh-my-pi';
      file('$shared/github-can1357-oh-my-pi/1.2.3/omp');
      final catalog = core.reads.catalog;
      final updates = AgentUpdates(
        adapters: catalog.adapters,
        home: home,
        path: bin,
        installer: (_) => null,
        agentInstaller: (_) => false,
        cachePath: '$home/cache',
      );
      final found = await updates.check(
        [for (final a in catalog.scan()) a.toJson()],
        [],
        now: 1000,
        mise: () async => {
          spec: ('1.2.3', '2.3.4'),
          'github:other/omp': ('1.2.3', '4.5.6'),
        },
      );
      expect(found.single['key'], 'omp');
      expect(found.single['command'], ['mise', 'upgrade', spec]);
      expect(preview('repair', 'omp')['commands'], [
        "mise --yes install --force --shared '$shared' $spec@1.2.3",
      ]);
    },
  );
}
