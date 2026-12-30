import 'dart:io';
import 'package:maprisma_core/src/agent_actions.dart';
import 'package:maprisma_core/src/installers.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  late Directory root;
  late InstallHost host;
  setUp(() {
    root = Directory.systemTemp.createTempSync('install drive ');
    host = InstallHost(root.path, Posix());
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('Jan launcher resolves the AppImage beside the installed version', () {
    final installer = JanInstaller(host);
    final app = File('${root.path}/squashfs-root/AppRun')
      ..createSync(recursive: true);
    app.writeAsStringSync('#!/bin/sh\nprintf "%s\\n" "\$0" "\$1"\n');
    expect(Process.runSync('chmod', ['700', app.path]).exitCode, 0);
    installer.writeLauncher(root.path);
    final link = Link('${root.path}/bin/desktop')
      ..createSync('${root.path}/${installer.binRel}', recursive: true);
    final result = Process.runSync(link.path, ['two words']);
    expect(result.exitCode, 0);
    expect(result.stdout, '${app.path}\ntwo words\n');
  });

  test('a failed sandbox cannot count as a successful stream', () async {
    final archive = File('${root.path}/fixture')..writeAsStringSync('contents');
    expect(
      await runWithDiskBudget(
        ['/usr/bin/false'],
        root.path,
        1000,
        const Duration(seconds: 5),
        input: archive,
      ),
      isFalse,
    );
    expect(
      await runWithDiskBudget(
        ['/usr/bin/grep', '-x', 'contents'],
        root.path,
        1000,
        const Duration(seconds: 5),
        input: archive,
      ),
      isTrue,
    );
  });

  test('provider preview resolves a dedicated folder without creating it', () {
    final jan = JanInstaller(host);
    expect(jan.programFolder(''), jan.defaultFolder);
    final folder = jan.programFolder(root.path);
    expect(folder, '${root.path}/jan');
    expect(Directory(folder).existsSync(), isFalse);
    Directory(folder).createSync();
    File('$folder/keep').writeAsStringSync('mine');
    expect(() => jan.programFolder(root.path), throwsStateError);
    expect(File('$folder/keep').readAsStringSync(), 'mine');
    expect(
      () => StrataInstaller(host).programFolder(root.path),
      throwsFormatException,
    );
  });

  test('unreadable program directory is rejected before listing', () {
    final folder = Directory('${root.path}/jan')..createSync();
    expect(Process.runSync('chmod', ['300', folder.path]).exitCode, 0);
    try {
      expect(
        () => JanInstaller(host).programFolder(root.path),
        throwsStateError,
      );
    } finally {
      Process.runSync('chmod', ['700', folder.path]);
    }
  });

  test('refuses missing mounts, traversal, links and unsafe unit values', () {
    final provider = OllamaInstaller(host);
    for (final path in [
      'relative',
      '${root.path}/missing',
      '${root.path}/..',
      '${root.path}/a\nb',
      '${root.path}/%u',
    ]) {
      expect(
        () => provider.programFolder(path),
        throwsA(anything),
        reason: path,
      );
    }
    Link('${root.path}/ollama').createSync(root.path);
    expect(() => provider.programFolder(root.path), throwsStateError);
  });

  test(
    'shared mise steps keep a spaced path in one argument and preserve the recipe',
    () {
      final folder = installationChild(root.path, 'mise-installs');
      const use = ['mise', '--yes', 'use', '-g', 'codex'];
      final plan = Recipes.sharedInstall(Step('mise', run: [use]), folder);
      expect(plan.run, [
        ['mise', '--yes', 'install', '--shared', folder, 'codex'],
        ['mise', 'settings', 'add', 'shared_install_dirs', folder],
        use,
      ]);
      expect(plan.commands.first, contains("'$folder'"));
      expect(
        () => Recipes.sharedInstall(Step('command', run: [use]), folder),
        throwsFormatException,
      );
      expect(
        () => Recipes.sharedInstall(
          Step(
            'mise',
            run: [
              ['mise', '--yes', 'use', '-g', '--force'],
            ],
          ),
          folder,
        ),
        throwsFormatException,
      );
    },
  );
}
