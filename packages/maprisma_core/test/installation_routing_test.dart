import 'dart:io';
import 'package:maprisma_core/maprisma_core.dart';
import 'package:maprisma_core/src/action_rules.dart';
import 'package:maprisma_core/src/installers.dart';
import 'package:test/test.dart';

void main() {
  test('repair requires update permission even if the binary is missing', () {
    for (final verb in ['repair', 'update']) {
      final agent = actionChecks('agents.action_preview', {
        'command': 'pi',
        'action': verb,
      }).single;
      final provider = actionChecks('installers.preview', {
        'kind': 'runtime',
        'key': 'ollama',
        'maintenance': verb,
      }, RuleFacts(installed: (_, _) => false)).single;
      expect(
        (agent.action, agent.category, agent.item),
        ('update', 'agents', 'pi'),
      );
      expect(
        (provider.action, provider.category, provider.item),
        ('update', 'providers', 'ollama'),
      );
    }
  });

  if (!Platform.isLinux) return;
  late String home;
  late CoreService core;
  setUp(() {
    home = Directory.systemTemp.createTempSync('installation routes ').path;
    core = CoreService(
      environment: {
        'HOME': home,
        'PATH': '$home/.local/bin:$home/bin',
        'MAPRISMA_DESKTOP': 'generic',
        'MAPRISMA_SCAN_PROC': '$home/proc',
        'MAPRISMA_SCAN_SYSTEM_ROOT': home,
      },
    );
  });
  tearDown(() {
    core.dispose();
    Directory(home).deleteSync(recursive: true);
  });
  Map<String, Map> local() => {
    for (final item in core.dispatch('providers.snapshot', {})['local'] as List)
      item['key'] as String: item as Map,
  };

  test('only real installers are offered and Jan desktop is detected', () {
    final exe = File('$home/bin/jan-desktop')
      ..createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\nexit 0\n');
    core.reads.files.posix.chmodPath(exe.path, 0x1c0);
    final rows = local();
    expect(rows['jan']!['installed'], isTrue);
    expect(rows['jan']!['installable'], isFalse);
    expect(rows['vllm']!['installable'], isFalse);
    expect(
      rows.values.where((r) => r['installable'] == true).map((r) => r['key']),
      unorderedEquals(['llamacpp', 'ollama', 'koboldcpp', 'strata']),
    );
  });

  test('a broken managed launcher still leads to maintenance', () {
    final registry = Installers(core.reads.files);
    final provider = registry.find('runtime', 'koboldcpp')!;
    final folder = provider.programFolder(
      (Directory('$home/Shared dir')..createSync()).path,
    );
    provider.claim(folder, '$home/models');
    const tag = 'v1.2.3-vulkan';
    final exe = File('$folder/$tag/${provider.binRel}')
      ..createSync(recursive: true);
    provider.switchTo(folder, tag);
    exe.deleteSync();
    final row = local()['koboldcpp']!;
    expect(row['installed'], isTrue);
    expect(row['installable'], isFalse);
    expect(row['can_control'], isFalse);
  });

  test(
    'maintenance rejects a new destination, new build or wrong operation',
    () {
      for (final change in [
        {'maintenance': 'install'},
        {'install_root': home},
        {'build': 'cpu'},
        {'kind': 'agent'},
      ]) {
        expect(
          () => core.dispatch('installers.preview', {
            'kind': 'runtime',
            'key': 'llamacpp',
            'maintenance': 'repair',
            ...change,
          }),
          throwsFormatException,
          reason: '$change',
        );
      }
    },
  );
}
