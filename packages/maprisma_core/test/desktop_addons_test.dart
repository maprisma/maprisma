import 'dart:convert';
import 'dart:io';
import 'package:maprisma_core/src/adapters.dart';
import 'package:maprisma_core/src/agent_catalog.dart';
import 'package:test/test.dart';

void main() {
  for (final (command, package, client) in [
    ('chatgpt', 'openai-codex-desktop', 'chatgpt'),
    ('claude-desktop', 'claude-desktop', 'claude'),
  ]) {
    test(
      '$command desktop template detects only its app and offers the curated package',
      () {
        final path = '../../templates/agent-$command';
        final meta = jsonDecode(File('$path/addon.json').readAsStringSync());
        final adapter = Adapter.parse(
          File('$path/agent.toml').readAsStringSync(),
        );
        final record = AgentRecord(
          adapter,
          name: adapter.name,
          icon: '',
          installed: false,
        );
        expect(meta['id'], 'agent-$command');
        expect(meta['provides'], [command]);
        expect(meta['detect'], {
          'commands': [command],
          'paths': [],
        });
        expect(meta['reads'], isEmpty);
        expect(adapter.facts['command'], command);
        expect(adapter.facts['package'], package);
        expect(adapter.facts['install'], [
          {
            'kind': 'command',
            'argv': ['omarchy-pkg-add-curated', package],
          },
        ]);
        expect(record.desktopClient, Platform.isLinux ? client : null);
      },
    );
  }
}
