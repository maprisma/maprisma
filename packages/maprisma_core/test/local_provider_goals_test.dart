@TestOn('linux')
library;

import 'dart:io';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_config.dart';
import 'package:maprisma_core/src/provider_config_files.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:test/test.dart';

/// Explicit live inventory only. No prompts, downloads, writes, service
/// changes or model loads. Report counts without model names or user paths.
void main() {
  test(
    'local provider goals use this computer and respect trained limits',
    () async {
      final identity = AppIdentity();
      final files = ScanFiles(identity);
      final store = ProviderConfigFiles(
        files,
        ConfigFiles(Posix(), identity.home),
      );
      var count = 0;
      for (final rt in ProviderScans(
        files,
      ).scan().where((r) => r.installed && configurable(r.key))) {
        final facts = await store.collect(rt);
        final scope = configSchema(rt.key).first['scope'];
        final models = scope == 'global'
            ? ['']
            : (facts['scope_models'] as List).cast<String>();
        var checked = 0, unknown = 0, blocked = 0;
        for (final model in models) {
          final math = ConfigMath(facts, model);
          for (final goal in configProfiles) {
            final rec = math.recommend(goal);
            final values = rec['values'] as Map;
            final tokens = configInt(math.role(values, 'context'));
            final row = (rec['recommended'] as List)
                .where((r) => r['id'] == math.id('context'))
                .firstOrNull;
            if (row == null || row['source'] == 'default') {
              unknown++;
              continue;
            }
            expect(tokens, greaterThan(0), reason: '${rt.key} $goal');
            if (math.trained > 0) {
              expect(
                tokens,
                lessThanOrEqualTo(math.trained),
                reason: '${rt.key} $goal',
              );
            }
            final result = math.validate(values);
            if ((result['errors'] as List).isNotEmpty) blocked++;
            checked++;
          }
        }
        printOnFailure('No settings were changed.');
        stdout.writeln(
          '${rt.key} — $checked sized, $unknown without estimates, $blocked blocked by validation. Writable: ${facts['writable']}',
        );
        count++;
      }
      expect(count, greaterThan(0), reason: 'No supported provider detected');
    },
    skip: Platform.environment['MAPRISMA_LIVE_PROVIDER_TESTS'] != '1'
        ? 'Opt in to read installed provider facts'
        : false,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
