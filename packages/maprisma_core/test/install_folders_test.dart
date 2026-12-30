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
