@TestOn('linux')
library;

import 'dart:io';
import 'package:maprisma_core/src/connect_apply.dart';
import 'package:maprisma_core/src/context.dart' show step;
import 'package:maprisma_core/src/identity.dart';
import 'package:maprisma_core/src/posix_ffi.dart';
import 'package:maprisma_core/src/provider_config.dart';
import 'package:maprisma_core/src/provider_config_files.dart';
import 'package:maprisma_core/src/provider_scans.dart';
import 'package:maprisma_core/src/scan_files.dart';
import 'package:test/test.dart';

const providerKeys = [
  'ollama',
  'llamacpp',
  'jan',
  'lmstudio',
  'koboldcpp',
  'vllm',
  'strata',
];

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
      final installed = {
        for (final rt in ProviderScans(files).scan())
          if (rt.installed && configurable(rt.key)) rt.key: rt,
      };
      for (final key in providerKeys) {
        final rt = installed[key];
        if (rt == null) {
          stdout.writeln('$key — absent');
          continue;
        }
        final facts = await store.collect(rt);
        final scope = configSchema(rt.key).first['scope'];
        final models = scope == 'global'
            ? ['']
            : (facts['scope_models'] as List).cast<String>();
        var checked = 0, unknown = 0, blocked = 0, measured = 0;
        var knownModels = 0, missingSize = 0, missingTrained = 0;
        final blockReasons = <String, int>{};
        for (final model in (facts['models'] as List).cast<Map>()) {
          final meta = model['meta'] as Map? ?? const {};
          final arch = '${meta['general.architecture'] ?? ''}';
          if (configInt(model['size']) > 0) {
            knownModels++;
          } else {
            missingSize++;
          }
          if (configInt(meta['$arch.context_length']) <= 0) missingTrained++;
        }
        for (final model in models) {
          final math = ConfigMath(facts, model);
          for (final goal in configProfiles) {
            final rec = math.recommend(goal);
            final values = rec['values'] as Map;
            final tokens = configInt(math.role(values, 'context'));
            final row = (rec['recommended'] as List)
                .where((r) => r['id'] == math.id('context'))
                .firstOrNull;
            final result = math.validate(values);
            if ((result['errors'] as List).isNotEmpty) {
              blocked++;
              for (final error in (result['errors'] as List).cast<Map>()) {
                final reason = '${error['text']}'.toLowerCase();
                final category =
                    reason.contains('memory') || reason.contains('gpu')
                    ? 'memory'
                    : reason.contains('context') || reason.contains('parallel')
                    ? 'context'
                    : 'settings';
                blockReasons.update(category, (n) => n + 1, ifAbsent: () => 1);
              }
            }
            if (row == null || row['source'] == 'default') {
              unknown++;
              continue;
            }
            final why = '${rt.key} $goal';
            if (row['source'] == 'measured') {
              measured++;
              expect(
                tokens,
                lessThanOrEqualTo(configInt(math.measurement['ctx'])),
                reason: why,
              );
            }
            expect(tokens, greaterThan(0), reason: why);
            if (math.trained > 0) {
              expect(tokens, lessThanOrEqualTo(math.trained), reason: why);
            }
            // Probe the next step only if placement stays fixed and the
            // calculation has no independent CPU split or measured ceiling.
            final fit = rec['fit'] as Map;
            final next = tokens + step;
            final limits = math.field('context')?['range'] as List?;
            if (row['source'] == 'calculated' &&
                !math.perSlot &&
                (math.trained == 0 || next <= math.trained) &&
                (limits == null || next <= configInt(limits.last)) &&
                (fit['basis'] == 'ram' ||
                    math.layers(values) >= math.blocks + 1)) {
              final larger = math.fit({...values, math.id('context')!: next});
              expect(
                larger['total'],
                greaterThan(larger['available'] as int),
                reason: why,
              );
            }
            checked++;
          }
        }
        printOnFailure('No settings were changed.');
        stdout.writeln(
          '${rt.key} — $scope, ${models.length} scopes, $knownModels sized models, '
          '$missingSize without size, $missingTrained without trained limit; '
          '$checked estimated goals ($measured measured), $unknown unknown, '
          '$blocked blocked ${blockReasons.toString()}; '
          '${facts['writable'] == true ? 'writable' : 'advice/read-only'}, '
          '${rt.running ? 'running' : 'stopped'}',
        );
      }
      expect(installed, isNotEmpty, reason: 'No supported provider detected');
    },
    skip: Platform.environment['MAPRISMA_LIVE_PROVIDER_TESTS'] != '1'
        ? 'Opt in to read installed provider facts'
        : false,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}
