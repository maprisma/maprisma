import 'dart:io';
import 'package:maprisma_core/src/setup_diagnostics.dart';
import 'package:test/test.dart';
import 'model_choice_test.dart' show llamaSetup, mapOf, qwen;
import 'support/private_fixture.dart';

void main() {
  test(
    'Codex binds its model by provider key across duplicate labels',
    () async {
      final (:home, :core) = llamaSetup('qwen');
      addTearDown(core.dispose);
      final bin = '${home.path}/bin';
      final suffix = Platform.isWindows ? '.cmd' : '';
      File('$bin/claude$suffix').copySync('$bin/codex$suffix');
      writePrivateFixture('${home.path}/.codex/config.toml', '''
model = "qwen"
model_provider = "workstation"
[model_providers.workstation]
name = "My server"
base_url = "http://127.0.0.1:8080/v1"
[model_providers.other]
name = "My server"
base_url = "https://example.org/v1"
''');

      final result = await diagnoseSetup(core.reads, {
        'key': 'llamacpp',
        'agent': 'codex',
      });
      final path = (result['paths'] as List).single as Map;
      expect(path['active'], true);
      expect(path['model'], 'qwen');
      final map = await mapOf(core);
      expect(
        (map['edges'] as List).cast<Map>().any(
          (e) =>
              e['source'] == 'agent:codex' &&
              e['kind'] == 'default' &&
              e['target'] == qwen,
        ),
        isTrue,
      );
    },
  );
}
