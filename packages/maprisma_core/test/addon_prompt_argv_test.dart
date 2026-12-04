// An agent add-on signed before 2.2.4 (the published agent-claude 2.2.2,
// copied unchanged) puts prompts into argv: it still loads, but its ask,
// research and project tables stay out, also the app's own copies of them,
// and its card asks for an update.
import 'dart:io';

import 'package:maprisma_core/src/addons.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory temp;
  setUp(() {
    temp = Directory.systemTemp.createTempSync('addon-prompt-argv');
    final folder = Directory(p.join(temp.path, 'agent-claude'))..createSync();
    final fixture = p.join(
      'test',
      'fixtures',
      'addons',
      'prompt-argv',
      'agent-claude',
    );
    for (final f in Directory(fixture).listSync()) {
      File(f.path).copySync(p.join(folder.path, p.basename(f.path)));
    }
  });
  tearDown(() => temp.deleteSync(recursive: true));

  test('an add-on with prompts in argv loads without those runs', () {
    final source = File(
      p.join(temp.path, 'agent-claude', 'agent.toml'),
    ).readAsStringSync();
    expect(source, contains('"{prompt}"'));
    final registry = AddonRegistry(AddonVerifier(Posix()), [temp.path])
      ..reload({'agent-claude'});
    final item = registry.items.single;
    expect(item.state, 'loaded');
    expect(item.reason, startsWith(promptArgvReason));
    expect(item.reason, contains('ask'));
    expect(item.reason, contains('project'));
    final claude = registry.adapters.lastWhere((a) => a.command == 'claude');
    // Fail closed: not the add-on's, and not the app's own either.
    for (final key in ['ask', 'research', 'project']) {
      expect(claude.table(key), isEmpty, reason: key);
    }
    // Its other facts still work.
    expect(claude.table('task')['argv'], ['claude', '{prompt}']);
    expect(claude.table('mcp')['path'], '~/.claude.json');
    final card =
        (registry.snapshot({'agent-claude'}, (_) => [], temp.path)['addons']
                    as List)
                .single
            as Map;
    expect(card['outdated'], isTrue);
    expect(card['loaded'], isTrue);
  });
}
