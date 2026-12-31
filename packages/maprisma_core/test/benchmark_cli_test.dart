import 'dart:io';

import 'package:maprisma_core/src/benchmark_cli.dart';
import 'package:test/test.dart';

void main() {
  if (!Platform.isLinux) return;
  test('OpenCode selects the bound model and allows only the file check', () {
    for (final read in [false, true]) {
      final args = <String>[];
      final files = <String, Object>{};
      final mounts = <String>[];
      configureBenchmarkCli(
        agent: 'opencode',
        binary: '/cli/opencode',
        home: '/home/bench',
        model: 'local:latest',
        context: 4096,
        prompt: 'Read the file',
        read: read,
        url: 'http://127.0.0.1:8080/v1',
        provider: 'benchmark-local',
        args: args,
        files: files,
        mounts: mounts,
      );
      final config = files.values.single as Map;
      expect(config['permission'], {'*': 'deny', if (read) 'read': 'allow'});
      expect(config['model'], 'benchmark-local/local:latest');
      expect(config['enabled_providers'], ['benchmark-local']);
      expect(
        config['provider']['benchmark-local']['models']['local:latest']['limit']['context'],
        4096,
      );
      expect(args, contains('--standalone'));
      expect(args.last, 'Read the file');
      expect(mounts, isNot(contains('--ro-bind')));
    }
  });

  test(
    'DSH requires an isolated runtime and headless permission controls',
    () async {
      final home = Directory.systemTemp.createTempSync('bench-dsh-');
      addTearDown(() => home.deleteSync(recursive: true));
      final install = Directory('${home.path}/.local/share/dsh')
        ..createSync(recursive: true);
      final modules = '${install.path}/node_modules';
      final cli = File('$modules/@deepseek-ai/dsh/lib/bin.js')
        ..createSync(recursive: true);
      await Process.run('/usr/bin/chmod', ['700', cli.path]);
      final command = Link('${home.path}/dsh')..createSync(cli.path);
      String? detected() => dshBenchmarkModules(home.path, command.path);
      expect(detected(), isNull);
      final parser = File('$modules/@deepseek-ai/dsh-headless/lib/startup.js')
        ..createSync(recursive: true);
      await Process.run('/usr/bin/chmod', ['600', parser.path]);
      parser.writeAsStringSync('--permission-mode');
      expect(detected(), isNull);
      const flags = '--permission-mode --approval-policy';
      parser.writeAsStringSync(flags);
      expect(detected(), modules);
      final outside = File('${home.path}/other')..writeAsStringSync(flags);
      parser.deleteSync();
      Link(parser.path).createSync(outside.path);
      expect(detected(), isNull);
      Link(parser.path).deleteSync();
      parser.writeAsStringSync(flags);
      await Process.run('/usr/bin/chmod', ['600', parser.path]);
      final version = install.renameSync('${home.path}/v0.4.0-rc.2');
      command.updateSync(cli.path.replaceFirst(install.path, version.path));
      expect(detected(), isNull);
      File('${home.path}/.maprisma').createSync();
      expect(detected(), '${version.path}/node_modules');
    },
    skip: !File('/usr/bin/node').existsSync(),
  );
}
