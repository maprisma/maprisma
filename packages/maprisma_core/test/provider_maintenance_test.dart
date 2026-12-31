import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/installers.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  late String home, folder, tag, build, latest;
  late Installer provider;
  late Installers registry;
  late InstallerPlans plans;
  const asset = 'package';
  const contents = 'stand-in executable';
  File write(String path, String content, {int mode = 0x180}) {
    final f = File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    registry.host.posix.chmodPath(path, mode);
    return f;
  }

  setUp(() {
    home = Directory.systemTemp.createTempSync('provider lifecycle ').path;
    registry = Installers(
      ScanFiles(
        AppIdentity(
          environment: {
            'HOME': home,
            'MAPRISMA_SCAN_PROC': '$home/proc',
            'PATH': '$home/.local/bin:$home/bin',
          },
        ),
      ),
      releaseLookup: (inst, gpu, currentBuild) async {
        expect(currentBuild, build);
        return Release(
          latest,
          [(asset, 'https://example.invalid/fixture', contents.length)],
          {asset: sha256.convert(utf8.encode(contents)).toString()},
        );
      },
    );
    plans = InstallerPlans(() => 'approved');
  });
  tearDown(() => Directory(home).deleteSync(recursive: true));
  void setup([String key = 'koboldcpp']) {
    provider = registry.find('runtime', key)!;
    build = provider.builds.isEmpty ? '' : 'vulkan';
    tag = switch (key) {
      'llamacpp' => 'b9001-vulkan',
      'koboldcpp' => 'v1.2.3-vulkan',
      _ => 'v1.2.3',
    };
    latest = switch (key) {
      'llamacpp' => 'b9010-vulkan',
      'koboldcpp' => 'v1.2.4-vulkan',
      _ => 'v1.2.4',
    };
    final custom = Directory('$home/Shared install')..createSync();
    folder = provider.programFolder(custom.path);
    final models = '$home/Unrelated models';
    provider.claim(folder, models);
    write('$folder/$tag/${provider.binRel}', 'old', mode: 0x1c0);
    provider.switchTo(folder, tag);
    if (provider.envFile != null) {
      provider.writeOwn(provider.envFile!, 'CUSTOM=stay\n', 0x180);
    }
    provider.writeOwn(provider.unitFile!, provider.unitText(models));
    write('$models/local.gguf', 'fixture');
  }

  Future<Map<String, dynamic>> preview([
    String op = 'update',
    String? id,
  ]) async => plans.register(
    await registry.prepare({
      'kind': 'runtime',
      'key': id ?? provider.key,
      'maintenance': op,
    }),
  );
  Map<String, dynamic> args(Map row) => {
    'installer': row['installer'],
    'start_now': false,
    'start_at_login': false,
  };
  Future<Map<String, dynamic>> apply(
    Map row, {
    void Function()? afterStage,
  }) async {
    final body = plans.apply(args(row), (plan) => plan);
    return registry.execute(utf8.encode(jsonEncode(body)), (n, text) {
      if (text == 'download $asset') {
        // Place the complete checked fixture in the private download cache.
        // The test uses no external provider, network or service manager.
        final stage = Directory(
          folder,
        ).listSync().where((e) => e.path.contains('/.maprisma-stage-')).single;
        write('${stage.path}/downloads/$asset', contents);
      } else if (text == 'unpack') {
        afterStage?.call();
      }
    });
  }

  test('managed review respects custom parent and installed build', () async {
    for (final key in ['ollama', 'llamacpp', 'jan', 'koboldcpp']) {
      setup(key);
      final row = await preview();
      expect(row['install_folder'], folder);
      expect(row['current_version'], tag);
      expect(row['build'], build);
      expect(row['version'], latest);
      expect(row['maintenance'], 'update');
      expect(row['has_service'], isFalse);
      expect(
        () => plans.apply({...args(row), 'start_now': true}, (x) => x),
        throwsFormatException,
      );
      expect(
        registry.prepare({
          'kind': 'runtime',
          'key': key,
          'maintenance': 'repair',
          'install_root': home,
        }),
        throwsFormatException,
      );
      Directory('$home/Shared install').renameSync('$home/saved-$key');
    }
  });
  test(
    'verified update preserves the old binary, service, preferences and models',
    () async {
      setup();
      final unit = File(provider.unitFile!).readAsStringSync();
      final env = File(provider.envFile!).readAsStringSync();
      final row = await preview();
      expect((await apply(row))['ok'], isTrue);
      expect(provider.currentVersion(), latest);
      expect(
        File('$folder/current/${provider.binRel}').readAsStringSync(),
        contents,
      );
      expect(File('$folder/$tag/${provider.binRel}').readAsStringSync(), 'old');
      expect(File(provider.unitFile!).readAsStringSync(), unit);
      expect(File(provider.envFile!).readAsStringSync(), env);
      expect(
        File('$home/Unrelated models/local.gguf').readAsStringSync(),
        'fixture',
      );
      await expectLater(apply(row), throwsFormatException);
      expect((await preview())['reason'], 'current');
    },
  );
  test(
    'same-version repair restores a missing executable and keeps the original tree',
    () async {
      setup();
      latest = tag;
      File('$folder/$tag/${provider.binRel}').deleteSync();
      final row = await preview('repair');
      expect((await apply(row))['ok'], isTrue);
      expect(provider.currentVersion(), tag);
      expect(Link('$folder/current').targetSync(), startsWith('$tag.repair-'));
      final first = Link('$folder/current').targetSync();
      expect((await apply(await preview('repair')))['ok'], isTrue);
      expect(Link('$folder/current').targetSync(), isNot(first));
      expect(provider.currentVersion(), tag);
      expect(Directory('$folder/$first').existsSync(), isTrue);
      expect(Directory('$folder/$tag').existsSync(), isTrue);
      expect(
        File('$folder/current/${provider.binRel}').readAsStringSync(),
        contents,
      );
    },
  );
  test(
    'running, external and vendor-owned providers never get an install token',
    () async {
      for (final key in ['vllm', 'lmstudio']) {
        expect(registry.find('runtime', key)!.canInstall, isFalse);
      }
      for (final key in ['strata', 'vllm', 'lmstudio', 'llamacpp']) {
        final row = await preview('repair', key);
        expect(row['manual'], isTrue);
        expect(row.containsKey('installer'), isFalse);
      }
      setup();
      write('$home/proc/1/comm', 'koboldcpp');
      write('$home/proc/1/cmdline', '$folder/current/koboldcpp');
      expect((await preview())['reason'], 'running');
    },
  );
  test(
    'unknown markers, mismatched links and older releases cannot update',
    () async {
      setup();
      latest = 'v1.1.1-vulkan';
      expect((await preview())['reason'], 'downgrade');
      final old = File('$folder/$marker').renameSync('$folder/$legacyMarker');
      expect(provider.installedFolder(), folder);
      write('$folder/$marker', '{"runtime":"other"}');
      expect(provider.installedFolder(), isNull);
      expect((await preview())['manual'], isTrue);
      File('$folder/$marker').deleteSync();
      expect(old.existsSync(), isTrue);
      Link('$home/.local/bin/koboldcpp').updateSync('$folder/current/other');
      expect(provider.installedFolder(), isNull);
    },
  );
  test(
    'stale preview and changes during extraction block publication',
    () async {
      setup();
      final row = await preview();
      provider.writeOwn(provider.envFile!, 'CUSTOM=changed');
      await expectLater(apply(row), throwsFormatException);
      final second = await preview();
      await expectLater(
        apply(second, afterStage: () => write(provider.unitFile!, 'foreign')),
        throwsFormatException,
      );
      expect(provider.currentVersion(), tag);
      expect(File(provider.unitFile!).readAsStringSync(), 'foreign');
      expect(Directory('$folder/$latest').existsSync(), isFalse);
    },
  );
  test('existing destination cannot be replaced', () async {
    setup();
    write('$folder/$latest/foreign', 'untouched');
    await expectLater(apply(await preview()), throwsFormatException);
    expect(provider.currentVersion(), tag);
    expect(File('$folder/$latest/foreign').readAsStringSync(), 'untouched');
  });

  test(
    'fresh install preview uses the chosen parent without claiming a folder',
    () async {
      final custom = Directory('$home/Empty folder')..createSync();
      build = 'vulkan';
      latest = 'v1.2.3-vulkan';
      final row = plans.register(
        await registry.prepare({
          'kind': 'runtime',
          'key': 'koboldcpp',
          'build': build,
          'install_root': custom.path,
        }),
      );
      expect(row['install_folder'], '${custom.path}/koboldcpp');
      expect(row.containsKey('maintenance'), isFalse);
      expect(custom.listSync(), isEmpty);
    },
  );
  test(
    'an unmanaged PATH executable blocks first install and gets manual actions',
    () async {
      final binary = write('$home/bin/ollama', 'external', mode: 0x1c0);
      final row = await preview('update', 'ollama');
      expect(row['reason'], 'external');
      expect(row['path'], binary.path);
      expect(row.containsKey('installer'), isFalse);
      await expectLater(
        registry.prepare({'kind': 'runtime', 'key': 'ollama'}),
        throwsFormatException,
      );
      expect(binary.readAsStringSync(), 'external');
    },
  );
  test('provider started during staging blocks an update', () async {
    setup();
    final row = await preview();
    await expectLater(
      apply(
        row,
        afterStage: () {
          write('$home/proc/123/comm', 'koboldcpp');
          write('$home/proc/123/cmdline', '$folder/current/koboldcpp');
        },
      ),
      throwsFormatException,
    );
    expect(provider.currentVersion(), tag);
  });
  test(
    'a change of build or release after approval blocks publication',
    () async {
      setup();
      final row = await preview();
      latest = 'v2.0.0-vulkan';
      await expectLater(apply(row), throwsFormatException);
      latest = 'v3.0.0-cuda';
      await expectLater(preview(), throwsFormatException);
      expect(provider.currentVersion(), tag);
    },
  );

  test('a damaged staged executable is never published', () async {
    setup();
    final row = await preview();
    final before = File('$folder/$marker').readAsStringSync();
    await expectLater(
      apply(
        row,
        afterStage: () {
          final work = Directory(folder)
              .listSync()
              .where((e) => e.path.contains('/.maprisma-stage-'))
              .single;
          File('${work.path}/downloads/$asset').writeAsStringSync('damaged');
        },
      ),
      throwsStateError,
    );
    expect(File('$folder/$marker').readAsStringSync(), before);
    expect(provider.currentVersion(), tag);
  });
  test(
    'a competing PATH executable blocks maintenance of a missing binary',
    () async {
      setup();
      File('$folder/$tag/${provider.binRel}').deleteSync();
      final other = write(
        '$home/bin/${provider.command}',
        'external',
        mode: 0x1c0,
      );
      final row = await preview('repair');
      expect(row['reason'], 'unsafe');
      expect(row.containsKey('installer'), isFalse);
      expect(other.readAsStringSync(), 'external');
    },
  );
}
